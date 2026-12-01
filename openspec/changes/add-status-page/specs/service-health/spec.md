# Spec Delta

## ADDED Requirements

### Requirement: vLLM model name
When vLLM is enabled, its entry SHALL be an object with its state under `status` and the name of the model it serves under `model`, also while it is still starting or down. When vLLM is off, its entry SHALL stay the plain state `off`.

#### Scenario: vLLM starting
- **WHEN** the container runs with `ENABLE_VLLM=1` and the default model, and vLLM is still loading it
- **THEN** `/health` reports `"vllm": {"status": "starting", "model": "Qwen/Qwen3-8B-FP8"}`

#### Scenario: Other model
- **WHEN** the container runs with `ENABLE_VLLM=1` and `VLLM_MODEL` set to another model
- **THEN** the `vllm` entry's `model` is that model's name

#### Scenario: vLLM off
- **WHEN** vLLM is off, by its flag or because the entrypoint turned it off
- **THEN** `/health` reports `"vllm": "off"` without a model name

#### Scenario: sandburg status
- **WHEN** `sandburg status` runs against a pod with vLLM enabled
- **THEN** it prints the `vllm` line with its state as before

## MODIFIED Requirements

### Requirement: Dashboard link
The dashboard SHALL show a "Status" card that links to the status page at `/status`.

#### Scenario: Status card
- **WHEN** a user opens the dashboard
- **THEN** a "Status" card is shown, and following it opens `/status` on the same host

### Requirement: No authentication and no secrets
The endpoint SHALL NOT require a token or password. Its response SHALL contain only service names, states, for `mcp` the names of unhealthy MCP servers, and for `vllm` the name of the model it serves: no tokens, passwords, file paths, addresses or other settings.

#### Scenario: Anonymous request
- **WHEN** a client without any credentials requests `/health`
- **THEN** it gets the full response

#### Scenario: Response content
- **WHEN** the response is inspected with the token known
- **THEN** neither value, nor any internal address or path, appears in it
