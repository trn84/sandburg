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
    <img src="assets/architecture.svg" alt="Architecture: Claude Code with the sandburg plugin on your machine connects through Tailscale to the reverse proxy on port 80 of the GPU pod, which passes /service/mcp to mcp-proxy and on to the MCP servers for Blender, FreeCAD, build123d, KiCad, ngspice, OpenModelica, Inkscape, ComfyUI, the browser and voice. The same proxy serves the dashboard (/), the file server (/files/), the noVNC desktop (/vnc/), the ComfyUI web UI (/comfyui/) and, optionally, the web terminal (/terminal/) and the OpenCode web UI (port 4096), an agent on the pod for any LLM that uses the same MCP servers. The web interfaces need no password.">
  </picture>
</p>

<p align="center">
  <img src="assets/dashboard.png" alt="The Sandburg's dashboard at http://sandburg/: cards for the web interfaces (Files, Desktop, ComfyUI, OpenCode, Terminal, Status) and the MCP services (MCP proxy, Blender, FreeCAD, KiCad, build123d, Inkscape, OpenModelica, ngspice, Browser, Voice)" width="900">
</p>
<p align="center"><em>The dashboard at <code>http://sandburg/</code> links to every web interface and lists the MCP services.</em></p>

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
| **ComfyUI** | Generate images with FLUX.2 [klein] 4B (downloaded on first start) or your own models | [comfy-mcp](https://github.com/Comfy-Org/comfy-mcp) 0.10.0 (official) | off |
| **Voice** | Speech output in 10 languages (incl. German) with preset, described or cloned voices, transcription and subtitles | custom server (`servers/voice-mcp`) with [Qwen3-TTS](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-Base) and Whisper | off |
| **OpenCode** 2.3.2 | An agent in the browser for any LLM (a cloud API, or vLLM on the pod) that works with all of the Sandburg's MCP servers, see [OpenCode in the browser](#opencode-in-the-browser) | no MCP server: uses the others, web UI at `http://sandburg:4096/` | on |
| **Web terminal** ([ttyd](https://github.com/tsl0922/ttyd) 1.7.7) | zsh with Powerlevel10k in the browser, as root on the pod | no MCP server: `/terminal/` | on |
| **vLLM** | A language model on the pod's GPU (Qwen3-8B by default) with an OpenAI-compatible API, preconfigured in OpenCode | no MCP server: API at `/vllm/v1`, [vLLM](https://github.com/vllm-project/vllm) 0.34.0 | off |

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

First add the tag `tag:sandburg` to your tailnet's policy, see [Restricting the Sandburg with an ACL](#restricting-the-sandburg-with-an-acl) below. Then create a key at <https://login.tailscale.com/admin/settings/keys>:

- **Reusable**, so every new pod can join.
- **Ephemeral**, so pods that were killed without shutting down disappear from the tailnet after 30–60 minutes. A pod that is stopped normally logs out and disappears at once.
- **Tags:** `tag:sandburg`. The pod then joins as a tagged device instead of one of yours, and the ACL below applies to it.

Tailscale runs in userspace mode and needs neither `/dev/net/tun` nor extra privileges.

### Restricting the Sandburg with an ACL

Tailscale's default policy lets every device in your tailnet reach every other one on every port. For the Sandburg that is too much in both directions: the pod could reach your laptops and servers, and your devices could reach the pod's internal ports, such as the Blender (9876) and FreeCAD (9875) bridges, which have no authentication. GPU clouds add a third risk: whoever runs the host can read the container's environment, including `TS_AUTHKEY`.

Under **Access controls** (<https://login.tailscale.com/admin/acls/file>), declare the tag and replace the default grant `{"src": ["*"], "dst": ["*"], "ip": ["*"]}` with these two:

```jsonc
"tagOwners": {
  "tag:sandburg": ["autogroup:admin"],
},

"grants": [
  // Your own devices reach each other as before.
  {"src": ["autogroup:member"], "dst": ["autogroup:self"], "ip": ["*"]},

  // The Sandburg only through the reverse proxy (80/443) and OpenCode (4096).
  // No rule has tag:sandburg as its source, so the Sandburg can't connect to anything.
  {"src": ["autogroup:member"], "dst": ["tag:sandburg"], "ip": ["tcp:80", "tcp:443", "tcp:4096"]},
],
```

Leave the other sections of the policy (`ssh`, `nodeAttrs` …) as they are. Optionally, a test checks the rules on every save (use the e-mail address you log into Tailscale with):

```jsonc
"tests": [
  {
    "src":    "you@example.com",
    "accept": ["tag:sandburg:80", "tag:sandburg:443", "tag:sandburg:4096"],
    "deny":   ["tag:sandburg:9876", "tag:sandburg:9875"],
  },
],
```

What this does:

- **Your devices** reach the dashboard, all web interfaces, MCP, OpenCode and the vLLM API, all of which go through ports 80, 443 and 4096. The plugin needs nothing else.
- **The Sandburg** can't open connections to any of your devices; it can only answer theirs. A machine someone joins with a stolen auth key gets the same tag and can't reach anything either.
- **The internal ports** (Blender's and FreeCAD's bridges, everything else on the pod's `127.0.0.1`) are closed to the tailnet. For SPICEBridge's schematic viewer (`open_viewer`), add `"tcp:8080"`.

Before you save, check three things, since the default grant also covered them:

- **Devices that already carry a tag** (e.g. a server) aren't covered by `autogroup:self` and need rules of their own.
- **An exit node or subnet router** needs its own grant: `{"src": ["autogroup:member"], "dst": ["autogroup:internet"], "ip": ["*"]}` for the exit node, and the subnet as `dst` (e.g. `["192.168.1.0/24"]`) for the router. In the admin console, such devices are labelled **Exit Node** or **Subnets**.
- **Other people in your tailnet** are members too and reach the Sandburg. To keep it to yourself, write your e-mail address instead of `autogroup:member` in the second grant.

After the next start, the pod shows up under **Machines** with the tag `tag:sandburg`. If it shows your account instead, it joined with a key without the tag, and the ACL doesn't apply to it: create a tagged key, use it as `TS_AUTHKEY` and revoke the old one. Do the same, and use a new `SANDBURG_TOKEN`, if you stop trusting a host: someone holding the key could join a machine named `sandburg` while your pod is off, and the plugin would send it the token.

A Sandburg on your own server ([docs/self-hosting.md](docs/self-hosting.md)) gets a tagged key as well, so the same rules apply to it.

## 3. RunPod template

| Field | Value |
|---|---|
| Container Image | `ghcr.io/<user>/sandburg:latest` |
| Container Disk | 50 GB |
| Volume Disk | 100 GB (PyTorch about 8 GB, FLUX.2 klein about 12.5 GB, speech models about 11 GB, vLLM about 5 GB plus its model, plus your projects), mount path `/workspace` |
| Expose HTTP/TCP Ports | **none**, everything goes through Tailscale |
| Environment Variables | `TS_AUTHKEY={{ RUNPOD_SECRET_ts_authkey }}`, `SANDBURG_TOKEN={{ RUNPOD_SECRET_sandburg_token }}` (create both under RunPod → **Secrets**); optional `TS_HOSTNAME`, `ENABLE_COMFYUI=1`, `ENABLE_VOICE=1`, `ENABLE_VLLM=1`, an API key for OpenCode such as `OPENROUTER_API_KEY` |

**Changed defaults:** in images after 0.1.0, ComfyUI is off by default (set `ENABLE_COMFYUI=1` to keep using it), and the web terminal and OpenCode are on (`ENABLE_TERMINAL=0`, `ENABLE_OPENCODE=0` turn them off).

The text for the template's README field, also for a public template, is in [docs/runpod-template.md](docs/runpod-template.md).

**On Vast.ai instead:** the same image runs there; template, secrets and storage work differently. See [docs/vast-template.md](docs/vast-template.md).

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

**Other interfaces in the tailnet:** everything goes through one reverse proxy ([Caddy](https://caddyserver.com)) on port 80, with a path per service. The services themselves listen on `127.0.0.2`, which Tailscale doesn't forward, so their own ports are not reachable from outside. The web interfaces have no password: the tailnet is the login, see [Security](#security).

| Path | Service | Login |
|---|---|---|
| `http://sandburg/` | Dashboard with a card per service (`ENABLE_DASHBOARD=0` turns it off; `/` then lists the paths) | – |
| `http://sandburg/files/` | File server and WebDAV, see [Exchange files](#5-exchange-files) | – |
| `http://sandburg/vnc/` | Desktop with Blender, FreeCAD and browser (noVNC) | – |
| `http://sandburg/comfyui/` | ComfyUI web UI | – |
| `http://sandburg/terminal/` | Web terminal (`ENABLE_TERMINAL=0` turns it off) | – |
| `http://sandburg:4096/` | OpenCode (`ENABLE_OPENCODE=0` turns it off), see below. Its web UI can't run under a path, so the proxy serves it on a port of its own; `http://sandburg/opencode/` redirects there | – |
| `http://sandburg/vllm/v1` | vLLM's OpenAI-compatible API (with `ENABLE_VLLM=1`), see [Optional services](#optional-services) | bearer token |
| `http://sandburg/<service>/mcp` | MCP servers (`blender`, `freecad`, …), used by the plugin | bearer token |
| `http://sandburg/status` | Status page: which services are up, starting, down or off, refreshed every 10 seconds | – |
| `http://sandburg/health` | The same as JSON, with `up`, `starting`, `down` or `off` per service; HTTP 200 once every enabled service is up, 503 before | – |

A path without a trailing slash redirects to the one with it. A service that is switched off has no route (404), and one that is still starting answers 502. The routes are generated at every start from the `ENABLE_*` variables (`web_routes` in `rootfs/opt/sandburg/bin/entrypoint.sh`); to add a web service, add a row there.

**HTTPS:** if HTTPS certificates are enabled in your tailnet ([admin console](https://login.tailscale.com/admin/dns) → *DNS* → enable MagicDNS, then *HTTPS Certificates* → *Enable HTTPS*), the proxy also serves every path at `https://sandburg.<tailnet>.ts.net/` with a certificate browsers trust; the container log shows the full name. The web terminal and noVNC then get clipboard access. A browser that opens `http://sandburg/…` is redirected to the same path on the `.ts.net` name. Everything else (the plugin, the `sandburg` command, WebDAV clients, curl) keeps using plain HTTP on the short name, which has no certificate of its own; the tailnet encrypts that traffic anyway. The certificate is cached in `/workspace/.sandburg/tailscale`, so a restarted pod doesn't request a new one each time. HTTPS and the redirect only switch on once the certificate is there; a new one takes about 40 seconds, during which the pod serves HTTP only. Let's Encrypt issues at most 5 certificates per name and week, and a pod whose `/workspace` doesn't survive restarts (no network volume) needs a new one each time. Once the limit is reached the pod stays on HTTP until the next start, and the log says so. Without HTTPS in the tailnet, or without Tailscale, only HTTP is served and the log (`/var/log/sandburg/caddy.log`) says why. Note that the name ends up in the public certificate transparency logs.

The web terminal is zsh with oh-my-zsh and Powerlevel10k, starting in `/workspace/projects`. The prompt uses Nerd Font icons: install [MesloLGS NF](https://github.com/romkatv/powerlevel10k#manual-font-installation) on the machine you browse from, otherwise you see placeholder boxes. Each browser tab is its own shell and ends when the tab closes.

### OpenCode in the browser

As an alternative to Claude Code, the Sandburg can run [OpenCode](https://opencode.ai) itself: a coding agent with a web interface that works with any LLM (OpenRouter, OpenAI, Anthropic, Gemini, an OpenAI-compatible endpoint …). Nothing needs to be installed on your machine; a browser in the tailnet is enough.

1. OpenCode is on by default (`ENABLE_OPENCODE=0` turns it off).
2. Open `http://sandburg:4096/` (or follow the OpenCode card on the dashboard). OpenCode works in `/workspace/projects`.
3. Choose a provider and model in OpenCode and enter the API key. The key is stored on the volume. Alternatively, set the provider's usual variable on the pod, e.g. `OPENROUTER_API_KEY`, `OPENAI_API_KEY`, `ANTHROPIC_API_KEY` or `GEMINI_API_KEY`.

All enabled services are preconfigured as MCP servers, and OpenCode receives the same instructions as the plugin's skill (folders, which service for what), adapted for working on the pod. The agent also has a shell on the pod and works directly in `/workspace/projects`. You fetch results through the [file server](#5-exchange-files), and sessions persist on the volume under `/workspace/.sandburg/opencode`.

**Local model:** with `ENABLE_VLLM=1`, the model served by [vLLM](#optional-services) on the pod is preconfigured as the provider "Sandburg (local)" and is OpenCode's default model, so OpenCode works without any cloud API. It answers once `http://sandburg/health` shows `vllm` as `up`; before that, requests to it fail. A model named in your own settings (below) stays the default, and the local one can still be picked in the model list. Keep the note on model choice below in mind: an 8B model handles simple tasks, not reliably all of the Sandburg's tools.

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

A small file server ([dufs](https://github.com/sigoden/dufs)) serves everything under `/workspace/projects` at `http://sandburg/files/`, without a password like the other web interfaces.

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

<a id="comfyui-on-the-volume"></a>**ComfyUI on the volume (`ENABLE_COMFYUI=1`):** On first start, ComfyUI's Python environment with PyTorch and the CUDA libraries (about 8 GB) is set up on the volume under `/workspace/.sandburg/comfyui-venv`. This takes a few minutes (log: `/var/log/sandburg/comfyui.log`). Until then, the ComfyUI tools report that ComfyUI is not reachable. Later starts only install what a newer ComfyUI needs. Voice uses the same PyTorch version, and uv shares the identical files of both environments through a cache in `/workspace/.cache/uv-torch`, so PyTorch is stored only once. If a new image brings a different PyTorch version, both environments are rebuilt on the next start, and packages installed by hand into them are lost.

**Voice (`ENABLE_VOICE=1`):** On first start, a separate Python environment for the speech models is set up on the volume. This takes a few minutes (log: `/var/log/sandburg/voice-setup.log`). The first speech call downloads the models: two Qwen3-TTS models of about 4.5 GB each (one designs voices from a description, the other clones them) and, for transcription and timestamps, Whisper. After that they stay in GPU memory and are unloaded again after 10 minutes without a call, so ComfyUI and Blender get the memory back.

- `speak`: text of any length to WAV or MP3 in English, German, French, Spanish, Italian, Portuguese, Russian, Chinese, Japanese or Korean. The voice is one of four preset voices, a voice described in words ("deep, calm male voice, slightly husky"), or a voice cloned from a few seconds of audio. Described and cloned voices can be saved under a name and reused. A preset voice is designed once per language on first use, with a sample sentence in that language, and cloned from then on, so it always sounds the same. With `timestamps`, it also returns when each word is spoken, e.g. for subtitles in sync with the speech. Clone a voice only with the consent of the person it belongs to.
- `list_voices`: the preset and saved voices.
- `transcribe`: audio or video to text in any language Whisper knows, optionally as SRT subtitles.

**vLLM (`ENABLE_VLLM=1`, needs an NVIDIA GPU):** serves a language model on the pod's GPU with an OpenAI-compatible API at `http://sandburg/vllm/v1`; the API key is the Sandburg token. Default model: [Qwen3-8B-FP8](https://huggingface.co/Qwen/Qwen3-8B-FP8) (Apache 2.0, about 9 GB), with tool calls. On first start, vLLM is installed in an environment of its own on the volume, `/workspace/.sandburg/vllm-venv` (about 5 GB; it needs a different PyTorch than ComfyUI and Voice, so it doesn't share their files), and the model is downloaded to `/workspace/.cache/huggingface`. This takes several minutes (log: `/var/log/sandburg/vllm.log`); `/health` and the status page show `vllm` as `starting` until the model is loaded, together with the model's name. vLLM compiles the model for the GPU on the first start and keeps the result in `/workspace/.cache/vllm` and `/workspace/.cache/triton`, so later starts are faster. To free the space, delete `/workspace/.sandburg/vllm-venv`, `/workspace/.cache/uv-vllm`, `/workspace/.cache/vllm` and the model's folder under `/workspace/.cache/huggingface/hub`.

- **Other models:** `VLLM_MODEL` takes a Hugging Face model id, e.g. `Qwen/Qwen3-14B-FP8`. Gated models need `HF_TOKEN`. `VLLM_ARGS` replaces the default options (tool call and reasoning parsers for Qwen3, `--max-model-len 32768`), so a model of another family brings its own; OpenCode's context limit follows `--max-model-len`.
- **GPU memory:** vLLM reserves a fixed share of the GPU's total memory when it starts, `VLLM_GPU_MEMORY` (default `0.5`), and keeps it while it runs. ComfyUI, Blender and Voice share the rest, so on a 24 GB GPU FLUX.2 klein should still fit next to the default model. For heavy image or render work, lower the share or switch vLLM off. Larger GPUs fit larger models, e.g. `Qwen/Qwen3-14B-FP8` (about 16 GB) on 48 GB, or `Qwen/Qwen3-32B-FP8` (about 33 GB) with `VLLM_GPU_MEMORY=0.6` on 80 GB.
- **Without a GPU** vLLM doesn't start; the log says so and everything else runs normally.

**Image model for ComfyUI:** With ComfyUI enabled, [FLUX.2 [klein] 4B](https://huggingface.co/black-forest-labs/FLUX.2-klein-4B) (distilled, fp8, Apache 2.0) is downloaded once on first start, in the background, to `/workspace/comfyui/models` on the volume: diffusion model (4.1 GB), Qwen3-4B text encoder (8 GB) and VAE. ComfyUI starts without waiting for it (log: `/var/log/sandburg/comfyui-models-setup.log`). It makes a 1024×1024 image in 4 steps. The workflow `projects/comfyui/workflows/flux2-klein-t2i.json` is ready for `run_workflow`.

## Configuration (environment variables)

| Variable | Default | Meaning |
|---|---|---|
| `TS_AUTHKEY` | – | Tailscale auth key; empty = Tailscale off |
| `TS_HOSTNAME` | `sandburg` | Name in the tailnet |
| `SANDBURG_TOKEN` | generated | Token for the MCP proxy (bearer). At least 16 characters, only `A-Z a-z 0-9 . _ ~ -` |
| `ENABLE_BLENDER`, `_FREECAD`, `_KICAD`, `_BUILD123D`, `_INKSCAPE`, `_OPENMODELICA`, `_NGSPICE`, `_BROWSER`, `_DASHBOARD`, `_OPENCODE`, `_TERMINAL` | `1` | Disable individual services (`0`) |
| `ENABLE_COMFYUI`, `ENABLE_VOICE`, `ENABLE_VLLM` | `0` | Enable optional services (`1`) |
| `VLLM_MODEL` | `Qwen/Qwen3-8B-FP8` | Model vLLM serves (Hugging Face id) |
| `VLLM_GPU_MEMORY` | `0.5` | Share of the GPU's total memory vLLM reserves, greater than 0 and at most 1 |
| `VLLM_ARGS` | tool call and reasoning parsers for Qwen3, `--max-model-len 32768` | Further `vllm serve` options; replaces the default entirely |
| `HF_TOKEN` | – | Hugging Face token for gated models (vLLM) |
| `OPENROUTER_API_KEY`, `OPENAI_API_KEY`, … | – | API keys for OpenCode; can also be entered in its web UI |
| `OPENCODE_CONFIG_FILE` | – | Only for `docker compose`: own OpenCode settings, e.g. `./opencode.jsonc` (see `opencode.jsonc.example`) |
| `PROXY_PORT` | `8080` | Only for `docker compose`: host port of the reverse proxy (port 80 in the container), published on `127.0.0.1`. Replaces `DASHBOARD_PORT` |
| `BIND_ADDR` | `127.0.0.1` | Listen address of the reverse proxy (the services behind it always listen on `127.0.0.2`). `docker compose` sets `0.0.0.0` and publishes the proxy port on the host's `127.0.0.1`. Leave it on a pod |

## Security

- **Python execution:** Several services run arbitrary Python code (`execute_blender_code`, `execute_code` in FreeCAD, build123d), and OpenModelica's `run_script` can call shell commands via `system()`. Anyone who can reach the proxy and has the token effectively has a shell on the pod.
- **The tailnet is the login.** The web interfaces (dashboard, file server, desktop, ComfyUI, OpenCode, web terminal) have no password of their own: whoever is in your tailnet can open them, and for a local container whoever is on the same machine. Caddy only passes requests addressed to the Sandburg itself (its tailnet name, also with the `.ts.net` suffix, an IP address or `localhost`), so a web page you visit cannot reach them by pointing its own domain at it (DNS rebinding). Only MCP needs the token. OpenCode cannot run without a password, so it gets a random one at every start, and Caddy sends it along.
- **The tailnet is the security boundary.** In userspace mode, Tailscale forwards every port listening on `127.0.0.1` into the tailnet. The web services and the VNC server therefore listen on `127.0.0.2` and are only reachable through the reverse proxy (ports 80, 443 and OpenCode's 4096). Still on `127.0.0.1`, and so reachable from the tailnet unless an ACL closes them, are the internal bridges of Blender (9876) and FreeCAD (9875), which have no authentication of their own, and SPICEBridge's schematic viewer (`open_viewer`, port 8080 by default), which is protected by its own token. The ACL in [Restricting the Sandburg with an ACL](#restricting-the-sandburg-with-an-acl) opens only ports 80, 443 and 4096 to your own devices and keeps the pod from reaching anything in your tailnet.
- **OpenCode:** Whoever opens OpenCode has a shell on the pod through the agent, and the agent's shell can read the token and API keys from its environment.
- **vLLM:** Its API needs the token, like MCP. Only `/vllm/health` and `/vllm/metrics` are open; they show that a model runs and how busy it is, no content.
- **Web terminal:** It is a root shell on the pod, which can read the token and API keys like any other process on the pod. It is on by default; set `ENABLE_TERMINAL=0` if not everyone in your tailnet should have it.
- **Browser and third-party websites:** Third-party pages may try to slip instructions to Claude (prompt injection), and the same session has tools that execute code. The pod is an isolated, disposable environment, but still: don't store important logins (Google, banking, company accounts) in the pod's browser.
- **Don't expose ports in RunPod or Vast.ai,** and leave `BIND_ADDR` at `127.0.0.1`: the web interfaces have no passwords, so the tailnet must stay the only way in.
- **Token on your machine:** The plugin also stores the token in `~/.config/sandburg/config` (readable only by you) so the `sandburg` command can use it.

## Troubleshooting

Inside the container (RunPod web terminal, the Sandburg's own web terminal at `http://sandburg/terminal/`, or `docker compose exec sandburg bash`):

```bash
sandburg-status                         # processes, ports, proxy status, Tailscale, GPU
tail -f /var/log/sandburg/blender.log   # or freecad.log, comfyui.log (incl. setup), comfyui-models-setup.log, voice-setup.log, opencode.log, vllm.log
supervisorctl -c /opt/sandburg/supervisord.conf restart blender
```

Locally: `sandburg status` checks whether the pod is reachable and the token is correct, and lists the state of each service.

- **A page answers 502 right after the start:** the service is still starting. ComfyUI installs its environment on first start, Blender and FreeCAD start their GUIs. The status page `http://sandburg/status` shows which services are ready and updates itself; `http://sandburg/health` has the same as JSON:

  ```json
  {"status": "starting", "services": {"files": "up", "vnc": "up", "comfyui": "starting", "opencode": "off", "terminal": "up", "vllm": {"status": "starting", "model": "Qwen/Qwen3-8B-FP8"}, "dashboard": "up", "mcp": {"status": "up"}, "blender": "up", "freecad": "up"}}
  ```

  `down` means the process failed; its log is in `/var/log/sandburg/<name>.log`. For `mcp`, any MCP servers that aren't connected yet are listed under `unhealthy`; for `vllm`, `model` names the model it serves (only while vLLM is enabled; switched off it reads just `off`). A script can wait for HTTP 200 from `/health`.

- **Blender tools don't respond:** Check that port 9876 is listening. On the desktop, press `N` in Blender, open the *MCP for Blender* tab and click *Start MCP Server* if needed.
- **FreeCAD tools don't respond:** Check that port 9875 is listening. On the desktop, open the *MCP Addon* workbench and click *Start RPC Server*. Close any first-run dialog that may be open.
- **ComfyUI doesn't respond after the first start:** PyTorch is still being installed on the volume, see `comfyui.log`. Voice waits for this setup and vice versa.
- **vLLM doesn't answer, or `/health` reads `down`:** `/health` lists which service failed; the overall status is `down` as soon as one enabled service is, even if everything else works. For `vllm`, see `vllm.log`: a model id that doesn't exist, a gated model without `HF_TOKEN`, or not enough free GPU memory (ComfyUI loaded a model first, or `VLLM_GPU_MEMORY` too small for the model). After three failed starts it stays down; fix the cause, then `supervisorctl -c /opt/sandburg/supervisord.conf restart vllm`.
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
| `docs/runpod-template.md`, `docs/vast-template.md` | Template texts and setup for RunPod and Vast.ai |
| `docs/self-hosting.md` | Running locally or on your own server |
| `.github/workflows/build.yml` | Image build to GHCR |

**Adding a service:**

1. Install it in the `Dockerfile`.
2. Add it under `mcpServers` in `rootfs/opt/sandburg/mcp-proxy.template.json`. The key becomes the path `/<name>/mcp`.
3. Add an `ENABLE_…` switch in `rootfs/opt/sandburg/bin/entrypoint.sh`, and a card with that `flag` in `rootfs/opt/sandburg/mafl/config.template.json` (dashboard).
4. Add it to the plugin (`plugin/.claude-plugin/plugin.json`).
5. Add it to `SERVICES` in `assets/architecture.py` and run the script to update the diagram.

If the service depends on a GUI application, also add a startup script and a `[program:…]` block in `supervisord.conf`. A web interface listens on `BACKEND_ADDR` (`127.0.0.2`) and gets a row in `web_routes` in `rootfs/opt/sandburg/bin/entrypoint.sh`, which puts it behind the reverse proxy.

## Running locally or on your own server

Sandburg also runs with `docker compose`, on your own machine or on a GPU server that joins your tailnet like a pod. See [docs/self-hosting.md](docs/self-hosting.md), which also covers switching the plugin between pod, local container and server.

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
