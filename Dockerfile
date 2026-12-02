# syntax=docker/dockerfile:1.7
#
# Sandburg: Blender, FreeCAD, KiCad, build123d, Inkscape, OpenModelica, ngspice,
# ComfyUI, a browser (Playwright) and optional speech output – with preconfigured
# MCP servers behind a shared HTTP endpoint (mcp-proxy), reachable via Tailscale,
# and optionally OpenCode as an agent in the browser for any LLM.
# Intended for RunPod and similar clouds, but runs on any Docker host with the
# NVIDIA Container Toolkit (and even without a GPU if need be). Results are
# fetched back via the built-in file server (dufs).

# ---------------------------------------------------------------------------
# Stage 1: mcp-proxy (bundles all stdio MCP servers behind one HTTP port)
# ---------------------------------------------------------------------------
FROM golang:1.26 AS mcp-proxy
ARG MCP_PROXY_VERSION=v1.1.0
# mcp-go rejects requests that arrive on a loopback address with a non-localhost
# Host header (DNS rebinding protection). Tailscale's userspace mode delivers
# every tailnet connection to 127.0.0.1 with Host "sandburg", so all requests
# would fail with 403. The protection is redundant here because every request
# needs the bearer token, which is checked first. mcp-proxy has no option for
# this, so it is patched in; the grep fails the build if the patch stops applying.
RUN git clone --depth 1 --branch "${MCP_PROXY_VERSION}" https://github.com/tbxark/mcp-proxy.git /src \
    && cd /src \
    && sed -i 's/^\(\s*\)server\.WithStateLess(true),$/&\n\1server.WithDisableLocalhostProtection(true),/' client.go \
    && grep -q 'server.WithDisableLocalhostProtection(true),' client.go \
    && CGO_ENABLED=0 go build -o /out/mcp-proxy . \
    && /out/mcp-proxy -version

# ---------------------------------------------------------------------------
# Stage 2: Mafl (dashboard, the landing page for all services on the tailnet)
# ---------------------------------------------------------------------------
# Built on a glibc Node image (upstream uses Alpine) and only the build output
# is copied into the Sandburg. Pinned to a commit, not a tag: the last release
# (v0.15.4) is from 2024.
# Cards link to the reverse proxy's paths (/files/ …), but Mafl renders a card as
# a link only if new URL(link) parses, which rejects paths without a host. The
# patch lets links starting with "/" through; the grep fails the build if it
# stops applying.
# Nitro bakes the config folder into the build as an absolute path, <build
# dir>/data. So the build runs in /opt/mafl, where the output ends up in the
# Sandburg, and the grep fails the build if that path ever changes.
FROM node:22-bookworm AS mafl
ARG MAFL_REF=7090a1a29d7f920c72af83833e7cacb6592327ee
RUN git init /opt/mafl \
    && cd /opt/mafl \
    && git fetch --depth 1 https://github.com/hywax/mafl.git "${MAFL_REF}" \
    && git checkout --quiet FETCH_HEAD \
    && sed -i 's|^\(\s*\)const _url = new URL(ur)$|\1if (ur.startsWith(\x27/\x27)) return true\n&|' src/utils/validation.ts \
    && grep -q "if (ur.startsWith('/')) return true" src/utils/validation.ts \
    && yarn install --frozen-lockfile \
    && yarn run build \
    && test -f .output/server/index.mjs \
    && grep -q '"base":"/opt/mafl/data"' .output/server/chunks/nitro/nitro.mjs

# ---------------------------------------------------------------------------
# Stage 3: the Sandburg itself
# ---------------------------------------------------------------------------
# Plain Ubuntu instead of an nvidia/cuda image: the NVIDIA Container Toolkit
# mounts the driver, Blender only needs that, and PyTorch brings its own CUDA
# libraries (on the volume, see setup-comfyui.sh).
FROM ubuntu:24.04

# --- Versions (all overridable via --build-arg) ------------------------------
ARG BLENDER_VERSION=5.2.3
# From https://download.blender.org/release/Blender<series>/blender-<version>.sha256
ARG BLENDER_SHA256=78486c018b4443efe5e75ab54c290ed8c15abafd249b862c2c9ce2530a918eec
ARG BLENDER_MCP_VERSION=2.2.4
ARG FREECAD_VERSION=1.1.4
ARG FREECAD_URL=https://github.com/FreeCAD/FreeCAD/releases/download/${FREECAD_VERSION}/FreeCAD_${FREECAD_VERSION}-Linux-x86_64-py311.AppImage
ARG FREECAD_MCP_REF=main
ARG KICAD_PPA=kicad-10.0-releases
ARG KICAD_3D_MODELS=false
ARG KICAD_MCP_REF=main
ARG COMFYUI_REF=master
ARG COMFY_MCP_VERSION=0.10.0
ARG DUFS_VERSION=0.47.0
ARG TTYD_VERSION=1.7.7
ARG TTYD_SHA256=8a217c968aba172e0dbf3f34447218dc015bc4d5e59bf51db2f2cd12b7be4f55
ARG CADDY_VERSION=2.11.9
ARG CADDY_SHA512=0e85544340290a16ce4bfb76fe7d65e9de1bf3a6e67f5ccfff30b30d27ea4c73e078077b7bf3e58ae60b6b12e44327705287059c775bca5782e8ee85ea7edd75
ARG OHMYZSH_REF=c0140703a53eb0d22be44f7bac318d0baacc927c
ARG P10K_REF=604f19a9eaa18e76db2e60b8d446d5f879065f90
ARG ZSH_AUTOSUGGESTIONS_REF=85919cd1ffa7d2d5412f6d3fe437ebdbeeec4fc5
ARG BUILD123D_MCP_VERSION=0.3.91
ARG INKSCAPE_PPA=inkscape.dev/stable
ARG NODE_MAJOR=22
ARG PLAYWRIGHT_MCP_VERSION=0.0.83
ARG OPENMODELICA_CHANNEL=release
ARG SPICEBRIDGE_VERSION=1.3.0
ARG OPENCODE_VERSION=2.3.2

# Defaults of the documented settings (README, .env.example), plus image constants
# such as TORCH_VERSION/TORCH_INDEX, QWEN_TTS_VERSION and VLLM_VERSION that belong to this build.
ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Etc/UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=all \
    UV_TOOL_DIR=/opt/uv-tools \
    UV_TOOL_BIN_DIR=/usr/local/bin \
    UV_PYTHON_DOWNLOADS=never \
    UV_LINK_MODE=copy \
    UV_COMPILE_BYTECODE=1 \
    PIP_BREAK_SYSTEM_PACKAGES=1 \
    WORKSPACE=/workspace \
    DISPLAY=:99 \
    XDG_RUNTIME_DIR=/tmp/runtime-root \
    BIND_ADDR=127.0.0.1 \
    TS_HOSTNAME=sandburg \
    ENABLE_BLENDER=1 \
    ENABLE_FREECAD=1 \
    ENABLE_KICAD=1 \
    ENABLE_COMFYUI=0 \
    ENABLE_DASHBOARD=1 \
    ENABLE_BUILD123D=1 \
    ENABLE_INKSCAPE=1 \
    ENABLE_BROWSER=1 \
    ENABLE_OPENMODELICA=1 \
    ENABLE_NGSPICE=1 \
    ENABLE_VOICE=0 \
    ENABLE_OPENCODE=1 \
    ENABLE_TERMINAL=1 \
    ENABLE_VLLM=0 \
    VLLM_VERSION=0.34.0 \
    VLLM_MODEL=Qwen/Qwen3-8B-FP8 \
    VLLM_GPU_MEMORY=0.5 \
    VLLM_ARGS="--enable-auto-tool-choice --tool-call-parser hermes --reasoning-parser qwen3 --max-model-len 32768" \
    VLLM_NO_USAGE_STATS=1 \
    VLLM_CACHE_ROOT=/workspace/.cache/vllm \
    TRITON_CACHE_DIR=/workspace/.cache/triton \
    QWEN_TTS_VERSION=0.1.1 \
    TORCH_VERSION=2.11.0 \
    TORCH_INDEX=https://download.pytorch.org/whl/cu128 \
    HF_HOME=/workspace/.cache/huggingface \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright \
    BLENDERMCP_NO_UPDATE_CHECK=1 \
    DISABLE_TELEMETRY=true \
    DO_NOT_TRACK=1 \
    QTWEBENGINE_DISABLE_SANDBOX=1

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- Base: X server, VNC, Supervisor, GL/Qt libraries -------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget git xz-utils unzip jq gnupg openssl iproute2 procps \
        software-properties-common \
        supervisor xvfb x11vnc novnc websockify openbox x11-utils xauth \
        python3 python3-venv python3-pip python3-dev \
        libgl1 libegl1 libglx-mesa0 libgl1-mesa-dri libglu1-mesa libglvnd0 \
        libxi6 libxxf86vm1 libxfixes3 libxrender1 libxrandr2 libxinerama1 libxcursor1 \
        libxkbcommon0 libxkbcommon-x11-0 libsm6 libice6 libx11-xcb1 \
        libxcb-cursor0 libxcb-icccm4 libxcb-image0 libxcb-keysyms1 libxcb-randr0 \
        libxcb-render-util0 libxcb-shape0 libxcb-xinerama0 libxcb-xkb1 libxcb-xfixes0 libxcb-glx0 \
        libwayland-client0 libwayland-cursor0 libwayland-egl1 libdecor-0-0 \
        libfontconfig1 libfreetype6 libdbus-1-3 libnss3 libasound2t64 libpulse0 \
        fonts-dejavu-core ffmpeg potrace zsh \
    && rm -rf /var/lib/apt/lists/*

# --- uv (Python package/tool manager) -----------------------------------------
COPY --from=ghcr.io/astral-sh/uv:latest /uv /uvx /usr/local/bin/

# --- dufs (file server: browser, curl, WebDAV) --------------------------------
RUN curl -fsSL "https://github.com/sigoden/dufs/releases/download/v${DUFS_VERSION}/dufs-v${DUFS_VERSION}-x86_64-unknown-linux-musl.tar.gz" \
        | tar -xz -C /usr/local/bin dufs \
    && dufs --version

# --- Caddy (reverse proxy: the single entry point for all web services) -------
# Checked against the release's SHA-512 (caddy_<version>_checksums.txt).
RUN curl -fsSL -o /tmp/caddy.tar.gz "https://github.com/caddyserver/caddy/releases/download/v${CADDY_VERSION}/caddy_${CADDY_VERSION}_linux_amd64.tar.gz" \
    && echo "${CADDY_SHA512}  /tmp/caddy.tar.gz" | sha512sum -c - \
    && tar -xzf /tmp/caddy.tar.gz -C /usr/local/bin caddy \
    && rm /tmp/caddy.tar.gz \
    && caddy version

# --- Web terminal (on by default, ENABLE_TERMINAL=0 turns it off) -------------
# ttyd serves a root shell in the browser, so its binary is checked against a
# pinned SHA-256 (from the release's SHA256SUMS). The shell is zsh with
# oh-my-zsh, Powerlevel10k and zsh-autosuggestions from pinned commits.
# gitstatusd, which Powerlevel10k otherwise downloads on first use, is fetched
# here so a session needs no network.
RUN curl -fsSL -o /usr/local/bin/ttyd "https://github.com/tsl0922/ttyd/releases/download/${TTYD_VERSION}/ttyd.x86_64" \
    && echo "${TTYD_SHA256}  /usr/local/bin/ttyd" | sha256sum -c - \
    && chmod +x /usr/local/bin/ttyd \
    && ttyd --version \
    && fetch() { git init -q "$1" && git -C "$1" fetch -q --depth 1 "$2" "$3" && git -C "$1" checkout -q FETCH_HEAD && rm -rf "$1/.git"; } \
    && fetch /opt/ohmyzsh https://github.com/ohmyzsh/ohmyzsh.git "${OHMYZSH_REF}" \
    && fetch /opt/ohmyzsh/custom/themes/powerlevel10k https://github.com/romkatv/powerlevel10k.git "${P10K_REF}" \
    && fetch /opt/ohmyzsh/custom/plugins/zsh-autosuggestions https://github.com/zsh-users/zsh-autosuggestions.git "${ZSH_AUTOSUGGESTIONS_REF}" \
    && GITSTATUS_CACHE_DIR=/opt/gitstatus /opt/ohmyzsh/custom/themes/powerlevel10k/gitstatus/install \
    && ls /opt/gitstatus/gitstatusd-*

# --- Tailscale ----------------------------------------------------------------
RUN curl -fsSL https://tailscale.com/install.sh | sh \
    && rm -rf /var/lib/apt/lists/* \
    && tailscale version

# --- KiCad (only the CLI + Python module are used, no GUI needed) -------------
RUN add-apt-repository -y "ppa:kicad/${KICAD_PPA}" \
    && apt-get update \
    && extra=""; if [ "${KICAD_3D_MODELS}" = "true" ]; then extra="kicad-packages3d"; fi \
    && apt-get install -y --no-install-recommends \
        kicad kicad-symbols kicad-footprints kicad-templates ${extra} \
    && rm -rf /var/lib/apt/lists/* \
    && kicad-cli version \
    && python3 -c "import pcbnew; print('pcbnew', pcbnew.Version())"

# --- Blender ------------------------------------------------------------------
# download.blender.org answers GitHub's runners with 403, so fall back to
# mirrors; the checksum makes any of them safe to use.
RUN series="${BLENDER_VERSION%.*}" \
    && file="blender-${BLENDER_VERSION}-linux-x64.tar.xz" \
    && for base in https://download.blender.org \
                   https://ftp.halifax.rwth-aachen.de/blender \
                   https://mirrors.ocf.berkeley.edu/blender \
                   https://mirror.clarkson.edu/blender; do \
           curl -fL --retry 3 -o "/tmp/${file}" "${base}/release/Blender${series}/${file}" && break; \
           rm -f "/tmp/${file}"; \
       done \
    && echo "${BLENDER_SHA256}  /tmp/${file}" | sha256sum -c - \
    && tar -xJf "/tmp/${file}" -C /opt \
    && rm "/tmp/${file}" \
    && mv "/opt/blender-${BLENDER_VERSION}-linux-x64" /opt/blender \
    && ln -s /opt/blender/blender /usr/local/bin/blender \
    && blender --version

# --- FreeCAD (AppImage, extracted -> no FUSE needed) ---------------------------
RUN curl -fL -o /tmp/FreeCAD.AppImage "${FREECAD_URL}" \
    && chmod +x /tmp/FreeCAD.AppImage \
    && cd /opt && /tmp/FreeCAD.AppImage --appimage-extract > /dev/null \
    && mv /opt/squashfs-root /opt/freecad \
    && rm /tmp/FreeCAD.AppImage \
    && test -x /opt/freecad/AppRun


# --- Inkscape (command line) + Python packages for the export extensions ------
RUN add-apt-repository -y "ppa:${INKSCAPE_PPA}" \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        inkscape python3-lxml python3-numpy python3-tinycss2 python3-cssselect \
    && rm -rf /var/lib/apt/lists/* \
    && inkscape --version

# --- OpenModelica (compiler omc + libraries, no GUI) --------------------------
# The release channel only holds the latest version, so it can't be pinned.
# The first loadModel unpacks the bundled libraries to ~/.openmodelica; doing it
# here keeps that out of the first tool call.
RUN curl -fsSL https://build.openmodelica.org/apt/openmodelica.asc \
        | gpg --dearmor -o /usr/share/keyrings/openmodelica-keyring.gpg \
    && echo "deb [arch=amd64 signed-by=/usr/share/keyrings/openmodelica-keyring.gpg] https://build.openmodelica.org/apt $(. /etc/os-release && echo "${VERSION_CODENAME}") ${OPENMODELICA_CHANNEL}" \
        > /etc/apt/sources.list.d/openmodelica.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends omc omlibrary \
    && rm -rf /var/lib/apt/lists/* \
    && omc --version \
    && cd /tmp \
    && printf 'loadModel(Modelica); getErrorString();\n' > load-msl.mos \
    && omc load-msl.mos | grep -x true \
    && rm load-msl.mos

# --- ngspice ------------------------------------------------------------------
RUN apt-get update \
    && apt-get install -y --no-install-recommends ngspice \
    && rm -rf /var/lib/apt/lists/* \
    && ngspice --version

# --- Node.js + Playwright MCP with Chromium ------------------------------------
RUN curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && npm install -g "@playwright/mcp@${PLAYWRIGHT_MCP_VERSION}" \
    && cd "$(npm root -g)/@playwright/mcp" \
    && npx playwright install --with-deps chromium \
    && npm cache clean --force \
    && rm -rf /var/lib/apt/lists/* \
    && playwright-mcp --version

# --- ComfyUI (code only) ------------------------------------------------------
# Its venv with PyTorch and the CUDA libraries (about 8 GB) is set up on the
# volume on first start (setup-comfyui.sh), .venv points there. comfy-cli is
# installed into that venv; its settings are written here directly.
RUN git clone --depth 1 --branch "${COMFYUI_REF}" https://github.com/Comfy-Org/ComfyUI.git /opt/ComfyUI \
    && mkdir -p /root/.config/comfy-cli \
    && printf '[DEFAULT]\ndefault_workspace = /opt/ComfyUI\nenable_tracking = False\n' \
        > /root/.config/comfy-cli/config.ini

# --- Third-party MCP servers --------------------------------------------------
# In one layer with hardlinks from the uv cache, so dependencies they share
# (numpy, scipy, matplotlib, mcp, pydantic …) are stored only once.
# - KiCad-MCP (Seeed Studio) runs on the system Python so that "import pcbnew"
#   from the KiCad package works.
# - MCP for Blender: the addon comes from the same package as the server.
# - FreeCAD-MCP (neka-nat): the addon goes into the system Mod directory and is
#   patched so that the RPC server starts automatically on launch.
RUN export UV_LINK_MODE=hardlink \
    && git clone --depth 1 --branch "${KICAD_MCP_REF}" https://github.com/Seeed-Studio/kicad-mcp-server.git /opt/kicad-mcp/src \
    && uv venv --system-site-packages --python /usr/bin/python3 /opt/kicad-mcp/.venv \
    && uv pip install --python /opt/kicad-mcp/.venv/bin/python /opt/kicad-mcp/src \
    && /opt/kicad-mcp/.venv/bin/python -c "import kicad_mcp_server, pcbnew; print('kicad-mcp ok')" \
    && uv tool install --python /usr/bin/python3 "mcp-for-blender==${BLENDER_MCP_VERSION}" \
    && addon="$(find "${UV_TOOL_DIR}/mcp-for-blender" -path '*/blender_mcp/bundled/addon.py' | head -n1)" \
    && test -n "${addon}" \
    && dest="/root/.config/blender/${BLENDER_VERSION%.*}/scripts/addons" \
    && mkdir -p "${dest}" \
    && cp "${addon}" "${dest}/blender_mcp.py" \
    && blender -b --factory-startup --python-exit-code 1 --addons blender_mcp --python-expr \
        "import addon_utils; assert addon_utils.check('blender_mcp')[1], 'blender_mcp addon not loaded'; print('blender_mcp addon ok')" \
    && git clone --depth 1 --branch "${FREECAD_MCP_REF}" https://github.com/neka-nat/freecad-mcp.git /tmp/freecad-mcp \
    && marker="$(find /opt/freecad -path '*/Mod/PartDesign/InitGui.py' | head -n1)" \
    && test -n "${marker}" \
    && moddir="$(dirname "$(dirname "${marker}")")" \
    && cp -r /tmp/freecad-mcp/addon/FreeCADMCP "${moddir}/" \
    && sed -i 's/"auto_start_rpc": False/"auto_start_rpc": True/' "${moddir}/FreeCADMCP/rpc_server/settings.py" \
    && grep -q '"auto_start_rpc": True' "${moddir}/FreeCADMCP/rpc_server/settings.py" \
    && echo "FreeCADMCP addon -> ${moddir}" \
    && uv tool install --python /usr/bin/python3 /tmp/freecad-mcp \
    && rm -rf /tmp/freecad-mcp \
    && uv tool install --python /usr/bin/python3 "build123d-mcp==${BUILD123D_MCP_VERSION}" \
    && build123d-mcp --version \
    && uv tool install --python /usr/bin/python3 "spicebridge==${SPICEBRIDGE_VERSION}" \
    && uv tool install --python /usr/bin/python3 "comfy-mcp==${COMFY_MCP_VERSION}" \
    && uv cache clean

# --- Custom MCP servers (Inkscape and OpenModelica built in, Voice is installed on the volume
#     on demand, see setup-voice.sh) -------------------------------------------
COPY servers/ /opt/sandburg/servers/
RUN export UV_LINK_MODE=hardlink \
    && uv tool install --python /usr/bin/python3 /opt/sandburg/servers/inkscape-mcp \
    && uv tool install --python /usr/bin/python3 /opt/sandburg/servers/openmodelica-mcp \
    && uv tool install --python /usr/bin/python3 /opt/sandburg/servers/disabled-mcp \
    && uv cache clean

# --- OpenCode (agent with web UI, on by default, ENABLE_OPENCODE=0 turns it off)
# A single binary; ripgrep backs its search tools (otherwise it downloads its own).
RUN apt-get update \
    && apt-get install -y --no-install-recommends ripgrep \
    && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL "https://github.com/anomalyco/opencode/releases/download/v${OPENCODE_VERSION}/opencode-linux-x64.tar.gz" \
        | tar -xz -C /usr/local/bin opencode \
    && opencode --version

# --- mcp-proxy (late, so a patch or version bump keeps the cache above) -------
COPY --from=mcp-proxy /out/mcp-proxy /usr/local/bin/mcp-proxy

# --- Mafl dashboard (ENABLE_DASHBOARD=1) ---------------------------------------
# Mafl reads its config from /opt/mafl/data/config.yml (fixed at build time,
# see the mafl stage). The config is generated at start from
# /opt/sandburg/mafl/config.template.json.
COPY --from=mafl /opt/mafl/.output /opt/mafl
RUN mkdir -p /opt/mafl/data

# --- Custom scripts & configuration ------------------------------------------
COPY rootfs/ /
RUN chmod +x /opt/sandburg/bin/* \
    && ln -s /opt/sandburg/bin/sandburg-status /usr/local/bin/sandburg-status \
    && mkdir -p /var/log/sandburg /run/sandburg "${WORKSPACE}"

WORKDIR /workspace

# For documentation only – in normal operation everything goes through Tailscale.
# Caddy is the only entry point: 80 = HTTP, 443 = HTTPS (with Tailscale
# certificates), 4096 = OpenCode (its web UI can't run under a path prefix).
# The services behind it listen on 127.0.0.2 (BACKEND_ADDR).
EXPOSE 80 443 4096

HEALTHCHECK --interval=30s --timeout=5s --start-period=120s --retries=3 \
    CMD curl -fsS http://127.0.0.1/_healthz > /dev/null || exit 1

ENTRYPOINT ["/opt/sandburg/bin/entrypoint.sh"]

# Links the image to the repository on GitHub, also for locally pushed builds.
# Kept at the end so changing it doesn't invalidate the build cache.
LABEL org.opencontainers.image.source="https://github.com/trn84/sandburg" \
      org.opencontainers.image.description="Blender, FreeCAD, KiCad, build123d, Inkscape, OpenModelica, ngspice, ComfyUI and a browser with MCP servers for Claude Code" \
      org.opencontainers.image.licenses="MIT"
