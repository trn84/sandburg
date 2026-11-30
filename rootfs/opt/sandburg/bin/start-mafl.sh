#!/usr/bin/env bash
# Mafl dashboard: landing page for all services, behind the reverse proxy at /.
set -euo pipefail
LOG_TAG=mafl
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
enabled ENABLE_DASHBOARD || idle "Dashboard disabled (ENABLE_DASHBOARD=0)"

# Mafl reads /opt/mafl/data/config.yml (the path is fixed when Mafl is built,
# see the Dockerfile). The entrypoint generates the config from the enabled
# services.
[ -s /run/sandburg/mafl-config.yml ] || { log "config /run/sandburg/mafl-config.yml missing"; exit 1; }
ln -sf /run/sandburg/mafl-config.yml /opt/mafl/data/config.yml

# Port 3000 on the backend address; Caddy owns port 80
cd /opt/mafl
export HOST="${BACKEND_ADDR}" PORT=3000
exec node server/index.mjs
