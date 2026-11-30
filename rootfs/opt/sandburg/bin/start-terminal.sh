#!/usr/bin/env bash
# Web terminal (ttyd): zsh in the browser, protected by HTTP basic auth.
set -euo pipefail
LOG_TAG=terminal
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
# The entrypoint validates the settings and turns ENABLE_TERMINAL off if they
# are invalid, so "on" here always means a usable password.
[ "${ENABLE_TERMINAL:-0}" = 1 ] || idle "Web terminal disabled (ENABLE_TERMINAL=1 turns it on)"

user="${TERMINAL_USER:-sandburg}"
pass="${TERMINAL_PASSWORD}"
# ttyd only takes the credential as an argument. At least keep the password out
# of the environment that ttyd and every shell it starts inherit.
unset TERMINAL_PASSWORD

mkdir -p "${WORKSPACE}/projects"
export ZDOTDIR=/opt/sandburg/zsh GITSTATUS_CACHE_DIR=/opt/gitstatus SHELL=/usr/bin/zsh

# -W: writable (ttyd is read-only by default), -O: refuse cross-origin
# WebSockets, -m: at most 5 sessions at once. Listens on the backend address
# and is reached through the reverse proxy at /terminal/ (--base-path).
# --debug 3 (errors and warnings): at the default level ttyd logs the
# credential base64-encoded, i.e. readable, at startup.
log "Starting on ${BACKEND_ADDR}:7681 for user ${user}"
exec /usr/local/bin/ttyd \
    --debug 3 \
    --writable \
    --check-origin \
    --max-clients 5 \
    --interface "${BACKEND_ADDR}" \
    --port 7681 \
    --base-path /terminal \
    --cwd "${WORKSPACE}/projects" \
    --credential "${user}:${pass}" \
    --client-option "fontFamily=MesloLGS NF, monospace" \
    --client-option fontSize=14 \
    /usr/bin/zsh
