#!/usr/bin/env bash
set -euo pipefail
LOG_TAG=novnc
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
wait_for_port 5900 120 "${WEB_LOCAL}" || { log "x11vnc not reachable"; exit 1; }
exec websockify --web /usr/share/novnc "${WEB_ADDR}:6080" "${WEB_LOCAL}:5900"
