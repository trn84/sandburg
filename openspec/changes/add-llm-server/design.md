# Design

## Context

See proposal.md for motivation. Current state that shapes the approach:

- Heavy GPU stacks live on the volume, not in the image. `setup-comfyui.sh` and `setup-voice.sh` create venvs under `/workspace/.sandburg/`, install PyTorch `TORCH_VERSION` (2.11.0) from `TORCH_INDEX` (CUDA 12.8), and hardlink identical files through a shared uv cache (`use_torch_cache` in `common.sh`). That helper keeps one cache per PyTorch version and **deletes every other cache directory** under `/workspace/.cache/uv-torch`. `lock_torch_venvs` serialises the two setups.
- vLLM 0.34.0 (PyPI, 16 Nov 2026) pins `torch==2.14.0`, `transformers>=5.16.1,<5.23`, `flashinfer-python==0.7.3` and Python `>=3.11,<3.15`. The image's Python is Ubuntu 24.04's 3.12.
- `HF_HOME=/workspace/.cache/huggingface` is already set image-wide, so Hugging Face downloads land on the volume.
- Services are supervisord programs with a `start-<name>.sh` that sources `common.sh` and calls `idle` when off. Token-protected services listen on `BIND_ADDR`. The entrypoint decides effective enablement once (pattern from the web terminal change) and the dashboard template drops cards by `ENABLE_*` flag.
- `start-opencode.sh` generates OpenCode's config with `jq` and lets OpenCode merge `OPENCODE_CONFIG_CONTENT` (own settings) over it. OpenCode 2's format (see `opencode.jsonc.example`): `providers.<id>.{name, package: "@opencode/ai/providers/openai-compatible", settings: {baseURL, apiKey}, models}` and `model: {providerID, model}`.
- GPU users today: ComfyUI (models loaded when a workflow runs; FLUX.2 klein needs about 12.5 GB), Blender Cycles (during renders), Voice (loads on demand, unloads after 10 idle minutes).

## Goals / Non-Goals

**Goals:**
- One switch (`ENABLE_LLM=1`) gives an OpenAI-compatible endpoint on the pod and a working local model in OpenCode.
- Nothing changes for pods that don't enable it: same image size, nothing installed, no GPU memory used.
- The LLM never breaks the other GPU services' environments, and a failing LLM never takes the pod down.

**Non-Goals:**
- Releasing GPU memory while idle (vLLM sleep mode), switching models at runtime, serving several models.
- A chat web UI, Ollama, CPU inference, multi-GPU tensor parallelism defaults (possible through `LLM_ARGS`).

## Decisions

**D1: vLLM in its own venv on the volume, with its own uv cache.**
`setup-llm.sh` creates `/workspace/.sandburg/llm-venv` and runs `uv pip install "vllm==${VLLM_VERSION}" --torch-backend=auto`, with `UV_CACHE_DIR=/workspace/.cache/uv-llm`. A stamp file (vLLM version, Python version) skips the install on later starts, as the other setup scripts do. It does **not** use `use_torch_cache`: vLLM needs PyTorch 2.14.0, and that helper would delete the 2.11.0 cache of ComfyUI and Voice (and they would delete vLLM's). `VLLM_VERSION=0.34.0` is an image `ENV` like `QWEN_TTS_VERSION`, so a rebuild pins it.
Alternatives: in the image (adds roughly 10 GB to every pull, also for pods that never enable it); the official `vllm/vllm-openai` image as a sidecar (the Sandburg is one container by design); aligning `TORCH_VERSION` to 2.14.0 for everything (would force ComfyUI and Voice onto an untested PyTorch to save a few GB).

**D2: Effective enablement decided in the entrypoint.**
As in the web terminal change: only exactly `ENABLE_LLM=1` counts. The entrypoint then checks `nvidia-smi -L` and that `LLM_GPU_MEMORY` is a number in (0, 1]. If either fails it logs an ERROR naming the reason and exports `ENABLE_LLM=0`, so the start script, the dashboard card, OpenCode's provider and the startup summary all see "off".

**D3: Start script and supervision.**
`start-llm.sh`: `idle` when off; run `setup-llm.sh`; then `exec` `vllm serve "$LLM_MODEL" --host "$BIND_ADDR" --port 8000 --served-model-name "$LLM_MODEL" --gpu-memory-utilization "$LLM_GPU_MEMORY" $LLM_ARGS`. The API key goes in as `VLLM_API_KEY=$SANDBURG_TOKEN` (environment, not argument, so it is not in `ps`). `VLLM_NO_USAGE_STATS=1`. The supervisord program uses `startsecs=30` and the default `startretries=3`: a model that cannot load fails a few times and then stays FATAL instead of retrying (and re-downloading) forever.

**D4: Defaults for model and options.**
`LLM_MODEL=Qwen/Qwen3-8B-FP8`: Apache 2.0, not gated, about 9 GB of weights, supported by vLLM with tool calling, and it fits next to ComfyUI's FLUX.2 klein on a 24 GB GPU at the default share. Newer Qwen generations (`Qwen/Qwen3.8-27B-FP8`: 31 GB, `Qwen/Qwen3.6-35B-A3B-FP8`: 37.5 GB) are documented as options for 48–80 GB GPUs; they use a different architecture, so their parser options must be checked when documenting them. `LLM_ARGS` defaults to `--enable-auto-tool-choice --tool-call-parser hermes --reasoning-parser qwen3 --max-model-len 32768`, which suits Qwen3. Setting `LLM_ARGS` replaces the default entirely, so a different model family can bring its own parsers.

**D5: GPU memory: a fixed share, chosen by the user.**
vLLM reserves `--gpu-memory-utilization` of the **total** GPU memory at startup (weights plus KV cache) and keeps it. `LLM_GPU_MEMORY` defaults to `0.5`. At boot, ComfyUI, Blender and Voice hold no model memory yet, so the reservation normally succeeds; the remaining half is what they share afterwards. This is simpler and more predictable than an idle-unload scheme, which vLLM supports only through its development-mode sleep API.

**D6: Authentication with the Sandburg token.**
The MCP proxy, the file server and OpenCode already use the token, and OpenCode's agent can read it anyway, so a separate LLM key would add a secret without adding protection. vLLM checks the key on `/v1` routes; `/health` stays open, which `sandburg-status` and supervision can use.

**D7: OpenCode provider generated next to the MCP servers.**
When `ENABLE_LLM=1` (effective), `start-opencode.sh` adds `providers.sandburg = {name: "Sandburg (local)", package: "@opencode/ai/providers/openai-compatible", settings: {baseURL: "http://127.0.0.1:8000/v1", apiKey: "{env:SANDBURG_TOKEN}"}, models: {<LLM_MODEL>: {name: <LLM_MODEL>, limit: {context: 32768, output: 8192}}}}` and `model: {providerID: "sandburg", model: <LLM_MODEL>}` to the generated config. Own settings are merged over it by OpenCode, so a user-set model wins. The context limit follows the default `--max-model-len`; if the user changes it in `LLM_ARGS`, the start script reads it back from there.

**D8: Dashboard card without link.**
vLLM has no web UI, so the card is informational: title "LLM", description with the model and `http://${TS_HOSTNAME}:8000/v1` (API key: token), flag `ENABLE_LLM`, icon `mdi:brain` (exists on Iconify), in a new "APIs" group so it isn't mixed with web UIs or MCP services.

**D9: Delivery as a stacked PR.**
New branch `feature/llm-server` from `feature/web-terminal` (PR #2), because it extends the same entrypoint section and dashboard template. Its PR targets `feature/web-terminal` until #2 merges.

## Risks / Trade-offs

- **CUDA and driver compatibility** → PyTorch 2.14 wheels may need a newer NVIDIA driver than some RunPod hosts have. `--torch-backend=auto` picks the CUDA build that matches the driver; the first real start on a pod must confirm it, and the README states the requirement once known.
- **ComfyUI or Blender run out of GPU memory** → The share is fixed and documented; lower `LLM_GPU_MEMORY` or turn the LLM off for heavy image or render work.
- **vLLM fails to start because memory is already in use** → Happens if ComfyUI loaded a model before vLLM finished its first-start download. supervisord retries three times; the log explains the cause; a restart of the `llm` program fixes it once memory is free.
- **Volume space** → About 10 GB for the environment plus the model (9 GB for the default). README recommends at least the 100 GB volume it already suggests.
- **Long first start** → Installing the environment and downloading the model take several minutes; the log shows progress, other services don't wait.
- **FP8 on older GPUs** → Ampere GPUs (A100, A40, RTX 30xx) have no native FP8; vLLM runs FP8 weights there with weight-only kernels, slower but working. Confirm on the first Ampere test.
- **Open `/health` and `/metrics`** → They reveal that a model runs and its load, not data; acceptable inside the tailnet.
- **Pinned versions age** → `VLLM_VERSION` is bumped deliberately; the stamp then rebuilds the venv on next start.

## Migration Plan

1. Branch `feature/llm-server` from `feature/web-terminal`; PR against it, retarget as the stack merges.
2. Default off, so nothing changes for existing pods. Enabling needs `ENABLE_LLM=1` and a GPU; the first start installs and downloads.
3. Rollback: unset `ENABLE_LLM`. To reclaim space, delete `/workspace/.sandburg/llm-venv`, `/workspace/.cache/uv-llm` and the model under `/workspace/.cache/huggingface`.

## Open Questions

- Whether vLLM's sleep mode should later free GPU memory after idle time, like Voice does. Can be added without changing these specs' behaviour when the server is in use.
