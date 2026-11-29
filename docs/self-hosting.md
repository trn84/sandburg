# Running Sandburg yourself

The Sandburg also runs without RunPod, with Docker and the [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html): on your own machine, or on a GPU server that joins your tailnet like a pod. Both use `docker-compose.yml` from this repository.

- [On your own machine](#on-your-own-machine)
- [On a server with Tailscale](#on-a-server-with-tailscale)
- [Switching the plugin](#switching-the-plugin)

## On your own machine

```bash
cp .env.example .env      # leave TS_AUTHKEY empty, set SANDBURG_TOKEN
docker compose pull       # prebuilt image from ghcr.io/trn84/sandburg:latest
docker compose up -d
# Dashboard: http://localhost:8080               (DASHBOARD_PORT in .env)
# MCP:     http://localhost:9090/<service>/mcp
# Files:   http://localhost:8090                 (user sandburg, password = token)
# Desktop: http://localhost:6080/vnc.html
# ComfyUI: http://localhost:8188
# OpenCode: http://localhost:4096                (with ENABLE_OPENCODE=1)
# Terminal: http://localhost:7681                (with ENABLE_TERMINAL=1)
```

To build the image yourself instead, run `docker compose up -d --build`. Run `pull` explicitly when you want the GHCR image: if the image is missing locally, `up` builds it instead of pulling it. Set `SANDBURG_IMAGE` in `.env` to use a different image or tag.

For your own OpenCode settings, such as an extra LLM provider, copy `opencode.jsonc.example` to `opencode.jsonc` and set `OPENCODE_CONFIG_FILE=./opencode.jsonc` in `.env`. Both `.env` and `opencode.jsonc` are gitignored.

`docker compose up` reads `.env` through `env_file`, with or without `-d`. After changing `.env`, run `docker compose up -d` again, which recreates the container. `docker compose restart` keeps the old values. Logs: `docker compose logs -f`.

The ports are only published on `127.0.0.1`, and the volume is the `workspace/` folder next to `docker-compose.yml`. The web interfaces have no passwords: being on the same machine is the login, as the tailnet is on a pod. That also means every user account on the machine can open them, including the desktop and the web terminal (a root shell in the container). Run it this way only on a machine you don't share; on a shared one, use Tailscale (below) and leave the machine out of it.

The GPUs are passed in through [CDI](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/cdi-support.html) (`nvidia.com/gpu=all`). This needs Docker 25 or newer and the CDI spec of the NVIDIA Container Toolkit, which recent versions generate on their own: `nvidia-ctk cdi list` should list `nvidia.com/gpu=all`, otherwise create it with `sudo nvidia-ctk cdi generate --output=/var/run/cdi/nvidia.yaml`. With the older `driver: nvidia` reservation, a host with cgroup v2 and the systemd cgroup driver takes the GPU away from the container on every `systemctl daemon-reload` (e.g. after package updates), and Blender, ComfyUI and `nvidia-smi` then fail with `Failed to initialize NVML: Unknown Error`. CDI avoids that. If the driver is updated, the spec has to be regenerated.

## On a server with Tailscale

On a GPU server, the container joins your tailnet just like a pod. Start it as [on your own machine](#on-your-own-machine), with the repository and `.env` on the server, but set a Tailscale auth key in `.env`:

```bash
TS_AUTHKEY=tskey-auth-...   # Reusable + Ephemeral, see .env.example
TS_HOSTNAME=sandburg-server # a different name if you also run a pod
```

Tailscale only makes outgoing connections, so the server needs no open port and no firewall rule. Everything is then reachable as on a pod: the dashboard at `http://sandburg-server`, the other interfaces at `http://sandburg-server:<port>`. As on a pod, the web interfaces need no password: your tailnet is the login, so limit access to your own devices with a [Tailscale ACL](https://tailscale.com/kb/1018/acls).

By default the container also listens on all its interfaces, so that docker compose can publish the ports on the server's `127.0.0.1`. Everyone with an account on the server could then open the web interfaces there, or through the container's Docker address. On a server you share, set `BIND_ADDR=127.0.0.1` in `.env`: the services then only listen where Tailscale reaches them, and the published ports stay unused.

In the plugin, the address is the Tailscale name (`TS_HOSTNAME`) and the token is the server's.

## Switching the plugin

Under `/plugin` → **Installed** → *sandburg* → **Configure options** (or `/plugin configure sandburg@sandburg`), enter:

| | Address | Token |
|---|---|---|
| Pod | its Tailscale name (`TS_HOSTNAME`, default `sandburg`) | the pod's token (`SANDBURG_TOKEN` on RunPod, or `/workspace/.sandburg-token` on the pod) |
| Local container | `127.0.0.1` | `SANDBURG_TOKEN` from your `.env` (or `workspace/.sandburg-token` if you left it empty) |
| Server with Tailscale | its Tailscale name (`TS_HOSTNAME`) | `SANDBURG_TOKEN` from the server's `.env` (or `workspace/.sandburg-token` on the server) |

In the VS Code extension, `/plugin` is not available. There, set the values in a terminal instead, e.g. for the local container (run in the repository, takes the token from `.env`):

```bash
printf '{"host":"127.0.0.1","token":"%s"}' "$(grep '^SANDBURG_TOKEN=' .env | cut -d= -f2-)" |
    claude plugin configure sandburg@sandburg --values-stdin
```

and back to the pod with `{"host":"sandburg","token":"<the pod's token>"}`.

Then start a new Claude Code session. The MCP servers connect with the new values, and the `sandburg` command only picks them up at session start. If you use the same `SANDBURG_TOKEN` everywhere, only the address changes when you switch.
