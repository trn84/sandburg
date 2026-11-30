# Proposal

## Why

Every LLM that works with the Sandburg today runs somewhere else: Claude Code on the user's machine, or a cloud provider configured in OpenCode. The pod already has a GPU, so a model served on the pod would make OpenCode work with no cloud API at all, and would give the tailnet an OpenAI-compatible endpoint for other tools. `TODOS.md` lists this as planned ("An LLM on the pod's GPU … `ENABLE_LLM=1`").

## What Changes

- Add an optional LLM server, [vLLM](https://github.com/vllm-project/vllm), with an OpenAI-compatible API on port 8000. **Off by default**; `ENABLE_LLM=1` turns it on.
- vLLM and its PyTorch are installed on the volume on first start, like ComfyUI's and Voice's environments. Models are downloaded to the volume (Hugging Face cache) on first use and survive restarts.
- The model is chosen with `LLM_MODEL` (default `Qwen/Qwen3-8B-FP8`). `LLM_GPU_MEMORY` sets the share of GPU memory vLLM reserves (default `0.5`), and `LLM_ARGS` passes extra vLLM options (default: tool calling and reasoning parsers for Qwen3).
- The API requires the Sandburg token as its API key, like the MCP proxy and OpenCode.
- Without an NVIDIA GPU the server does not start; the rest of the pod is unaffected.
- OpenCode gets the local model preconfigured as a provider and uses it as its default model when the server is enabled.
- The dashboard shows an "LLM" card when the server is enabled.
- Docs: README (interfaces, variables, GPU memory, security), `.env.example`, `docker-compose.yml` (port 8000), and `TODOS.md` (item done).

## Capabilities

### New Capabilities
- `llm-server`: optional on-pod LLM server: enabling, GPU requirement, installation and model storage on the volume, model choice, GPU memory share, OpenAI-compatible API with token authentication, network exposure and its dashboard entry.
- `opencode-local-llm`: how OpenCode uses the on-pod model: preconfigured provider and default model when the server is enabled, unchanged behaviour when it is not.

### Modified Capabilities
<!-- None. openspec/specs/ is still empty; the dashboard and web terminal changes are not archived yet. -->

## Impact

- **Code:** `Dockerfile` (ENV defaults, `EXPOSE 8000`), new `rootfs/opt/sandburg/bin/setup-llm.sh` and `start-llm.sh`, `supervisord.conf`, `entrypoint.sh` (known variables, GPU check, summary), `start-opencode.sh` (provider), `mafl/config.template.json`, `sandburg-status`, `docker-compose.yml`, `.env.example`, `README.md`, `TODOS.md`.
- **Dependencies:** vLLM 0.34.0 from PyPI, which pins PyTorch 2.14.0. That doesn't match the 2.11.0 shared by ComfyUI and Voice, so it gets its own environment and uv cache. The image itself stays the same size; the volume grows by roughly 10 GB for the environment plus the model (about 9 GB for the default).
- **GPU:** vLLM reserves its memory share at startup and keeps it, so ComfyUI, Blender rendering and Voice have less memory while it runs.
- **Builds on** PR #2 (`feature/web-terminal`, stacked on PR #1) because of the dashboard template and the entrypoint changes there.
- **Affected by `add-reverse-proxy`:** with the reverse proxy, the API is served at `http://<host>/llm/v1` through Caddy, and vLLM listens on `127.0.0.2:8000` instead of `BIND_ADDR`; port 8000 is not published. See the note in `tasks.md`.
- **Out of scope:** freeing GPU memory while idle (vLLM sleep mode), several models at once, Ollama, a chat web UI, and fine-tuning.
