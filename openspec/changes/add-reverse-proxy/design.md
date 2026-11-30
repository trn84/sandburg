# Design

## Context

Everything runs in one container under supervisord. Each web service binds `BIND_ADDR` (default `127.0.0.1`, `0.0.0.0` under compose) on a fixed port. Tailscale runs in userspace mode (`start-tailscale.sh`), and tailscaled forwards incoming tailnet connections on *any* port to `127.0.0.1:<port>`. That's why the README calls the tailnet the security boundary.

The entrypoint already generates two configs from the `ENABLE_*` flags: `/run/sandburg/mcp-proxy.json`, which has a placeholder server for each disabled service, and `/run/sandburg/mafl-config.yml`. The terminal's on/off decision is made once in the entrypoint and exported. Tailscale state is in memory only (`--state=mem:`), so the node is ephemeral.

Clients: the plugin's `plugin.json` builds URLs from `${user_config.host}`, and the `sandburg` CLI builds `http://${host}:8090` and `http://${host}:9090`. The CLI's `status` uses the MCP proxy's `/_readyz`, and the image's `HEALTHCHECK` uses `/_healthz`.

See proposal.md for the motivation and specs/ for the required behaviour.

## Goals / Non-Goals

**Goals:**
- Generate the routes from the existing flags, so adding a service means adding one entry, not editing five files.
- Make "proxy only" real on the tailnet, not just in the docs.
- Get HTTPS without a public DNS name or opening ports, and without hitting Let's Encrypt rate limits on frequently restarted pods.

**Non-Goals:**
- A shared login in front of all services. The web interfaces have none at all (D6); MCP keeps its token.
- Hiding the Blender and FreeCAD bridges or SPICEBridge's viewer. They stay on `127.0.0.1` and are a possible follow-up using the same backend address.
- Subdomain routing and per-route access control by client identity.

## Decisions

**D1: Caddy, as a pinned static binary.**
Caddy is installed from its GitHub release, pinned by version and SHA-256 the same way as ttyd. It serves HTTP and HTTPS from one small config. It gets certificates for `*.ts.net` names from the local tailscaled on its own, with no plugin needed. It streams responses with `flush_interval -1`, which the MCP streamable-HTTP responses need.
Alternatives: Traefik (its discovery reads Docker labels across containers, which doesn't apply to a single container, and it would need a file provider anyway); nginx (no built-in Tailscale certificates, more config for websockets and streaming); `tailscale serve` (works only with Tailscale, so compose would need a second mechanism, and it can't do basic auth).

**D2: Routes generated in two steps.**
The entrypoint writes `/run/sandburg/caddy-routes.caddy`, a snippet holding every `handle` block. It is built from the effective flags and the server names in `/run/sandburg/mcp-proxy.json`, which include the placeholders. The entrypoint then checks the snippet with `caddy validate` against a minimal site, in the same way it calls `mcp-proxy -check-config`, so a broken config fails at start with a clear error.
`start-caddy.sh` writes the site blocks around the snippet at run time: `http://` always, and `https://<fqdn>` when D5 applies. The site blocks are written at run time because the Tailscale name and certificate status are only known after `tailscale up`, which happens after the entrypoint.
The web routes come from a small table in the entrypoint: path, backend port, flag, prefix mode, and fallback port. That way the dashboard cards (D9) and the summary are generated from the same data.

**D3: Backends on `127.0.0.2`; only Caddy on `BIND_ADDR`.**
`common.sh` defines `BACKEND_ADDR=127.0.0.2`. The whole `127.0.0.0/8` range is local on Linux, so no setup is needed. The services that used to bind `BIND_ADDR` now bind `BACKEND_ADDR`: dufs, websockify, ComfyUI, OpenCode, ttyd, Mafl and mcp-proxy. Tailscale's forwarding dials `127.0.0.1:<port>` and is refused, which meets the "Backends unreachable from outside" requirement without firewall rules. Under compose only the proxy port is published, and backends don't listen on `0.0.0.0` anymore.
Internal callers switch to `BACKEND_ADDR`: OpenCode's MCP URLs, comfy-mcp's ComfyUI host (`COMFY_LOCAL_URL`, which comfy-cli reads), `wait_for_port`, `sandburg-status` and the `HEALTHCHECK`, which now goes through Caddy on `127.0.0.1:80/_healthz`. `wait_for_port` gets an address argument, but its default stays `127.0.0.1`, because x11vnc (5900) and the Blender and FreeCAD bridges remain there. Mafl moves from port 80 to `127.0.0.2:3000`, since Caddy takes port 80.
A fallback port can't reuse the backend's port number: under compose, Caddy binds `0.0.0.0:<port>`, which on Linux collides with a backend on `127.0.0.2:<port>`. OpenCode therefore listens on `127.0.0.2:4097`, and Caddy serves it on 4096.
`BIND_ADDR` keeps its name and meaning: the address the outside world uses. The `BIND_ADDR` warning in the entrypoint now applies only to the proxy.
Alternatives: Unix sockets (not every service supports them, e.g. websockify and Mafl); keeping `127.0.0.1` and relying on Tailscale ACLs (userspace mode can't restrict local ports); running tailscaled with a TUN device (not available on RunPod).

**D4: How each app handles its path.**
- `/files/`: dufs `--path-prefix /files`, proxied without stripping, so its HTML links and WebDAV `href`s are correct.
- `/terminal/`: ttyd `--base-path /terminal`, proxied without stripping. `--check-origin` still holds because Caddy passes the `Host` header through.
- `/vnc/`: `handle_path` strips the prefix. `/vnc/` redirects to `/vnc/vnc.html?path=vnc/websockify&autoconnect=1&resize=remote`, because noVNC takes its websocket path relative to the host root.
- `/comfyui/` and `/opencode/`: `handle_path` strips the prefix. An app that fails under a prefix gets a **fallback port** instead: Caddy listens on `BIND_ADDR:<port>` and proxies to the backend, keeping the familiar number (8188, 4096). The path route then redirects to that port, and compose publishes it. The fallback is a per-row setting in the D2 table, so switching an app needs no new code.
  Spike 1.2 results (local container, Caddy 2.11.9):
  - **ComfyUI:** path. The frontend derives its API base from `location.pathname` (`readLaunchContext`), and its assets are relative. Through `/comfyui/`, `api/system_stats` and `api/object_info` return 200, and `ws?clientId=…` upgrades (101). Queueing an image wasn't tested, because no model was loaded; that's covered by 8.2.
  - **OpenCode 2.3.2:** fallback port 4096. Its HTML loads `/_assets/…` from the root, and `opencode serve` has no base-path option.
- Web routes and the fallback-port sites use `encode zstd gzip`. On the pod, ComfyUI's ~20 MB of uncompressed JavaScript over plain HTTP made the first load take long enough to look broken. The MCP route is not encoded, so streamed responses aren't buffered.
- `/<service>/mcp`, `/_readyz`, `/_healthz`: to mcp-proxy, unstripped, with `flush_interval -1`. mcp-proxy's `baseURL` becomes `http://${TS_HOSTNAME}`.
- `/`: Mafl. With the dashboard off, `/` is a static `respond` listing the available paths.
- Unknown paths: `respond 404`.

**D5: HTTPS from tailscaled, with certificates cached on the volume.**
When `TS_AUTHKEY` is set, `start-caddy.sh` waits up to 60 s for `tailscale status --json`. It reads `.Self.DNSName` (trailing dot removed) and `.CertDomains`. If the name is among the cert domains, it adds an `https://<fqdn>` site that imports the routes and listens on `BIND_ADDR:443`. Caddy then fetches the certificate from tailscaled.
`auto_https disable_redirects` turns off Caddy's general redirect. With HTTPS active, the HTTP site redirects only browser page loads (`GET` with `Upgrade-Insecure-Requests: 1`) to the `.ts.net` name, with a 302 so browsers don't cache it if HTTPS is turned off later. The plugin, the `sandburg` command, WebDAV clients and curl don't send that header and stay on HTTP. (A first attempt used `Sec-Fetch-Mode: navigate`, but browsers send the Fetch Metadata headers only to secure origins, never over plain HTTP.)
HTTPS and the redirect are only switched on once tailscaled actually has a certificate. Otherwise a refused certificate (e.g. Let's Encrypt's limit of 5 per name and week) would send browsers to an HTTPS address that can't answer. `start-caddy.sh` asks tailscaled for it (`tailscale cert`) in a detached background job and waits up to 10 s: a cached certificate comes back in well under a second and Caddy starts with HTTPS. A new one took about 40 s on the pod, so Caddy then starts HTTP-only, and the job restarts Caddy once the certificate is there. A refusal leaves HTTP only and logs Tailscale's error. State files in `/run/sandburg` (`https-ready`, `https-failed`, `https-deferred`, removed by the entrypoint at every boot) limit this to one attempt per boot, so a Caddy crash loop can't use up the limit. This replaces an earlier warm-up request, which fetched the certificate but couldn't stop the redirect when that failed. The container summary is printed before Caddy knows the name, so `start-caddy.sh` writes the HTTPS URL to the container log itself. If Tailscale is off, comes up too late, or has no cert domains, Caddy starts HTTP-only and logs the reason. Caddy starts without waiting when `TS_AUTHKEY` is unset.
Certificate caching: tailscaled stores certificates under its state directory, which `--state=mem:` doesn't have. Without a cache, every pod restart would request a new Let's Encrypt certificate and run into the limit of 5 duplicate certificates per week. `start-tailscale.sh` therefore adds `--statedir=/workspace/.sandburg/tailscale` and keeps `--state=mem:`. The node stays ephemeral, and certificates persist on the volume. Task 1.1 checks that tailscaled accepts this combination and caches there; if it doesn't, the fallback is Caddy's own storage at `/workspace/.sandburg/caddy`.
Alternatives: `tailscale cert` into files plus a renewal cron (more moving parts); HTTPS only with a redirect (would break the short MagicDNS name, whose certificate can't match).

**D6: No passwords on the web interfaces, and a host-name gate.**
Merged with the `feature/tailnet-proxy` work: the tailnet is the login, and compose publishes the proxy on `127.0.0.1` only (`PUBLISH_ADDR` and the intranet/SSH-tunnel setups are gone). So the VNC password, `TERMINAL_PASSWORD`/`TERMINAL_USER`, the file server's required token and the ComfyUI `basic_auth` planned here are dropped. x11vnc moves to the backend address without a password. dufs accepts anonymous requests and still the token user the `sandburg` command sends. OpenCode always wants a password, so the entrypoint generates one per start and the proxy adds the `Authorization` header (and strips a stale `auth_token` query parameter).
Without passwords, DNS rebinding becomes the main browser risk: a page could point its own domain at `127.0.0.1` or the tailnet IP. The entrypoint therefore writes a gate (`caddy-gate.caddy`), imported first into every site, that answers 403 unless the host name is the tailnet name (`<name>(-<n>)?(.<tailnet>.ts.net)?`), an IP address or `localhost`. It is a `route` block of its own so it runs before the routes, which are also a `route` block.

**D7: Clients.**
`plugin.json` URLs become `http://${user_config.host}/<service>/mcp`. The `host` description mentions `127.0.0.1:8080` for a local container, and the version goes to 0.3.0. In `plugin/bin/sandburg`, `files="http://${host}/files"` and `proxy="http://${host}"`. When `status` gets no answer from `/_readyz`, it probes `http://${host}:9090/_readyz`. If that answers, the CLI reports an old image and suggests plugin 0.2.0, as required by "Clear error against an old image". `client/mcp.json.example` and OpenCode's `AGENTS.md` change the same way. MCP clients stay on HTTP: the tailnet already encrypts the traffic, and the short name has no matching certificate.

**D8: Compose.**
Compose publishes one port, `"127.0.0.1:${PROXY_PORT:-8080}:80"`, plus any fallback ports from D4. `DASHBOARD_PORT` becomes `PROXY_PORT`, and `.env.example` and `docs/self-hosting.md` explain the rename. A server joins the tailnet like a pod; on a shared one, `BIND_ADDR=127.0.0.1` keeps the proxy off the host. There's no HTTPS under compose unless Tailscale runs inside the container.

**D9: Dashboard links are relative.**
Cards link to `/files/`, `/vnc/` and so on instead of `http://${TS_HOSTNAME}:<port>`. The links then work whichever way the dashboard was opened: the short name, the HTTPS name, or `localhost:8080`. Only fallback-port cards need an absolute URL. They use `${TS_HOSTNAME}` and say "port N" in the description. The MCP card shows `http://${TS_HOSTNAME}/<service>/mcp`.
Spike 1.3 result: Mafl's config schema accepts any string, but its card component renders an `<a>` only when `isUrl(link)` passes, and `isUrl` is `new URL(link)` without a base. That rejects `/files/`, so the card would become a plain `<div>`. The Mafl build stage therefore patches `src/utils/validation.ts` so that links starting with `/` count as URLs, the same approach as the mcp-proxy patch, with a `grep` that fails the build if the patch stops applying.

**Pod check 2026-11-30 (image `:proxy`, spike 1.1):** from a tailnet device, ports 8090, 6080, 8188, 4097, 7681, 9090 and 3000 are refused; only Caddy's 80, 443 and 4096 answer. HTTPS on `https://sandburg.<tailnet>.ts.net/` serves a valid Let's Encrypt certificate obtained through tailscaled. After the second restart, `tailscale cert` returned the cached certificate from `/workspace/.sandburg/tailscale/certs` in 0.03 s (same serial number). The cache folder was empty at that start, so it issued a new certificate once. The third pod start issued yet another one: on this pod `/workspace` comes up empty after every restart (no network volume), so the cache can't help there. The cache only pays off with a persistent `/workspace`, as the README assumes.

**D10: Relation to `add-llm-server`.**
That change publishes vLLM on `BIND_ADDR:8000`. Whichever lands second updates the other. If this one lands first, `add-llm-server` binds `BACKEND_ADDR:8000` and adds a `/llm/` row (prefix stripped, so the API is `http://<host>/llm/v1`), with no compose port. If the LLM change lands first, this change adds that row and removes port 8000 from compose. Task 7.3 records it in the LLM change.

## Risks / Trade-offs

- [ComfyUI or OpenCode frontends break under a prefix] → spike task 1.2 before any routing work; the fallback port from D4 is a config-row switch.
- [Tailscale userspace forwarding reaches `127.0.0.2` after all] → task 1.1 checks this first with a throwaway listener. If it does, stop and bring the options to the user (Unix sockets where the service supports them, or "proxy only" in compose and the docs only) before going on.
- [Let's Encrypt rate limit on frequent restarts] → certificate cache on the volume (D5); verified by restarting twice and checking that no new certificate is issued (tailscaled log).
- [Breaking change for every existing user] → plugin version bump, release note, and the old-image detection in the CLI. The plugin and image are released together.
- [Long MCP calls (15–30 min renders) cut off by proxy timeouts] → Caddy has no default read or write timeout for proxied requests; task 8.2 runs a long Blender render through the proxy.
- [Caddy crash takes down all web access] → supervisord restarts it. The MCP proxy, files and the rest keep running and are reachable again as soon as Caddy is back. `sandburg-status` shows Caddy's state.
- [Websockets (noVNC, ttyd, ComfyUI) through the proxy] → Caddy proxies upgrades by default; covered by the integration checks.

## Migration Plan

1. Release the image and plugin 0.3.0 together, with a release note: update the plugin (`/plugin update sandburg@sandburg`) when switching to the new image, and change `DASHBOARD_PORT` to `PROXY_PORT` in compose `.env` files.
2. Pods pick up the change on their next image pull. Nothing on the volume needs migrating, apart from the new `tailscale/` cache directory.
3. Rollback: the previous image tag together with plugin 0.2.0.

## Open Questions

- Exact Caddy version to pin (latest 2.x at implementation time).
- noVNC query parameters beyond `path` (e.g. `reconnect`) are cosmetic and can be settled during the spike.
