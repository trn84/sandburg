# Sandburg on Vast.ai

A workshop in the cloud for Claude Code: Blender, FreeCAD, KiCad, build123d, Inkscape, OpenModelica, ngspice, ComfyUI and a browser on a GPU instance, each with a ready-to-use MCP server.

## Description

Sandburg turns a Vast.ai GPU instance into a remote workshop for [Claude Code](https://claude.com/claude-code). The instance joins your Tailscale network, so no port is open to the internet. Your local Claude Code then works with the programs on the instance as if they were installed on your machine: it models parts in FreeCAD or build123d, renders scenes in Blender on the GPU, designs circuit boards in KiCad, simulates circuits and physical systems, and generates images with FLUX.2 [klein] in ComfyUI. The files it creates are downloaded to your machine on their own.

Blender, FreeCAD and the browser run visibly on a virtual desktop, which you can watch and take over in your browser. OpenCode, an agent in the browser for any LLM, and a web terminal with zsh are on by default. Image generation in ComfyUI (`ENABLE_COMFYUI=1`), a language model on the GPU with vLLM that OpenCode uses without any cloud API (`ENABLE_VLLM=1`), and speech output in 10 languages with voice cloning and transcription (`ENABLE_VOICE=1`) are optional. A dashboard at `http://sandburg/` links to all of it; the web interfaces need no password, because your tailnet is the login.

The image is the same as on RunPod. Only the template settings differ, and how your data is kept (see [Your data](#your-data)).

Source and full documentation: <https://github.com/trn84/sandburg>

## Getting Started

### Dependencies

* A [Tailscale](https://tailscale.com) account (the free plan is enough), with the machine running Claude Code in the same tailnet.
* [Claude Code](https://claude.com/claude-code) on your machine.
* Two environment variables in your Vast.ai account, created once in the **Environment Variables** section of your [account settings](https://cloud.vast.ai/account/), or with `vastai create env-var <NAME> <value>`:

| Name | Value |
|---|---|
| `TS_AUTHKEY` | A Tailscale auth key from <https://login.tailscale.com/admin/settings/keys>. Tick **Reusable** and **Ephemeral**, and give it a tag such as `tag:sandburg` (see [Security](#security)). |
| `SANDBURG_TOKEN` | A long random string, e.g. the output of `openssl rand -hex 24`. At least 16 characters, only `A-Z a-z 0-9 . _ -`. |

Vast.ai stores these values encrypted and passes them to every instance you start, so the key and the token never appear in the template. It only accepts letters, digits and `_ - .` in a value: a token with `~`, which the Sandburg would allow, is refused there. Don't put them into a template's environment variables or Docker options instead: a public template shows them to everyone.

### Creating the template

Under **Templates → New Template**:

| Field | Value |
|---|---|
| Image Path:Tag | `ghcr.io/trn84/sandburg:latest` |
| Launch Mode | **Docker ENTRYPOINT**. With *SSH* or *Jupyter*, Vast.ai replaces the image's entrypoint with its own, and none of the Sandburg's services start. |
| Disk Space | 150 GB. On Vast.ai one disk holds everything: the image (about 11 GB), the browser profile and your projects, and what the optional services download on their first start: PyTorch for ComfyUI and speech output (about 8 GB), FLUX.2 klein (about 12.5 GB), the speech models (about 11 GB), vLLM with its default model (about 14 GB, plus its compile cache). The size can't be changed once the instance exists. |
| Ports | **none**. Leave out any `-p` option; everything goes through Tailscale. |
| Environment Variables | Optional: `ENABLE_COMFYUI=1`, `ENABLE_VOICE=1`, `ENABLE_VLLM=1` (model: `VLLM_MODEL`), an API key for OpenCode such as `OPENROUTER_API_KEY` (best in your account's environment variables too), `ENABLE_OPENCODE=0` to switch OpenCode off, `ENABLE_BLENDER=0`, `ENABLE_KICAD=0` … to switch off services you don't need, `TS_HOSTNAME` for a different name in your tailnet (default `sandburg`). |
| On-start Script | leave empty; it doesn't run in this launch mode |

**Keep the web terminal on** (it is by default; `ENABLE_TERMINAL=0` would switch it off): in the *Docker ENTRYPOINT* mode Vast.ai offers no SSH and no console into the instance, so the web terminal is your only shell on it.

### Renting an instance

1. Pick an offer with the template selected.
   * **GPU:** any NVIDIA GPU. 24 GB of VRAM or more leaves room for ComfyUI and Blender at the same time.
   * **CUDA:** with `ENABLE_COMFYUI=1` or `ENABLE_VOICE=1`, filter for a *Max CUDA* of **12.8** or higher. Both install PyTorch built for CUDA 12.8, which a host with an older driver can't run.
   * **Download speed:** each new host pulls the whole image first. A host with a fast connection (*Inet Down*, ideally 500 Mbps or more) is ready sooner.
   * **Secure Cloud:** consider it, see [Security](#security).
2. Wait for the first start. The image is pulled first. With `ENABLE_COMFYUI=1`, PyTorch and FLUX.2 klein are then downloaded to the instance's disk, which takes a while once. The instance log in the Vast.ai console shows when the instance has joined your tailnet (`In the tailnet as sandburg`).
3. Connect Claude Code on your machine:

```
claude plugin marketplace add trn84/sandburg
claude plugin install sandburg@sandburg
```

4. In a Claude Code session, run `/plugin configure sandburg@sandburg`. Enter `sandburg` as the address (or your `TS_HOSTNAME`) and your `SANDBURG_TOKEN` as the token. Claude can now use all services.

From any device in your tailnet you can also open the following. The web interfaces need no password: your tailnet is the login.

| What | Address | Login |
|---|---|---|
| Dashboard with links to everything below | `http://sandburg/` | – |
| Desktop with Blender, FreeCAD and the browser | `http://sandburg/vnc/` | – |
| Files | `http://sandburg/files/` | – |
| ComfyUI (with `ENABLE_COMFYUI=1`) | `http://sandburg/comfyui/` | – |
| OpenCode | `http://sandburg:4096/` | – |
| Web terminal | `http://sandburg/terminal/` | – |
| vLLM API (with `ENABLE_VLLM=1`) | `http://sandburg/vllm/v1` | token as API key |
| Which services are up (status page) | `http://sandburg/status` | – |
| The same as JSON | `http://sandburg/health` | – |

With HTTPS certificates enabled in your tailnet, the same paths also work at `https://sandburg.<your-tailnet>.ts.net/`.

### Your data

Everything lives on the instance's disk under `/workspace`, which belongs to that one instance on that one host. Vast.ai has no network volume that you could attach to the next instance on another host, as RunPod does.

* **Stopping** an instance keeps its disk, and you keep paying for the storage. It starts again only if its GPU hasn't been rented by someone else in the meantime; otherwise you wait or copy the data off.
* **Destroying** an instance deletes the disk. The next instance on a new host downloads PyTorch and the models again, which takes a while on first start.

The files Claude creates are downloaded to your machine anyway. Anything else you want to keep, such as projects you made on the desktop or in OpenCode, copy off through `http://sandburg/files/` before you destroy the instance.

### Security

Your tailnet is the boundary. Anyone in it can open the web interfaces, including the web terminal, and anyone with the token can use the MCP servers.

Vast.ai's hosts are run by many different providers, and whoever runs a host can look into the containers on it, including their environment variables. Assume that the host can read your `TS_AUTHKEY` and `SANDBURG_TOKEN`, and limit what they would be good for:

* **Tag the auth key** (`tag:sandburg`) and restrict the tag with an ACL, so that your own devices reach the instance only on the ports they need and the instance reaches nothing in your tailnet. A stolen key then only adds a machine that can't get anywhere. See the ACL below.
* **Use a token you don't use anywhere else,** and a new one if you stop trusting a host.
* **Don't log into important accounts** in the browser on the instance.
* For sensitive work, filter for **Secure Cloud**: hosts in certified data centres.

#### The ACL

Under **Access controls** in Tailscale (<https://login.tailscale.com/admin/acls/file>), declare the tag and replace the default grant `{"src": ["*"], "dst": ["*"], "ip": ["*"]}` with these two. Leave the rest of the policy as it is.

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

* **Everything still works:** the dashboard, the web interfaces, MCP, OpenCode and the vLLM API all go through ports 80, 443 and 4096. The internal ports, such as Blender's and FreeCAD's bridges, which have no authentication, are closed to the tailnet.
* **Check before you save:** devices that already carry a tag, an exit node and a subnet router were covered by the default grant and need rules of their own. With other people in your tailnet, write your e-mail address instead of `autogroup:member` in the second grant.
* **Check after the start:** under **Machines**, the instance should show the tag `tag:sandburg`. If it shows your account instead, it joined with a key without the tag and the ACL doesn't apply to it.

The [README](https://github.com/trn84/sandburg#restricting-the-sandburg-with-an-acl) has the details, including a test that checks the rules on every save.

The reverse proxy only listens on `127.0.0.1` inside the container, so even a port that Vast.ai maps from the image's `EXPOSE` line leads nowhere. Leave `BIND_ADDR` at its default and don't add `-p` options.

## Help

* **`sandburg` is not found:** check that your machine is in the same tailnet and the instance shows up in `tailscale status`. The instance log in the Vast.ai console shows whether Tailscale started, and why not. If an old instance with the same name is still listed, the new one is called `sandburg-1`; ephemeral auth keys avoid this.
* **Nothing starts at all, the log stays empty or shows an SSH or Jupyter setup:** the template's launch mode isn't *Docker ENTRYPOINT*.
* **The log says `TS_AUTHKEY not set`:** the variable is missing from your account's environment variables, or misspelled. The Sandburg warns about names it doesn't know.
* **The plugin reports 401:** the token in the plugin doesn't match your `SANDBURG_TOKEN`. Run `/plugin configure sandburg@sandburg` again.
* **A service doesn't respond:** `http://sandburg/status` shows which services are still starting and which failed; the log of each is in `/var/log/sandburg/<name>.log`.
* **ComfyUI doesn't respond after the first start:** PyTorch is still being installed, see `/var/log/sandburg/comfyui.log`. FLUX.2 klein downloads in the background (`comfyui-models-setup.log`). If it fails with a CUDA error, the host's driver is too old: rent one with a *Max CUDA* of 12.8 or higher.
* **Blender or FreeCAD tools don't respond:** open the desktop and check that the MCP server is running in the program.

In the web terminal, this shows processes, ports, the proxy, Tailscale and the GPU:

```
sandburg-status
tail -f /var/log/sandburg/comfyui.log   # or blender.log, freecad.log, voice-setup.log, vllm.log, opencode.log, mafl.log, terminal.log, caddy.log
```

## Authors

Bugra Turan
[@trn84](https://github.com/trn84)
