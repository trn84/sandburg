# Tasks

Work continues on `feature/reverse-proxy` (this change builds on `add-reverse-proxy`, which is not merged yet). Local checks run in the arm64 test containers used for `add-reverse-proxy`. Checks marked "pod" need a `:proxy` image built from the branch.

## 1. Service list from the entrypoint

- [x] 1.1 `entrypoint.sh`: add the supervisord program as a sixth column to `web_routes` (files→`files`, vnc→`novnc`, comfyui→`comfyui`, opencode→`opencode`, terminal→`terminal`) and adjust the `read` in the route loop. Verify that the route harness output for defaults and for all-on is byte-identical before and after
- [x] 1.2 `entrypoint.sh`: write `/run/sandburg/services.json` from the table plus `dashboard` (`mafl`, `BACKEND_ADDR:3000`, `ENABLE_DASHBOARD`), `mcp` (`mcp-proxy`, `BACKEND_ADDR:9090`, always on, `readyz: true`), `blender` and `freecad` (`127.0.0.1:9876`/`9875`, their flags), each with the effective `enabled`. Verify with the harness for defaults, `ENABLE_COMFYUI=0 ENABLE_OPENCODE=0`, `ENABLE_TERMINAL=1` with a short password (terminal `enabled: false`), and `ENABLE_DASHBOARD=0`, and that the file holds no token, password or path

## 2. Health server

- [x] 2.1 Add `rootfs/opt/sandburg/bin/sandburg-health` (Python standard library): serve `GET /health` on `127.0.0.2:9100`; per round, in parallel, supervisord states over XML-RPC on `/run/supervisor.sock`, a TCP connect per enabled service (1 s timeout) and `/_readyz` for `mcp`; state rules, overall result and HTTP status as in design D2; 1 s cache behind a lock; 404 for other paths. Verify `python3 -m py_compile` and a unit test with stubbed supervisord states and sockets for every state rule (off, up, starting, down for FATAL/EXITED/BACKOFF, mcp degraded with unhealthy names) and the overall result/HTTP status table
- [x] 2.2 Add `[program:health]` to `supervisord.conf` (`priority=20`, `autorestart=true`, log `/var/log/sandburg/health.log`) and port 9100 to `sandburg-status`. Verify in a test container with supervisord running two dummy programs (one listening, one `exit 1` until FATAL) that `/health` reports `up` and `down` for them
- [x] 2.3 `entrypoint.sh`: add `handle /health { reverse_proxy 127.0.0.2:9100 }` first in the generated `route {}` block. Verify with the route harness that `/health` is present with the dashboard on and off, `caddy validate` passes, and every name in `services.json` that is a web route has a matching route
- [x] 2.4 Functional test in the test container (Caddy, dufs, ttyd, ComfyUI stopped then started, a slow listener that never answers): `/health` returns 503 with `comfyui: starting` while ComfyUI is stopped and 200 once all enabled services are up; it answers within 2 s while the slow listener hangs; 50 parallel requests trigger only one check round (count in the server log); no credentials needed; the response contains no token, password, address or path

## 3. Clients and dashboard

- [x] 3.1 `plugin/bin/sandburg` `status`: after the existing lines, fetch `/health` (5 s timeout) and print one aligned line per service (plus unhealthy MCP names); print nothing more if the request fails or isn't health JSON; `jq` with a `python3` fallback. Verify against the test container (all up, comfyui starting) and against an old-layout container (output unchanged), with and without `jq` on PATH
- [x] 3.2 `mafl/config.template.json`: "Status" card without a flag, link `/health`, icon `mdi:heart-pulse`. Verify with the dashboard generation harness that it appears for every flag combination
- [x] 3.3 README: `/health` row in the interfaces table, a troubleshooting line about 502 right after start, and a summary line in `entrypoint.sh`; plugin README: the extra `status` output. Verify the documented JSON matches a real response from 2.4

## 4. Integration on the pod

- [x] 4.1 Pod (`:proxy` image built from the branch): right after a restart, `/health` shows `comfyui` as `starting` while it installs, then `up`; the overall status changes from 503 to 200; `sandburg status` shows the same; the dashboard's Status card opens `/health` on HTTP and on HTTPS — *2026-11-30: `comfyui` was `starting` for the whole install on an empty `/workspace` (~20 min incl. waiting for the Voice setup), then `up`; the status went from 503 to 200; `sandburg status` (branch version) showed the same; the Status card is on the dashboard over HTTP and HTTPS and `/health` answers on both*
- [ ] 4.2 Pod with `ENABLE_COMFYUI=0` and the terminal enabled without a password: `comfyui` and `terminal` report `off`, and the overall status is 200 once the rest is up

## Workflow follow-up

- Include in the `add-reverse-proxy` PR (same branch), or open a follow-up PR if that one is already merged.
- Archive after `add-reverse-proxy` is archived, so the specs land in order.
