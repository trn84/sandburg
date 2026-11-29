#!/usr/bin/env bash
# On first start with ENABLE_VOICE=1, sets up a separate Python venv for the
# speech models on the volume (several GB, hence not in the image).
# After that, only the small Sandburg server inside it is updated.
set -euo pipefail
LOG_TAG=voice-setup
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
enabled ENABLE_VOICE || { log "Voice disabled (ENABLE_VOICE=0)"; exit 0; }

venv="${WORKSPACE}/.sandburg/voice-venv"
# qwen-tts is installed without its dependencies, which include Gradio for its
# demo UI. The others are listed here with the pins of qwen-tts 0.1.1.
tts_deps=("transformers==4.57.3" "accelerate==1.12.0" librosa soundfile sox onnxruntime einops)
stamp="qwen-tts==${QWEN_TTS_VERSION} ${tts_deps[*]} $(torch_stamp)"
lock_torch_venvs
use_torch_cache

if [ -f "${venv}/.sandburg-stamp" ] && [ "$(< "${venv}/.sandburg-stamp")" = "${stamp}" ]; then
    log "Speech model environment present (${venv})"
else
    log "Setting up the speech model environment, this takes a few minutes …"
    rm -rf "${venv}"
    mkdir -p "$(dirname "${venv}")"
    uv venv --python /usr/bin/python3 "${venv}"
    # torch from the CUDA 12.8 index, so new GPUs (e.g. RTX 50xx) are supported.
    # Installed on its own and exactly like in setup-comfyui.sh, so both venvs
    # share its files through the cache.
    # torchaudio comes from the same index so it matches torch.
    uv pip install --python "${venv}/bin/python" --index-url "${TORCH_INDEX}" \
        "torch==${TORCH_VERSION}" torchaudio
    uv pip install --python "${venv}/bin/python" --no-deps "qwen-tts==${QWEN_TTS_VERSION}"
    uv pip install --python "${venv}/bin/python" "${tts_deps[@]}"
    printf '%s' "${stamp}" > "${venv}/.sandburg-stamp"
fi

uv pip install --python "${venv}/bin/python" --reinstall-package sandburg-voice-mcp \
    /opt/sandburg/servers/voice-mcp
touch "${venv}/.sandburg-ready"
# Removes leftovers of aborted downloads, which can be several GB.
uv cache prune --quiet
log "Voice ready. Models are loaded on the first call (including download the first time)."
