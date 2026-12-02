## ADDED Requirements

### Requirement: Default set of optional services
Without the corresponding `ENABLE_*` variable set, the pod SHALL run the web terminal and OpenCode, and SHALL NOT run ComfyUI, Voice or the LLM server. The CAD, simulation, browser and dashboard services SHALL stay on by default as before.

#### Scenario: No variables set
- **WHEN** the container starts without any `ENABLE_*` variable
- **THEN** `/health` reports `terminal` and `opencode` as running (`starting` or `up`) and `comfyui` and `vllm` as `off`, the dashboard shows Terminal and OpenCode cards but no ComfyUI card, and the ComfyUI and Voice MCP services explain how to enable them

#### Scenario: Nothing downloaded for disabled GPU services
- **WHEN** the container starts on a fresh volume without any `ENABLE_*` variable
- **THEN** no PyTorch environment and no ComfyUI, speech or LLM model is downloaded to the volume

### Requirement: Uniform switches
Every `ENABLE_*` switch SHALL be read the same way: `1`, `true`, `yes` or `on` turn the service on, `0`, `false`, `no` or `off` turn it off, and an unset variable means the service's default.

#### Scenario: Turning off a default service
- **WHEN** the container starts with `ENABLE_TERMINAL=0` or `ENABLE_OPENCODE=0`
- **THEN** that service does not run, has no route on the reverse proxy and no dashboard card

#### Scenario: Turning on an optional service
- **WHEN** the container starts with `ENABLE_COMFYUI=true`
- **THEN** ComfyUI runs as it did when it was on by default, including the model download on first start
