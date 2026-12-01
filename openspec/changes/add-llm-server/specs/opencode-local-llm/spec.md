## ADDED Requirements

### Requirement: Local model preconfigured in OpenCode
When OpenCode and the LLM server are both enabled, OpenCode SHALL list the served model under a provider named "Sandburg (local)", reaching the server inside the pod with the Sandburg token, without any setup by the user.

#### Scenario: Both enabled
- **WHEN** the pod starts with `ENABLE_VLLM=1` on a GPU pod and OpenCode at its default (on)
- **THEN** OpenCode's model list contains the served model under "Sandburg (local)", and a prompt to it is answered by the pod's server

#### Scenario: No API key in the config file
- **WHEN** the generated OpenCode configuration is read
- **THEN** it refers to the token through the environment and does not contain the token itself

### Requirement: Local model is the default
When the local provider is configured, OpenCode SHALL use the served model as its default model. Settings the user provides (`OPENCODE_CONFIG_CONTENT`, `OPENCODE_CONFIG_FILE`, `/workspace/projects/opencode.json`) SHALL still take precedence.

#### Scenario: No own settings
- **WHEN** the user has not set a model themselves
- **THEN** a new OpenCode session uses the local model

#### Scenario: Own model setting
- **WHEN** the user's own settings name another default model
- **THEN** OpenCode uses that model, and the local one is still selectable

### Requirement: Tools work with the local model
OpenCode sessions with the local default model SHALL be able to call the pod's MCP tools.

#### Scenario: Calling a tool
- **WHEN** a user asks OpenCode, using the local model, to list the files in `/workspace/projects`
- **THEN** the model issues a tool call and OpenCode shows its result

### Requirement: No change without the server
When the LLM server is not enabled, or no GPU is available, the OpenCode configuration SHALL contain no local provider and OpenCode SHALL behave as before.

#### Scenario: Server off
- **WHEN** OpenCode is enabled and `ENABLE_VLLM` is off
- **THEN** the generated OpenCode configuration has no "Sandburg (local)" provider and no default model set by the Sandburg
