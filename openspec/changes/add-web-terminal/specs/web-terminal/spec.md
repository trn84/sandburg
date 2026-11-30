## ADDED Requirements

### Requirement: Web terminal is opt-in
The pod SHALL NOT offer a web terminal unless `ENABLE_TERMINAL` is set to `1`. The default SHALL be off, and no terminal port SHALL be open in that case.

#### Scenario: Default configuration
- **WHEN** the container starts without `ENABLE_TERMINAL`
- **THEN** nothing listens on port 7681 and the dashboard shows no Terminal card

#### Scenario: Enabled with valid credentials
- **WHEN** the container starts with `ENABLE_TERMINAL=1` and a valid `TERMINAL_PASSWORD`
- **THEN** the terminal listens on port 7681

### Requirement: Password is mandatory
When `ENABLE_TERMINAL=1`, the pod SHALL require `TERMINAL_PASSWORD` of at least 12 characters and SHALL NOT provide a default. The terminal SHALL start only with a valid password.

#### Scenario: Password missing
- **WHEN** the container starts with `ENABLE_TERMINAL=1` and no `TERMINAL_PASSWORD`
- **THEN** the terminal does not start, an error naming `TERMINAL_PASSWORD` is logged, and nothing listens on port 7681

#### Scenario: Password too short
- **WHEN** `TERMINAL_PASSWORD` has fewer than 12 characters
- **THEN** the terminal does not start and the log says the password is too short

#### Scenario: Other services unaffected
- **WHEN** the terminal does not start because of its configuration
- **THEN** all other enabled services start and work normally

### Requirement: Terminal user name
The terminal SHALL accept the user name from `TERMINAL_USER` and SHALL default to `sandburg`. A user name containing a colon SHALL be rejected as invalid configuration.

#### Scenario: Default user name
- **WHEN** `TERMINAL_USER` is unset
- **THEN** logging in works with the user name `sandburg` and the configured password

#### Scenario: Custom user name
- **WHEN** `TERMINAL_USER=alice`
- **THEN** only `alice` with the configured password is accepted and `sandburg` is refused

#### Scenario: Invalid user name
- **WHEN** `TERMINAL_USER` contains a colon
- **THEN** the terminal does not start and an error is logged

### Requirement: Every request is authenticated
The terminal SHALL require HTTP basic authentication for all requests, and no shell SHALL be started for a client that has not authenticated.

#### Scenario: No credentials
- **WHEN** a client requests the terminal page or its WebSocket without credentials
- **THEN** the response is `401` and no shell process is started

#### Scenario: Wrong password
- **WHEN** a client sends the right user name and a wrong password
- **THEN** the response is `401`

#### Scenario: Correct credentials
- **WHEN** a client sends the configured credentials
- **THEN** it receives an interactive, writable shell

### Requirement: Cross-origin connections are refused
The terminal SHALL refuse WebSocket connections whose origin differs from the host being served, so a web page on another site cannot drive an authenticated session.

#### Scenario: Foreign origin
- **WHEN** a WebSocket upgrade arrives with an `Origin` that does not match the request host
- **THEN** the connection is refused

### Requirement: Same listen address as other protected services
The terminal SHALL listen on the address given by `BIND_ADDR`, like the MCP proxy and the file server, and not on `UI_BIND_ADDR`. With `docker compose` it SHALL be published on `PUBLISH_ADDR`.

#### Scenario: Default addresses
- **WHEN** `BIND_ADDR` is `127.0.0.1`
- **THEN** the terminal is not reachable from outside the container except through Tailscale

#### Scenario: Compose publishing
- **WHEN** the pod runs with `docker compose` and `PUBLISH_ADDR` is unset
- **THEN** port 7681 is published on `127.0.0.1` only

### Requirement: Password stays out of sessions and logs
The terminal password SHALL NOT be present in the environment of terminal sessions and SHALL NOT be written to any log.

#### Scenario: Session environment
- **WHEN** a user lists the environment inside a terminal session
- **THEN** `TERMINAL_PASSWORD` is not among the variables

#### Scenario: Log output
- **WHEN** the terminal starts, fails or serves requests
- **THEN** the password does not appear in `/var/log/sandburg/terminal.log` or the container log

### Requirement: Dashboard entry only when enabled
The dashboard SHALL show a "Terminal" card that links to the terminal if and only if the terminal is effectively enabled, meaning `ENABLE_TERMINAL=1` and a valid configuration.

#### Scenario: Enabled
- **WHEN** the terminal is enabled and starts
- **THEN** the dashboard lists a Terminal card linking to `http://<hostname>:7681`

#### Scenario: Disabled
- **WHEN** `ENABLE_TERMINAL` is unset or `0`
- **THEN** the dashboard has no Terminal card

#### Scenario: Enabled but misconfigured
- **WHEN** `ENABLE_TERMINAL=1` but the password is missing or too short
- **THEN** the dashboard has no Terminal card
