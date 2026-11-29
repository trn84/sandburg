#!/usr/bin/env bash
set -euo pipefail
LOG_TAG=vnc
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
wait_for_x

# On WEB_ADDR without a password: only noVNC behind the gate connects to it
# (see common.sh).
exec x11vnc -display "${DISPLAY}" -rfbport 5900 -listen "${WEB_ADDR}" -forever -shared \
    -nopw -noxdamage -quiet
