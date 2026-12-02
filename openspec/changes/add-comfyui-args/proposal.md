# Proposal

## Why

ComfyUI's command line is fixed in `start-comfyui.sh`; only `--cpu` is added when no GPU is found. On GPUs with FP8 hardware (Ada such as L40S, Hopper, Blackwell such as RTX PRO 6000) options like `--fast` speed up image generation, and on small GPUs options like `--lowvram` help, but today they can only be set by editing the image. vLLM already has `VLLM_ARGS` for the same need.

## What Changes

- New environment variable `COMFYUI_ARGS` (default empty): further ComfyUI command-line options, split on whitespace like `VLLM_ARGS`, applied on every start of ComfyUI.
- Sandburg's own options win: `--listen` and `--port` stay on the backend address and port 8188 even if `COMFYUI_ARGS` names them, so the reverse proxy keeps working. `--cpu` is still added automatically without a GPU.
- The start log names the extra options when there are any.
- Documented in the README's configuration table and the ComfyUI section, `.env.example` and the RunPod template's optional variables.

## Capabilities

### New Capabilities
- `image-generation`: how ComfyUI is started on the pod and how its launch options are configured.

### Modified Capabilities
<!-- none -->

## Impact

- `rootfs/opt/sandburg/bin/start-comfyui.sh`: read `COMFYUI_ARGS` and pass it to `main.py`.
- `Dockerfile`: `COMFYUI_ARGS=` default in the `ENV` block.
- `README.md`, `.env.example`, `docs/runpod-template.md`: documentation.
- No change to ComfyUI's environment, models, the proxy, `/health` or the MCP server. Without `COMFYUI_ARGS`, ComfyUI starts exactly as before.
