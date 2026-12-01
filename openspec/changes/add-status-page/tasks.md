# Tasks

Work on a branch of `feature/vllm` (it has `/health` and the vLLM row). Page checks use fixture JSON served locally; route checks use the route harness and `caddy validate` from `add-reverse-proxy`; checks marked "pod" need an image built from the branch.

## 1. Status page

- [x] 1.1 Add `rootfs/opt/sandburg/status/index.html`: header with the inline Sandburg mark and "Sandburg Status", overall banner, groups and labels as in design D3, state badges, unhealthy MCP names, footer with last update time and a link to `/health`, `<noscript>` note with a link to `/health`; all CSS/JS inline, colors as custom properties with a dark-mode override, text inserted only via `textContent`. Verify with `grep` that the file references no `http(s)://` URL and contains no `innerHTML`
- [x] 1.2 Fetch and refresh as in design D2 (relative `/health`, `no-store`, 5 s timeout, every 10 s, 503 body rendered, gray "Status unavailable" with dimmed rows on error, recovery on the next success). Verify in a browser against a local stub server (scratchpad) that serves `/status` and a switchable `/health` fixture: all up (200), starting with `mcp` unhealthy `["comfyui","kicad"]` (503), one service down (503), every service `off` but files, an unknown service name, and the stub stopped then restarted. Expected per scenario in `specs/status-page/spec.md`: banner color/text, badge per row, unknown name in Web interfaces, unhealthy names under `mcp`, unavailable banner then recovery within 10 s
- [x] 1.3 Look and layout (design D4). Verify with screenshots in light and dark color scheme and at 375 px width (no horizontal scroll, rows on one line), and that the page loads with the browser offline from the internet (no failed external requests in the network log)

## 2. Route, dashboard and docs

- [x] 2.1 `entrypoint.sh`: add the `handle /status { root …; rewrite * /index.html; header Cache-Control no-cache; file_server }` block next to `/health` (design D1), add `/status` to the path list and a "Status page" line to the summary. Verify with the route harness for defaults and `ENABLE_DASHBOARD=0` that `/status` is present in both and the rest of the output is unchanged, and `caddy validate` passes
- [x] 2.2 Functional check in the test container: `curl -i http://localhost/status` returns 200, `Content-Type: text/html`, `Cache-Control: no-cache`, the page; `/health` returns the same body and status as before the change; `sandburg status` output is unchanged; a request with a foreign `Host` header gets 403 from the gate
- [x] 2.3 `mafl/config.template.json`: Status card links to `/status`, description "Which services are up, starting or off" (design D5). Verify with the dashboard generation harness that the card appears with the new link for every flag combination
- [x] 2.4 README (interfaces table: `/status` row, `/health` row stays; troubleshooting points browsers to `/status`) and `docs/runpod-template.md` (`/status` row, feature line). Verify every `/status` mention matches the route and the summary line from 2.1

## 3. vLLM model name

- [x] 3.1 `entrypoint.sh`: optional model argument for `svc()`, written as `"model"` only when the service is enabled; pass `${VLLM_MODEL}` for the `vllm` row (design D6). Verify with the route harness that `services.json` has `"model": "Qwen/Qwen3-8B-FP8"` for vllm with `ENABLE_VLLM=1` (default model) and with another `VLLM_MODEL`, no `model` key with vLLM off, and the other rows unchanged
- [x] 3.2 `sandburg-health`: an entry whose service has a model becomes `{"status", "model"}`. Verify with a stubbed check round: vllm enabled and starting/up/down carries the model, vllm off is the plain string `off`, `mcp` and all other entries are unchanged; `sandburg status` (jq and Python paths) prints the vllm line as before
- [x] 3.3 Status page: show "Model: <name>" under the vLLM row when the entry has a model. Verify against the stub server: model shown for up and starting, nothing for off, text inserted via `textContent`
- [x] 3.4 README: `/health` JSON example and the vLLM paragraph mention the model in the `vllm` entry. Verify the example matches a real response from 3.2

## 4. Integration on the pod

- [ ] 4.1 Pod (image built from the branch): open the dashboard's Status card over HTTP and HTTPS right after a restart; the page shows the yellow banner with `comfyui` starting, switches to green on its own once everything is up, and matches `sandburg status`; on a GPU pod with `ENABLE_VLLM=1` the vLLM row names the model while it loads and once it is up; check it on a phone

## Workflow follow-up

- Archive with spec sync: creates `specs/status-page`; in `specs/service-health` adds "vLLM model name" and updates "Dashboard link" and "No authentication and no secrets".
