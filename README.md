<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
    <img src="assets/logo.svg" alt="Sandburg" width="520">
  </picture>
</p>

<p align="center"><a href="https://www.buymeacoffee.com/trn84"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-ffdd00?style=flat&logo=buy-me-a-coffee&logoColor=black" alt="Buy me a coffee"></a></p>

**A workshop in the cloud for Claude Code.** Sandburg is a Docker image with Blender, FreeCAD, KiCad, build123d, Inkscape, OpenModelica, ngspice, ComfyUI, a browser and optional speech output, each with a ready-to-use MCP server. You start it on a GPU cloud such as RunPod, it joins your tailnet, and your local Claude Code works with it as if the programs were installed on your machine. A Claude Code plugin wires everything up with a single command, and Claude downloads finished files to you on its own. Without Claude Code, [OpenCode in the browser](#opencode-in-the-browser) runs on the pod itself and works with any LLM.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/architecture-dark.svg">
    <img src="assets/architecture.svg" alt="Architecture: Claude Code with the sandburg plugin on your machine connects through Tailscale to the reverse proxy on port 80 of the GPU pod, which passes /service/mcp to mcp-proxy and on to the MCP servers for Blender, FreeCAD, build123d, KiCad, ngspice, OpenModelica, Inkscape, ComfyUI, the browser and voice. The same proxy serves the file server (/files/), the noVNC desktop (/vnc/), the ComfyUI web UI (/comfyui/) and, optionally, the OpenCode web UI (port 4096), an agent on the pod for any LLM that uses the same MCP servers.">
  </picture>
</p>

## What's inside

| Service | What it does | MCP server | Default |
|---|---|---|---|
| **Blender** 5.2.3 LTS | 3D models, scenes, renders (Cycles on the GPU), animation | [mcp-for-blender](https://github.com/ahujasid/mcp-for-blender) 2.2.4 | on |
| **FreeCAD** 1.1.4 | Parametric CAD, assemblies, FEM, STEP/STL | [neka-nat/freecad-mcp](https://github.com/neka-nat/freecad-mcp) | on |
| **KiCad** 10 | Schematics, PCBs, ERC/DRC, Gerber, bills of materials | [Seeed-Studio/kicad-mcp-server](https://github.com/Seeed-Studio/kicad-mcp-server) | on |
| **build123d** | CAD as Python code: reproducible, preview images, STEP/STL/DXF | [build123d-mcp](https://github.com/pzfreo/build123d-mcp) 0.3.91 | on |
| **Inkscape** (current stable release) | Check and view SVGs, convert text to paths, export to DXF/PDF/PNG, vectorize images | custom server (`servers/inkscape-mcp`) | on |
| **OpenModelica** (current release, compiler `omc` without GUI) | Model and simulate physical systems in Modelica (electrical, mechanical, thermal, control) with the Modelica Standard Library, plots as images | custom server (`servers/openmodelica-mcp`) | on |
| **ngspice** 42 | Circuit simulation: AC, transient, DC operating point, measurements, Monte Carlo and worst case, export to KiCad schematics | [SPICEBridge](https://github.com/clanker-lover/spicebridge) 1.3.0 | on |
| **Browser** (Chromium) | Operate websites, download files straight to the pod, view your own HTML output | [Playwright MCP](https://github.com/microsoft/playwright-mcp) 0.0.83 | on |
| **ComfyUI** | Generate images with FLUX.2 [klein] 4B (downloaded on first start) or your own models | [comfy-mcp](https://github.com/Comfy-Org/comfy-mcp) 0.10.0 (official) | on |
| **Voice** | Speech output in 10 languages (incl. German) with preset, described or cloned voices, transcription and subtitles | custom server (`servers/voice-mcp`) with [Qwen3-TTS](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-Base) and Whisper | off |

Blender, FreeCAD and the browser run visibly on a virtual desktop. You can watch them in your browser via noVNC and step in when needed. A disabled service stays visible in the plugin and tells Claude how to enable it.

## 1. Build the image

**Locally:**

```bash
docker login ghcr.io -u <user>    # password: a GitHub token with the write:packages scope
docker build -t ghcr.io/<user>/sandburg:latest .
docker push ghcr.io/<user>/sandburg:latest
```

**Via GitHub Actions:** The workflow in `.github/workflows/build.yml` only builds when you start it manually (*Actions* → *Build image* → *Run workflow*) or when the last commit of a push to `main` contains `[build]` in its message. It publishes the image as `ghcr.io/<user>/<repo>:latest`.

After the first push, set the visibility to *public* in the package settings on GitHub so RunPod can pull the image.

The image is large (roughly 11 GB, mostly FreeCAD, build123d, Blender and Chromium). PyTorch for ComfyUI is not in the image but is installed on the volume on first start (see [ComfyUI on the volume](#comfyui-on-the-volume)). `--build-arg KICAD_3D_MODELS=true` adds the KiCad 3D models. All versions are defined as `ARG`s at the top of the `Dockerfile`.

## 2. Create a Tailscale auth key

Create a key at <https://login.tailscale.com/admin/settings/keys>:

- **Reusable**, so every new pod can join.
- **Ephemeral**, so pods that were killed without shutting down disappear from the tailnet after 30–60 minutes. A pod that is stopped normally logs out and disappears at once.
- Optionally a **tag** such as `tag:sandburg`, to restrict access to your devices via ACL.

Tailscale runs in userspace mode and needs neither `/dev/net/tun` nor extra privileges.

## 3. RunPod template

| Field | Value |
|---|---|
| Container Image | `ghcr.io/<user>/sandburg:latest` |
| Container Disk | 50 GB |
| Volume Disk | 100 GB (PyTorch about 8 GB, FLUX.2 klein about 12.5 GB, speech models about 11 GB, plus your projects), mount path `/workspace` |
| Expose HTTP/TCP Ports | **none**, everything goes through Tailscale |
| Environment Variables | `TS_AUTHKEY={{ RUNPOD_SECRET_ts_authkey }}`, `SANDBURG_TOKEN={{ RUNPOD_SECRET_sandburg_token }}` (create both under RunPod → **Secrets**); optional `TS_HOSTNAME`, `ENABLE_VOICE=1`, `ENABLE_OPENCODE=1` with an API key such as `OPENROUTER_API_KEY` |

The text for the template's README field, also for a public template, is in [docs/runpod-template.md](docs/runpod-template.md).

After the first start the token is stored in `/workspace/.sandburg-token`, unless you set `SANDBURG_TOKEN` yourself. With a volume, the token, browser profile, projects and models persist across restarts. The Tailscale node does not: each start joins as a new ephemeral node under the same name, and the pod leaves the tailnet as soon as it stops.

## 4. Connect Claude Code

On your machine (which must be in the same tailnet):

```bash
claude plugin marketplace add trn84/sandburg
claude plugin install sandburg@sandburg
```

Or in a running session: `/plugin marketplace add trn84/sandburg`, then `/plugin install sandburg@sandburg`.

Then set the address (default `sandburg`, i.e. the Tailscale name) and the token (`cat /workspace/.sandburg-token` on the pod) in a Claude Code session with `/plugin configure sandburg@sandburg`. The token is stored in the system keychain. In the VS Code extension, where `/plugin` is not available, use `claude plugin configure sandburg@sandburg --values-stdin` in a terminal instead (see [Switching the plugin](docs/self-hosting.md#switching-the-plugin) for an example). After that, all services are connected. The plugin also ships a skill that explains the folders and workflows on the Sandburg to Claude, and the `sandburg` command for file transfer. Address and token can be changed later under `/plugin` → **Installed** → *sandburg* → **Configure options**.

It also works without the plugin: copy `client/mcp.json.example` into your project as `.mcp.json` and set `SANDBURG_TOKEN` in your shell.

Without MagicDNS, enter the pod's 100.x IP instead of `sandburg` (`tailscale status`). If an old pod with the same name is still in the tailnet, Tailscale assigns `sandburg-1`. Ephemeral keys avoid this.

**Other interfaces in the tailnet:** everything goes through one reverse proxy ([Caddy](https://caddyserver.com)) on port 80, with a path per service. The services themselves listen on `127.0.0.2`, which Tailscale doesn't forward, so their own ports are not reachable from outside.

| Path | Service | Login |
|---|---|---|
| `http://sandburg/` | Dashboard with a card per service (`ENABLE_DASHBOARD=0` turns it off; `/` then lists the paths) | – |
| `http://sandburg/files/` | File server and WebDAV, see [Exchange files](#5-exchange-files) | `sandburg` / token |
| `http://sandburg/vnc/` | Desktop with Blender, FreeCAD and browser (noVNC) | password in `/workspace/.vnc-password` |
| `http://sandburg/comfyui/` | ComfyUI web UI | none on the tailnet; `sandburg` / token under docker compose |
| `http://sandburg/terminal/` | Web terminal (with `ENABLE_TERMINAL=1` and `TERMINAL_PASSWORD`) | `TERMINAL_USER` / `TERMINAL_PASSWORD` |
| `http://sandburg:4096/` | OpenCode (with `ENABLE_OPENCODE=1`), see below. Its web UI can't run under a path, so the proxy serves it on a port of its own; `http://sandburg/opencode/` redirects there | `opencode` / token |
| `http://sandburg/<service>/mcp` | MCP servers (`blender`, `freecad`, …), used by the plugin | bearer token |
| `http://sandburg/health` | Which services are `up`, `starting`, `down` or `off` (JSON); HTTP 200 once every enabled service is up, 503 before | – |

A path without a trailing slash redirects to the one with it. A service that is switched off has no route (404), and one that is still starting answers 502. The routes are generated at every start from the `ENABLE_*` variables (`web_routes` in `rootfs/opt/sandburg/bin/entrypoint.sh`); to add a web service, add a row there.

**HTTPS:** if HTTPS certificates are enabled in your tailnet ([admin console](https://login.tailscale.com/admin/dns) → *DNS* → enable MagicDNS, then *HTTPS Certificates* → *Enable HTTPS*), the proxy also serves every path at `https://sandburg.<tailnet>.ts.net/` with a certificate browsers trust; the container log shows the full name. The web terminal and noVNC then get clipboard access. A browser that opens `http://sandburg/…` is redirected to the same path on the `.ts.net` name. Everything else (the plugin, the `sandburg` command, WebDAV clients, curl) keeps using plain HTTP on the short name, which has no certificate of its own; the tailnet encrypts that traffic anyway. The certificate is cached in `/workspace/.sandburg/tailscale`, so a restarted pod doesn't request a new one each time. HTTPS and the redirect only switch on once the certificate is there; a new one takes about 40 seconds, during which the pod serves HTTP only. Let's Encrypt issues at most 5 certificates per name and week, and a pod whose `/workspace` doesn't survive restarts (no network volume) needs a new one each time. Once the limit is reached the pod stays on HTTP until the next start, and the log says so. Without HTTPS in the tailnet, or without Tailscale, only HTTP is served and the log (`/var/log/sandburg/caddy.log`) says why. Note that the name ends up in the public certificate transparency logs.

The web terminal is zsh with oh-my-zsh and Powerlevel10k, starting in `/workspace/projects`. The prompt uses Nerd Font icons: install [MesloLGS NF](https://github.com/romkatv/powerlevel10k#manual-font-installation) on the machine you browse from, otherwise you see placeholder boxes. Each browser tab is its own shell and ends when the tab closes.

### OpenCode in the browser

As an alternative to Claude Code, the Sandburg can run [OpenCode](https://opencode.ai) itself: a coding agent with a web interface that works with any LLM (OpenRouter, OpenAI, Anthropic, Gemini, an OpenAI-compatible endpoint …). Nothing needs to be installed on your machine; a browser in the tailnet is enough.

1. Set `ENABLE_OPENCODE=1` on the pod.
2. Open `http://sandburg:4096/` (or follow the OpenCode card on the dashboard) and log in as user `opencode` with the Sandburg token as the password. OpenCode works in `/workspace/projects`.
3. Choose a provider and model in OpenCode and enter the API key. The key is stored on the volume. Alternatively, set the provider's usual variable on the pod, e.g. `OPENROUTER_API_KEY`, `OPENAI_API_KEY`, `ANTHROPIC_API_KEY` or `GEMINI_API_KEY`.

All enabled services are preconfigured as MCP servers, and OpenCode receives the same instructions as the plugin's skill (folders, which service for what), adapted for working on the pod. The agent also has a shell on the pod and works directly in `/workspace/projects`. You fetch results through the [file server](#5-exchange-files), and sessions persist on the volume under `/workspace/.sandburg/opencode`.

Your own settings, such as a custom provider, belong in `/workspace/projects/opencode.json` (upload it through the file server). It is merged with the generated configuration. An example for an OpenAI-compatible endpoint (Ollama, vLLM, LM Studio …) that the pod can reach:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "myllm": {
      "name": "My LLM",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": { "baseURL": "https://llm.example.com/v1" },
      "models": { "qwen3-coder:30b": { "name": "Qwen3 Coder 30B" } }
    }
  }
}
```

With `docker compose`, the settings can instead stay next to `docker-compose.yml`: copy `opencode.jsonc.example` to `opencode.jsonc` (gitignored) and set `OPENCODE_CONFIG_FILE=./opencode.jsonc` in `.env`. On any pod, `OPENCODE_CONFIG_CONTENT` takes the same settings as a variable.

The Sandburg uses OpenCode 2, whose configuration differs from version 1 (`providers` instead of `provider`, `package` instead of `npm`, `settings` instead of `options`). See [OpenCode's providers documentation](https://opencode.ai/docs/providers).

Notes:

- **Model choice:** All services together expose a few hundred tools. OpenCode's Code Mode keeps their definitions out of the model's context until they are needed, but the model still has to use them reliably: strong models cope well, small local models often don't. Disable services you don't need (`ENABLE_…=0`), and they disappear from OpenCode as well.
- **Ollama on your own machine** can't be reached from the pod through the tailnet yet, because Tailscale runs in userspace mode there and doesn't route outgoing connections into the tailnet. Cloud APIs and publicly reachable endpoints work.
- OpenCode connects to the MCP servers when it starts. If a service only becomes ready later (Voice on first start), restart OpenCode: `supervisorctl -c /opt/sandburg/supervisord.conf restart opencode`.

## 5. Exchange files

A small file server ([dufs](https://github.com/sigoden/dufs)) serves everything under `/workspace/projects` at `http://sandburg/files/`. Login: user `sandburg`, the password is the token.

**With the plugin, Claude does this itself.** Given a request like "Design an enclosure for me and put the STL in my project folder", Claude models on the pod, exports to `/workspace/projects/…` and downloads the file with the `sandburg` command. It uploads local files beforehand. You can use the command yourself, too:

```bash
sandburg status                      # reachable? which services?
sandburg ls freecad                  # list a folder
sandburg get freecad/enclosure.stl   # download (folders arrive as .zip)
sandburg put drawing.step freecad/   # upload
```

Claude Code only puts the command on the PATH for its own shells. In your terminal, call it from the repository as `plugin/bin/sandburg`, or link it once into a folder on your PATH:

```bash
ln -s "$PWD/plugin/bin/sandburg" ~/.local/bin/sandburg
```

It reads address and token from `~/.config/sandburg/config`, which the plugin writes at the start of every Claude Code session.

Also:

- **In the browser:** `http://sandburg/files/` with a file list, drag-and-drop upload and folders as zip.
- **As a network drive (WebDAV):**
  - macOS: Finder → *Go* → *Connect to Server* → `http://sandburg/files/`
  - Windows: Explorer → *Map network drive*
  - Linux: `dav://sandburg/files/`

| Folder on the Sandburg | Contents |
|---|---|
| `projects/blender`, `freecad`, `kicad`, `build123d`, `inkscape`, `openmodelica` | Working directories of the respective services |
| `projects/ngspice/circuits` | One folder per ngspice circuit: netlist, raw data, schematic, KiCad export |
| `projects/comfyui/input`, `projects/comfyui/output` | ComfyUI inputs and results |
| `projects/comfyui/workflows` | Ready-made ComfyUI workflows (`flux2-klein-t2i.json`), restored on every start |
| `projects/browser` | Browser downloads and screenshots |
| `projects/audio` | Speech output, `transcripts/` |
| `comfyui/models` | ComfyUI models (not exposed via the file server) |
| `.sandburg/` | Browser profile, speech model environment, ngspice models created with `create_model` |

## Optional services

<a id="comfyui-on-the-volume"></a>**ComfyUI on the volume:** On first start, ComfyUI's Python environment with PyTorch and the CUDA libraries (about 8 GB) is set up on the volume under `/workspace/.sandburg/comfyui-venv`. This takes a few minutes (log: `/var/log/sandburg/comfyui.log`). Until then, the ComfyUI tools report that ComfyUI is not reachable. Later starts only install what a newer ComfyUI needs. Voice uses the same PyTorch version, and uv shares the identical files of both environments through a cache in `/workspace/.cache/uv-torch`, so PyTorch is stored only once. If a new image brings a different PyTorch version, both environments are rebuilt on the next start, and packages installed by hand into them are lost.

**Voice (`ENABLE_VOICE=1`):** On first start, a separate Python environment for the speech models is set up on the volume. This takes a few minutes (log: `/var/log/sandburg/voice-setup.log`). The first speech call downloads the models: two Qwen3-TTS models of about 4.5 GB each (one designs voices from a description, the other clones them) and, for transcription and timestamps, Whisper. After that they stay in GPU memory and are unloaded again after 10 minutes without a call, so ComfyUI and Blender get the memory back.

- `speak`: text of any length to WAV or MP3 in English, German, French, Spanish, Italian, Portuguese, Russian, Chinese, Japanese or Korean. The voice is one of four preset voices, a voice described in words ("deep, calm male voice, slightly husky"), or a voice cloned from a few seconds of audio. Described and cloned voices can be saved under a name and reused. A preset voice is designed once per language on first use, with a sample sentence in that language, and cloned from then on, so it always sounds the same. With `timestamps`, it also returns when each word is spoken, e.g. for subtitles in sync with the speech. Clone a voice only with the consent of the person it belongs to.
- `list_voices`: the preset and saved voices.
- `transcribe`: audio or video to text in any language Whisper knows, optionally as SRT subtitles.

**Image model for ComfyUI:** With ComfyUI enabled, [FLUX.2 [klein] 4B](https://huggingface.co/black-forest-labs/FLUX.2-klein-4B) (distilled, fp8, Apache 2.0) is downloaded once on first start, in the background, to `/workspace/comfyui/models` on the volume: diffusion model (4.1 GB), Qwen3-4B text encoder (8 GB) and VAE. ComfyUI starts without waiting for it (log: `/var/log/sandburg/comfyui-models-setup.log`). It makes a 1024×1024 image in 4 steps. The workflow `projects/comfyui/workflows/flux2-klein-t2i.json` is ready for `run_workflow`.

## Configuration (environment variables)

| Variable | Default | Meaning |
|---|---|---|
| `TS_AUTHKEY` | – | Tailscale auth key; empty = Tailscale off |
| `TS_HOSTNAME` | `sandburg` | Name in the tailnet |
| `SANDBURG_TOKEN` | generated | Token for the MCP proxy, the file server and OpenCode. At least 16 characters, only `A-Z a-z 0-9 . _ ~ -` |
| `VNC_PASSWORD` | generated | Password for the desktop |
| `ENABLE_BLENDER`, `_FREECAD`, `_KICAD`, `_BUILD123D`, `_INKSCAPE`, `_OPENMODELICA`, `_NGSPICE`, `_BROWSER`, `_COMFYUI`, `_DASHBOARD` | `1` | Disable individual services (`0`) |
| `ENABLE_VOICE`, `ENABLE_OPENCODE`, `ENABLE_TERMINAL` | `0` | Enable optional services (`1`) |
| `TERMINAL_PASSWORD` | – | Password for the web terminal, at least 12 characters. Required with `ENABLE_TERMINAL=1`; without it the terminal stays off |
| `TERMINAL_USER` | `sandburg` | Login name for the web terminal (not a Linux user: the shell runs as root) |
| `OPENROUTER_API_KEY`, `OPENAI_API_KEY`, … | – | API keys for OpenCode; can also be entered in its web UI |
| `OPENCODE_CONFIG_FILE` | – | Only for `docker compose`: own OpenCode settings, e.g. `./opencode.jsonc` (see `opencode.jsonc.example`) |
| `BIND_ADDR` | `127.0.0.1` | Listen address of the reverse proxy (the services behind it always listen on `127.0.0.2`). `docker compose` sets `0.0.0.0` and publishes the proxy port on the host; ComfyUI then asks for the token. Leave it on a pod |

## Security

- **Python execution:** Several services run arbitrary Python code (`execute_blender_code`, `execute_code` in FreeCAD, build123d), and OpenModelica's `run_script` can call shell commands via `system()`. Anyone who can reach the proxy and has the token effectively has a shell on the pod.
- **The tailnet is the security boundary.** In userspace mode, Tailscale forwards every port listening on `127.0.0.1` into the tailnet. The web services therefore listen on `127.0.0.2` and are only reachable through the reverse proxy (ports 80, 443 and OpenCode's 4096). Still on `127.0.0.1`, and so reachable from the tailnet, are the internal bridges of Blender (9876) and FreeCAD (9875), which have no authentication of their own, and SPICEBridge's schematic viewer (`open_viewer`, port 8080 by default), which is protected by its own token. Restrict access to the pod to your own devices with a [Tailscale ACL](https://tailscale.com/kb/1018/acls).
- **OpenCode:** Whoever logs in to OpenCode has a shell on the pod through the agent, and the agent's shell can read the token and API keys from its environment. That is why OpenCode's password is the token itself: a second password would not protect anything more.
- **Web terminal:** It is a root shell on the pod, protected only by HTTP basic auth. The password protects the entrance, not the secrets: the shell can read the token and API keys like any other process on the pod. The connection is plain HTTP, which is fine inside the tailnet (encrypted by WireGuard) but not on an intranet via `PUBLISH_ADDR`. That is why it is off by default and needs its own password of at least 12 characters.
- **Browser and third-party websites:** Third-party pages may try to slip instructions to Claude (prompt injection), and the same session has tools that execute code. The pod is an isolated, disposable environment, but still: don't store important logins (Google, banking, company accounts) in the pod's browser.
- **Don't expose ports in RunPod.** As an exception, without Tailscale: `BIND_ADDR=0.0.0.0`, expose only port 80 (the reverse proxy), and use a long `SANDBURG_TOKEN`. The proxy then asks for the token on `/comfyui/` as well. The connection is plain HTTP, and the Blender and FreeCAD bridges (9876, 9875) must never be exposed.
- **Token on your machine:** The plugin also stores the token in `~/.config/sandburg/config` (readable only by you) so the `sandburg` command can use it.

## Troubleshooting

Inside the container (RunPod web terminal, or `docker compose exec sandburg bash`):

```bash
sandburg-status                         # processes, ports, proxy status, Tailscale, GPU
tail -f /var/log/sandburg/blender.log   # or freecad.log, comfyui.log (incl. setup), comfyui-models-setup.log, voice-setup.log, opencode.log
supervisorctl -c /opt/sandburg/supervisord.conf restart blender
```

Locally: `sandburg status` checks whether the pod is reachable and the token is correct, and lists the state of each service.

- **A page answers 502 right after the start:** the service is still starting. ComfyUI installs its environment on first start, Blender and FreeCAD start their GUIs. `http://sandburg/health` shows which services are ready:

  ```json
  {"status": "starting", "services": {"files": "up", "vnc": "up", "comfyui": "starting", "opencode": "off", "terminal": "up", "dashboard": "up", "mcp": {"status": "up"}, "blender": "up", "freecad": "up"}}
  ```

  `down` means the process failed; its log is in `/var/log/sandburg/<name>.log`. For `mcp`, any MCP servers that aren't connected yet are listed under `unhealthy`. A script can wait for HTTP 200 from `/health`.

- **Blender tools don't respond:** Check that port 9876 is listening. On the desktop, press `N` in Blender, open the *MCP for Blender* tab and click *Start MCP Server* if needed.
- **FreeCAD tools don't respond:** Check that port 9875 is listening. On the desktop, open the *MCP Addon* workbench and click *Start RPC Server*. Close any first-run dialog that may be open.
- **ComfyUI doesn't respond after the first start:** PyTorch is still being installed on the volume, see `comfyui.log`. Voice waits for this setup and vice versa.
- **Voice doesn't respond:** Setup is still running or has failed, see `voice-setup.log`. The proxy retries the connection every 15 seconds.
- **OpenCode is missing a service's tools:** OpenCode only connects to the MCP servers when it starts. Restart it (`supervisorctl … restart opencode`) once the service is ready. `/var/log/sandburg/opencode.log` lists the configured servers.
- **Browser doesn't start:** A crashed browser sometimes leaves a profile lock behind. It is cleaned up on the next start. If all else fails, delete `/workspace/.sandburg/browser-profile`.
- **Without a GPU:** ComfyUI runs with `--cpu`, Cycles on the CPU, Voice much slower. The GUIs use Mesa on the CPU anyway, which is normal under Xvfb.

## Repository layout

| Path | Contents |
|---|---|
| `Dockerfile`, `rootfs/` | Image, startup scripts, supervisord and proxy configuration, OpenCode instructions (`rootfs/opt/sandburg/opencode/AGENTS.md`) |
| `servers/` | Custom MCP servers: Inkscape, OpenModelica, Voice, placeholder for disabled services |
| `plugin/`, `.claude-plugin/marketplace.json` | Claude Code plugin and its catalog |
| `client/mcp.json.example` | Manual setup without the plugin |
| `docs/self-hosting.md` | Running locally or on your own server |
| `.github/workflows/build.yml` | Image build to GHCR |

**Adding a service:**

1. Install it in the `Dockerfile`.
2. Add it under `mcpServers` in `rootfs/opt/sandburg/mcp-proxy.template.json`. The key becomes the path `/<name>/mcp`.
3. Add an `ENABLE_…` switch in `rootfs/opt/sandburg/bin/entrypoint.sh`, and a card with that `flag` in `rootfs/opt/sandburg/mafl/config.template.json` (dashboard).
4. Add it to the plugin (`plugin/.claude-plugin/plugin.json`).
5. Add it to `SERVICES` in `assets/architecture.py` and run the script to update the diagram.

If the service depends on a GUI application, also add a startup script and a `[program:…]` block in `supervisord.conf`.

## Running locally or on your own server

Sandburg also runs with `docker compose`, on your own machine or on a GPU server reached through an SSH tunnel or inside an intranet. See [docs/self-hosting.md](docs/self-hosting.md), which also covers switching the plugin between pod, local container and server.

## Licenses

The scripts, custom servers and the plugin in this repository are licensed under MIT. The image contains programs with their own licenses, including:

- Blender, KiCad and ComfyUI under the GPL
- FreeCAD under the LGPL
- Inkscape under the GPL
- OpenModelica under the AGPL-3.0 or the OSMC Public License, the Modelica Standard Library under the BSD 3-Clause license
- ngspice under a modified BSD license, SPICEBridge under the GPL-3.0
- comfy-mcp under the AGPL-3.0
- Qwen3-TTS under Apache 2.0
- Chromium under BSD licenses
- the NVIDIA CUDA base under NVIDIA's license terms

The sources of each project are linked in the table above.
