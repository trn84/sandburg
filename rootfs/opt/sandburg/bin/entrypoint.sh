#!/usr/bin/env bash
# Container entrypoint: prepares /workspace, generates the token and proxy config,
# then hands over to supervisord.
set -euo pipefail
LOG_TAG=entrypoint
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh

projects="${WORKSPACE}/projects"
mkdir -p /var/log/sandburg /run/sandburg "${WORKSPACE}/.sandburg"
for d in blender freecad kicad build123d inkscape openmodelica ngspice browser audio; do
    mkdir -p "${projects}/${d}"
done

# --- Catch typos in variable names -------------------------------------------
# A misspelled name such as SANDBURG_TOKN is otherwise silently ignored and the
# container falls back to its defaults, e.g. a generated token.
known_vars=" SANDBURG_TOKEN SANDBURG_PROJECTS TS_AUTHKEY TS_HOSTNAME
    ENABLE_BLENDER ENABLE_FREECAD ENABLE_KICAD ENABLE_BUILD123D ENABLE_INKSCAPE ENABLE_BROWSER
    ENABLE_OPENMODELICA ENABLE_NGSPICE ENABLE_COMFYUI ENABLE_VOICE ENABLE_OPENCODE ENABLE_DASHBOARD ENABLE_TERMINAL "
known_vars="${known_vars//$'\n'/ }"
while IFS= read -r name; do
    case "${known_vars}" in *" ${name} "*) continue ;; esac
    case "${name}" in TS_DEBUG_*) continue ;; esac # Tailscale's own debug switches
    log "WARNING: environment variable ${name} is not used by Sandburg – typo?"
done < <(compgen -e | grep -iE '^(SANDBURG|TS|ENABLE|VOICE)_|SANDB' | grep -viE 'SANDBOX' || true)

# --- Token (MCP proxy and file server) ---------------------------------------
token_file="${WORKSPACE}/.sandburg-token"
if [ -z "${SANDBURG_TOKEN:-}" ]; then
    if [ -s "${token_file}" ]; then
        SANDBURG_TOKEN="$(< "${token_file}")"
        log "SANDBURG_TOKEN not set – using the token from ${token_file}"
    else
        SANDBURG_TOKEN="$(openssl rand -hex 24)"
        (umask 077 && printf '%s' "${SANDBURG_TOKEN}" > "${token_file}")
        log "Generated a new token and saved it to ${token_file}"
    fi
fi
# The token also ends up in the file server's access rule (user:pass@/path),
# so characters with a special meaning there are not allowed.
if [[ ! "${SANDBURG_TOKEN}" =~ ^[A-Za-z0-9._~-]{16,}$ ]]; then
    log "ERROR: SANDBURG_TOKEN must be at least 16 characters long and may only contain A-Z, a-z, 0-9 and . _ ~ -"
    exit 1
fi
export SANDBURG_TOKEN

# --- Web terminal: on only with valid settings -------------------------------
# Decided once here: with invalid settings the terminal is switched off for
# everything that follows (start script, dashboard, summary) instead of failing
# the whole pod. Only exactly "1" turns it on, because enabled() treats unset
# as on and the terminal must default to off. The password is never logged.
# With Tailscale the terminal is behind the gate and needs no password.
if [ "${ENABLE_TERMINAL:-0}" = 1 ]; then
    if gated; then
        if [ -n "${TERMINAL_PASSWORD:-}" ]; then
            log "TERMINAL_PASSWORD is not used with Tailscale: the tailnet is the login"
        fi
    elif [ -z "${TERMINAL_PASSWORD:-}" ]; then
        log "ERROR: ENABLE_TERMINAL=1 but TERMINAL_PASSWORD is not set – web terminal stays off"
        ENABLE_TERMINAL=0
    elif [ "${#TERMINAL_PASSWORD}" -lt 12 ]; then
        log "ERROR: TERMINAL_PASSWORD is too short (at least 12 characters) – web terminal stays off"
        ENABLE_TERMINAL=0
    elif [[ "${TERMINAL_USER:-sandburg}" == *:* ]]; then
        log "ERROR: TERMINAL_USER must not contain ':' – web terminal stays off"
        ENABLE_TERMINAL=0
    fi
else
    ENABLE_TERMINAL=0
fi
export ENABLE_TERMINAL

# --- ComfyUI -----------------------------------------------------------------
# Inputs and outputs live under projects/comfyui so the file server serves
# them. Models and user data stay under /workspace/comfyui.
if enabled ENABLE_COMFYUI; then
    comfy_dir=/opt/ComfyUI
    declare -A targets=(
        [input]="${projects}/comfyui/input"
        [output]="${projects}/comfyui/output"
        [models]="${WORKSPACE}/comfyui/models"
        [user]="${WORKSPACE}/comfyui/user"
    )
    for d in "${!targets[@]}"; do
        target="${targets[$d]}"
        mkdir -p "${target}"
        if [ -L "${comfy_dir}/${d}" ]; then
            continue
        fi
        if [ -d "${comfy_dir}/${d}" ]; then
            # Keep the bundled structure (e.g. models/checkpoints), don't overwrite anything
            cp -a -n "${comfy_dir}/${d}/." "${target}/" 2> /dev/null || true
            rm -rf "${comfy_dir:?}/${d}"
        fi
        ln -s "${target}" "${comfy_dir}/${d}"
    done
    # Ready-made workflows for run_workflow, overwritten on every start so
    # they match the downloaded models
    mkdir -p "${projects}/comfyui/workflows"
    cp /opt/sandburg/comfyui/workflows/*.json "${projects}/comfyui/workflows/"
fi

# --- Proxy config: replace disabled services with a placeholder -------------
# The Claude Code plugin always connects all services. This way a disabled service
# doesn't show up as an error there, but explains how to enable it.
declare -A service_flags=(
    [blender]=ENABLE_BLENDER [freecad]=ENABLE_FREECAD [kicad]=ENABLE_KICAD
    [comfyui]=ENABLE_COMFYUI [build123d]=ENABLE_BUILD123D [inkscape]=ENABLE_INKSCAPE
    [openmodelica]=ENABLE_OPENMODELICA [ngspice]=ENABLE_NGSPICE
    [browser]=ENABLE_BROWSER [voice]=ENABLE_VOICE
)
filter='.'
for service in "${!service_flags[@]}"; do
    flag="${service_flags[$service]}"
    if ! enabled "${flag}"; then
        filter+=" | .mcpServers.${service} = {\"command\": \"/usr/local/bin/sandburg-disabled-mcp\", \"args\": [\"${service}\", \"${flag}\"]}"
    fi
done
jq "${filter}" /opt/sandburg/mcp-proxy.template.json > /run/sandburg/mcp-proxy.json
mcp-proxy -config /run/sandburg/mcp-proxy.json -check-config

# --- Address of the web interfaces (dashboard links, summary) ---------------
# The tailnet name with Tailscale, otherwise localhost: docker compose publishes
# the same ports, also through an SSH tunnel. DASHBOARD_HOST overrides it, e.g.
# with an intranet IP when PUBLISH_ADDR is set.
if [ -n "${DASHBOARD_HOST:-}" ]; then
    web_host="${DASHBOARD_HOST}"
elif [ -n "${TS_AUTHKEY:-}" ]; then
    web_host="${TS_HOSTNAME:-sandburg}"
else
    web_host=localhost
fi

# --- Dashboard config: cards only for enabled services -----------------------
# Each card in the template names its ENABLE_* variable in "flag" (no flag =
# always shown). Disabled cards are dropped, then ${HOST} is filled in.
if enabled ENABLE_DASHBOARD; then
    mafl_template=/opt/sandburg/mafl/config.template.json
    off='[]'
    while IFS= read -r flag; do
        enabled "${flag}" || off="$(jq -c --arg f "${flag}" '. + [$f]' <<< "${off}")"
    done < <(jq -r '[.services[][].flag // empty] | unique[]' "${mafl_template}")
    # JSON is valid YAML, but Mafl's storage layer parses a file that looks like
    # JSON into an object before its YAML parser sees it and then fails. The
    # leading comment keeps it a string.
    {
        echo '# Generated by entrypoint.sh from config.template.json'
        jq --argjson off "${off}" --arg host "${web_host}" '
            .services |= (map_values(map(select(.flag as $f | $f == null or ($off | index($f) | not)) | del(.flag)))
                          | with_entries(select(.value | length > 0)))
            | walk(if type == "string" then gsub("\\$\\{HOST\\}"; $host) else . end)
        ' "${mafl_template}"
    } > /run/sandburg/mafl-config.yml
fi

# --- Warn about listen addresses that are never needed on a pod --------------
is_loopback() {
    case "$1" in
        127.* | localhost | ::1) return 0 ;;
        *) return 1 ;;
    esac
}
if ! is_loopback "${BIND_ADDR}"; then
    if gated; then
        # The web interfaces stay behind the gate; only the token-protected ones move
        log "NOTE: BIND_ADDR=${BIND_ADDR}: the MCP proxy and the file server (both token-protected) also listen beyond localhost. Under docker compose that is what publishes them; on a pod leave BIND_ADDR at 127.0.0.1."
    else
        log "WARNING: BIND_ADDR=${BIND_ADDR}: all services listen beyond localhost, including ComfyUI, which has no authentication. Only meant for docker compose, which publishes the ports on 127.0.0.1 by default; on a pod leave BIND_ADDR at 127.0.0.1 and never expose ports."
    fi
fi

# --- Summary in the container log --------------------------------------------
host="${web_host}"
# Without Tailscale, docker compose publishes the dashboard on DASHBOARD_PORT
# instead of 80 (see docker-compose.yml).
if [ -n "${TS_AUTHKEY:-}" ]; then
    dashboard_url="http://${host}"
else
    dashboard_url="http://${host}:${DASHBOARD_PORT:-8080}"
fi
servers="$(jq -r '.mcpServers | to_entries[] | select(.value.command != "/usr/local/bin/sandburg-disabled-mcp") | .key' /run/sandburg/mcp-proxy.json | sort | tr '\n' ' ')"
{
    echo "=================================================================="
    echo " Sandburg"
    echo "------------------------------------------------------------------"
    if [ -z "${TS_AUTHKEY:-}" ]; then
        echo " Tailscale: OFF (TS_AUTHKEY not set)"
    else
        echo " Tailscale hostname: ${TS_HOSTNAME:-sandburg}"
    fi
    echo " Token: ${token_file} (or env SANDBURG_TOKEN)"
    echo
    echo " Active services: ${servers}"
    echo
    echo " Connect Claude Code (run locally, asks for host and token):"
    echo "   claude plugin marketplace add trn84/sandburg"
    echo "   claude plugin install sandburg@sandburg"
    echo
    if enabled ENABLE_DASHBOARD; then
        echo " Dashboard (all services): ${dashboard_url}"
    fi
    echo " Files (browser/WebDAV): http://${host}:8090  user: sandburg, password: token"
    if gated; then
        echo " Desktop (noVNC): http://${host}:6080/vnc.html"
    else
        echo " Desktop (noVNC): http://${host}:6080/vnc.html  password in ${WORKSPACE}/.vnc-password"
    fi
    if enabled ENABLE_COMFYUI; then
        echo " ComfyUI web UI: http://${host}:8188"
    fi
    if enabled ENABLE_OPENCODE; then
        if gated; then
            echo " OpenCode (agent in the browser): http://${host}:4096"
        else
            echo " OpenCode (agent in the browser): http://${host}:4096  user: opencode, password: token"
        fi
    fi
    if enabled ENABLE_TERMINAL; then
        if gated; then
            echo " Web terminal (zsh, root): http://${host}:7681"
        else
            echo " Web terminal (zsh, root): http://${host}:7681  user: ${TERMINAL_USER:-sandburg}, password: TERMINAL_PASSWORD"
        fi
    fi
    if enabled ENABLE_VOICE; then
        echo " Voice: set up on first start (log: /var/log/sandburg/voice-setup.log)"
    fi
    echo "=================================================================="
}

exec /usr/bin/supervisord -n -c /opt/sandburg/supervisord.conf
