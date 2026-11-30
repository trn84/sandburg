#!/usr/bin/env bash
set -euo pipefail
LOG_TAG=novnc
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
wait_for_port 5900 120 "${BACKEND_ADDR}" || { log "x11vnc not reachable"; exit 1; }
# Behind the reverse proxy at /vnc/
exec websockify --web /usr/share/novnc "${BACKEND_ADDR}:6080" "${BACKEND_ADDR}:5900"
