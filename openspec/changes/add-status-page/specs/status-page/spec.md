# Spec Delta

## Purpose

A human-readable status page at `/status` that shows in a browser, at a glance, which Sandburg services are up, starting, down or off, based on what `/health` reports, in the layout of an Uptime Kuma status page.

## ADDED Requirements

### Requirement: Status page route
The reverse proxy SHALL serve `GET /status` as an HTML page, on HTTP and on HTTPS like the other routes. `/health` SHALL keep returning the same JSON and status codes as before.

#### Scenario: Open in a browser
- **WHEN** a user opens `http://<host>/status`
- **THEN** the response is 200 with `Content-Type: text/html` and the browser shows the status page

#### Scenario: Health endpoint unchanged
- **WHEN** a client requests `/health` after this change
- **THEN** it gets the same JSON body and HTTP status as before, and `sandburg status` prints the same output

### Requirement: Overall banner
The page SHALL show the overall result from `/health` as a large banner near the top: green for `up`, yellow for `starting`, red for `down`, each with a short text (e.g. "All systems operational", "Some services are starting", "Some services are down").

#### Scenario: Everything up
- **WHEN** `/health` reports overall `up`
- **THEN** the banner is green and says all systems are operational

#### Scenario: Pod starting
- **WHEN** `/health` reports overall `starting`
- **THEN** the banner is yellow and says some services are starting

#### Scenario: A service failed
- **WHEN** `/health` reports overall `down`
- **THEN** the banner is red and says some services are down

### Requirement: Services listed in groups
The page SHALL list every service from `/health` as a row with its name and a colored state badge: green `up`, yellow `starting`, red `down`, gray `off`. Rows SHALL be grouped into web interfaces and MCP-related services (`mcp`, `blender`, `freecad`); a service the page doesn't know SHALL still appear, in the web interfaces group.

#### Scenario: Mixed states
- **WHEN** `/health` reports `files` up, `comfyui` starting, `vllm` down and `opencode` off
- **THEN** each of these rows shows its name with a green, yellow, red or gray badge respectively

#### Scenario: Service added later
- **WHEN** `/health` contains a service name the page has no group for
- **THEN** it is shown as a row in the web interfaces group

### Requirement: Unhealthy MCP servers
When the `mcp` entry in `/health` lists unhealthy MCP servers, the page SHALL show their names with the `mcp` row.

#### Scenario: MCP servers still connecting
- **WHEN** `/health` reports `mcp` as `starting` with `unhealthy: ["comfyui", "kicad"]`
- **THEN** the `mcp` row shows a yellow badge and the names comfyui and kicad

### Requirement: vLLM model name
When the `vllm` entry in `/health` names a model, the page SHALL show that name with the `vllm` row.

#### Scenario: Model shown
- **WHEN** `/health` reports `"vllm": {"status": "up", "model": "Qwen/Qwen3-8B-FP8"}`
- **THEN** the `vllm` row shows a green badge and the model name Qwen/Qwen3-8B-FP8

#### Scenario: vLLM off
- **WHEN** `/health` reports `"vllm": "off"`
- **THEN** the `vllm` row shows a gray badge and no model name

### Requirement: Automatic refresh
The page SHALL reload the data from `/health` every 10 seconds without reloading the page, and SHALL show the time of the last successful update. It SHALL render the body of a 503 response like a 200 one.

#### Scenario: Service becomes ready
- **WHEN** the page is open and `comfyui` changes from `starting` to `up`
- **THEN** within 10 seconds its badge turns green without the user reloading the page

#### Scenario: Starting state is not an error
- **WHEN** `/health` answers 503 with overall `starting`
- **THEN** the page shows the services and the yellow banner, not an error

### Requirement: Health unreachable
When `/health` can't be fetched or doesn't return valid JSON, the page SHALL show that the status is unavailable instead of stale or empty data presented as current, and SHALL keep retrying.

#### Scenario: Health service not responding
- **WHEN** the request to `/health` fails
- **THEN** the page shows a gray "status unavailable" banner with the time of the last successful update, and recovers on its own once `/health` answers again

### Requirement: Self-contained page without login
The page SHALL load without a token or password and SHALL NOT load any resource from outside the Sandburg (fonts, scripts, styles, images). It SHALL show nothing beyond what `/health` returns.

#### Scenario: Tailnet without internet
- **WHEN** the page is opened from a machine that reaches the Sandburg but not the internet
- **THEN** it renders fully, with layout, logo and badges

#### Scenario: Anonymous request
- **WHEN** a client without credentials requests `/status`
- **THEN** it gets the page

### Requirement: Light and dark theme
The page SHALL follow the browser's color scheme preference, with a light and a dark theme, and SHALL be usable at phone width without horizontal scrolling.

#### Scenario: Dark mode
- **WHEN** the browser prefers a dark color scheme
- **THEN** the page uses a dark background with readable text and the same badge colors

#### Scenario: Phone
- **WHEN** the page is opened at 375 px width
- **THEN** all rows and the banner fit without horizontal scrolling
