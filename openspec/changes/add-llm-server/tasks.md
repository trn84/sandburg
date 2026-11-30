# Tasks

Work happens on a new branch `feature/llm-server` based on `feature/web-terminal` (design D9). Checks marked "GPU pod" need a built x86_64 image (workflow dispatch with a tag, as for `:dev`) running on a pod with an NVIDIA GPU, e.g. RunPod.


> **Note from `add-reverse-proxy`:** once that change is in, the services listen on `BACKEND_ADDR` (`127.0.0.2`) behind Caddy instead of on `BIND_ADDR`. For this change that means: vLLM binds `--host "$BACKEND_ADDR"` (3.1); the API gets a `llm|8000||strip|` row in `web_routes` in `entrypoint.sh` (with the `ENABLE_LLM` flag), so it is `http://<host>/llm/v1`; no compose port (6.1) and no tunnel port (6.5); the dashboard card shows `http://${TS_HOSTNAME}/llm/v1` (5.1); and the OpenCode provider's `baseURL` is `http://127.0.0.2:8000/v1` (4.1). The branch base is `main`, not `feature/web-terminal`. Update tasks and specs with these before implementing.
## 1. Defaults and enablement

- [ ] 1.1 Create the branch from `feature/web-terminal`; verify `git log --oneline -1` shows the web terminal commits as base
- [ ] 1.2 `Dockerfile`: add `ENABLE_LLM=0`, `VLLM_VERSION=0.34.0`, `LLM_MODEL=Qwen/Qwen3-8B-FP8`, `LLM_GPU_MEMORY=0.5`, `LLM_ARGS="--enable-auto-tool-choice --tool-call-parser hermes --reasoning-parser qwen3 --max-model-len 32768"`, `VLLM_NO_USAGE_STATS=1` to the `ENV` block and `8000` to `EXPOSE` and its comment; verify the Dockerfile parses with `podman build --target mafl`
- [ ] 1.3 `entrypoint.sh`: add `ENABLE_LLM` to the known variables; normalise it to exactly `0`/`1`; with `1`, require `nvidia-smi -L` to succeed and `LLM_GPU_MEMORY` to be a number in (0, 1], otherwise log an ERROR naming the reason and export `ENABLE_LLM=0`; add a summary line with the API URL. Verify with a harness over the extracted block (stubbing `nvidia-smi`) for: unset, `0`, `true`, `1` without GPU, `1` with `LLM_GPU_MEMORY=0`, `1.5`, `abc`, `1` with GPU and `0.5` (expected: off ×7, on)

## 2. Installation on the volume

- [ ] 2.1 Add `rootfs/opt/sandburg/bin/setup-llm.sh`: venv `/workspace/.sandburg/llm-venv`, `UV_CACHE_DIR=/workspace/.cache/uv-llm`, `uv pip install "vllm==${VLLM_VERSION}" --torch-backend=auto`, stamp with vLLM and Python versions, `uv cache prune` at the end; no `use_torch_cache`/`lock_torch_venvs`. Verify `bash -n`, and in an arm64 test container (no GPU needed for installing): first run installs and writes the stamp, a second run finishes in seconds without downloading, and a pre-existing `/workspace/.cache/uv-torch/<dir>` and `comfyui-venv` are untouched
- [ ] 2.2 Document the volume usage (environment and model sizes, where to delete them) in README's optional services section; verify the paths match `setup-llm.sh`

## 3. Server process

- [ ] 3.1 Add `rootfs/opt/sandburg/bin/start-llm.sh`: `idle` unless `ENABLE_LLM=1`; run `setup-llm.sh`; `export VLLM_API_KEY="$SANDBURG_TOKEN"`; `exec` `vllm serve "$LLM_MODEL" --host "$BIND_ADDR" --port 8000 --served-model-name "$LLM_MODEL" --gpu-memory-utilization "$LLM_GPU_MEMORY" $LLM_ARGS`; log model, address and share (never the key). Verify `bash -n` and that with `ENABLE_LLM=0` it idles with one log line in the test container
- [ ] 3.2 Add `[program:llm]` to `supervisord.conf` (log `/var/log/sandburg/llm.log`, `startsecs=30`, default `startretries`, `stopasgroup`/`killasgroup`); verify in the test container that it idles when off and, with a model that cannot load, ends as FATAL after three attempts instead of looping
- [ ] 3.3 Add port 8000 to the port list in `sandburg-status`; verify the output lists it (GPU pod)
- [ ] 3.4 GPU pod: verify the API scenarios from the spec: `/v1/models` gives 401 without or with a wrong key and lists `Qwen/Qwen3-8B-FP8` with the token; a chat completion works; a request with a function tool returns `tool_calls`; `nvidia-smi` shows at most about half the GPU memory; `ss -ltn` shows `BIND_ADDR:8000`; the token is not in `/var/log/sandburg/llm.log` or `ps` output
- [ ] 3.5 GPU pod: verify failure handling: an invalid `LLM_MODEL` ends FATAL with vLLM's error in the log while the dashboard, files and MCP proxy keep working; a restart with the same volume starts without installing or downloading (log and timing)

## 4. OpenCode provider

- [ ] 4.1 `start-opencode.sh`: when `ENABLE_LLM=1`, add the "Sandburg (local)" provider (`package` openai-compatible, `baseURL` `http://127.0.0.1:8000/v1`, `apiKey` `{env:SANDBURG_TOKEN}`, the model with context limit taken from `--max-model-len` in `LLM_ARGS`, default 32768) and `model: {providerID: "sandburg", model: $LLM_MODEL}` to the generated config. Verify by running the extracted `jq` generation for `ENABLE_LLM=0` (no provider, no model key) and `1` (both present, no token value in the file)
- [ ] 4.2 GPU pod with `ENABLE_OPENCODE=1`: verify the local model is the default for a new session, answers a prompt, and lists files in `/workspace/projects` through a tool call; with an own `OPENCODE_CONFIG_CONTENT` naming another model, that model is the default and the local one is still selectable
- [ ] 4.3 Add a short "Local model" paragraph to the OpenCode section of the README (provider name, default, how to override); verify it matches the generated config

## 5. Dashboard card

- [ ] 5.1 Add the LLM card to `rootfs/opt/sandburg/mafl/config.template.json` in a new "APIs" group: flag `ENABLE_LLM`, title "LLM", description with `http://${TS_HOSTNAME}:8000/v1` and "API key: token", icon `mdi:brain`, no link. Verify with the dashboard generation harness that the card (and the group) appear only for an effective `ENABLE_LLM=1`, and that a local Mafl build loads the result

## 6. Compose, environment and documentation

- [ ] 6.1 `docker-compose.yml`: publish `"${PUBLISH_ADDR:-127.0.0.1}:8000:8000"` with the other protected ports; verify with `uvx podman-compose config` (default `127.0.0.1:8000`, `PUBLISH_ADDR` respected)
- [ ] 6.2 `.env.example`: `ENABLE_LLM=0` and commented `LLM_MODEL`, `LLM_GPU_MEMORY`, `LLM_ARGS`, `HF_TOKEN` with one-line explanations; verify the file still loads in `podman-compose config`
- [ ] 6.3 `README.md`: interfaces list (`http://sandburg:8000/v1`, token as API key), environment table rows, a GPU memory paragraph (fixed share, effect on ComfyUI/Blender/Voice, larger models for 48–80 GB GPUs), Security note (token-protected; `/health` and `/metrics` open) and the RunPod never-expose list; verify every variable and path named exists in the code
- [ ] 6.4 `TODOS.md`: remove the "An LLM on the pod's GPU" item (or reduce it to what stays open, e.g. sleep mode); verify the remaining text is accurate
- [ ] 6.5 `docs/self-hosting.md`: port 8000 in the tunnel examples and `PUBLISH_ADDR` text; verify consistency with `docker-compose.yml`

## 7. Integration check on a GPU pod

- [ ] 7.1 Build a tagged image (workflow dispatch, e.g. tag `llm`) and start it on a GPU pod with `ENABLE_LLM=1`, `ENABLE_OPENCODE=1`; verify first start (install, download, API up), dashboard LLM card, OpenCode default model, and a FLUX.2 image in ComfyUI while the model is loaded
- [ ] 7.2 Verify on the same pod with `ENABLE_LLM` unset: no port 8000, no card, no provider, nothing new on the volume
- [ ] 7.3 Record the GPU, driver version and timings (install, download, load) in the PR, and the driver requirement in the README if one shows up

## Workflow follow-up

- Open the PR against `feature/web-terminal` (retarget as the stack merges).
- Archive the change after the PR is merged and the GPU pod checks pass.
