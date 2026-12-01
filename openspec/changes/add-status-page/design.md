# Design

## Context

`/health` is served by `sandburg-health` (Python, standard library) on `BACKEND_ADDR:9100`; `entrypoint.sh` writes `handle /health { reverse_proxy … }` first in the generated Caddy `route {}` block, so it exists with or without the dashboard. Its JSON is `{"status": <overall>, "services": {<name>: <state> | {"status": <state>, "unhealthy": [...]}}}`, with services in the order of `services.json` (route table, then dashboard, mcp, blender, freecad). It answers 200 for overall `up` and 503 otherwise. The dashboard (Mafl) has a "Status" card linking to `/health`. Motivation: see proposal.md. Requirements: see `specs/status-page/spec.md` and the modified "Dashboard link" in `specs/service-health/spec.md`.

## Goals / Non-Goals

**Goals:**
- One static file that renders `/health` in the browser; no server-side templating.
- The only change to `/health` is the vLLM model name (D6); no change to the plugin.

**Non-Goals:**
- Server-side rendering, so the page needs JavaScript. Without it, it shows a short note and a link to `/health`.
- Reusing Uptime Kuma code, assets, its name or logo. Only the general layout is borrowed.

## Decisions

### D1: Caddy serves the file directly
`entrypoint.sh` adds, next to `/health`:
```
handle /status {
    root * /opt/sandburg/status
    rewrite * /index.html
    header Cache-Control no-cache
    file_server
}
```
The file is `rootfs/opt/sandburg/status/index.html`, copied into the image by the existing `COPY rootfs/ /`.
- *Alternative: serve it from `sandburg-health`.* Works, but adds code and a second content type to a process whose job is checks. Caddy already serves static files.
- *Alternative: content negotiation on `/health`.* Rejected by the user in favor of a separate URL, which keeps `/health` byte-identical for scripts.
- `Cache-Control: no-cache` so a browser picks up a new page after an image update.

### D2: Rendering in the browser
The page fetches `/health` (relative URL, `cache: "no-store"`, 5 s timeout via `AbortController`) on load and every 10 s. It parses the body whatever the HTTP status (503 is the normal "starting"/"down" answer). A network error, timeout or invalid JSON switches the banner to gray "Status unavailable" and keeps the last update time; the service rows are dimmed so they are not read as current. All text from the response goes in via `textContent`, never `innerHTML`, since MCP server names come from configuration.
- *Alternative: refresh with `<meta http-equiv="refresh">`.* Reloads the whole page and flickers; also can't render a 503 body nicely without server-side rendering.

### D3: Groups and labels in the page
A small table in the page script:
- **MCP & bridges:** `mcp` ("MCP proxy"), `blender` ("Blender bridge"), `freecad` ("FreeCAD bridge").
- **Web interfaces:** everything else, in the order `/health` returns it, with labels for known names (`files` "Files", `vnc` "Desktop (noVNC)", `comfyui` "ComfyUI", `opencode` "OpenCode", `terminal` "Terminal", `vllm` "vLLM", `dashboard` "Dashboard").

An unknown name falls into Web interfaces with its raw name as label, so a new route-table row shows up without touching the page (same rule as `/health`'s "new web service" scenario). The raw name is shown in small muted text under the label, matching what `sandburg status` and the README call each service.

### D4: Look
The layout of an Uptime Kuma status page, rebuilt with plain CSS:
- Light gray page background, centered column (max ~ 960 px), header with the Sandburg mark (inline SVG from `assets/mark.svg`, ~2 KB) and the title "Sandburg Status".
- A rounded, full-width banner: green "All systems operational", yellow "Some services are starting", red "Some services are down", gray "Status unavailable", with a matching icon (inline SVG).
- One white rounded card per group with a group title; rows with the label left and a pill badge right (`Up` green, `Starting` yellow, `Down` red, `Off` gray). Unhealthy MCP servers as a muted line under the `mcp` row ("Not connected yet: comfyui, kicad").
- Footer: "Last updated hh:mm:ss · refreshes every 10 s" and a link to the raw `/health` JSON.
- Colors as CSS custom properties on `:root`, redefined under `@media (prefers-color-scheme: dark)` (near-black background, dark cards). Badge colors stay the same in both themes, with text contrast checked.
- System font stack, no web fonts. 16 px side padding; at narrow widths rows stay one line (label truncates, badge keeps its size).

### D5: Dashboard card
`mafl/config.template.json`: the Status card's `link` becomes `/status`, the description "Which services are up, starting or off". The icon stays.

### D6: vLLM model name in `/health`
The model comes from the configuration, not from asking vLLM: `start-vllm.sh` passes `VLLM_MODEL` as `--served-model-name`, so the configured name is exactly what the API serves, and it is known while the model is still downloading or after vLLM failed. `entrypoint.sh`'s `svc()` takes an optional model argument and writes `"model"` into the `vllm` row of `services.json` only when vLLM is effectively enabled. `sandburg-health` turns an entry with a model into `{"status": …, "model": …}`, the same object form `mcp` already uses, so `sandburg status` (jq and Python paths) and the page handle it without new cases.
- *Alternative: query `/v1/models` on vLLM.* Needs the API key inside `sandburg-health`, only works once vLLM is up, and gives the same name.
- *Alternative: a separate top-level `models` field.* Keeps `vllm` a plain string, but splits one service's information over two places; the object form is already established by `mcp`.

The page shows the model as a muted line under the vLLM row ("Model: Qwen/Qwen3-8B-FP8"), like the unhealthy MCP servers under `mcp`.

## Risks / Trade-offs

- [The `vllm` entry changes from a string to an object while enabled] → vLLM is new on this branch and unreleased; `sandburg status` and the page already read both forms. The README's JSON example shows the new form.

- [The page hard-codes groups and labels] → Unknown names still render (D3); only a nicer label or a different group needs a page edit.
- [Polling every 10 s from several open tabs] → `/health` caches its check round for 1 s and is cheap; 10 s per tab is negligible.
- [A browser shows an old copy of the page after an update] → `Cache-Control: no-cache` (D1).
- [`/status` is reachable without login] → It only shows what the already-public `/health` returns; the host gate in front of all routes still applies.

## Migration Plan

Ships with the image. Old bookmarks of `/health` keep working. Rollback: revert the commit; nothing is stored.
