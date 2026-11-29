#!/usr/bin/env bash
# Web terminal (ttyd): zsh in the browser, without a password behind the gate
# (see common.sh).
set -euo pipefail
LOG_TAG=terminal
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
# Only exactly "1" turns it on (see entrypoint.sh)
[ "${ENABLE_TERMINAL:-0}" = 1 ] || idle "Web terminal disabled (ENABLE_TERMINAL=1 turns it on)"

mkdir -p "${WORKSPACE}/projects"
export ZDOTDIR=/opt/sandburg/zsh GITSTATUS_CACHE_DIR=/opt/gitstatus SHELL=/usr/bin/zsh

# -W: writable (ttyd is read-only by default), -O: refuse cross-origin
# WebSockets, -m: at most 5 sessions at once.
log "Starting on ${WEB_ADDR}:7681"
exec /usr/local/bin/ttyd \
    --debug 3 \
    --writable \
    --check-origin \
    --max-clients 5 \
    --interface "${WEB_ADDR}" \
    --port 7681 \
    --cwd "${WORKSPACE}/projects" \
    --client-option "fontFamily=MesloLGS NF, monospace" \
    --client-option fontSize=14 \
    /usr/bin/zsh
