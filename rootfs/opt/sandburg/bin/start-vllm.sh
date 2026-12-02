#!/usr/bin/env bash
# vLLM: an OpenAI-compatible API for a model on the pod's GPU, reached through
# the reverse proxy at /vllm/v1 with the Sandburg token as API key.
set -euo pipefail
LOG_TAG=vllm
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
# Only exactly "1": the entrypoint has checked the GPU and the memory share
[ "${ENABLE_VLLM:-0}" = 1 ] || idle "vLLM disabled (ENABLE_VLLM=1 turns it on, needs an NVIDIA GPU)"

/opt/sandburg/bin/setup-vllm.sh

# vLLM reads VLLM_* variables itself. The Sandburg's own settings go in as
# arguments and are removed from the environment, so vLLM neither warns about
# them nor ever takes one for a setting of its own.
model="${VLLM_MODEL}" share="${VLLM_GPU_MEMORY}" args="${VLLM_ARGS:-}"
unset VLLM_MODEL VLLM_GPU_MEMORY VLLM_ARGS VLLM_VERSION
# In the environment, not as an argument, so the token is not visible in ps
export VLLM_API_KEY="${SANDBURG_TOKEN}"

log "Serving ${model} on ${BACKEND_ADDR}:8000 with ${share} of the GPU memory (model download on first start)"
# shellcheck disable=SC2086 # VLLM_ARGS holds several options
exec "${WORKSPACE}/.sandburg/vllm-venv/bin/vllm" serve "${model}" \
    --host "${BACKEND_ADDR}" \
    --port 8000 \
    --served-model-name "${model}" \
    --gpu-memory-utilization "${share}" \
    ${args}
