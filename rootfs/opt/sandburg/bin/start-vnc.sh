#!/usr/bin/env bash
set -euo pipefail
LOG_TAG=vnc
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
wait_for_x

# With Tailscale: on 127.0.0.2 without a password, out of the tailnet's reach;
# only noVNC behind the gate connects to it (see gated() in common.sh).
if gated; then
    exec x11vnc -display "${DISPLAY}" -rfbport 5900 -listen "${WEB_LOCAL}" -forever -shared \
        -nopw -noxdamage -quiet
fi

pw_file="${WORKSPACE}/.vnc-password"
if [ -z "${VNC_PASSWORD:-}" ]; then
    if [ -s "${pw_file}" ]; then
        VNC_PASSWORD="$(< "${pw_file}")"
    else
        VNC_PASSWORD="$(openssl rand -hex 4)"
        (umask 077 && printf '%s' "${VNC_PASSWORD}" > "${pw_file}")
        log "Generated VNC password: ${pw_file}"
    fi
fi
mkdir -p /root/.vnc
x11vnc -storepasswd "${VNC_PASSWORD}" /root/.vnc/passwd > /dev/null

# -localhost: local only; noVNC forwards to it
exec x11vnc -display "${DISPLAY}" -rfbport 5900 -localhost -forever -shared \
    -rfbauth /root/.vnc/passwd -noxdamage -quiet
