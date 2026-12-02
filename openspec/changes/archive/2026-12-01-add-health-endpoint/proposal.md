# Proposal

## Why

After a start or restart, several services take a while to come up. ComfyUI installs its environment (about 80 s on the pod, longer on a fresh volume), Blender and FreeCAD start their GUIs, and the first HTTPS request may wait for a certificate. Until then the reverse proxy answers 502, which looks like a broken setup. That is how it looked during the first pod tests of `add-reverse-proxy`.

Nothing shows which services are ready. `/_readyz` only covers the MCP proxy, and `sandburg-status` needs a shell on the pod. Mafl's status feature can't fill the gap: it only opens a TCP connection to the host and port of a card's link, and with the reverse proxy that is always Caddy. During that pod test the dashboard would have shown ComfyUI as up while it answered 502.

## What Changes

- New endpoint `GET /health` through the reverse proxy: JSON with one entry per service and its state, `up`, `starting`, `down` or `off`, plus an overall result.
- The services listed are the web services from the proxy's route table, the dashboard, the MCP proxy, and the Blender and FreeCAD bridges the MCP tools depend on.
- States combine supervisord's view of each process with a connection check on the service's internal address. `off` comes from the effective `ENABLE_*` decision in the entrypoint, so a service the entrypoint turned off (e.g. the terminal without a valid password) shows as `off`, not `down`.
- HTTP status 200 when every enabled service is up, 503 otherwise, so scripts and monitors can poll it.
- No login. The endpoint shows only service names and states, no paths, tokens or settings.
- `sandburg status` (in the plugin) prints the per-service states when the pod offers `/health`. Against older images it behaves as today.
- The dashboard gets a "Status" card linking to `/health`. The container summary and the README mention the endpoint.

## Capabilities

### New Capabilities
- `service-health`: the `/health` endpoint. Covers which services it reports, how each state is determined, the overall result and HTTP status, no authentication, and how the `sandburg` command and the dashboard present it.

### Modified Capabilities
<!-- None. openspec/specs/ is still empty; add-reverse-proxy, which this builds on, is not archived yet. -->

## Impact

- **Code:** new `rootfs/opt/sandburg/bin/sandburg-health` (Python, standard library only) and a `[program:health]` in `supervisord.conf`. `entrypoint.sh` gets a supervisord program column in `web_routes`, writes `/run/sandburg/services.json` and adds the `/health` route. Also `mafl/config.template.json` (Status card), `plugin/bin/sandburg` (`status`), and `sandburg-status` (port list).
- **Docs:** README (interfaces table, troubleshooting), plugin README.
- **Dependencies:** none new. Python 3 is already in the image.
- **Builds on `add-reverse-proxy`:** it uses that change's route table, `BACKEND_ADDR` and Caddy routes. Work continues on its branch `feature/reverse-proxy` until that change is merged.
- **Out of scope:** health of individual MCP tools beyond what mcp-proxy's `/_readyz` reports, history or metrics, notifications, and showing states inside Mafl's cards.
