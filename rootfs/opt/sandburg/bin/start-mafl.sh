#!/usr/bin/env bash
# Mafl dashboard: landing page for all services, on port 80.
set -euo pipefail
LOG_TAG=mafl
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
enabled ENABLE_DASHBOARD || idle "Dashboard disabled (ENABLE_DASHBOARD=0)"

# Mafl reads ./data/config.yml relative to its working directory. The entrypoint
# generates the config from the enabled services.
[ -s /run/sandburg/mafl-config.yml ] || { log "config /run/sandburg/mafl-config.yml missing"; exit 1; }
ln -sf /run/sandburg/mafl-config.yml /opt/mafl/data/config.yml

# Only protected by the tailnet like the other web UIs, so it follows UI_BIND_ADDR
cd /opt/mafl
export HOST="${UI_BIND_ADDR:-127.0.0.1}" PORT=80
exec node server/index.mjs
