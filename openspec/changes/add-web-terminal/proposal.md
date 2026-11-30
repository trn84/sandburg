# Proposal

> **Note (reverse proxy merge):** the web interfaces no longer have passwords and compose no longer has `PUBLISH_ADDR` (see `add-reverse-proxy/design.md`, D6). Statements below about `TERMINAL_PASSWORD`, `TERMINAL_USER`, `PUBLISH_ADDR` and listen addresses describe the state when this change was written.

## Why

Today the only ways into a Sandburg pod's shell are the RunPod web terminal (not available when no ports are exposed, which is the recommended setup), `docker compose exec`, or OpenCode's agent. Debugging a pod, inspecting files the MCP servers produced, or running a command by hand all need a plain terminal. A browser terminal behind the same tailnet boundary as the other web UIs closes that gap, and it should feel like the maintainer's own shell (zsh, oh-my-zsh, Powerlevel10k) so it is pleasant to use.

## What Changes

- Add an optional web terminal on port 7681, using [ttyd](https://github.com/tsl0922/ttyd). **Off by default**; `ENABLE_TERMINAL=1` turns it on.
- When enabled, `TERMINAL_PASSWORD` is mandatory. `TERMINAL_USER` is optional and defaults to `sandburg`. Without a valid password the terminal does not start, and the rest of the pod is unaffected.
- The terminal runs zsh with oh-my-zsh and the Powerlevel10k theme, configured from the maintainer's local `~/.zshrc` and `~/.p10k.zsh` after removing everything machine-specific.
- Add a "Terminal" card to the Mafl dashboard, shown only when the terminal is actually enabled.
- Publish port 7681 with `docker compose` like the other token-protected ports, and document the setting and its security implications (root shell in the container) in the README and `.env.example`.

## Capabilities

### New Capabilities
- `web-terminal`: opt-in browser terminal: enabling, mandatory credentials, authentication, network exposure, credential handling and its dashboard entry.
- `terminal-shell-environment`: what a terminal session looks and behaves like: zsh, oh-my-zsh, Powerlevel10k, plugins, start directory, fonts and encoding.

### Modified Capabilities
<!-- None. openspec/specs/ is empty; the dashboard (PR #1) has no spec yet, so its new card is specified under web-terminal. -->

## Impact

- **Code:** `Dockerfile`, `rootfs/opt/sandburg/supervisord.conf`, `rootfs/opt/sandburg/bin/entrypoint.sh`, new `rootfs/opt/sandburg/bin/start-terminal.sh`, new shell config under `rootfs/opt/sandburg/zsh/`, `rootfs/opt/sandburg/mafl/config.template.json`, `docker-compose.yml`, `.env.example`, `README.md`, `docs/self-hosting.md`.
- **Dependencies:** ttyd 1.7.7 (MIT, static binary), the `zsh` package, and pinned checkouts of oh-my-zsh, powerlevel10k and zsh-autosuggestions. The browser needs a Nerd Font (MesloLGS NF) on the viewer's machine.
- **Security:** adds a root shell reachable over HTTP basic auth. Same trust boundary as the MCP token (anyone with the token already has a shell), but a wider surface; see design.md.
- **Builds on** PR #1 (`feature/mafl-dashboard`); the dashboard card depends on it.
- **Out of scope:** session persistence (tmux), TLS, multi-user accounts, shipping the font, and any change to OpenCode.
