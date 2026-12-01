# Tasks

Work happens on branch `feature/vllm`, based on `main` (design D10). Checks marked "GPU pod" need a built x86_64 image (workflow dispatch with a tag, as for `:dev`) running on a pod with an NVIDIA GPU, e.g. RunPod. Checks marked "test container" run the image without a GPU (arm64 is fine for scripts that don't need CUDA).

## 1. Service defaults

- [x] 1.1 Create the branch `feature/vllm` from `main`; verify `git log --oneline -1` shows the current `main` head (`b455411`)
- [x] 1.2 `Dockerfile`: `ENABLE_COMFYUI=0`, `ENABLE_OPENCODE=1`, `ENABLE_TERMINAL=1` (Voice stays `0`) and the section comments; verify with `git diff Dockerfile`
- [x] 1.3 Terminal switch reads like the others: drop the exact-`1` block in `entrypoint.sh` and use `enabled ENABLE_TERMINAL` in `start-terminal.sh`; verify `bash -n` on both and that `enabled` gives on for `1`, `true`, empty and unset and off for `0` and `no`
- [x] 1.4 Docs for the new defaults: `.env.example`, README (service table, RunPod settings, interfaces, OpenCode steps, optional services, variables table, terminal security note), `docker-compose.yml` comments, `docs/runpod-template.md`, `docs/self-hosting.md`; verify `grep -rn "ENABLE_TERMINAL=1\|ENABLE_OPENCODE=1"` outside `openspec/` only finds the new defaults
- [ ] 1.5 Test container without any `ENABLE_*` variable: verify `/health` shows `terminal` and `opencode` running and `comfyui` `off`, the dashboard has Terminal and OpenCode cards and no ComfyUI card, `comfyui-models-setup.log` says ComfyUI is disabled, nothing is created under `/workspace/.cache/uv-torch`, and the ComfyUI MCP service answers with the "enable it" placeholder; with `ENABLE_TERMINAL=0 ENABLE_OPENCODE=0` neither has a route (`/terminal/` 404) or card
- [x] 1.6 README: add a short note on the changed defaults (ComfyUI now needs `ENABLE_COMFYUI=1`) where users upgrading will see it, e.g. the RunPod section; verify it matches the Dockerfile

## 2. Enablement

- [x] 2.1 `Dockerfile`: add `ENABLE_VLLM=0`, `VLLM_VERSION=0.34.0`, `VLLM_MODEL=Qwen/Qwen3-8B-FP8`, `VLLM_GPU_MEMORY=0.5`, `VLLM_ARGS="--enable-auto-tool-choice --tool-call-parser hermes --reasoning-parser qwen3 --max-model-len 32768"`, `VLLM_NO_USAGE_STATS=1` to the `ENV` block (no `EXPOSE` change); verify the Dockerfile parses with `podman build --target mafl`
- [x] 2.2 `entrypoint.sh`: add `ENABLE_VLLM` to the known variables; if `enabled ENABLE_VLLM`, require `nvidia-smi -L` to succeed and `VLLM_GPU_MEMORY` to be a number in (0, 1], otherwise log an ERROR naming the reason; export exactly `ENABLE_VLLM=0`/`1`. Verify with a harness over the extracted block (stubbing `nvidia-smi`) for: unset with Dockerfile default `0`, `0`, `no`, `1` without GPU, `1` with `VLLM_GPU_MEMORY=0`, `1.5`, `abc`, `true` with GPU and `0.5`, `1` with GPU and `0.5` (expected: off ×7, on ×2), and that `VLLM_MODEL=x` triggers no typo warning

## 3. Installation and server process

- [x] 3.1 Add `rootfs/opt/sandburg/bin/setup-vllm.sh`: venv `/workspace/.sandburg/vllm-venv`, `UV_CACHE_DIR=/workspace/.cache/uv-vllm`, `uv pip install "vllm==${VLLM_VERSION}" --torch-backend=auto`, stamp with vLLM and Python versions, `uv cache prune` at the end; no `use_torch_cache`/`lock_torch_venvs`. Verify `bash -n`, and in the test container: first run installs and writes the stamp, a second run finishes in seconds without downloading, a pre-existing `/workspace/.cache/uv-torch/<dir>` and `comfyui-venv` are untouched, and whether `vllm --version` with `VLLM_MODEL` set logs an unknown-variable warning (record the result in design D3)
- [x] 3.2 Add `rootfs/opt/sandburg/bin/start-vllm.sh`: `idle` unless `ENABLE_VLLM=1`; run `setup-vllm.sh`; copy `VLLM_MODEL`, `VLLM_GPU_MEMORY`, `VLLM_ARGS` into locals and `unset` them and `VLLM_VERSION`; `export VLLM_API_KEY="$SANDBURG_TOKEN"`; `exec vllm serve "$model" --host "$BACKEND_ADDR" --port 8000 --served-model-name "$model" --gpu-memory-utilization "$share" $args`; log model, address and share (never the key). Verify `bash -n` and that with `ENABLE_VLLM=0` it idles with one log line in the test container
- [x] 3.3 Add `[program:vllm]` to `supervisord.conf` (log `/var/log/sandburg/vllm.log`, `startsecs=30`, default `startretries`, `stopasgroup`/`killasgroup`); verify in the test container that it idles when off and, with `ENABLE_VLLM=1` forced past the GPU check and a model that cannot load, ends as FATAL after three attempts instead of looping
- [ ] 3.4 Add port 8000 to the port list in `sandburg-status`; verify the output lists `127.0.0.2:8000` (GPU pod)

## 4. Reverse proxy route and status

- [x] 4.1 `entrypoint.sh`: add the route mode `stream` (like `strip`, but without `encode` and with `flush_interval -1` on `reverse_proxy`) and the row `vllm|8000|ENABLE_VLLM|stream||vllm` to `web_routes`; extend the mode comment. Verify with the entrypoint harness that the generated routes pass `caddy validate`, contain `handle_path /vllm/*` with `flush_interval -1` and no `encode` only when `ENABLE_VLLM=1`, and that the path list (no dashboard) shows `/vllm/`
- [x] 4.2 Verify `/run/sandburg/services.json` lists `vllm` (program `vllm`, `127.0.0.2:8000`) with `enabled` matching the effective decision, and that `/health` reports `off` when disabled (test container)
- [ ] 4.3 GPU pod: verify the API scenarios from the spec through Caddy: `http://<host>/vllm/v1/models` gives 401 without or with a wrong key and lists `Qwen/Qwen3-8B-FP8` with the token; a chat completion works; `curl -N` with `"stream": true` prints chunks as they come (not all at the end); a request with a function tool returns `tool_calls`; `nvidia-smi` shows at most about half the GPU memory; `ss -ltn` shows `127.0.0.2:8000` only; the token is not in `/var/log/sandburg/vllm.log` or `ps` output; `/health` goes from `starting` to `up`
- [ ] 4.4 GPU pod: verify failure handling: an invalid `VLLM_MODEL` ends FATAL with vLLM's error in the log, `/health` shows `vllm: down`, and the dashboard, files, OpenCode and MCP keep working; a restart with the same volume starts without installing or downloading (log and timing)

## 5. OpenCode provider

- [x] 5.1 `start-opencode.sh`: when `ENABLE_VLLM=1`, add the "Sandburg (local)" provider (`package` openai-compatible, `baseURL` `http://${BACKEND_ADDR}:8000/v1`, `apiKey` `{env:SANDBURG_TOKEN}`, the model with context limit taken from `--max-model-len` in `VLLM_ARGS`, default 32768) and `model: {providerID: "sandburg", model: $VLLM_MODEL}` to the generated config. Verify by running the extracted `jq` generation for `ENABLE_VLLM=0` (no provider, no model key) and `1` (both present, no token value in the file, context from a custom `--max-model-len 16384`), and load the `1` result with a local OpenCode 2 against a mock OpenAI-compatible server (as in design Context)
- [ ] 5.2 GPU pod with OpenCode at its default: verify the local model is the default for a new session, answers a prompt, and lists files in `/workspace/projects` through a tool call; with an own `OPENCODE_CONFIG_CONTENT` naming another model, that model is the default and the local one is still selectable
- [x] 5.3 Add a short "Local model" paragraph to the OpenCode section of the README (provider name, default, how to override, that it works once `/health` shows vLLM `up`); verify it matches the generated config

## 6. Dashboard card

- [x] 6.1 Add the vLLM card to `rootfs/opt/sandburg/mafl/config.template.json` in a new "APIs" group: flag `ENABLE_VLLM`, title "vLLM", description with `http://${HOST}/vllm/v1` and "API key: token", icon `mdi:brain`, no link. Verify with the dashboard generation harness that the card (and the group) appear only for an effective `ENABLE_VLLM=1`, and that a local Mafl build loads the result

## 7. Environment and documentation

- [x] 7.1 `.env.example`: `ENABLE_VLLM=0` in the optional services and commented `VLLM_MODEL`, `VLLM_GPU_MEMORY`, `VLLM_ARGS`, `HF_TOKEN` with one-line explanations; verify the file still loads in `uvx podman-compose config`
- [x] 7.2 `README.md`: service table row, interfaces list (`http://sandburg/vllm/v1`, token as API key), environment table rows, an optional-services paragraph (volume usage of `vllm-venv`, `uv-vllm` and the model, where to delete them; GPU memory: fixed share, effect on ComfyUI/Blender/Voice, larger models for 48–80 GB GPUs), Security note (token-protected; `/vllm/health` and `/vllm/metrics` open), troubleshooting (`/health` overall `down` when only vLLM failed); verify every variable and path named exists in the code
- [x] 7.3 `docker-compose.yml` comment, `docs/self-hosting.md` and `docs/runpod-template.md`: the API path with `ENABLE_VLLM=1`; verify consistency with the route table
- [x] 7.4 `TODOS.md`: remove the "An LLM on the pod's GPU" item (or reduce it to what stays open, e.g. sleep mode); verify the remaining text is accurate

## 8. Integration check on a GPU pod

- [ ] 8.1 Build a tagged image (workflow dispatch, e.g. tag `vllm`) and start it on a GPU pod with `ENABLE_VLLM=1` and `ENABLE_COMFYUI=1`; verify first start (install, download, API up), dashboard vLLM card, OpenCode default model, and a FLUX.2 image in ComfyUI while the model is loaded
- [ ] 8.2 Verify on the same pod with no `ENABLE_*` variables: no `/vllm/` route, no card, no provider, `/health` shows `vllm` and `comfyui` `off`, terminal and OpenCode running, nothing new on the volume
- [ ] 8.3 Record the GPU, driver version and timings (install, download, load) and how well Qwen3-8B handles the Sandburg's tools in OpenCode in the PR, and the driver requirement in the README if one shows up

## Workflow follow-up

- Open the PR against `main`; call out the changed defaults (BREAKING for pods relying on ComfyUI being on).
- Archive the change after the PR is merged and the GPU pod checks pass.
