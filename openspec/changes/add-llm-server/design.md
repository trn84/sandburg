# Design

## Context

See proposal.md for motivation. Current state on `main` that shapes the approach:

- Heavy GPU stacks live on the volume, not in the image. `setup-comfyui.sh` and `setup-voice.sh` create venvs under `/workspace/.sandburg/`, install PyTorch `TORCH_VERSION` (2.11.0) from `TORCH_INDEX` (CUDA 12.8), and hardlink identical files through a shared uv cache (`use_torch_cache` in `common.sh`). That helper keeps one cache per PyTorch version and **deletes every other cache directory** under `/workspace/.cache/uv-torch`. `lock_torch_venvs` serialises the two setups.
- vLLM 0.34.0 (PyPI, 16 Nov 2026, still the latest on 1 Dec 2026) pins `torch==2.14.0`, `transformers>=5.16.1,<5.23`, `flashinfer-python==0.7.3` and Python `>=3.11,<3.15`. The image's Python is Ubuntu 24.04's 3.12.
- vLLM reads its own settings from `VLLM_*` environment variables (`VLLM_API_KEY`, `VLLM_NO_USAGE_STATS`, …) and checks every `VLLM_*` variable at startup: unknown names log "Unknown vLLM environment variable detected", and in its strict mode they stop the start (`vllm/platforms/interface.py` in 0.34.0, confirmed in task 3.1). Names the Sandburg chooses there could also collide with a future vLLM setting.
- `HF_HOME=/workspace/.cache/huggingface` is already set image-wide, so Hugging Face downloads land on the volume.
- **Reverse proxy (merged):** Caddy is the only entry point. Services listen on `BACKEND_ADDR` (`127.0.0.2`, set in `common.sh`); Caddy listens on `BIND_ADDR`. `entrypoint.sh` generates the routes from the `web_routes` table (`name|backend port|flag|mode|public port|program`) with modes `keep`, `strip` and `port`. Every web route gets `encode zstd gzip`; the MCP route deliberately doesn't and uses `flush_interval -1`, because compression would buffer streamed responses. A host gate blocks foreign host names (DNS rebinding). Web UIs have no password (the tailnet is the login); MCP keeps the bearer token. docker compose publishes only the proxy port (`PROXY_PORT`, default 8080) and OpenCode's 4096; `PUBLISH_ADDR` is gone.
- **Health endpoint (merged):** `entrypoint.sh` writes `/run/sandburg/services.json` from the `web_routes` rows (plus a few fixed services), with the effective on/off decision; `sandburg-health` combines supervisord states with a port check and reports `off`, `starting`, `up` or `down`, and an overall status.
- **Switches:** `enabled` in `common.sh` treats `1/true/yes/on` (and unset) as on. Default-off services (Voice, now ComfyUI) get `0` from the Dockerfile `ENV`. The typo check in `entrypoint.sh` warns about unknown `SANDBURG_*`, `TS_*`, `ENABLE_*` and `VOICE_*` variables.
- **Defaults (changed on this branch):** terminal and OpenCode on, ComfyUI, Voice off. So with `ENABLE_VLLM=1` alone, OpenCode is running and gets the local model.
- `start-opencode.sh` generates OpenCode's config with `jq` and lets OpenCode merge `OPENCODE_CONFIG_CONTENT` (own settings) over it. OpenCode 2's format (see `opencode.jsonc.example`): `providers.<id>.{name, package: "@opencode/ai/providers/openai-compatible", settings: {baseURL, apiKey}, models}` and `model: {providerID, model}`. Checked with OpenCode 2.4.2 against a mock OpenAI-compatible server with bearer auth: the provider is accepted, the model becomes the default, `{env:SANDBURG_TOKEN}` is sent as bearer, tools are passed, and `OPENCODE_CONFIG_CONTENT` naming another model wins.
- GPU users today: ComfyUI when enabled (models loaded when a workflow runs; FLUX.2 klein needs about 12.5 GB), Blender Cycles (during renders), Voice when enabled (loads on demand, unloads after 10 idle minutes).

## Goals / Non-Goals

**Goals:**
- One switch (`ENABLE_VLLM=1`) gives an OpenAI-compatible endpoint on the pod and a working local model in OpenCode.
- Nothing changes for pods that don't enable it: same image size, nothing installed, no GPU memory used.
- The LLM never breaks the other GPU services' environments, and a failing LLM never takes the pod down.

**Non-Goals:**
- Releasing GPU memory while idle (vLLM sleep mode), switching models at runtime, serving several models.
- A chat web UI, Ollama, CPU inference, multi-GPU tensor parallelism defaults (possible through `VLLM_ARGS`).

## Decisions

**D1: vLLM in its own venv on the volume, with its own uv cache.**
`setup-vllm.sh` creates `/workspace/.sandburg/vllm-venv` and runs `uv pip install "vllm==${VLLM_VERSION}" --torch-backend=auto`, with `UV_CACHE_DIR=/workspace/.cache/uv-vllm`. A stamp file (vLLM version, Python version) skips the install on later starts, as the other setup scripts do. It does **not** use `use_torch_cache`: vLLM needs PyTorch 2.14.0, and that helper would delete the 2.11.0 cache of ComfyUI and Voice (and they would delete vLLM's). `VLLM_VERSION=0.34.0` is an image `ENV` like `QWEN_TTS_VERSION`, so a rebuild pins it.
Alternatives: in the image (adds roughly 10 GB to every pull, also for pods that never enable it); the official `vllm/vllm-openai` image as a sidecar (the Sandburg is one container by design); aligning `TORCH_VERSION` to 2.14.0 for everything (would force ComfyUI and Voice onto an untested PyTorch to save a few GB).

**D2: Effective enablement decided in the entrypoint, with the usual switch semantics.**
`ENABLE_VLLM` is read with `enabled` like every other switch; the Dockerfile sets `ENABLE_VLLM=0`. If it is on, the entrypoint checks `nvidia-smi -L` and that `VLLM_GPU_MEMORY` is a number in (0, 1]. If either fails it logs an ERROR naming the reason; either way it exports exactly `ENABLE_VLLM=0` or `1`, so the start script, route table, `/health`, dashboard card, OpenCode's provider and the startup summary all see the same decision. `ENABLE_VLLM` joins the known variables of the typo check. The `VLLM_*` settings are not added to the typo check's prefixes, because users may legitimately set vLLM's own `VLLM_*` variables.
Alternative: the exact-`1` rule the terminal used to have (dropped on this branch with the new defaults; it existed only because the terminal had to be off when unset).

**D3: Start script, environment and supervision.**
`start-vllm.sh`: `idle` when off; run `setup-vllm.sh`; read `VLLM_MODEL`, `VLLM_GPU_MEMORY` and `VLLM_ARGS` into local variables, `unset` the Sandburg's own `VLLM_MODEL VLLM_GPU_MEMORY VLLM_ARGS VLLM_VERSION` so vLLM neither warns about them nor ever interprets them, then `exec` `vllm serve "$model" --host "$BACKEND_ADDR" --port 8000 --served-model-name "$model" --gpu-memory-utilization "$share" $args`. The API key goes in as `VLLM_API_KEY=$SANDBURG_TOKEN` (environment, not argument, so it is not in `ps`); `VLLM_NO_USAGE_STATS=1`. The supervisord program `vllm` uses `startsecs=30` and the default `startretries=3`: a model that cannot load fails a few times and then stays FATAL (`/health`: `down`) instead of retrying (and re-downloading) forever.

**D4: Defaults for model and options.**
`VLLM_MODEL=Qwen/Qwen3-8B-FP8`: Apache 2.0, not gated, about 9 GB of weights, supported by vLLM with tool calling, and it fits next to ComfyUI's FLUX.2 klein on a 24 GB GPU at the default share. Newer Qwen generations (`Qwen/Qwen3.8-27B-FP8`: 31 GB, `Qwen/Qwen3.6-35B-A3B-FP8`: 37.5 GB) are documented as options for 48–80 GB GPUs; they use a different architecture, so their parser options must be checked when documenting them. `VLLM_ARGS` defaults to `--enable-auto-tool-choice --tool-call-parser hermes --reasoning-parser qwen3 --max-model-len 32768`, which suits Qwen3. Setting `VLLM_ARGS` replaces the default entirely, so a different model family can bring its own parsers.

**D5: GPU memory: a fixed share, chosen by the user.**
vLLM reserves `--gpu-memory-utilization` of the **total** GPU memory at startup (weights plus KV cache) and keeps it. `VLLM_GPU_MEMORY` defaults to `0.5`. At boot, ComfyUI, Blender and Voice hold no model memory yet, so the reservation normally succeeds; the remaining half is what they share afterwards. This is simpler and more predictable than an idle-unload scheme, which vLLM supports only through its development-mode sleep API.

**D6: Authentication with the Sandburg token.**
The web UIs are open inside the tailnet, but an API is used by programs, like MCP, which keeps the bearer token; OpenCode's agent can read the token anyway, so a separate key would add a secret without adding protection. vLLM checks the key on `/v1` routes; `/health` and `/metrics` stay open (also as `/vllm/health` through Caddy).

**D7: Behind the reverse proxy with a streaming route mode.**
vLLM listens on `BACKEND_ADDR:8000`. A row `vllm|8000|ENABLE_VLLM|stream||vllm` in `web_routes` adds the route and, through the same table, the `/health` entry. The new mode `stream` works like `strip` (Caddy removes `/vllm`, so vLLM sees `/v1/…`) but without `encode` and with `flush_interval -1`, as on the MCP route, so streamed chat completions (server-sent events) reach the client chunk by chunk. No port is published and the Dockerfile's `EXPOSE` stays as it is; `sandburg-status` adds 8000 to its port list.
Alternatives: `strip` as is (compression may hold back streamed chunks); a special case for the name `vllm` inside the `strip` branch, as noVNC has (works, but a mode states the intent and serves a later streaming API too); a port of its own like OpenCode (unnecessary, the API runs fine under a prefix).

**D8: OpenCode provider generated next to the MCP servers.**
When `ENABLE_VLLM=1` (effective), `start-opencode.sh` adds `providers.sandburg = {name: "Sandburg (local)", package: "@opencode/ai/providers/openai-compatible", settings: {baseURL: "http://127.0.0.2:8000/v1", apiKey: "{env:SANDBURG_TOKEN}"}, models: {<VLLM_MODEL>: {name: <VLLM_MODEL>, limit: {context: <max-model-len>, output: 8192}}}}` and `model: {providerID: "sandburg", model: <VLLM_MODEL>}` to the generated config. OpenCode talks to vLLM directly on the backend address (it runs in the same container), not through Caddy. Own settings are merged over it by OpenCode, so a user-set model wins (verified, see Context). The context limit is read from `--max-model-len` in `VLLM_ARGS`, default 32768. OpenCode starts before the model is loaded; requests to the local model fail until vLLM is up, which `/health` shows.

**D9: Dashboard card without link.**
vLLM has no web UI, so the card is informational: title "vLLM", description with `http://${HOST}/vllm/v1` (API key: token; the template only fills in `${HOST}`, so the model is named in the startup summary instead), flag `ENABLE_VLLM`, icon `mdi:brain` (exists on Iconify), in a new "APIs" group so it isn't mixed with web UIs or MCP services.

**D10: Delivery.**
Branch `feature/vllm` from `main` (the reverse proxy, health endpoint and web terminal are merged). The service default changes ship on the same branch; their PR targets `main`.

## Risks / Trade-offs

- **CUDA and driver compatibility** → PyTorch 2.14 wheels may need a newer NVIDIA driver than some RunPod hosts have. `--torch-backend=auto` picks the CUDA build that matches the driver; the first real start on a pod must confirm it, and the README states the requirement once known.
- **ComfyUI or Blender run out of GPU memory** → The share is fixed and documented; lower `VLLM_GPU_MEMORY` or turn vLLM off for heavy image or render work.
- **vLLM fails to start because memory is already in use** → Happens if ComfyUI loaded a model before vLLM finished its first-start download. supervisord retries three times; the log explains the cause; a restart of the `vllm` program fixes it once memory is free.
- **Overall `/health` reads `down` while only vLLM failed** → Intended: the service list shows which one; the rest of the pod keeps working. Documented in the troubleshooting section.
- **Long first start** → Installing the environment and downloading the model take several minutes; the log shows progress, `/health` shows `starting`, other services don't wait.
- **Streaming through Caddy** → Verified on the pod with a streamed request (tasks); if chunks still arrive late, the route mode is the single place to adjust.
- **Small local model and many tools** → All services together expose a few hundred tools; Qwen3-8B may not use them reliably even with OpenCode's Code Mode. The README already warns about small local models; the GPU pod check records how it does.
- **Volume space** → About 10 GB for the environment plus the model (9 GB for the default). README recommends at least the 100 GB volume it already suggests.
- **FP8 on older GPUs** → Ampere GPUs (A100, A40, RTX 30xx) have no native FP8; vLLM runs FP8 weights there with weight-only kernels, slower but working. Confirm on the first Ampere test.
- **Open `/health` and `/metrics`** → They reveal that a model runs and its load, not data; acceptable inside the tailnet.
- **Pinned versions age** → `VLLM_VERSION` is bumped deliberately; the stamp then rebuilds the venv on next start.
- **New defaults surprise existing pods** → Pods that used ComfyUI without setting `ENABLE_COMFYUI` lose it on the next image; the terminal and OpenCode appear for everyone in the tailnet. Marked BREAKING in the proposal and called out in the PR and README.

## Migration Plan

1. Branch `feature/vllm` from `main`; PR against `main`.
2. vLLM is off by default, so nothing changes for it on existing pods. Enabling needs `ENABLE_VLLM=1` and a GPU; the first start installs and downloads.
3. Service defaults: pods that want ComfyUI set `ENABLE_COMFYUI=1`; pods that don't want the terminal or OpenCode set `ENABLE_TERMINAL=0` / `ENABLE_OPENCODE=0`.
4. Rollback: unset `ENABLE_VLLM`. To reclaim space, delete `/workspace/.sandburg/vllm-venv`, `/workspace/.cache/uv-vllm` and the model under `/workspace/.cache/huggingface`.

## Open Questions

- Whether vLLM's sleep mode should later free GPU memory after idle time, like Voice does. Can be added without changing these specs' behaviour when the server is in use.
