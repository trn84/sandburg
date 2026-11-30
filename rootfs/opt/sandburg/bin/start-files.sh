#!/usr/bin/env bash
# File server (dufs) for /workspace/projects: browser, curl and WebDAV.
set -euo pipefail
LOG_TAG=files
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh

root="${WORKSPACE}/projects"
mkdir -p "${root}"

# Behind the reverse proxy without a password (see common.sh): anonymous may
# do everything. User "sandburg" with the token stays valid, because the
# plugin's sandburg command always sends it; a wrong token is rejected. Via the
# environment instead of an argument so the token doesn't show up in the
# process list.
export DUFS_AUTH="sandburg:${SANDBURG_TOKEN}@/:rw|@/:rw"

# Behind the reverse proxy at /files/; the prefix keeps the links in its HTML
# listing and the WebDAV hrefs under that path.
exec /usr/local/bin/dufs "${root}" \
    --bind "${BACKEND_ADDR}" \
    --port 8090 \
    --path-prefix /files \
    --allow-all \
    --hidden '.*'
