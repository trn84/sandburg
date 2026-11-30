# Tasks

Work happens on a new branch `feature/web-terminal` based on `feature/mafl-dashboard` (design D9). Checks marked "image" need a built x86_64 image (GitHub Actions workflow dispatch on the branch, or a Linux x86_64 machine; an Apple-silicon Mac cannot build it natively).

## 1. Shell configuration files

- [x] 1.1 Create the branch from `feature/mafl-dashboard`; verify `git log --oneline -1` shows the dashboard commits as base
- [x] 1.2 Add `rootfs/opt/sandburg/zsh/.p10k.zsh` as an unchanged copy of the maintainer's file; verify with `diff ~/.p10k.zsh rootfs/opt/sandburg/zsh/.p10k.zsh` (no output)
- [x] 1.3 Add `rootfs/opt/sandburg/zsh/.zshrc` with only: instant-prompt block, `ZSH` under `/opt/ohmyzsh`, `ZSH_THEME="powerlevel10k/powerlevel10k"`, plugins `git docker zsh-autosuggestions`, `zstyle ':omz:update' mode disabled`, sourcing of `.p10k.zsh` from `ZDOTDIR`, alias `cc="clear"`; verify with `zsh -n` on the file
- [x] 1.4 Verify the shipped files are free of local specifics: in non-comment lines no `/Users/`, user name or local tools (`herdr`, `claude`, bun, rustup, lmstudio, hermes, envman, homebrew); no `alias`/`function` definitions for kubectl, oc, gcloud, skaffold, terraform, herdr, claude or bd; no key, token, secret or password assignments. (A plain grep for `kubectl` or `password` also hits Powerlevel10k's own template text, which is expected.)

## 2. Image: ttyd, zsh and the shell stack

- [x] 2.1 Add `ARG`s for the ttyd version and SHA-256 and for the three pinned commits (oh-my-zsh `c0140703a53eb0d22be44f7bac318d0baacc927c`, powerlevel10k `604f19a9eaa18e76db2e60b8d446d5f879065f90`, zsh-autosuggestions `85919cd1ffa7d2d5412f6d3fe437ebdbeeec4fc5`); full SHAs must be re-read from the local checkouts before use. Verify the file still parses with a build that stops after the stage
- [ ] 2.2 Add `zsh` to the base `apt-get install` list and install ttyd to `/usr/local/bin/ttyd` with `sha256sum -c`; verify in the image: `ttyd --version` prints 1.7.7 and a deliberately wrong hash fails the build
- [ ] 2.3 Install oh-my-zsh, powerlevel10k and zsh-autosuggestions at the pinned commits into `/opt/ohmyzsh` (`custom/themes`, `custom/plugins`); verify in the image: `ls /opt/ohmyzsh/custom/themes/powerlevel10k/powerlevel10k.zsh-theme`
- [ ] 2.4 Prefetch Powerlevel10k's `gitstatusd` during the build into a fixed `GITSTATUS_CACHE_DIR`; verify in the image: with the network disabled, the prompt in a git repository shows branch and status
- [ ] 2.5 Add `ENV ENABLE_TERMINAL=0` and `EXPOSE 7681`; verify `docker inspect` shows both. Keep the known-variable list in sync (task 3.3)

## 3. Start script, supervisord and entrypoint validation

- [ ] 3.1 Add `rootfs/opt/sandburg/bin/start-terminal.sh` (pattern of `start-files.sh`): `idle` when `ENABLE_TERMINAL` is off; read `TERMINAL_USER` (default `sandburg`) and `TERMINAL_PASSWORD` into locals, `unset TERMINAL_PASSWORD`, set `ZDOTDIR` and `GITSTATUS_CACHE_DIR`, then `exec ttyd -W -O -m 5 -i "$BIND_ADDR" -p 7681 -w /workspace/projects -c "$user:$pass" -t fontFamily='MesloLGS NF, monospace' -t fontSize=14 zsh`; verify `bash -n` and, in the image, that `ss -ltn` shows 7681 on `BIND_ADDR` (confirms the `-i` assumption from the design)
- [ ] 3.2 Add `[program:terminal]` to `supervisord.conf` with its own log `/var/log/sandburg/terminal.log`; verify `supervisorctl status terminal` shows RUNNING when enabled and does not restart-loop when off
- [x] 3.3 In `entrypoint.sh`: add `ENABLE_TERMINAL` to the known-variable list; when `ENABLE_TERMINAL` is on, validate the password (at least 12 characters) and user name (no colon), log an ERROR naming the variable and set `ENABLE_TERMINAL=0` when invalid; add a startup-summary line with the terminal URL when it is on. Verify with a small harness that extracts the block and runs it for: unset, `1` without password, `1` with 11 characters, `1` with a colon in the user, `1` with valid values (expected: off, off, off, off, on)
- [ ] 3.4 Verify in the image the security scenarios from the specs: `curl -i http://127.0.0.1:7681/` returns 401; wrong password returns 401; correct credentials return 200; a WebSocket upgrade with a foreign `Origin` is refused; inside a session `env | grep -c TERMINAL_PASSWORD` is 0; `grep -r "$TERMINAL_PASSWORD" /var/log/sandburg` finds nothing; with `ENABLE_TERMINAL=1` and no password the other services (`sandburg-status`) still run

## 4. Dashboard card

- [x] 4.1 Add a Terminal card to `rootfs/opt/sandburg/mafl/config.template.json` in "Web interfaces": `"flag": "ENABLE_TERMINAL"`, title "Terminal", icon `mdi:console`, link `http://${TS_HOSTNAME}:7681`; verify the icon name exists via `https://api.iconify.design/mdi.json?icons=console` and `jq` still parses the template
- [x] 4.2 Verify with the existing generation harness (extract the dashboard block from `entrypoint.sh`, as done for the dashboard change) that the card appears for a valid enabled configuration and is absent for unset, `0` and enabled-but-invalid configurations, and that a local Mafl build still loads the generated file

## 5. Compose, environment and documentation

- [x] 5.1 `docker-compose.yml`: publish `"${PUBLISH_ADDR:-127.0.0.1}:7681:7681"` next to the other token-protected ports and extend the header comment; verify `docker compose config` shows `127.0.0.1:7681` by default and the given address when `PUBLISH_ADDR` is set
- [x] 5.2 `.env.example`: add `ENABLE_TERMINAL=0`, an empty `TERMINAL_PASSWORD=` with the 12-character rule, and `# TERMINAL_USER=sandburg`; verify the file still loads with `docker compose config` and that `TERMINAL_PASSWORD` is not given a default value
- [x] 5.3 `README.md`: add the terminal to the interfaces list and the environment variable table, and extend the Security section (root shell, password protects the entrance not the secrets, plain HTTP outside the tailnet, MesloLGS NF font on the viewer's machine, shells end with the browser tab); verify every command and variable named in the text against the files
- [x] 5.4 `docs/self-hosting.md`: add port 7681 to the SSH tunnel examples and mention it next to the `PUBLISH_ADDR` text; verify the examples are consistent with `docker-compose.yml`

## 6. Integration check on a built image

- [ ] 6.1 Build the image (workflow dispatch on `feature/web-terminal`) and start it with `ENABLE_TERMINAL=1`, `TERMINAL_PASSWORD` and `TERMINAL_USER=alice`; verify login works only for `alice`, `http://localhost:8080` (dashboard) shows the Terminal card and it opens the terminal
- [ ] 6.2 In a browser with MesloLGS NF installed, verify the prompt matches the local one (two lines, rainbow segments, icons), the session starts in `/workspace/projects`, `echo $TERM` is `xterm-256color`, `alias gst` is defined and autosuggestions work; without the font, verify the terminal still works
- [ ] 6.3 Verify the default image (no variables) has nothing on 7681 and no Terminal card, and that `ENABLE_TERMINAL=1` without a password logs the ERROR, leaves port 7681 closed and shows no card

## Workflow follow-up

- Open the PR against `feature/mafl-dashboard` (retarget to `main` after PR #1 merges).
- Archive the change after the PR is merged and the integration checks above pass.
