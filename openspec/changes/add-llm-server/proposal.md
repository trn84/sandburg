# Proposal

## Why

Every LLM that works with the Sandburg today runs somewhere else: Claude Code on the user's machine, or a cloud provider configured in OpenCode. The pod already has a GPU, so a model served on the pod would make OpenCode work with no cloud API at all, and would give the tailnet an OpenAI-compatible endpoint for other tools. `TODOS.md` lists this as planned ("An LLM on the pod's GPU …").

## What Changes

- Add an optional LLM server, [vLLM](https://github.com/vllm-project/vllm), with an OpenAI-compatible API. **Off by default**; `ENABLE_VLLM=1` turns it on.
- The API is served through the reverse proxy at `http://<host>/vllm/v1`, with streamed answers passed through as they arrive. vLLM itself listens on the backend address only; no new port is published.
- vLLM and its PyTorch are installed on the volume on first start, like ComfyUI's and Voice's environments. Models are downloaded to the volume (Hugging Face cache) on first use and survive restarts.
- The model is chosen with `VLLM_MODEL` (default `Qwen/Qwen3-8B-FP8`). `VLLM_GPU_MEMORY` sets the share of GPU memory vLLM reserves (default `0.5`), and `VLLM_ARGS` passes extra vLLM options (default: tool calling and reasoning parsers for Qwen3).
- The API requires the Sandburg token as its API key, like MCP.
- Without an NVIDIA GPU the server does not start; the rest of the pod is unaffected.
- OpenCode gets the local model preconfigured as a provider and uses it as its default model when the server is enabled.
- The dashboard shows a "vLLM" card and `/health` lists the server when it is enabled.
- **BREAKING** (defaults): the web terminal and OpenCode are now **on** by default; ComfyUI is now **off** by default (Voice and vLLM stay off). Pods that relied on ComfyUI without setting `ENABLE_COMFYUI` need `ENABLE_COMFYUI=1`. The terminal switch behaves like the other switches (`0` turns it off) instead of requiring exactly `1`. Already implemented on the branch.
- Docs: README (interfaces, variables, GPU memory, security), `.env.example`, `docs/self-hosting.md`, `docs/runpod-template.md`, and `TODOS.md` (item done).

## Capabilities

### New Capabilities
- `llm-server`: optional on-pod LLM server: enabling, GPU requirement, installation and model storage on the volume, model choice, GPU memory share, OpenAI-compatible API with token authentication behind the reverse proxy, its status and dashboard entry.
- `opencode-local-llm`: how OpenCode uses the on-pod model: preconfigured provider and default model when the server is enabled, unchanged behaviour when it is not.
- `service-defaults`: which optional services run when their `ENABLE_*` variable is not set, and how the switches are read.

### Modified Capabilities
<!-- None. openspec/specs/ is still empty. The unarchived changes add-web-terminal and add-health-endpoint still describe the terminal as off by default; service-defaults supersedes that. -->

## Impact

- **Code:** `Dockerfile` (ENV defaults), new `rootfs/opt/sandburg/bin/setup-vllm.sh` and `start-vllm.sh`, `supervisord.conf`, `entrypoint.sh` (known variables, GPU check, route table with a streaming route mode, summary), `start-opencode.sh` (provider), `mafl/config.template.json`, `sandburg-status`, `.env.example`, `README.md`, `docs/`, `TODOS.md`. Defaults already changed: `Dockerfile`, `entrypoint.sh`, `start-terminal.sh`, `.env.example`, `README.md`, `docker-compose.yml` (comments), `docs/runpod-template.md`, `docs/self-hosting.md`.
- **Dependencies:** vLLM 0.34.0 from PyPI, which pins PyTorch 2.14.0. That doesn't match the 2.11.0 shared by ComfyUI and Voice, so it gets its own environment and uv cache. The image itself stays the same size; the volume grows by roughly 10 GB for the environment plus the model (about 9 GB for the default).
- **GPU:** vLLM reserves its memory share at startup and keeps it, so ComfyUI (when enabled), Blender rendering and Voice have less memory while it runs.
- **Builds on** the merged reverse proxy (`add-reverse-proxy`) and health endpoint (`add-health-endpoint`) on `main`.
- **Out of scope:** freeing GPU memory while idle (vLLM sleep mode), several models at once, Ollama, a chat web UI, and fine-tuning.
