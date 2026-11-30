## ADDED Requirements

### Requirement: LLM server is opt-in
The pod SHALL NOT run an LLM server unless `ENABLE_LLM` is set to `1`. The default SHALL be off, and in that case nothing SHALL listen on port 8000 and nothing SHALL be installed or downloaded for it.

#### Scenario: Default configuration
- **WHEN** the container starts without `ENABLE_LLM`
- **THEN** nothing listens on port 8000, no LLM environment or model is created on the volume, and the dashboard shows no LLM card

#### Scenario: Enabled on a GPU pod
- **WHEN** the container starts with `ENABLE_LLM=1` on a pod with an NVIDIA GPU
- **THEN** after setup and model loading, the API answers on port 8000

### Requirement: GPU is required
The LLM server SHALL start only when an NVIDIA GPU is available. Without one, the server SHALL stay off, an error SHALL be logged, and all other services SHALL start normally.

#### Scenario: No GPU
- **WHEN** `ENABLE_LLM=1` and no NVIDIA GPU is visible in the container
- **THEN** the log says the LLM server needs a GPU, nothing listens on port 8000, and the dashboard shows no LLM card

### Requirement: Installation and models on the volume
On first start the server environment SHALL be installed on the `/workspace` volume and the model SHALL be downloaded to the volume. Later starts with the same versions and model SHALL reuse both without downloading them again.

#### Scenario: First start
- **WHEN** the server starts for the first time on a fresh volume
- **THEN** it installs its environment and downloads the model, logging progress, and the other services start without waiting for it

#### Scenario: Restart
- **WHEN** the pod restarts with the same volume, versions and `LLM_MODEL`
- **THEN** the server starts without installing or downloading anything

#### Scenario: Other GPU environments untouched
- **WHEN** the LLM environment is installed or updated
- **THEN** the ComfyUI and Voice environments and their package cache are not modified or removed

### Requirement: Model choice
The served model SHALL be taken from `LLM_MODEL` (a Hugging Face model id) and SHALL default to `Qwen/Qwen3-8B-FP8`. Gated models SHALL work when `HF_TOKEN` is set.

#### Scenario: Default model
- **WHEN** `LLM_MODEL` is unset
- **THEN** `GET /v1/models` lists `Qwen/Qwen3-8B-FP8`

#### Scenario: Custom model
- **WHEN** `LLM_MODEL=Qwen/Qwen3-14B-FP8`
- **THEN** that model is downloaded and served, and `GET /v1/models` lists it

#### Scenario: Model cannot be loaded
- **WHEN** the model does not exist, needs a token that is missing, or does not fit into the reserved GPU memory
- **THEN** the server logs vLLM's error and the rest of the pod keeps running

### Requirement: GPU memory share
The server SHALL reserve the share of total GPU memory given by `LLM_GPU_MEMORY` (a number between 0 and 1, default `0.5`) and SHALL NOT grow beyond it, leaving the rest to ComfyUI, Blender and Voice.

#### Scenario: Default share
- **WHEN** the server runs with the default setting on a GPU with 48 GB
- **THEN** `nvidia-smi` shows the server using at most about 24 GB

#### Scenario: Invalid value
- **WHEN** `LLM_GPU_MEMORY` is not a number greater than 0 and at most 1
- **THEN** the server does not start and the log names the variable

### Requirement: OpenAI-compatible API with token authentication
The server SHALL offer an OpenAI-compatible API under `/v1` (models, chat completions, completions) including tool calls for the default model, and SHALL require the Sandburg token as bearer API key on every `/v1` request.

#### Scenario: No or wrong key
- **WHEN** a client calls `/v1/models` without a key or with a wrong one
- **THEN** the response is `401`

#### Scenario: Correct key
- **WHEN** a client calls `/v1/chat/completions` with `Authorization: Bearer <SANDBURG_TOKEN>`
- **THEN** it gets a completion from the served model

#### Scenario: Tool call
- **WHEN** a chat request with the default model offers a function tool and asks for something only that tool can answer
- **THEN** the response contains a structured `tool_calls` entry

### Requirement: Same listen address as other protected services
The server SHALL listen on `BIND_ADDR` port 8000, like the other token-protected services. With `docker compose` it SHALL be published on `PUBLISH_ADDR`.

#### Scenario: Compose publishing
- **WHEN** the pod runs with `docker compose` and `PUBLISH_ADDR` is unset
- **THEN** port 8000 is published on `127.0.0.1` only

### Requirement: Dashboard entry only when enabled
The dashboard SHALL show an "LLM" card naming the API address if and only if the server is enabled and a GPU is available.

#### Scenario: Enabled with GPU
- **WHEN** `ENABLE_LLM=1` on a GPU pod
- **THEN** the dashboard lists an LLM card with `http://<hostname>:8000/v1`

#### Scenario: Disabled or no GPU
- **WHEN** `ENABLE_LLM` is not `1`, or no GPU is available
- **THEN** the dashboard has no LLM card
