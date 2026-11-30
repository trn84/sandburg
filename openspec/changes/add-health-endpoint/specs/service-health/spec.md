# Spec Delta

## Purpose

Shows at one address which Sandburg services are ready, still starting, failed or switched off, for people opening it in a browser, for the `sandburg` command, and for scripts that wait until the pod is usable.

## ADDED Requirements

### Requirement: Health endpoint
The reverse proxy SHALL serve `GET /health` as JSON with one entry per service and its state, plus an overall result. It SHALL be served on HTTP and on HTTPS like the other routes, and clients other than browsers SHALL get it over HTTP without a redirect.

#### Scenario: All services up
- **WHEN** every enabled service is running and answering, and a client requests `http://<host>/health`
- **THEN** the response is 200, `Content-Type: application/json`, every enabled service reports `up`, and the overall result is `up`

#### Scenario: Plain client on HTTP
- **WHEN** HTTPS is active and curl requests `http://<host>/health`
- **THEN** it gets the JSON directly, without a redirect

### Requirement: Services covered
The endpoint SHALL list each web service from the proxy's route table (files, vnc, comfyui, opencode, terminal), the dashboard, the MCP proxy (`mcp`), and the Blender and FreeCAD bridges (`blender`, `freecad`). Each service SHALL appear whether it is enabled or not.

#### Scenario: Service list
- **WHEN** a client requests `/health` with default settings
- **THEN** the JSON lists exactly files, vnc, comfyui, opencode, terminal, dashboard, mcp, blender and freecad

#### Scenario: New web service
- **WHEN** a web service is added as a row of the route table
- **THEN** it appears in `/health` without further changes

### Requirement: Service states
Each service SHALL report one of four states: `off` if it is disabled by the entrypoint's effective decision; `up` if its process runs and it accepts connections on its internal address; `starting` if its process is starting or running but not yet accepting connections; `down` if its process has exited or failed.

#### Scenario: ComfyUI installing
- **WHEN** ComfyUI is enabled and its first-start setup is still running
- **THEN** `comfyui` reports `starting` while the other services report their own states

#### Scenario: Disabled service
- **WHEN** the container runs with `ENABLE_OPENCODE=0`
- **THEN** `opencode` reports `off`

#### Scenario: Terminal turned off by validation
- **WHEN** `ENABLE_TERMINAL=1` is set but `TERMINAL_PASSWORD` is too short, so the entrypoint turns the terminal off
- **THEN** `terminal` reports `off`, not `down`

#### Scenario: Crashed service
- **WHEN** a service's process has failed and supervisord has given up restarting it
- **THEN** that service reports `down`

#### Scenario: MCP proxy degraded
- **WHEN** mcp-proxy runs but its `/_readyz` reports some MCP servers as unhealthy
- **THEN** `mcp` reports `starting`, and the names of the unhealthy MCP servers are included in its entry

### Requirement: Overall result and HTTP status
The overall result SHALL be `up` when every service not `off` is `up`, `down` when any service is `down`, and `starting` otherwise. The HTTP status SHALL be 200 for an overall `up` and 503 otherwise, with the same JSON body.

#### Scenario: Waiting for the pod
- **WHEN** a script polls `/health` after a pod start
- **THEN** it gets 503 with overall `starting` until every enabled service is up, and 200 from then on

#### Scenario: One service failed
- **WHEN** one enabled service is `down` and the others are `up`
- **THEN** the overall result is `down` and the status is 503

### Requirement: No authentication and no secrets
The endpoint SHALL NOT require a token or password. Its response SHALL contain only service names, states and, for `mcp`, the names of unhealthy MCP servers: no tokens, passwords, file paths, addresses or settings.

#### Scenario: Anonymous request
- **WHEN** a client without any credentials requests `/health`
- **THEN** it gets the full response

#### Scenario: Response content
- **WHEN** the response is inspected with the token and terminal password known
- **THEN** neither value, nor any internal address or path, appears in it

### Requirement: Responsive under load
The endpoint SHALL answer within 2 seconds even while services are starting, and repeated requests SHALL NOT start more than one round of checks per second.

#### Scenario: Backend hanging
- **WHEN** a service accepts connections slowly or not at all during startup
- **THEN** `/health` still answers within 2 seconds and reports that service as `starting`

#### Scenario: Frequent polling
- **WHEN** a dashboard or script requests `/health` many times per second
- **THEN** the checks run at most once per second and the requests share the result

### Requirement: Status in the sandburg command
`sandburg status` SHALL print each service's state from `/health` after its reachability line, when the pod offers the endpoint. Against an image without `/health`, it SHALL print what it prints today, with no error.

#### Scenario: Pod starting
- **WHEN** the user runs `sandburg status` while ComfyUI is still installing
- **THEN** the output shows `comfyui: starting` among the other services' states

#### Scenario: Image without health endpoint
- **WHEN** `sandburg status` runs against an image from before this change
- **THEN** it prints reachability and the file server check as before, and nothing about services

### Requirement: Dashboard link
The dashboard SHALL show a "Status" card that links to `/health`.

#### Scenario: Status card
- **WHEN** a user opens the dashboard
- **THEN** a "Status" card is shown, and following it opens `/health` on the same host
