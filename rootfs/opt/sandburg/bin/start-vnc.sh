#!/usr/bin/env bash
set -euo pipefail
LOG_TAG=vnc
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
wait_for_x

# On the backend address without a password, so Tailscale doesn't forward it:
# only noVNC behind the reverse proxy connects to it (see common.sh).
exec x11vnc -display "${DISPLAY}" -rfbport 5900 -listen "${BACKEND_ADDR}" -forever -shared \
    -nopw -noxdamage -quiet
