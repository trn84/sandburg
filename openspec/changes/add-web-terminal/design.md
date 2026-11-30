# Design

> **Note (reverse proxy merge):** the web interfaces no longer have passwords and compose no longer has `PUBLISH_ADDR` (see `add-reverse-proxy/design.md`, D6). Statements below about `TERMINAL_PASSWORD`, `TERMINAL_USER`, `PUBLISH_ADDR` and listen addresses describe the state when this change was written.

## Context

See proposal.md for motivation. Current state that shapes the approach:

- Single-purpose services follow one pattern: a binary installed in the `Dockerfile`, a `bin/start-<name>.sh` that sources `common.sh` and calls `idle` when disabled, a `[program:<name>]` in `supervisord.conf`, and an `ENABLE_*` flag. The file server (dufs) is the closest model.
- Token-protected services listen on `BIND_ADDR`, UIs without their own auth on `UI_BIND_ADDR`. `docker compose` publishes the former on `PUBLISH_ADDR`.
- Tailscale runs in userspace mode and forwards tailnet connections to `127.0.0.1:<port>` with the tailnet name as `Host`.
- Everything runs as root with `HOME=/root`; the container environment (token, `TS_AUTHKEY`, API keys) is inherited by every child process.
- PR #1 added the Mafl dashboard. Its config template carries an `ENABLE_*` flag per card and the entrypoint drops cards whose flag is off.
- Observed on the maintainer's machine: `~/.zshrc` (169 lines) is mostly Mac-specific (iTerm/herdr launcher, Homebrew/bun/rust/lmstudio PATHs, `claude` wrapper, aliases for kubectl, herdr, beads). Reusable: `ZSH_THEME`, the plugin list, `cc`. `~/.p10k.zsh` (96 KB, wizard-generated: nerdfont-complete, rainbow, two lines) contains no host names, paths or credentials, only URLs in comments. oh-my-zsh, powerlevel10k and zsh-autosuggestions are plain git checkouts (commits `c0140703`, `604f19a9`, `85919cd1`). iTerm uses the font `MesloLGS NF`.

## Goals / Non-Goals

**Goals:**
- A terminal that cannot be reached, and cannot spawn a shell, without the password.
- A misconfigured terminal never takes down the pod and never runs unauthenticated.
- A session that looks like the maintainer's local zsh, with no first-run questions and no network access needed.

**Non-Goals:**
- Session persistence across browser reloads (each connection is a new shell; tmux is a possible follow-up).
- TLS, multi-user accounts, per-user Linux users, or privilege separation inside the container.
- Shipping the Nerd Font to the browser.
- Reproducing the maintainer's whole `.zshrc` (PATH tweaks, wrappers, aliases for tools not in the image).

## Decisions

**D1: ttyd, not adaptive-scale/webshell or Tailscale SSH alone.**
ttyd is MIT, widely used, a single static binary (`ttyd.x86_64`, 1.7.7) with built-in basic auth, a PTY and xterm.js. webshell has no authentication, no license and is mostly a REST command runner. Tailscale SSH (`TS_EXTRA_ARGS=--ssh`) already works without code but needs an SSH client and ACLs; it stays an alternative, not a replacement. The binary is verified against a pinned SHA-256 (`8a217c96…4f55`, from the release's `SHA256SUMS`) because it is a root shell; dufs is not checked this way today, so this is stricter than the existing pattern on purpose.

**D2: Enable semantics are decided once, in the entrypoint.**
`entrypoint.sh` validates the terminal configuration (`ENABLE_TERMINAL` on, password at least 12 characters, no colon in the user name). If it is invalid it logs an ERROR and sets `ENABLE_TERMINAL=0` in its own environment. Everything downstream (start script, dashboard generation, startup summary) then sees "off" and needs no validation of its own. Alternative considered: exiting the entrypoint like the token check does. Rejected: an optional convenience feature should not make the whole pod crash-loop on RunPod, and the unauthenticated case is already impossible because the service does not start.

**D3: Auth and exposure.**
`ttyd -W -c "$user:$password" -i "$BIND_ADDR" -p 7681 -O -m 5 -w /workspace/projects -t …`. `-W` is required because ttyd is read-only by default. `-O` refuses cross-origin WebSockets; with Tailscale the `Host` is `sandburg:7681` and the `Origin` matches, so it does not get in the way. `-m 5` bounds concurrent shells. `TERMINAL_USER` is only the HTTP login name; sessions still run as root.

**D4: Password handling.**
ttyd only accepts credentials as an argument, so the password is visible in the process list inside the container. That is accepted: anyone who can read it already has a root shell and the token. The start script reads `TERMINAL_PASSWORD` into a local variable, unsets it, and then execs ttyd, so neither ttyd nor the shells it spawns carry it in their environment. It is never echoed or logged. Found during implementation: at its default log level ttyd prints the credential base64-encoded (that is, readable) in its startup configuration dump. ttyd therefore runs with `--debug 3` (errors and warnings only), and the start script writes its own start line without the password.

**D5: Shell configuration lives outside `/root`, via `ZDOTDIR`.**
Files are shipped as `rootfs/opt/sandburg/zsh/.zshrc` and `.p10k.zsh`; the start script sets `ZDOTDIR` so no dotfiles are written into the home directory and a user's own `~/.zshrc` on the volume is not touched. The `.zshrc` is a trimmed copy of the local one: instant-prompt block, `ZSH_THEME`, plugins `git docker zsh-autosuggestions`, `source p10k`, alias `cc`, and `zstyle ':omz:update' mode disabled`, plus `ZSH_COMPDUMP` in `~/.cache`. A one-line `.zshenv` sets `skip_global_compinit=1`, because Ubuntu's `/etc/zsh/zshrc` otherwise runs a second `compinit` and writes `.zcompdump` into `ZDOTDIR`. `.p10k.zsh` is copied unchanged (it has no private data, and its header credits the p10k wizard). oh-my-zsh, powerlevel10k and zsh-autosuggestions are installed at build time from the pinned commits into `/opt/ohmyzsh` with `ZSH_CUSTOM` under it, using the same `git fetch --depth 1 <sha>` approach as the Mafl stage.

**D6: No network at session start.**
oh-my-zsh update checks are disabled (the shallow checkout has no history to update anyway). Powerlevel10k downloads its `gitstatusd` helper on first use; the build runs its installer so the binary is already in `GITSTATUS_CACHE_DIR`. If that prefetch fails to work offline, the fallback is a slower prompt, not an error, but a task verifies it.

**D7: Fonts stay on the viewer's side.**
ttyd gets `-t fontFamily='MesloLGS NF, monospace' -t fontSize=14` (the maintainer's iTerm font and size). A browser can use a locally installed font by family name. Shipping the font would mean serving files through a custom index page and a license review; deferred.

**D8: Dashboard card through the existing flag mechanism.**
One card in `config.template.json` with `"flag": "ENABLE_TERMINAL"`, icon `mdi:console`, link `http://${TS_HOSTNAME}:7681`. Because of D2 the flag already reflects a valid configuration, so the generation code does not change.

**D9: Delivery as a stacked PR.**
The card and the template only exist on `feature/mafl-dashboard` (PR #1). Implementation happens on a new branch based on it, and its PR targets that branch until #1 merges.

## Risks / Trade-offs

- **Root shell over HTTP basic auth** → Opt-in and off by default, 12-character minimum, `-O` origin check, document the implications in README Security. Plain HTTP is only safe inside the tailnet (WireGuard) or on loopback; on a `PUBLISH_ADDR` intranet setup the password is sent unencrypted, as the token already is for the file server.
- **A separate password is not privilege separation** → The shell is root and can read `/workspace/.sandburg-token` and `/proc/1/environ`, so the terminal password protects the entrance, not the secrets. Say so in the README, as it already does for OpenCode.
- **`-i` with an IP address** → Resolved: in a test container ttyd 1.7.7 binds `127.0.0.1:7681` when given `--interface 127.0.0.1` (`ss -ltn`). Recheck on the x86_64 image.
- **ttyd's last release is from March 2024** → The project is mature and pinned by checksum; no ongoing updates are assumed.
- **Missing font in the browser** → Placeholder glyphs only; documented, with the font name and where to get it.
- **Image size and build time** → zsh plus three shallow clones add on the order of tens of MB. Acceptable against an 11 GB image.
- **Shells die with the browser tab** → Known limitation; long jobs should use `nohup` or a future tmux integration.
- **Pinned shell components age** → Bump the three commit ARGs deliberately, like the other versions.

## Migration Plan

1. Branch `feature/web-terminal` from `feature/mafl-dashboard`; PR against it, retarget to `main` after #1 merges.
2. No data migration. Default is off, so existing pods behave as before; enabling needs `ENABLE_TERMINAL=1` and `TERMINAL_PASSWORD` on the pod.
3. Rollback: unset `ENABLE_TERMINAL` (instant), or revert the PR. The image keeps working without the terminal.

## Open Questions

- Should `sandburg status` (plugin command) report the terminal? Not needed for this change; can be added later without touching the specs.
