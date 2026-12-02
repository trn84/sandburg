#!/usr/bin/env bash
# OpenCode web UI: a coding agent in the browser that works directly on the pod,
# with all enabled MCP servers preconfigured and any LLM provider (OpenRouter,
# OpenAI, Anthropic, an OpenAI-compatible endpoint …).
set -euo pipefail
LOG_TAG=opencode
# shellcheck source=common.sh
source /opt/sandburg/bin/common.sh
enabled ENABLE_OPENCODE || idle "OpenCode disabled (ENABLE_OPENCODE=0)"

# --- Password (HTTP basic auth, user "opencode") -----------------------------
# OpenCode 2.x always requires a password (without one it makes up a random
# one). The entrypoint generates one per start, and the reverse proxy adds it
# to every request it passes on (entrypoint.sh), so the browser never asks.
# OpenCode keeps it out of the agent's environment.
OPENCODE_PASSWORD="$(< /run/sandburg/opencode-password)"
export OPENCODE_PASSWORD

# --- Sessions, API keys and settings on the volume ---------------------------
# Linked instead of changing XDG_* so the programs the agent starts from its
# shell (Blender, comfy-cli …) still find their own configuration in ~/.config.
state="${WORKSPACE}/.sandburg/opencode"
for pair in config:.config data:.local/share state:.local/state cache:.cache; do
    target="${state}/${pair%%:*}"
    link="${HOME:-/root}/${pair#*:}/opencode"
    mkdir -p "${target}" "$(dirname "${link}")"
    [ -L "${link}" ] || rm -rf "${link}"
    ln -sfn "${target}" "${link}"
done

# --- Config: the enabled MCP servers from the proxy config -------------------
# The token is not written into the file; OpenCode substitutes {env:…} itself.
# The tool timeout follows the proxy's timeout for the service ("15m" -> ms).
# Starting and listing tools gets two minutes: services such as Blender load
# their bridge on the first connection. With Code Mode (OpenCode's default) the
# model doesn't get a few hundred tool definitions up front.
config=/run/sandburg/opencode.json
jq '{
    "$schema": "https://opencode.ai/config.json",
    update: "disable",
    share: "disabled",
    snapshots: false,
    instructions: ["/opt/sandburg/opencode/AGENTS.md"],
    mcp: {
        timeout: {startup: 120000, catalog: 120000},
        servers: (.mcpServers
            | with_entries(select(.value.command != "/usr/local/bin/sandburg-disabled-mcp"))
            | with_entries(.value = {
                type: "remote",
                url: "http://\(env.BACKEND_ADDR):9090/\(.key)/mcp",
                headers: {Authorization: "Bearer {env:SANDBURG_TOKEN}"},
                oauth: false,
                timeout: {execution: ((.value.timeout // "10m") | if endswith("m") then (rtrimstr("m") | tonumber * 60000) else 600000 end)}
            }))
    }
}' /run/sandburg/mcp-proxy.json > "${config}"
export OPENCODE_CONFIG="${config}"
log "MCP servers: $(jq -r '.mcp.servers | keys | join(" ")' "${config}")"

# --- Images through ComfyUI ---------------------------------------------------
# With a provider that has image models (e.g. OPENROUTER_API_KEY), OpenCode
# offers its own image tool, and models pick it instead of ComfyUI. While
# ComfyUI is on, it is removed; own settings (below) can allow it again.
if enabled ENABLE_COMFYUI; then
    jq '. + {permission: {experimental_image_generate: "deny"}}' "${config}" > "${config}.new"
    mv "${config}.new" "${config}"
fi

# --- The pod's own model (vLLM) as provider and default model ----------------
# OpenCode talks to vLLM directly on the backend address. The context limit
# follows --max-model-len in VLLM_ARGS. Own settings (below) still win.
if [ "${ENABLE_VLLM:-0}" = 1 ]; then
    context=32768
    if [[ " ${VLLM_ARGS:-} " =~ [[:space:]]--max-model-len[=[:space:]]+([0-9]+)[[:space:]] ]]; then
        context="${BASH_REMATCH[1]}"
    fi
    jq --arg model "${VLLM_MODEL}" --argjson context "${context}" '. + {
        providers: {sandburg: {
            name: "Sandburg (local)",
            package: "@opencode/ai/providers/openai-compatible",
            settings: {baseURL: "http://\(env.BACKEND_ADDR):8000/v1", apiKey: "{env:SANDBURG_TOKEN}"},
            models: {($model): {name: $model, limit: {context: $context, output: 8192}}}
        }},
        model: {providerID: "sandburg", model: $model}
    }' "${config}" > "${config}.new"
    mv "${config}.new" "${config}"
    log "Local model: ${VLLM_MODEL} (Sandburg (local), context ${context}), the default unless own settings name another"
fi

# --- Own settings from docker compose (OPENCODE_CONFIG_FILE) ------------------
# JSONC, so jq can't merge it; OpenCode merges OPENCODE_CONFIG_CONTENT itself.
# A variable set on the pod wins.
own_config=/etc/sandburg/opencode.jsonc
if [ -z "${OPENCODE_CONFIG_CONTENT:-}" ] && [ -f "${own_config}" ]; then
    export OPENCODE_CONFIG_CONTENT="$(< "${own_config}")"
    log "Own settings: ${own_config}"
fi

# OpenCode connects to the MCP servers once at startup.
wait_for_port 9090 120 "${BACKEND_ADDR}" || log "WARNING: MCP proxy not reachable on port 9090 – the tools will be missing"

cd "${WORKSPACE}/projects"
# OpenCode identifies a project by the first commit of its git repository, so
# give /workspace/projects one. The server runs in it, which makes it the
# server's default location. Snapshots are off (above), so OpenCode doesn't
# copy renders and ComfyUI output into git before every step.
if ! git rev-parse --verify -q HEAD > /dev/null 2>&1; then
    [ -d .git ] || git init -q
    git -c user.name=Sandburg -c user.email=sandburg@localhost \
        commit -q --allow-empty -m "Sandburg projects"
    log "Initialized ${WORKSPACE}/projects as a git repository for OpenCode"
fi

# "serve" runs OpenCode's server, including its web UI, in the foreground
# instead of as a background service, on the backend address; the reverse
# proxy logs in for the browser. Its web UI can't run under a path prefix, so Caddy serves it
# on port 4096 of its own (4097 here, because Caddy on 0.0.0.0:4096 under
# docker compose would collide with a backend on 4096).
exec /usr/local/bin/opencode serve --hostname "${BACKEND_ADDR}" --port 4097
