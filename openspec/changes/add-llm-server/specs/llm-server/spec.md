## ADDED Requirements

### Requirement: LLM server is opt-in
The pod SHALL NOT run an LLM server unless `ENABLE_VLLM` is switched on (`1`, `true`, `yes` or `on`, like the other `ENABLE_*` switches). The default SHALL be off, and in that case nothing SHALL listen on the server's port, the `/vllm/` path SHALL not exist, and nothing SHALL be installed or downloaded for it.

#### Scenario: Default configuration
- **WHEN** the container starts without `ENABLE_VLLM`
- **THEN** nothing listens on port 8000, `http://<host>/vllm/v1/models` answers 404, no vLLM environment or model is created on the volume, and the dashboard shows no vLLM card

#### Scenario: Enabled on a GPU pod
- **WHEN** the container starts with `ENABLE_VLLM=1` on a pod with an NVIDIA GPU
- **THEN** after setup and model loading, the API answers at `http://<host>/vllm/v1`

### Requirement: GPU is required
The LLM server SHALL start only when an NVIDIA GPU is available. Without one, the server SHALL stay off, an error SHALL be logged, and all other services SHALL start normally.

#### Scenario: No GPU
- **WHEN** `ENABLE_VLLM=1` and no NVIDIA GPU is visible in the container
- **THEN** the log says the LLM server needs a GPU, nothing listens on port 8000, `/health` reports the server as `off`, and the dashboard shows no vLLM card

### Requirement: Installation and models on the volume
On first start the server environment SHALL be installed on the `/workspace` volume and the model SHALL be downloaded to the volume. Later starts with the same versions and model SHALL reuse both without downloading them again.

#### Scenario: First start
- **WHEN** the server starts for the first time on a fresh volume
- **THEN** it installs its environment and downloads the model, logging progress, and the other services start without waiting for it

#### Scenario: Restart
- **WHEN** the pod restarts with the same volume, versions and `VLLM_MODEL`
- **THEN** the server starts without installing or downloading anything

#### Scenario: Other GPU environments untouched
- **WHEN** the vLLM environment is installed or updated
- **THEN** the ComfyUI and Voice environments and their package cache are not modified or removed

### Requirement: Model choice
The served model SHALL be taken from `VLLM_MODEL` (a Hugging Face model id) and SHALL default to `Qwen/Qwen3-8B-FP8`. Gated models SHALL work when `HF_TOKEN` is set.

#### Scenario: Default model
- **WHEN** `VLLM_MODEL` is unset
- **THEN** `GET /vllm/v1/models` lists `Qwen/Qwen3-8B-FP8`

#### Scenario: Custom model
- **WHEN** `VLLM_MODEL=Qwen/Qwen3-14B-FP8`
- **THEN** that model is downloaded and served, and `GET /vllm/v1/models` lists it

#### Scenario: Model cannot be loaded
- **WHEN** the model does not exist, needs a token that is missing, or does not fit into the reserved GPU memory
- **THEN** the server logs vLLM's error, `/health` reports it as `down`, and the rest of the pod keeps running

### Requirement: GPU memory share
The server SHALL reserve the share of total GPU memory given by `VLLM_GPU_MEMORY` (a number between 0 and 1, default `0.5`) and SHALL NOT grow beyond it, leaving the rest to ComfyUI, Blender and Voice.

#### Scenario: Default share
- **WHEN** the server runs with the default setting on a GPU with 48 GB
- **THEN** `nvidia-smi` shows the server using at most about 24 GB

#### Scenario: Invalid value
- **WHEN** `VLLM_GPU_MEMORY` is not a number greater than 0 and at most 1
- **THEN** the server does not start and the log names the variable

### Requirement: OpenAI-compatible API with token authentication
The server SHALL offer an OpenAI-compatible API under `/vllm/v1` (models, chat completions, completions) including tool calls for the default model, and SHALL require the Sandburg token as bearer API key on every `/v1` request.

#### Scenario: No or wrong key
- **WHEN** a client calls `/vllm/v1/models` without a key or with a wrong one
- **THEN** the response is `401`

#### Scenario: Correct key
- **WHEN** a client calls `/vllm/v1/chat/completions` with `Authorization: Bearer <SANDBURG_TOKEN>`
- **THEN** it gets a completion from the served model

#### Scenario: Streamed answer
- **WHEN** a client requests a chat completion with `"stream": true` through the reverse proxy
- **THEN** the chunks arrive as the model produces them, not all at once at the end

#### Scenario: Tool call
- **WHEN** a chat request with the default model offers a function tool and asks for something only that tool can answer
- **THEN** the response contains a structured `tool_calls` entry

### Requirement: Reachable only through the reverse proxy
The server SHALL listen only on the backend address, like the other services behind the reverse proxy, and SHALL be reachable from outside the container solely through the proxy at `/vllm/`. No additional port SHALL be published.

#### Scenario: Listen address
- **WHEN** the server runs
- **THEN** `ss -ltn` shows it on `127.0.0.2:8000` and not on `127.0.0.1` or `0.0.0.0`

#### Scenario: Compose publishing
- **WHEN** the pod runs with `docker compose`
- **THEN** the API is reachable at `http://localhost:<PROXY_PORT>/vllm/v1` and no port 8000 is published

### Requirement: Status and dashboard entry
`/health` SHALL list the server, reporting `off` when it is not enabled. The dashboard SHALL show a "vLLM" card naming the API address if and only if the server is enabled and a GPU is available.

#### Scenario: Enabled with GPU
- **WHEN** `ENABLE_VLLM=1` on a GPU pod
- **THEN** the dashboard lists a vLLM card with `http://<host>/vllm/v1`, and `/health` reports the server as `starting` until the model is loaded and `up` after that

#### Scenario: Disabled or no GPU
- **WHEN** `ENABLE_VLLM` is off, or no GPU is available
- **THEN** the dashboard has no vLLM card and `/health` reports the server as `off`
