# Spec Delta

## Purpose

Defines how clients outside the pod (the Claude Code plugin, the `sandburg` command, and hand-written MCP configs) address the Sandburg through its reverse proxy, from a plain host name or from a host with a port for a local container.

## ADDED Requirements

### Requirement: Plugin MCP URLs through the proxy
The Claude Code plugin SHALL connect every MCP server at `http://<host>/<service>/mcp`, where `<host>` is the plugin's `host` setting, and SHALL send the token as a bearer token.

#### Scenario: Pod on the tailnet
- **WHEN** the plugin is configured with host `sandburg` and the pod's token
- **THEN** all ten MCP servers connect at `http://sandburg/<service>/mcp`

#### Scenario: Local container
- **WHEN** the plugin is configured with host `127.0.0.1:8080` for a compose container with the default proxy port
- **THEN** all MCP servers connect at `http://127.0.0.1:8080/<service>/mcp`

### Requirement: Host setting accepts a port
The plugin's `host` setting and `SANDBURG_HOST` SHALL accept a name or IP address with an optional `:port`, and its description SHALL say so.

#### Scenario: Host with port in the sandburg command
- **WHEN** `SANDBURG_HOST=127.0.0.1:8080` and the user runs `sandburg ls`
- **THEN** the listing is fetched from `http://127.0.0.1:8080/files/`

### Requirement: File transfer through the proxy
The `sandburg` command SHALL use `http://<host>/files/` for `ls`, `get`, `put` and `url`, and the proxy for `status`. Its commands, arguments and output SHALL stay the same.

#### Scenario: Download
- **WHEN** the user runs `sandburg get freecad/part.stl`
- **THEN** the file is downloaded through `/files/freecad/part.stl` and saved under the same name as before

#### Scenario: URL output
- **WHEN** the user runs `sandburg url freecad/part.stl`
- **THEN** it prints `http://<host>/files/freecad/part.stl`

#### Scenario: Status
- **WHEN** the user runs `sandburg status` against a running pod
- **THEN** it reports the pod as reachable, lists the active MCP servers, and checks the file server, as before

### Requirement: Clear error against an old image
When the `sandburg` command reaches a host that does not answer on the proxy paths, it SHALL report that the pod may run an image without the reverse proxy, instead of a bare HTTP error.

#### Scenario: Old pod
- **WHEN** the plugin's `sandburg status` runs against a pod with an image from before this change
- **THEN** the message says the Sandburg did not answer at `/files/`, and suggests updating the image or using plugin 0.2.0

### Requirement: Example config and docs match the proxy
`client/mcp.json.example`, the plugin README and the main README SHALL use the proxy URLs, and SHALL state that plugin 0.3.0 needs an image with the reverse proxy.

#### Scenario: Example config
- **WHEN** a user copies `client/mcp.json.example` for a pod named `sandburg`
- **THEN** every entry points to `http://sandburg/<service>/mcp`, and no entry names port 9090
