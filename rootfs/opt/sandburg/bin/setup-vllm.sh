#!/usr/bin/env bash
# On first start with ENABLE_VLLM=1, sets up vLLM in a venv of its own on the
# volume (about 10 GB, hence not in the image). Called by start-vllm.sh.
# vLLM pins a different PyTorch than ComfyUI and Voice, so it neither shares
# their uv cache nor uses use_torch_cache, which would delete the other
# version's cache (and theirs would delete this one).
set -euo pipefail
LOG_TAG=vllm-setup
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh

venv="${WORKSPACE}/.sandburg/vllm-venv"
stamp="vllm==${VLLM_VERSION} $(/usr/bin/python3 -V)"
export UV_CACHE_DIR="${WORKSPACE}/.cache/uv-vllm" UV_LINK_MODE=hardlink
# The CUDA wheels are several hundred MB each (see use_torch_cache)
export UV_HTTP_TIMEOUT="${UV_HTTP_TIMEOUT:-300}"

if [ -f "${venv}/.sandburg-stamp" ] && [ "$(< "${venv}/.sandburg-stamp")" = "${stamp}" ]; then
    log "vLLM environment present (${venv})"
    exit 0
fi

log "Setting up vLLM ${VLLM_VERSION}, this takes a few minutes …"
rm -rf "${venv}"
mkdir -p "$(dirname "${venv}")"
uv venv --python /usr/bin/python3 "${venv}"
# --torch-backend=auto picks the PyTorch CUDA build that matches the driver
uv pip install --python "${venv}/bin/python" --torch-backend=auto "vllm==${VLLM_VERSION}"
printf '%s' "${stamp}" > "${venv}/.sandburg-stamp"
# Removes leftovers of aborted downloads, which can be several GB.
uv cache prune --quiet
log "vLLM ${VLLM_VERSION} installed"
