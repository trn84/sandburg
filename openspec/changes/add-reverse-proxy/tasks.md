# Tasks

Work happens on a new branch `feature/reverse-proxy` based on `main`. Checks marked "pod" need a built x86_64 image (workflow dispatch with a tag, as for `:dev`) running with `TS_AUTHKEY` in a tailnet with MagicDNS and HTTPS certificates enabled. Checks marked "compose" run with `docker compose` on a local machine.

## 1. Spikes (before any routing work)

- [x] 1.1 Pod: check the two Tailscale assumptions from D3 and D5. (a) Start `python3 -m http.server --bind 127.0.0.2 8099` on a running pod and confirm that `curl http://<TS_HOSTNAME>:8099` from a tailnet device is refused, while `--bind 127.0.0.1` answers. (b) Restart tailscaled with `--state=mem: --statedir=/workspace/.sandburg/tailscale`, run `tailscale cert <fqdn>` twice and confirm that the second run comes from the cache (tailscaled log) and that the node is still ephemeral. Record the results in design.md. If (a) fails, stop and ask the user before going on — *2026-11-30 on the pod: (a) ports 8090, 6080, 8188, 4097, 7681, 9090 and 3000 refused from the tailnet, only Caddy's 80/443/4096 answer; (b) `tailscale cert` returned the cached certificate from `--statedir` in 0.03 s (same serial), and the node still leaves the tailnet on stop (confirmed by the user). Results in design.md*
- [x] 1.2 Local container: put a throwaway Caddy in front of ComfyUI and OpenCode with `handle_path /comfyui/*` and `/opencode/*` and check in a browser: UI loads, websocket connects, ComfyUI queues an image, OpenCode opens a session. Record per app "path" or "fallback port" in the D4 table of design.md
- [x] 1.3 Build Mafl locally with a card whose `link` is `/files/` and confirm that it renders and links relative to the current host. Record the result in design.md (D9)

## 2. Caddy and the backend address

- [x] 2.1 `Dockerfile`: add `CADDY_VERSION`/`CADDY_SHA256` ARGs and install the static binary like ttyd; set `EXPOSE 80 443` (plus fallback ports from 1.2); point `HEALTHCHECK` at `http://127.0.0.1:80/_healthz`. Verify `podman build --target mafl` parses, and `caddy version` in the built stage — *SHA-512 (Caddy publishes SHA-512 sums), checked with the step built on amd64 Ubuntu; EXPOSE also 4096 (OpenCode fallback)*
- [x] 2.2 `common.sh`: add `BACKEND_ADDR=127.0.0.2` and an address argument to `wait_for_port` (default `BACKEND_ADDR`). Verify with `bash -n` and a small harness that `wait_for_port` succeeds against a listener on `127.0.0.2` and times out without one — *default address stays 127.0.0.1 because x11vnc and the Blender/FreeCAD bridges remain there; backends pass BACKEND_ADDR*
- [x] 2.3 Move the backends to `BACKEND_ADDR`: `start-files.sh` (plus `--path-prefix /files`), `start-novnc.sh`, `start-comfyui.sh`, `start-opencode.sh` (also its MCP URLs), `start-terminal.sh` (plus `--base-path /terminal`), `start-mafl.sh` (port 3000), `mcp-proxy.template.json` (`addr`, `baseURL` `http://${TS_HOSTNAME}`, comfy-mcp's ComfyUI host), and every `wait_for_port` caller. Verify with `grep -rn 'BIND_ADDR' rootfs/` that only the entrypoint warning and the Caddy files use it, and in a test container that `ss -ltn` shows the services on `127.0.0.2` only — *implemented and checked per service in a local arm64 container; the `ss -ltn` check of the full image runs in 8.1. OpenCode listens on 4097 internally (Caddy owns 4096)*
- [x] 2.4 `sandburg-status`: list ports 80/443 and the backend ports on `127.0.0.2`, and check `/_readyz` through Caddy. Verify the output in the test container — *`ss` and curl output of the full image checked in 8.1*

## 3. Route generation and the proxy process

- [x] 3.1 `entrypoint.sh`: add the route table (path, backend port, flag, prefix mode, fallback port) and generate `/run/sandburg/caddy-routes.caddy`: web routes for effectively enabled services, `/<service>/mcp` for every key in `mcp-proxy.json`, `/_readyz` and `/_healthz`, trailing-slash redirects, the `/vnc/` redirect, a `/` fallback listing paths when the dashboard is off, and `respond 404` for everything else; validate it with `caddy validate`. Verify with a harness that generates the snippet for: all defaults; `ENABLE_COMFYUI=0 ENABLE_OPENCODE=0`; `ENABLE_TERMINAL=1` with a short password; `ENABLE_DASHBOARD=0` (expected routes per spec "Routes follow the enabled services")
- [x] 3.2 ComfyUI basic auth (D6): with a non-loopback `BIND_ADDR`, add `basic_auth` with `caddy hash-password` of the token. Verify that the harness output contains the bcrypt hash only for `BIND_ADDR=0.0.0.0` and never the token itself
- [x] 3.3 Add `rootfs/opt/sandburg/bin/start-caddy.sh` (HTTP site on `BIND_ADDR:80` importing the routes, fallback-port sites, `auto_https disable_redirects`, Caddy data under `/workspace/.sandburg/caddy`) and a `[program:caddy]` in `supervisord.conf` (log `/var/log/sandburg/caddy.log`). Verify in the test container: `curl` against `127.0.0.1` returns the dashboard at `/`, the file listing at `/files/` (with token), 401 at `/blender/mcp` without a token, 404 at `/nope`, and 502 at `/comfyui/` while ComfyUI is stopped — *functional test in a local container with dufs, ttyd, websockify, Mafl, ComfyUI, OpenCode and an mcp-proxy stub: all routes, WebDAV hrefs under /files/, websockets for ttyd and noVNC*
- [x] 3.4 Document the route layout (table of paths, fallback ports, how to add a service) in README's interfaces section. Verify every path in the table matches the generated snippet from 3.1

## 4. HTTPS through Tailscale

- [x] 4.1 `start-tailscale.sh`: add `--statedir=/workspace/.sandburg/tailscale` (or the fallback from 1.1). Verify with `bash -n` and on the pod that the node still leaves the tailnet on stop (shutdown log) — *`bash -n` ok; the user confirmed that the pod leaves the tailnet right after a stop*
- [x] 4.2 `start-caddy.sh`: when `TS_AUTHKEY` is set, wait up to 60 s for `tailscale status --json`, add an `https://<fqdn>` site on `BIND_ADDR:443` when the name is in `.CertDomains`, and otherwise log why HTTPS is off. Verify with a harness that stubs `tailscale` for: no `TS_AUTHKEY`, never ready, empty `CertDomains`, ready with a cert domain (expected: HTTP-only ×3, HTTP+HTTPS)
- [ ] 4.3 Pod: `https://<fqdn>/terminal/` loads with a trusted certificate; `http://<TS_HOSTNAME>/blender/mcp` is not redirected; after two pod restarts tailscaled reports the cached certificate instead of issuing a new one — *partly verified 2026-11-30: trusted certificate on `https://<fqdn>/terminal/` (401 for the password, `ssl_verify=0`), `POST http://sandburg/blender/mcp` answered 401 without a redirect. Open: reuse after restarts, untestable on this pod because `/workspace` starts empty on every redeploy (no persistent volume)*
- [x] 4.4 README: an HTTPS paragraph (enable HTTPS in the tailnet admin, the `.ts.net` URL, HTTP stays available, where the certificate cache lives). Verify the admin steps against Tailscale's current docs

## 5. Dashboard, summary and status

- [x] 5.1 `mafl/config.template.json`: relative links (`/files/`, `/vnc/`, `/comfyui/`, `/opencode/`, `/terminal/`), absolute `${TS_HOSTNAME}:<port>` only for fallback-port apps, and an MCP card describing `http://${TS_HOSTNAME}/<service>/mcp`. Verify with the dashboard generation harness and a local Mafl build that the links work from `localhost:8080` — *generation harness plus the patched Mafl loading the config; links checked in the SSR payload and the patched `isUrl` in the client bundle; a click test in a real browser is part of 8.1. The OpenCode card links to `/opencode/`, which redirects to port 4096 on whatever host the dashboard was opened with*
- [x] 5.2 `entrypoint.sh` summary: proxy URLs instead of ports, the HTTPS URL hint, and the backends' internal address; update the `BIND_ADDR` warning to say it now applies to the proxy only. Verify by running the summary block with all flags on and with defaults — *the full HTTPS name is only known to start-caddy.sh, which writes it to the container log after the summary*

## 6. Clients

- [x] 6.1 `plugin/.claude-plugin/plugin.json`: URLs `http://${user_config.host}/<service>/mcp`, host description with `127.0.0.1:8080`, version 0.3.0. Verify with `jq` that no URL contains `:9090` and that all ten servers are present
- [x] 6.2 `plugin/bin/sandburg`: `files="http://${host}/files"`, `proxy="http://${host}"`, and the old-image probe in `status` (D7). Verify against the test container that `ls`, `get`, `put`, `url` and `status` work with `SANDBURG_HOST=127.0.0.1:8080`, and that `status` against a container of the previous image prints the old-image message
- [x] 6.3 `client/mcp.json.example`, `rootfs/opt/sandburg/opencode/AGENTS.md`, `plugin/README.md`, `plugin/skills/sandburg/SKILL.md`: proxy URLs and the "plugin 0.3.0 needs the new image" note. Verify with `grep -rnE ':(9090|8090)\b'` over those files (no hits)

## 7. Compose, environment and docs

- [x] 7.1 `docker-compose.yml`: publish only `${PUBLISH_ADDR:-127.0.0.1}:${PROXY_PORT:-8080}:80` (plus fallback ports from 1.2) and update the header comment. Verify with `uvx podman-compose config`
- [x] 7.2 `.env.example`: `PROXY_PORT` instead of `DASHBOARD_PORT`, and the OpenCode and terminal comments with proxy URLs. Verify it loads in `podman-compose config`
- [x] 7.3 README, `docs/self-hosting.md` (single-port SSH tunnel, `PROXY_PORT`), `docs/runpod-template.md` (URLs), the Security section (backends on `127.0.0.2`; Blender/FreeCAD bridges still reachable), `TODOS.md` (adjust the WireGuard note about forwarded ports). Note in `openspec/changes/add-llm-server/` (proposal Impact and tasks 1.2/3.1/6.1) that the LLM API becomes `/llm/` on `BACKEND_ADDR` (D10). Verify with `grep -rnE ':(9090|8090|6080|4096|7681)\b' README.md docs .env.example` (only intentional mentions remain)

## 8. Integration checks

- [ ] 8.1 Compose: all routes from the spec work through `localhost:8080` in a browser (dashboard, files with WebDAV in Finder, noVNC with the desktop, ComfyUI with basic auth, OpenCode, terminal), the Claude Code plugin 0.3.0 with host `127.0.0.1:8080` lists all MCP servers, and no other host port is open (`ss -ltn` on the host)
- [ ] 8.2 Pod: from a tailnet device, ports 8090, 6080, 8188, 4096, 7681 and 9090 are refused; every route works over `http://<TS_HOSTNAME>/` and over HTTPS; a 20-minute Blender render through `/blender/mcp` completes without a proxy timeout; ComfyUI generates an image through the plugin — *partly verified 2026-11-30: old ports refused; dashboard, files, VNC, terminal, ComfyUI and MCP work over HTTP and HTTPS. Open: the 20-minute Blender render and a ComfyUI image through the plugin (needs plugin 0.3.0 or a project `.mcp.json`)*
- [ ] 8.3 Pod with `ENABLE_COMFYUI=0 ENABLE_OPENCODE=0 ENABLE_DASHBOARD=0`: the matching routes return 404, `/` lists the available paths, and the plugin shows the ComfyUI placeholder message

## Workflow follow-up

- Open the PR against `main`, with a release note about the breaking change (plugin 0.3.0, `PROXY_PORT`).
- Release the image and plugin together.
- Archive the change after the PR is merged and the pod checks pass.
