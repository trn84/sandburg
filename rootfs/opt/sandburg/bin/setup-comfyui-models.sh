#!/usr/bin/env bash
# Downloads FLUX.2 [klein] 4B (distilled, fp8, Apache 2.0) to the volume once, about
# 12.5 GB in total: diffusion model, Qwen3-4B text encoder and VAE. Runs next to
# ComfyUI and doesn't delay its start. The matching workflow is copied to
# projects/comfyui/workflows/flux2-klein-t2i.json. ENABLE_COMFYUI_FLUX=0 skips the download.
set -euo pipefail
LOG_TAG=comfyui-models
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
if ! enabled ENABLE_COMFYUI || ! enabled ENABLE_COMFYUI_FLUX; then
    log "FLUX.2 klein download disabled (ENABLE_COMFYUI_FLUX=0)"
    exit 0
fi

models="${WORKSPACE}/comfyui/models"

# fetch <models subfolder> <file name> <url> <size for the log>
fetch() {
    local target="${models}/$1/$2"
    mkdir -p "${models}/$1"
    if [ -s "${target}" ]; then
        log "$2 present"
        return
    fi
    log "Downloading $2 ($4) to ${target} …"
    # -C - resumes an interrupted download
    curl -fL --retry 5 --retry-delay 10 -C - -o "${target}.part" "$3"
    mv "${target}.part" "${target}"
}

fetch diffusion_models flux-2-klein-4b-fp8.safetensors \
    https://huggingface.co/black-forest-labs/FLUX.2-klein-4b-fp8/resolve/main/flux-2-klein-4b-fp8.safetensors "4.1 GB"
fetch text_encoders qwen_3_4b.safetensors \
    https://huggingface.co/Comfy-Org/Flux-2-Klein-4B/resolve/main/split_files/text_encoders/qwen_3_4b.safetensors "8 GB"
fetch vae flux2-vae.safetensors \
    https://huggingface.co/Comfy-Org/Flux-2-Klein-4B/resolve/main/split_files/vae/flux2-vae.safetensors "0.3 GB"
log "FLUX.2 klein 4B ready"
