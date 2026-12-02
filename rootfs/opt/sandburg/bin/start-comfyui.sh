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
# Further options from COMFYUI_ARGS, e.g. --fast. They come before Sandburg's
# own: ComfyUI keeps the last value of an option, so --listen and --port can't
# be changed this way.
args="${COMFYUI_ARGS:-}"
[ -z "${args}" ] || log "Extra options: ${args}"
cd /opt/ComfyUI
# The web UI has no authentication. It listens on the backend address only and
# is reached through the reverse proxy at /comfyui/ (see common.sh).
# shellcheck disable=SC2086 # COMFYUI_ARGS holds several options
exec /opt/ComfyUI/.venv/bin/python main.py ${args} --listen "${BACKEND_ADDR}" --port 8188 "${extra[@]}"
