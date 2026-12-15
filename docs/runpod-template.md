# Sandburg

A workshop in the cloud for Claude Code: Blender, FreeCAD, KiCad, build123d, Inkscape, OpenModelica, ngspice, ComfyUI and a browser on a GPU pod, each with a ready-to-use MCP server.

## Description

Sandburg turns a RunPod GPU pod into a remote workshop for [Claude Code](https://claude.com/claude-code). The pod joins your Tailscale network, so no port is open to the internet. Your local Claude Code then works with the programs on the pod as if they were installed on your machine: it models parts in FreeCAD or build123d, renders scenes in Blender on the GPU, designs circuit boards in KiCad, simulates circuits and physical systems, and generates images with FLUX.2 [klein] in ComfyUI. The files it creates are downloaded to your machine on their own.

Blender, FreeCAD and the browser run visibly on a virtual desktop, which you can watch and take over in your browser. OpenCode, an agent in the browser for any LLM, and a web terminal with zsh are on by default. Image generation in ComfyUI (`ENABLE_COMFYUI=1`), a language model on the GPU with vLLM that OpenCode uses without any cloud API (`ENABLE_VLLM=1`), and speech output in 10 languages with voice cloning and transcription (`ENABLE_VOICE=1`) are optional. A dashboard at `http://sandburg/` links to all of it; the web interfaces need no password, because your tailnet is the login.

Source and full documentation: <https://github.com/trn84/sandburg>

## Getting Started

### Dependencies

* A [Tailscale](https://tailscale.com) account (the free plan is enough), with the machine running Claude Code in the same tailnet.
* [Claude Code](https://claude.com/claude-code) on your machine.
* Two RunPod secrets, created once under **Secrets** with exactly these names:

| Secret name | Value |
|---|---|
| `ts_authkey` | A Tailscale auth key from <https://login.tailscale.com/admin/settings/keys>. Tick **Reusable** and **Ephemeral**, and give it the tag `tag:sandburg` (see [Security](#security)). |
| `sandburg_token` | A long random string, e.g. the output of `openssl rand -hex 24`. At least 16 characters, only `A-Z a-z 0-9 . _ ~ -`. |

The template reads them as `{{ RUNPOD_SECRET_ts_authkey }}` and `{{ RUNPOD_SECRET_sandburg_token }}`, so the key and the token never appear in plain text in the template or in your pod's settings. Create both before you deploy.

### Using the template

1. Deploy a pod from this template.
   * **GPU:** any NVIDIA GPU. 24 GB of VRAM or more leaves room for ComfyUI and Blender at the same time.
   * **Volume:** keep the template's volume (100 GB at `/workspace`). It holds your projects, the models (about 32 GB with speech output) and the browser profile. Attach a network volume instead if your data should survive terminating the pod.
   * **Ports:** expose none. Everything goes through Tailscale.
   * **Optional variables:** `ENABLE_COMFYUI=1`, `ENABLE_VOICE=1`, `ENABLE_VLLM=1` (model: `VLLM_MODEL`), an API key for OpenCode such as `OPENROUTER_API_KEY` (best as a secret too), `ENABLE_OPENCODE=0` or `ENABLE_TERMINAL=0` to switch those off, `ENABLE_BLENDER=0`, `ENABLE_KICAD=0` … to switch off services you don't need, `TS_HOSTNAME` for a different name in your tailnet (default `sandburg`).
2. Wait for the first start. With `ENABLE_COMFYUI=1`, PyTorch (about 8 GB) and FLUX.2 klein (about 12.5 GB) are downloaded to the volume once; later starts are fast.
3. Connect Claude Code on your machine:

```
claude plugin marketplace add trn84/sandburg
claude plugin install sandburg@sandburg
```

4. In a Claude Code session, run `/plugin configure sandburg@sandburg`. Enter `sandburg` as the address (or your `TS_HOSTNAME`) and the value of your `sandburg_token` secret as the token. Claude can now use all services.

From any device in your tailnet you can also open the following. The web interfaces need no password: your tailnet is the login.

| What | Address | Login |
|---|---|---|
| Dashboard with links to everything below | `http://sandburg/` | – |
| Desktop with Blender, FreeCAD and the browser | `http://sandburg/vnc/` | – |
| Files | `http://sandburg/files/` | – |
| ComfyUI | `http://sandburg/comfyui/` | – |
| OpenCode | `http://sandburg:4096/` | – |
| Web terminal | `http://sandburg/terminal/` | – |
| vLLM API (with `ENABLE_VLLM=1`) | `http://sandburg/vllm/v1` | token as API key |
| Which services are up (status page) | `http://sandburg/status` | – |
| The same as JSON | `http://sandburg/health` | – |

Everything goes through one reverse proxy on the pod. With HTTPS certificates enabled in your tailnet, the same paths also work at `https://sandburg.<your-tailnet>.ts.net/`.

### Security

Your tailnet is the boundary. Anyone in it can open the web interfaces, including the web terminal, and anyone with the token can use the MCP servers. Don't expose ports in RunPod: the web interfaces have no passwords.

Tailscale's default policy lets every device reach every other one on every port: the pod could reach your laptops and servers, and your devices could reach the pod's internal ports, such as Blender's and FreeCAD's bridges, which have no authentication. Restrict the pod with an ACL. Under **Access controls** in Tailscale (<https://login.tailscale.com/admin/acls/file>), declare the tag and replace the default grant `{"src": ["*"], "dst": ["*"], "ip": ["*"]}` with these two. Leave the rest of the policy as it is.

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

Then create the auth key with **Tags:** `tag:sandburg` (the tag can only be picked once it is in `tagOwners`).

* **Everything still works:** the dashboard, the web interfaces, MCP, OpenCode and the vLLM API all go through ports 80, 443 and 4096. The internal ports are closed to the tailnet.
* **Check before you save:** devices that already carry a tag, an exit node and a subnet router were covered by the default grant and need rules of their own. With other people in your tailnet, write your e-mail address instead of `autogroup:member` in the second grant.
* **Check after the start:** under **Machines**, the pod should show the tag `tag:sandburg`. If it shows your account instead, it joined with a key without the tag and the ACL doesn't apply to it.

The [README](https://github.com/trn84/sandburg#restricting-the-sandburg-with-an-acl) has the details, including a test that checks the rules on every save.

## Help

* **`sandburg` is not found:** check that your machine is in the same tailnet and the pod shows up in `tailscale status`. If an old pod with the same name is still listed, the new one is called `sandburg-1`; ephemeral auth keys avoid this.
* **The plugin reports 401:** the token in the plugin doesn't match your `sandburg_token` secret. Run `/plugin configure sandburg@sandburg` again.
* **ComfyUI doesn't respond after the first start:** PyTorch is still being installed, see `/var/log/sandburg/comfyui.log`. FLUX.2 klein downloads in the background (`comfyui-models-setup.log`).
* **Blender or FreeCAD tools don't respond:** open the desktop and check that the MCP server is running in the program.

In the RunPod web terminal, this shows processes, ports, the proxy, Tailscale and the GPU:

```
sandburg-status
tail -f /var/log/sandburg/comfyui.log   # or blender.log, freecad.log, voice-setup.log, opencode.log, mafl.log, terminal.log, caddy.log
```

## Authors

Bugra Turan
[@trn84](https://github.com/trn84)

## Version History

* 0.1.0 (2026-11)
    * One reverse proxy (Caddy) for everything: a path per service (`/files/`, `/vnc/`, `/comfyui/`, `/terminal/`, `/<service>/mcp`), HTTPS with a Tailscale certificate, and a status page at `/status` (JSON at `/health`) showing which services are up. Needs plugin 0.3.0
    * The web interfaces need no passwords any more: the tailnet is the login, and the proxy blocks requests for foreign host names
    * Dashboard with a card per enabled service, optional web terminal (zsh with Powerlevel10k)
    * ComfyUI comes with FLUX.2 [klein] 4B instead of the optional Hunyuan3D image-to-3D model
    * Far fewer settings
    * Speech output with Qwen3-TTS instead of Kokoro: German and 9 more languages, voices from a description, voice cloning
* 2026-10
    * Initial release
