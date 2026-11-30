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
# The web UI has no authentication. It listens on the backend address only and
# is reached through the reverse proxy, which adds a login when the proxy is
# reachable beyond this machine (entrypoint.sh).
exec /opt/ComfyUI/.venv/bin/python main.py --listen "${BACKEND_ADDR}" --port 8188 "${extra[@]}"
