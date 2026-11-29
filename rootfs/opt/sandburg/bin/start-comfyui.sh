#!/usr/bin/env bash
set -euo pipefail
LOG_TAG=comfyui
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
enabled ENABLE_COMFYUI || idle "ComfyUI disabled (ENABLE_COMFYUI=0)"
/opt/sandburg/bin/setup-comfyui.sh

extra=()
if ! nvidia-smi -L > /dev/null 2>&1; then
    log "No NVIDIA GPU found – ComfyUI runs in CPU mode"
    extra+=(--cpu)
fi
cd /opt/ComfyUI
# The web UI has no authentication. With Tailscale it sits behind the gate
# (WEB_ADDR, see common.sh); without, BIND_ADDR is 127.0.0.1 except under
# docker compose, which only publishes it on 127.0.0.1.
exec /opt/ComfyUI/.venv/bin/python main.py --listen "${WEB_ADDR}" --port 8188 "${extra[@]}"
