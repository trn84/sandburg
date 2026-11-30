# Design

## Context

See proposal.md for the motivation and specs/service-health/spec.md for the required behaviour. This builds on `add-reverse-proxy`, which is not merged yet. The facts this design relies on:

- `entrypoint.sh` holds the route table `web_routes` (`name|backend port|flag|mode|public port`). It decides each optional service's effective state once and exports it, e.g. `ENABLE_TERMINAL` normalised to `0`/`1` after password validation. It generates `/run/sandburg/caddy-routes.caddy`.
- The services listen on `BACKEND_ADDR=127.0.0.2`: dufs 8090, websockify 6080, ComfyUI 8188, OpenCode 4097, ttyd 7681, Mafl 3000, mcp-proxy 9090. The Blender (9876) and FreeCAD (9875) bridges stay on `127.0.0.1`.
- A disabled service's start script `idle`s (`sleep infinity`), so supervisord reports it as `RUNNING`. Supervisord's state alone can't tell "off" from "up".
- supervisord exposes XML-RPC on `/run/supervisor.sock`. mcp-proxy's `/_readyz` returns JSON with `status` (`ok`, `initializing`, `degraded`, `unavailable`) and `unhealthy` (names).

## Goals / Non-Goals

**Goals:**
- One list of services, derived from the route table, so a new web service shows up in `/health` without extra edits.
- No new dependencies, and nothing that can hang the endpoint while services start.

**Non-Goals:**
- Checking that a service works beyond accepting connections (e.g. queueing a ComfyUI job).
- Showing the states inside Mafl's cards: Mafl can only ping a link's host and port (see proposal).

## Decisions

**D1: The entrypoint writes the service list; a small server reads it.**
`web_routes` gets a sixth column, the supervisord program name (`files|8090||keep||files`, `vnc|6080||strip||novnc`, …). After generating the routes, the entrypoint writes `/run/sandburg/services.json`: one object per service with `name`, `program`, `addr`, `port` and `enabled`, the effective decision made in the entrypoint. The dashboard (`mafl`, 3000), `mcp` (`mcp-proxy`, 9090, with a `readyz` flag) and the Blender and FreeCAD bridges (`127.0.0.1`, 9876/9875) are appended explicitly, since they aren't web routes. The file has no secrets.
Alternatives: having the server parse `entrypoint.sh` or the Caddyfile (brittle); a hard-coded list in the server (it would drift from the route table).

**D2: `sandburg-health`: Python standard library, under supervisord, on `127.0.0.2:9100`.**
It uses `http.server.ThreadingHTTPServer` and serves `GET /health` only (404 for anything else). Per check round, run in parallel threads:
- supervisord states via `xmlrpc.client` over the unix socket (`supervisor.getAllProcessInfo`), with a small `UnixStreamTransport`;
- a TCP connect to each enabled service's `addr:port`, with a 1 s timeout;
- for `mcp`, an HTTP GET of `http://127.0.0.2:9090/_readyz`, with a 1 s timeout.

State per service (the spec's "Service states"):
- `enabled` false → `off`
- process `FATAL`, `EXITED`, `STOPPED` or `BACKOFF` → `down`
- process `RUNNING` and the connect succeeds → `up`; for `mcp`, only if `/_readyz` says `ok`, otherwise `starting` with `unhealthy` names attached
- anything else → `starting`

`BACKOFF` counts as `down`, not `starting`: supervisord only enters it after a process exited too quickly, and a service in a restart loop should look broken. The result is cached for 1 second behind a lock, so concurrent requests share one round. The whole round is bounded by the 1 s timeouts, which keeps responses under the spec's 2 seconds.
Response:
```json
{"status": "starting", "services": {"files": "up", "comfyui": "starting", "opencode": "off", "mcp": {"status": "up"}}}
```
Each service is a plain string, except `mcp`, which is an object so `unhealthy` can be added. Overall result and HTTP status as in the spec.
Alternatives: a shell CGI (Caddy has no CGI without a plugin); Caddy's active health checks plus the admin API (admin is off, and its output has addresses, not service names); having mcp-proxy or Mafl serve it (not their job, and neither knows supervisord).

**D3: Route and supervisord program.**
The entrypoint adds `handle /health { reverse_proxy 127.0.0.2:9100 }` before the other routes in the generated `route {}` block, so it works whether or not the dashboard is on. It isn't encoded (the responses are tiny) and isn't redirected: the browser redirect in `start-caddy.sh` only applies to page loads with `Upgrade-Insecure-Requests`, and a browser opening `/health` is such a page load. It then ends up on the HTTPS name, which serves the same route. `[program:health]` runs with `priority=20` and `autorestart=true`, logging to `/var/log/sandburg/health.log`. If it isn't running, `/health` answers 502 like any other backend.

**D4: `sandburg status`.**
After the existing reachability and file-server lines, it fetches `${proxy}/health` (5 s timeout). If the answer has a `services` object, it prints one aligned line per service (`  comfyui     starting`) and, for `mcp`, the unhealthy names. If the request fails or isn't such JSON (an older image, where it is 404 or Mafl), it prints nothing more. It uses `jq` when available, otherwise a short `python3 -c` fallback, the same as `ls` handles a missing `jq`.

**D5: Dashboard card and docs.**
A "Status" card without a flag in the "Web interfaces" group, link `/health`, icon `mdi:heart-pulse`. The README gets a row in the interfaces table and a troubleshooting line ("502 right after start: check `/health`"). The container summary gets one line. `sandburg-status` on the pod adds port 9100 to its list.

## Risks / Trade-offs

- [Port open but app not ready, e.g. ComfyUI listening before its frontend is usable] → accepted; `up` means "accepts connections", as the spec says. ComfyUI only listens after its setup, which is the long part.
- [The service list drifts from the routes] → both come from `web_routes` in the same entrypoint run (D1). Task 2.3 checks the list against the generated routes.
- [Information disclosure without login] → only names and states, no addresses or paths (spec). The same names already appear on the dashboard.
- [Server bug takes down `/health`] → supervisord restarts it; the other routes are unaffected.

## Migration Plan

Ships with the `add-reverse-proxy` image. No settings or volume changes. Rollback by using the previous image tag.

## Open Questions

- Icon choice for the Status card (any Iconify name Mafl supports) can be settled during implementation.
