# Sandburg – Claude Code plugin

Connects Claude Code to a running Sandburg (the Docker image from this repository,
e.g. on RunPod, reachable via Tailscale). The plugin connects all of the Sandburg's MCP servers
(Blender, FreeCAD, KiCad, build123d, Inkscape, OpenModelica, ngspice, ComfyUI, Browser, Voice), ships a
skill that explains the folders and workflows on the Sandburg to Claude, and the
`sandburg` command for uploading and downloading files.

## Installation

```bash
claude plugin marketplace add trn84/sandburg
claude plugin install sandburg@sandburg
```

Or in a running Claude Code session: `/plugin marketplace add trn84/sandburg`, then `/plugin install sandburg@sandburg`.

After installing, set the Sandburg's address (default `sandburg`) and the token from
`/workspace/.sandburg-token` in a Claude Code session with `/plugin configure sandburg@sandburg`.
For a local docker compose container, the address includes the proxy port: `127.0.0.1:8080`.
The token is stored in the system keychain. A session-start hook also writes address and token to
`~/.config/sandburg/config` (readable only by you), because the `sandburg` command could
not reach them otherwise.

Both values can be changed later under `/plugin` → **Installed** tab → *sandburg* →
**Configure options**.

Plugin 0.3.0 reaches everything through the Sandburg's reverse proxy
(`http://<address>/<service>/mcp`, files at `http://<address>/files/`), so it needs an image with
that proxy. For an older image, which used ports 9090 and 8090, stay on plugin 0.2.0; `sandburg
status` tells you when it meets such an image.

## The `sandburg` command

```bash
sandburg status                      # check reachability, the token, and each service's state
sandburg ls freecad                  # list a folder on the Sandburg
sandburg get freecad/part.stl        # download a file (folders arrive as .zip)
sandburg put drawing.step freecad/   # upload a file
```

Privacy: the plugin only talks to your own Sandburg. It sends no data to
third parties.
