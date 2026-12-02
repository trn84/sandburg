# Spec Delta

## Purpose

Covers how ComfyUI is started on the pod for image generation and how its launch options can be configured through environment variables.

## ADDED Requirements

### Requirement: Extra launch options for ComfyUI
When ComfyUI is enabled, the options in `COMFYUI_ARGS` SHALL be passed to ComfyUI on every start, split on whitespace. The default SHALL be empty, and without it ComfyUI SHALL start with the same options as before.

#### Scenario: Default configuration
- **WHEN** the container starts with `ENABLE_COMFYUI=1` and without `COMFYUI_ARGS`
- **THEN** ComfyUI starts with only Sandburg's own options, as before this change

#### Scenario: Extra options set
- **WHEN** the container starts with `ENABLE_COMFYUI=1` and `COMFYUI_ARGS=--fast --preview-method auto`
- **THEN** ComfyUI's process runs with `--fast --preview-method auto`, and the ComfyUI log names these options

#### Scenario: Invalid option
- **WHEN** `COMFYUI_ARGS` contains an option ComfyUI does not know
- **THEN** ComfyUI fails to start, its error is in `comfyui.log`, `/health` reports `comfyui` as `down`, and the rest of the pod keeps running

### Requirement: Sandburg's own ComfyUI options take precedence
ComfyUI SHALL always listen on the backend address and port 8188, so the reverse proxy and the ComfyUI MCP server reach it, even when `COMFYUI_ARGS` names `--listen` or `--port`. Without an NVIDIA GPU, `--cpu` SHALL still be added.

#### Scenario: Listen address overridden
- **WHEN** `COMFYUI_ARGS=--listen 0.0.0.0 --port 9000`
- **THEN** ComfyUI still listens only on the backend address and port 8188, and `http://<host>/comfyui/` works

#### Scenario: No GPU with extra options
- **WHEN** no NVIDIA GPU is visible and `COMFYUI_ARGS=--preview-method auto`
- **THEN** ComfyUI runs with both `--cpu` and `--preview-method auto`
