#!/usr/bin/env bash
# Container entrypoint: prepares /workspace, generates the token and proxy config,
# then hands over to supervisord.
set -euo pipefail
LOG_TAG=entrypoint
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh

projects="${WORKSPACE}/projects"
mkdir -p /var/log/sandburg /run/sandburg "${WORKSPACE}/.sandburg"
# HTTPS certificate state of the previous boot (start-caddy.sh)
rm -f /run/sandburg/https-ready /run/sandburg/https-failed /run/sandburg/https-deferred
for d in blender freecad kicad build123d inkscape openmodelica ngspice browser audio; do
    mkdir -p "${projects}/${d}"
done

# --- Catch typos in variable names -------------------------------------------
# A misspelled name such as SANDBURG_TOKN is otherwise silently ignored and the
# container falls back to its defaults, e.g. a generated token.
known_vars=" SANDBURG_TOKEN SANDBURG_PROJECTS TS_AUTHKEY TS_HOSTNAME
    ENABLE_BLENDER ENABLE_FREECAD ENABLE_KICAD ENABLE_BUILD123D ENABLE_INKSCAPE ENABLE_BROWSER
    ENABLE_OPENMODELICA ENABLE_NGSPICE ENABLE_COMFYUI ENABLE_VOICE ENABLE_OPENCODE ENABLE_DASHBOARD ENABLE_TERMINAL
    ENABLE_VLLM "
known_vars="${known_vars//$'\n'/ }"
while IFS= read -r name; do
    case "${known_vars}" in *" ${name} "*) continue ;; esac
    case "${name}" in TS_DEBUG_*) continue ;; esac # Tailscale's own debug switches
    log "WARNING: environment variable ${name} is not used by Sandburg – typo?"
done < <(compgen -e | grep -iE '^(SANDBURG|TS|ENABLE|VOICE)_|SANDB' | grep -viE 'SANDBOX' || true)

# --- Token (MCP proxy; the file server still accepts it) ---------------------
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

# --- OpenCode: internal password -------------------------------------------
# OpenCode can't run without one. Only OpenCode and the reverse proxy know it;
# the proxy sends it along, so nobody has to type it (see start-opencode.sh).
if enabled ENABLE_OPENCODE; then
    (umask 077 && openssl rand -hex 24 > /run/sandburg/opencode-password)
fi

# --- vLLM --------------------------------------------------------------------
# Decided once here for everything that follows (start script, proxy route,
# /health, dashboard, OpenCode's provider, summary): it needs a GPU and a valid
# memory share, otherwise it stays off and the rest of the pod starts normally.
if enabled ENABLE_VLLM; then
    ENABLE_VLLM=1
    if ! nvidia-smi -L > /dev/null 2>&1; then
        log "ERROR: ENABLE_VLLM=1, but vLLM needs an NVIDIA GPU and none is visible – vLLM stays off"
        ENABLE_VLLM=0
    elif ! awk -v v="${VLLM_GPU_MEMORY:-}" 'BEGIN { exit !(v ~ /^[0-9]*\.?[0-9]+$/ && v + 0 > 0 && v + 0 <= 1) }'; then
        log "ERROR: VLLM_GPU_MEMORY=${VLLM_GPU_MEMORY:-} must be a number greater than 0 and at most 1 – vLLM stays off"
        ENABLE_VLLM=0
    fi
else
    ENABLE_VLLM=0
fi
export ENABLE_VLLM

# --- Settings that no longer exist -------------------------------------------
# The web interfaces lost their passwords (they are behind the reverse proxy,
# see common.sh), docker compose only publishes on 127.0.0.1, and the dashboard
# links are relative paths.
for name in VNC_PASSWORD TERMINAL_PASSWORD TERMINAL_USER PUBLISH_ADDR DASHBOARD_HOST DASHBOARD_PORT; do
    if [ -n "${!name:-}" ]; then
        if [ "${name}" = DASHBOARD_PORT ]; then
            log "NOTE: DASHBOARD_PORT is no longer used and is ignored – the reverse proxy's port is PROXY_PORT"
        else
            log "NOTE: ${name} is no longer used and is ignored"
        fi
    fi
done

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

# --- Address of the Sandburg (dashboard, summary) ----------------------------
# The tailnet name with Tailscale, otherwise localhost and the port docker
# compose publishes the reverse proxy on. OpenCode has a port of its own.
if [ -n "${TS_AUTHKEY:-}" ]; then
    web_name="${TS_HOSTNAME:-sandburg}"
    web_host="${web_name}"
else
    web_name=localhost
    web_host="localhost:${PROXY_PORT:-8080}"
fi

# --- Dashboard config: cards only for enabled services -----------------------
# Each card in the template names its ENABLE_* variable in "flag" (no flag =
# always shown). Disabled cards are dropped, then ${HOST} is filled in. The
# links themselves are paths on the reverse proxy.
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
    log "WARNING: BIND_ADDR=${BIND_ADDR}: the reverse proxy, in front of web interfaces without passwords, listens beyond localhost (the services behind it stay on ${BACKEND_ADDR}). Only meant for docker compose, which publishes the proxy port on the host's 127.0.0.1; on a pod leave BIND_ADDR at 127.0.0.1 and never expose ports."
fi

# --- Reverse proxy routes ----------------------------------------------------
# Caddy is the only entry point; the services listen on BACKEND_ADDR. One row
# per web service: name|backend port|ENABLE_* flag (empty = always)|mode|port|program
# (program = its supervisord program, for /health)
#   keep:  the app knows its prefix (/name/) and gets the full path
#   strip: Caddy removes the prefix before passing the request on
#   stream: like strip, but uncompressed and flushed at once, for APIs that
#          stream their answers (server-sent events), as on the MCP route
#   port:  the app can't run under a prefix; Caddy serves it on its own port
#          and /name/ redirects there
# start-caddy.sh wraps the generated routes in the HTTP (and HTTPS) site.
web_routes=(
    "files|8090||keep||files"
    "vnc|6080||strip||novnc"
    "comfyui|8188|ENABLE_COMFYUI|strip||comfyui"
    "opencode|4097|ENABLE_OPENCODE|port|4096|opencode"
    "terminal|7681|ENABLE_TERMINAL|keep||terminal"
    "vllm|8000|ENABLE_VLLM|stream||vllm"
)
routes=/run/sandburg/caddy-routes.caddy
ports=/run/sandburg/caddy-ports.caddy
gate=/run/sandburg/caddy-gate.caddy

# The gate, imported first into every site: only requests addressed to the
# Sandburg itself get through, i.e. the tailnet name (also as sandburg-1 and
# with the MagicDNS suffix, which the HTTPS name has), an IP address or
# localhost. A web page that points its own domain at the Sandburg (DNS
# rebinding) sends its own name and gets 403, so the web interfaces can do
# without passwords. Its own route block, so it runs before the routes.
ts_name="${TS_HOSTNAME:-sandburg}"
if [[ ! "${ts_name}" =~ ^[A-Za-z0-9-]+$ ]]; then
    log "ERROR: TS_HOSTNAME=${ts_name} is not a plain host name"
    exit 1
fi
hosts="${ts_name}(-[0-9]+)?(\\.[a-z0-9-]+\\.ts\\.net)?|localhost|[0-9.]+|\\[?[0-9a-f:]+\\]?"
cat > "${gate}" << EOF
# Generated by entrypoint.sh: refuse foreign host names (DNS rebinding)
@foreign not vars_regexp {http.request.host} "^(?i)(${hosts})\$"
route @foreign {
	respond "Forbidden: unknown host name" 403
}
EOF

mcp_paths="/_healthz /_readyz"
for name in $(jq -r '.mcpServers | keys[]' /run/sandburg/mcp-proxy.json); do
    mcp_paths+=" /${name}/mcp /${name}/mcp/*"
done
path_list="Sandburg – available paths:"$'\n'
# umask: the ports file holds OpenCode's internal password
(umask 077 && echo "# Generated by entrypoint.sh: sites on ports of their own" > "${ports}.new")
{
    echo "# Generated by entrypoint.sh"
    echo "route {"
    # Which services are up (sandburg-health); first, so it exists with or
    # without the dashboard
    echo "    handle /health {"
    echo "        reverse_proxy ${BACKEND_ADDR}:9100"
    echo "    }"
    # The same as a web page (rendered in the browser from /health)
    echo "    handle /status {"
    echo "        root * /opt/sandburg/status"
    echo "        rewrite * /index.html"
    echo "        header Cache-Control no-cache"
    echo "        file_server"
    echo "    }"
    echo "    @mcp path ${mcp_paths}"
    echo "    handle @mcp {"
    echo "        reverse_proxy ${BACKEND_ADDR}:9090 {"
    echo "            flush_interval -1"
    echo "        }"
    echo "    }"
    for row in "${web_routes[@]}"; do
        IFS='|' read -r name port flag mode public _ <<< "${row}"
        if [ -n "${flag}" ] && ! enabled "${flag}"; then
            continue
        fi
        case "${mode}" in
            keep)
                echo "    redir /${name} /${name}/"
                echo "    handle /${name}/* {"
                ;;
            strip)
                echo "    redir /${name} /${name}/"
                if [ "${name}" = vnc ]; then
                    # noVNC takes its websocket path relative to the host root
                    echo "    redir /vnc/ /vnc/vnc.html?path=vnc/websockify&autoconnect=1&resize=remote"
                fi
                echo "    handle_path /${name}/* {"
                ;;
            stream)
                echo "    redir /${name} /${name}/"
                echo "    handle_path /${name}/* {"
                echo "        reverse_proxy ${BACKEND_ADDR}:${port} {"
                echo "            flush_interval -1"
                echo "        }"
                echo "    }"
                path_list+="  /${name}/"$'\n'
                continue
                ;;
            port)
                echo "    redir /${name}* http://{host}:${public}/"
                path_list+="  http://<host>:${public}/ (${name})"$'\n'
                {
                    echo "http://:${public} {"
                    echo "    bind ${BIND_ADDR}"
                    echo "    import ${gate}"
                    echo "    encode zstd gzip"
                    if [ "${name}" = opencode ]; then
                        # OpenCode always wants its password (see
                        # start-opencode.sh), so the proxy sends it along. It
                        # reads an auth_token query parameter before the
                        # header, so a stale one stored in the browser is dropped.
                        basic="$(printf 'opencode:%s' "$(< /run/sandburg/opencode-password)" | base64 -w0)"
                        echo "    uri query -auth_token"
                        echo "    reverse_proxy ${BACKEND_ADDR}:${port} {"
                        echo "        header_up Authorization \"Basic ${basic}\""
                        echo "    }"
                    else
                        echo "    reverse_proxy ${BACKEND_ADDR}:${port}"
                    fi
                    echo "}"
                } >> "${ports}.new"
                continue
                ;;
        esac
        # Compress text responses (Caddy picks the types): ComfyUI's frontend
        # alone is ~20 MB of JavaScript. Not on the MCP route, where it would
        # buffer streamed responses.
        echo "        encode zstd gzip"
        echo "        reverse_proxy ${BACKEND_ADDR}:${port}"
        echo "    }"
        path_list+="  /${name}/"$'\n'
    done
    path_list+="  /<service>/mcp (MCP, bearer token)"$'\n'"  /health (which services are up)"$'\n'"  /status (the same as a web page)"
    if enabled ENABLE_DASHBOARD; then
        echo "    handle {"
        echo "        encode zstd gzip"
        echo "        reverse_proxy ${BACKEND_ADDR}:3000"
        echo "    }"
    else
        echo "    handle / {"
        printf '        respond `%s` 200\n' "${path_list}"
        echo "    }"
        echo "    handle {"
        echo "        respond \"Not found\" 404"
        echo "    }"
    fi
    echo "}"
} > "${routes}"
mv "${ports}.new" "${ports}"
caddy fmt --overwrite "${routes}" 2> /dev/null || true
caddy fmt --overwrite "${ports}" 2> /dev/null || true
# Check the generated routes now, so a broken config stops the start with a
# clear message instead of a Caddy restart loop
printf '{\n    admin off\n}\n:80 {\n    import %s\n    import %s\n}\nimport %s\n' "${gate}" "${routes}" "${ports}" > /run/sandburg/caddy-check.caddy
caddy validate --adapter caddyfile --config /run/sandburg/caddy-check.caddy > /dev/null 2>&1 || {
    caddy validate --adapter caddyfile --config /run/sandburg/caddy-check.caddy
    log "ERROR: generated proxy routes are invalid (${routes})"
    exit 1
}

# --- Service list for /health ------------------------------------------------
# The web services from the route table plus the dashboard, the MCP proxy and
# the Blender/FreeCAD bridges, each with the effective on/off decision made
# above. sandburg-health reads it; it holds no secrets. A model (vLLM's, which
# start-vllm.sh serves under exactly this name) is listed only when enabled.
svc() { # name program addr port flag [readyz] [model]
    local on=true
    if [ -n "$5" ] && ! enabled "$5"; then
        on=false
    fi
    jq -cn --arg n "$1" --arg p "$2" --arg a "$3" --argjson port "$4" --argjson on "${on}" \
        --argjson readyz "${6:-false}" --arg model "${7:-}" \
        '{name: $n, program: $p, addr: $a, port: $port, enabled: $on, readyz: $readyz}
         + (if $on and $model != "" then {model: $model} else {} end)'
}
{
    for row in "${web_routes[@]}"; do
        IFS='|' read -r name port flag _ _ program <<< "${row}"
        model=""
        if [ "${name}" = vllm ]; then
            model="${VLLM_MODEL:-}"
        fi
        svc "${name}" "${program}" "${BACKEND_ADDR}" "${port}" "${flag}" false "${model}"
    done
    svc dashboard mafl "${BACKEND_ADDR}" 3000 ENABLE_DASHBOARD
    svc mcp mcp-proxy "${BACKEND_ADDR}" 9090 "" true
    svc blender blender 127.0.0.1 9876 ENABLE_BLENDER
    svc freecad freecad 127.0.0.1 9875 ENABLE_FREECAD
} | jq -s '.' > /run/sandburg/services.json

# --- Summary in the container log --------------------------------------------
host="${web_host}"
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
    echo " Everything goes through the reverse proxy (Caddy); the services behind"
    echo " it listen on ${BACKEND_ADDR} only. The web interfaces have no passwords:"
    echo " the tailnet is the login (for a local container: being on this machine)."
    if [ -n "${TS_AUTHKEY:-}" ]; then
        echo " HTTPS: https://${host}.<tailnet>.ts.net when the tailnet has HTTPS"
        echo "   certificates enabled (see /var/log/sandburg/caddy.log)"
    fi
    if enabled ENABLE_DASHBOARD; then
        echo " Dashboard (all services): http://${host}/"
    else
        echo " Path list: http://${host}/"
    fi
    echo " MCP: http://${host}/<service>/mcp  bearer token"
    echo " Health (which services are up): http://${host}/health"
    echo " Status page: http://${host}/status"
    echo " Files (browser/WebDAV): http://${host}/files/"
    echo " Desktop (noVNC): http://${host}/vnc/"
    if enabled ENABLE_COMFYUI; then
        echo " ComfyUI web UI: http://${host}/comfyui/"
    fi
    if enabled ENABLE_OPENCODE; then
        echo " OpenCode (agent in the browser): http://${web_name}:4096/"
    fi
    if enabled ENABLE_TERMINAL; then
        echo " Web terminal (zsh, root): http://${host}/terminal/"
    fi
    if enabled ENABLE_VOICE; then
        echo " Voice: set up on first start (log: /var/log/sandburg/voice-setup.log)"
    fi
    if enabled ENABLE_VLLM; then
        echo " vLLM API (${VLLM_MODEL}): http://${host}/vllm/v1  API key: token"
        echo "   ready once /health shows vllm up (log: /var/log/sandburg/vllm.log)"
    fi
    echo "=================================================================="
}

exec /usr/bin/supervisord -n -c /opt/sandburg/supervisord.conf
