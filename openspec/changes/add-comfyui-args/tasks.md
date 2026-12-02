# Tasks

Checks marked "test container" run the image without a GPU (arm64 is fine). Checks marked "GPU pod" need a built x86_64 image on a pod with an NVIDIA GPU.

## 1. Launch options

- [x] 1.1 `Dockerfile`: add `COMFYUI_ARGS=` (empty) to the `ENV` block next to `ENABLE_COMFYUI`; verify with `git diff Dockerfile` and that the Dockerfile still parses
- [x] 1.2 `start-comfyui.sh`: read `COMFYUI_ARGS`, log it when non-empty, and pass it to `main.py` word-split (like `VLLM_ARGS`, with a `shellcheck disable=SC2086` note) *before* Sandburg's own `--listen`/`--port`, so ComfyUI's parser keeps Sandburg's values (last one wins); keep the automatic `--cpu`. Verify `bash -n` and `shellcheck`, and in the test container that `ps` shows the extra options with `COMFYUI_ARGS=--preview-method auto`, that without it the command line is unchanged, and that with `COMFYUI_ARGS=--listen 0.0.0.0 --port 9000` `ss -ltn` still shows only `127.0.0.2:8188` and `http://<host>/comfyui/` loads
  - Verified locally, not in a full test container (the image wasn't built): a harness ran the script with stubs and bash 5 (command line unchanged without `COMFYUI_ARGS`; extra options placed before `--listen`/`--port`; `--cpu` kept), and ComfyUI's own parser (`comfy/cli_args.py`, current master) resolved `--listen 0.0.0.0 --port 9000 --listen 127.0.0.2 --port 8188` to `127.0.0.2:8188`. `shellcheck` is clean.
- [ ] 1.3 Test container: with `COMFYUI_ARGS=--no-such-option`, verify `comfyui.log` shows ComfyUI's argument error, `/health` reports `comfyui` as `down` after the retries, and the other services stay `up`
- [x] 1.4 Docs: a `COMFYUI_ARGS` row in the README's configuration table, a sentence in the README's ComfyUI section (e.g. `--fast` on GPUs with FP8 such as L40S, H100 or RTX PRO 6000, `--lowvram` on small GPUs; options are split on whitespace, `--listen`/`--port` can't be changed), a commented `# COMFYUI_ARGS=` under `ENABLE_COMFYUI` in `.env.example`, and `COMFYUI_ARGS` in the optional variables of `docs/runpod-template.md`; verify `grep -rn COMFYUI_ARGS` outside `openspec/` finds all four places

## 2. Integration

- [ ] 2.1 GPU pod with `ENABLE_COMFYUI=1 COMFYUI_ARGS=--fast`: verify the log names `--fast`, ComfyUI reports the fast option at start, and `run_workflow` with `flux2-klein-t2i.json` through the MCP server returns an image
