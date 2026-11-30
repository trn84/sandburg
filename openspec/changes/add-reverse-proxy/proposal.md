# Proposal

## Why

Every web service on the Sandburg has its own port: dashboard on 80, MCP on 9090, files on 8090, noVNC on 6080, OpenCode on 4096, terminal on 7681, ComfyUI on 8188, and port 8000 for the planned LLM server. Users have to remember the numbers, `docker-compose.yml` publishes a growing list, and every new service adds another port in the Dockerfile, the compose file, the dashboard, the summary and the docs. Browsers also get plain HTTP only. Ttyd and noVNC would get clipboard access over HTTPS, and Tailscale can issue a certificate for the pod's name.

One reverse proxy in front of all services gives everything a single address, `http(s)://sandburg/<service>/`. Its routes are generated from the same `ENABLE_*` flags that already drive the dashboard and the MCP proxy config.

## What Changes

- Add [Caddy](https://caddyserver.com) as the single entry point. It runs under supervisord, and `entrypoint.sh` generates its routes from the `ENABLE_*` flags, the same way it generates the Mafl and mcp-proxy configs. A disabled service gets no route.
- Path-based routes on one host: `/` dashboard, `/files/` file server, `/vnc/` noVNC, `/comfyui/` ComfyUI, `/opencode/` OpenCode, `/terminal/` web terminal, `/<service>/mcp` for every MCP server in the proxy config. The planned `/llm/` route for the LLM server belongs to `add-llm-server`. An app that cannot run under a path prefix gets a port of its own on Caddy instead, so all traffic still goes through the proxy.
- **BREAKING:** the per-service ports are no longer reachable from outside. The backends move to an internal loopback address (`127.0.0.2`), which Tailscale's userspace forwarding (always to `127.0.0.1`) cannot reach. Only Caddy listens on the external address (`BIND_ADDR`).
- HTTPS via Tailscale: when the tailnet has HTTPS certificates enabled, Caddy also serves `https://<name>.<tailnet>.ts.net` with a certificate from the local `tailscaled`. Plain HTTP on port 80 stays available without a redirect, so the short MagicDNS name keeps working. Without Tailscale, or without HTTPS in the tailnet, only HTTP is served and the log says why.
- ComfyUI has no authentication. When `BIND_ADDR` is not loopback (`docker compose`), Caddy protects the `/comfyui/` route with the Sandburg token, because the proxy port can be published beyond this machine and ComfyUI's own port is no longer published.
- **BREAKING:** the Claude Code plugin (version 0.3.0) and the `sandburg` command use the proxy URLs: `http://<host>/<service>/mcp` and `http://<host>/files/`. `client/mcp.json.example` and OpenCode's local MCP config change the same way. Plugin 0.2.0 does not work with the new image.
- Dashboard cards link to the proxy paths. The MCP card shows `http://<host>/<service>/mcp`.
- `docker-compose.yml` publishes only the proxy port (`PROXY_PORT`, default 8080, replacing `DASHBOARD_PORT`). The Dockerfile exposes 80 and 443 only. The container summary, `sandburg-status`, README, `docs/self-hosting.md` and `docs/runpod-template.md` describe the new URLs.

## Capabilities

### New Capabilities
- `service-routing`: the reverse proxy as the single entry point. Covers routes generated from the enabled services, the path layout, the internal backend address, HTTP and Tailscale HTTPS, the ComfyUI protection outside the tailnet, and what happens when a route's backend is down.
- `client-connection`: how clients reach the Sandburg through the proxy. Covers the plugin's MCP URLs, the `sandburg` command's file and status URLs, the example MCP config, and the local container case (`host:port`).

### Modified Capabilities
<!-- None. openspec/specs/ is still empty. -->

## Impact

- **Code:** `Dockerfile` (Caddy binary, `EXPOSE`), new `rootfs/opt/sandburg/bin/start-caddy.sh`, a Caddyfile template, `supervisord.conf`, `entrypoint.sh` (route generation, summary, known variables), `common.sh` (backend address, `wait_for_port`), every `start-*.sh` that binds a port (files, noVNC, ComfyUI, OpenCode, terminal, Mafl, mcp-proxy), `mcp-proxy.template.json` (address, `baseURL`, ComfyUI host for comfy-mcp), `mafl/config.template.json`, `sandburg-status`.
- **Clients:** `plugin/.claude-plugin/plugin.json` (URLs, version, host description), `plugin/bin/sandburg`, `plugin/README.md`, `plugin/skills/sandburg/SKILL.md` (ngspice viewer URL note), `client/mcp.json.example`, `rootfs/opt/sandburg/opencode/AGENTS.md` if it names ports.
- **Docs and compose:** `docker-compose.yml`, `.env.example`, `README.md`, `docs/self-hosting.md`, `docs/runpod-template.md`.
- **Dependencies:** Caddy (static binary, pinned version and checksum, like ttyd). No other new packages.
- **Related changes:** `add-llm-server` (not implemented yet) has to add its route as `/llm/` instead of publishing port 8000. Whichever change lands second adapts.
- **Out of scope:** authentication in front of services that have their own (dufs, OpenCode, ttyd and the MCP proxy keep theirs); hiding the Blender (9876) and FreeCAD (9875) bridges, which remain on `127.0.0.1` and reachable through Tailscale; subdomain routing; Traefik.
