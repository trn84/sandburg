#!/usr/bin/env bash
set -euo pipefail
LOG_TAG=tailscale
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
[ -n "${TS_AUTHKEY:-}" ] || idle "TS_AUTHKEY not set – Tailscale stays off"

sock=/var/run/tailscale/tailscaled.sock
mkdir -p /var/run/tailscale

# The state lives in memory only: the node is always ephemeral, and tailscaled
# logs out when the container stops, so the pod disappears from the tailnet at
# once instead of 30–60 minutes later. The name (TS_HOSTNAME) stays the same.

# --statedir only holds files such as the HTTPS certificate for the pod's
# .ts.net name (the node state stays in memory). On the volume, a restarted pod
# reuses the certificate instead of requesting a new one each time, which would
# soon hit Let's Encrypt's limit of 5 identical certificates per week.
statedir="${WORKSPACE}/.sandburg/tailscale"
mkdir -p "${statedir}"
chmod 700 "${statedir}"

# Userspace networking: needs no /dev/net/tun (RunPod and similar clouds usually
# don't have it). Incoming tailnet connections are forwarded to 127.0.0.1:<port>;
# the services behind the reverse proxy listen on 127.0.0.2 and are not.
tailscaled --tun=userspace-networking --state=mem: --statedir="${statedir}" --socket="${sock}" &
ts_pid=$!

# On stop: log out first (removes the ephemeral node at once), then stop
# tailscaled. Logged to the volume, since the container log is gone afterwards.
shutdown_log="${WORKSPACE}/.sandburg/shutdown.log"
note() {
    log "$*"
    mkdir -p "$(dirname "${shutdown_log}")"
    printf '%s %s\n' "$(date -Is)" "$*" >> "${shutdown_log}"
}
leave() {
    note "Stop received, leaving the tailnet"
    if timeout 5 tailscale --socket="${sock}" logout; then
        note "Logged out of the tailnet"
    else
        note "WARNING: logout failed – the node disappears only after 30–60 minutes"
    fi
    kill -TERM "${ts_pid}" 2> /dev/null || true
    wait "${ts_pid}" || true
    note "tailscaled stopped"
    exit 0
}
trap leave TERM INT

for _ in $(seq 1 30); do
    [ -S "${sock}" ] && break
    sleep 1
done

tailscale --socket="${sock}" up \
    --auth-key="${TS_AUTHKEY}" \
    --hostname="${TS_HOSTNAME:-sandburg}" \
    --accept-dns=false

log "In the tailnet as ${TS_HOSTNAME:-sandburg} ($(tailscale --socket="${sock}" ip -4 2> /dev/null | head -n1))"
wait "${ts_pid}"
