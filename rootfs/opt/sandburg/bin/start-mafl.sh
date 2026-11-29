#!/usr/bin/env bash
# Mafl dashboard: landing page for all services, on port 80.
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

# Behind the gate with Tailscale, else on BIND_ADDR (see WEB_ADDR in common.sh)
cd /opt/mafl
export HOST="${WEB_ADDR}" PORT=80
exec node server/index.mjs
