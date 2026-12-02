# Proposal

## Why

The dashboard's "Status" card opens `/health`, which is raw JSON. That works for scripts and `sandburg status`, but in a browser it is hard to read at a glance which services are up, still starting or failed, which is the question people have right after a pod start. A status page in the familiar layout of an Uptime Kuma status page answers that with one look.

## What Changes

- New page `GET /status` through the reverse proxy: an HTML page that renders what `/health` reports, in the style of an Uptime Kuma status page. It has a header with the Sandburg logo and title, a large overall banner (all up / starting / down), and the services in groups, each row showing the name and a colored state badge.
- The page loads `/health` in the browser and reloads it every few seconds, so states change on screen while the pod starts. It shows when it last updated, and says so if `/health` can't be reached.
- For `mcp`, the names of MCP servers that aren't connected yet are shown under its row.
- `/health` also names the model vLLM serves: while vLLM is enabled its entry becomes `{"status": …, "model": …}`, like `mcp`'s. The page shows the model under the vLLM row. That way it's visible which model the pod's API answers with, without a shell or the token.
- The page is self-contained: no external fonts, scripts or CDNs, so it works on a tailnet without internet access. Light and dark theme follow the browser.
- Apart from the vLLM model name, `/health` stays as it is: same JSON, same status codes, same consumers (`sandburg status`, curl, scripts). Only the current state is shown; no history, heartbeat bars or uptime percentages.
- The dashboard's "Status" card links to `/status` instead of `/health`. The container summary, README and RunPod template docs mention `/status`.

## Capabilities

### New Capabilities
- `status-page`: the `/status` HTML page. Covers what it shows (overall banner, grouped services, states, unhealthy MCP servers), auto-refresh, behavior when `/health` is unreachable, no authentication and no external resources, and the theme.

### Modified Capabilities
- `service-health`: the "Dashboard link" requirement (the Status card links to `/status` instead of `/health`), a new "vLLM model name" requirement, and "No authentication and no secrets", which now allows the model name in the response.

## Impact

- **Code:** new static page `rootfs/opt/sandburg/status/index.html` (HTML, CSS and JavaScript inline). `sandburg-health` also serves `/status` from that file; `entrypoint.sh` adds a `/status` route next to `/health` and a line in the summary. `mafl/config.template.json` (card link and description).
- **Docs:** README (interfaces table, troubleshooting), `docs/runpod-template.md`.
- **Dependencies:** none new.
- **`/health`:** `entrypoint.sh` writes the vLLM model into `services.json`, and `sandburg-health` adds it to the `vllm` entry. Scripts that compare `services.vllm` with a string have to read `services.vllm.status` while vLLM is enabled (vLLM is new on this branch and not released yet).
- **Unchanged:** the status codes and the other entries of `/health`, and `sandburg status` in the plugin, which already reads object entries.
- **Out of scope:** history, heartbeat bars, uptime percentages, incidents, maintenance notices, notifications, and links from the page into the services. Using Uptime Kuma itself, or its name or logo.
