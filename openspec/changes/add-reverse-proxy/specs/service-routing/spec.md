# Spec Delta

## Purpose

Gives every web service on the Sandburg one address behind a single reverse proxy, with path-based routes derived from the enabled services, HTTPS through Tailscale where available, and no direct access to the services' own ports.

## ADDED Requirements

### Requirement: Single entry point
The reverse proxy SHALL be the only Sandburg web endpoint on the external address (`BIND_ADDR`, reached through Tailscale or published by compose). It SHALL serve HTTP on port 80 inside the container, and HTTPS on port 443 when HTTPS is available.

#### Scenario: Pod with Tailscale
- **WHEN** the container runs with `TS_AUTHKEY` set and default settings
- **THEN** `http://<TS_HOSTNAME>/` answers with the dashboard, and the services are reached through paths on that host

#### Scenario: Local container with compose
- **WHEN** the container runs with `docker compose` and default settings
- **THEN** `http://localhost:8080/` answers with the dashboard, and no other Sandburg port is published on the host

### Requirement: Path routes for web services
The proxy SHALL route these paths to their services: `/` to the dashboard, `/files/` to the file server, `/vnc/` to noVNC, `/comfyui/` to ComfyUI, `/opencode/` to OpenCode, and `/terminal/` to the web terminal. A request to a route's path without its trailing slash SHALL redirect to the path with the slash.

#### Scenario: File server under its path
- **WHEN** a client sends a WebDAV or browser request to `/files/freecad/part.stl`, without credentials or with the token credentials the `sandburg` command sends
- **THEN** the file server answers for `freecad/part.stl` under `/workspace/projects`, and links in its HTML listing stay under `/files/`

#### Scenario: Desktop under its path
- **WHEN** a browser opens `/vnc/`
- **THEN** noVNC loads, its websocket connects through the proxy, and the desktop appears without a password

#### Scenario: Missing trailing slash
- **WHEN** a browser opens `/terminal`
- **THEN** it is redirected to `/terminal/`

### Requirement: Fallback port for apps without path support
A web app that does not work under a path prefix SHALL instead get its own port on the proxy. That port SHALL be listed in the container summary and on the dashboard card, and SHALL still pass through the proxy rather than expose the backend.

#### Scenario: App needs a fallback port
- **WHEN** an app's assets or API calls break under its path prefix and it is configured with a proxy port
- **THEN** the app works at `http://<host>:<port>/`, and its backend port stays unreachable from outside

### Requirement: MCP routes
The proxy SHALL route `/<service>/mcp` to the MCP proxy for every MCP server in the generated MCP proxy configuration, including the placeholders for disabled services. MCP requests SHALL still require the bearer token.

#### Scenario: Enabled MCP service
- **WHEN** a client sends an MCP request to `/blender/mcp` with `Authorization: Bearer <token>`
- **THEN** the request reaches the Blender MCP server and responses, including streamed ones, arrive unbuffered

#### Scenario: Missing token
- **WHEN** a client sends an MCP request to `/blender/mcp` without a token
- **THEN** the response is 401

#### Scenario: Disabled MCP service
- **WHEN** `ENABLE_COMFYUI=0` and a client connects to `/comfyui/mcp` with the token
- **THEN** it reaches the placeholder server that explains how to enable ComfyUI, as it does today

### Requirement: Routes follow the enabled services
Routes for optional web services (ComfyUI, OpenCode, web terminal, dashboard) SHALL exist only while the service is effectively enabled. A path without a route SHALL return 404 from the proxy.

#### Scenario: Disabled web service
- **WHEN** the container starts with `ENABLE_OPENCODE=0`
- **THEN** `/opencode/` returns 404

#### Scenario: Terminal off by default
- **WHEN** `ENABLE_TERMINAL` is unset or anything other than `1`
- **THEN** `/terminal/` returns 404

#### Scenario: Dashboard disabled
- **WHEN** `ENABLE_DASHBOARD=0`
- **THEN** `/` returns a short plain-text page that lists the available paths, instead of the dashboard

### Requirement: Backends unreachable from outside
Services behind the proxy SHALL NOT be reachable on their own ports through Tailscale or a compose-published port. Processes inside the container SHALL still reach them directly.

#### Scenario: Direct port through Tailscale
- **WHEN** a tailnet device connects to `<TS_HOSTNAME>:8090`, `:6080`, `:5900`, `:8188`, `:4097`, `:7681` or `:9090`
- **THEN** the connection is refused

#### Scenario: Internal clients
- **WHEN** OpenCode on the pod uses the MCP servers, or comfy-mcp talks to ComfyUI
- **THEN** they work as before

### Requirement: HTTPS through Tailscale
When Tailscale is up and the tailnet offers HTTPS certificates, the proxy SHALL serve all routes at `https://<pod name>.<tailnet>.ts.net` with a valid certificate. On HTTP, browser page loads SHALL be redirected to the same path on that name; all other HTTP requests SHALL be served without a redirect.

#### Scenario: HTTPS enabled in the tailnet
- **WHEN** the tailnet has MagicDNS and HTTPS certificates enabled
- **THEN** `https://<TS_HOSTNAME>.<tailnet>.ts.net/terminal/` loads with a certificate the browser trusts, and the container summary shows that URL

#### Scenario: HTTP stays available for clients
- **WHEN** HTTPS is active and the plugin, the `sandburg` command or a WebDAV client requests `http://<TS_HOSTNAME>/blender/mcp` or `/files/`
- **THEN** it is served over HTTP without a redirect

#### Scenario: Browser moves to HTTPS
- **WHEN** HTTPS is active and a browser opens `http://<TS_HOSTNAME>/comfyui/`
- **THEN** it is redirected (302) to `https://<TS_HOSTNAME>.<tailnet>.ts.net/comfyui/`

#### Scenario: HTTPS not available
- **WHEN** Tailscale is off, or the tailnet has no HTTPS certificates enabled
- **THEN** the proxy serves HTTP only, the log names the reason, and nothing listens on port 443

#### Scenario: Certificate refused
- **WHEN** the tailnet offers certificates but none can be obtained, e.g. because Let's Encrypt's rate limit is reached
- **THEN** the proxy serves HTTP only without redirecting browsers, the log shows the error, and no further certificate is requested until the next container start

#### Scenario: New certificate being issued
- **WHEN** no certificate is cached and issuing one takes longer than a few seconds
- **THEN** the proxy serves HTTP without a redirect meanwhile, and switches to HTTPS and the redirect once the certificate is there

### Requirement: Web interfaces without passwords
The web interfaces (dashboard, file server, desktop, ComfyUI, OpenCode, web terminal) SHALL NOT ask for a password: the tailnet is the login, or being on the same machine for a compose container, which publishes the proxy on `127.0.0.1` only. Only the MCP routes SHALL require the bearer token. OpenCode, which cannot run without a password, SHALL get a random one per start that only the proxy knows and sends along.

#### Scenario: Browser in the tailnet
- **WHEN** a tailnet browser opens `/comfyui/`, `/vnc/`, `/files/`, `/terminal/` or OpenCode's port
- **THEN** each loads without a login prompt

#### Scenario: MCP without the token
- **WHEN** a client calls `/blender/mcp` without the bearer token
- **THEN** the response is 401

### Requirement: Only the Sandburg's own host names
The proxy SHALL answer 403 to every request, on every route and port, whose host name is not the Sandburg's own: its tailnet name (also with a `-<n>` suffix and with the MagicDNS suffix), an IP address or `localhost`. This keeps a web page from reaching the password-free interfaces through DNS rebinding.

#### Scenario: Foreign host name
- **WHEN** a request arrives with `Host: evil.example.com` or `Host: sandburg.evil.com`
- **THEN** the response is 403, including on `/blender/mcp` and OpenCode's port

#### Scenario: Own names
- **WHEN** a request arrives with `Host: sandburg`, `sandburg-1`, `sandburg.<tailnet>.ts.net`, `100.64.0.12`, `127.0.0.1` or `localhost`
- **THEN** it is routed normally

### Requirement: Backend not ready
When a routed service is enabled but not listening, for example still starting or crashed, the proxy SHALL answer 502 for its routes and keep serving all other routes.

#### Scenario: ComfyUI still installing
- **WHEN** ComfyUI is enabled and its first-start setup is still running
- **THEN** `/comfyui/` returns 502, and `/files/` and the MCP routes work normally
