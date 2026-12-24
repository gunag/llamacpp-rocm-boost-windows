# llamacpp-rocm-boost

Weekly GitHub Actions build of a standalone **llama.cpp ROCm (HIP) backend for AMD RDNA4** on Windows, with the [stew675/llama-cpp-rdna-boosts](https://github.com/stew675/llama-cpp-rdna-boosts) patch set applied.

This repository does **not** store llama.cpp source or compiled binaries. It stores one workflow and two helper scripts. Every run fetches fresh sources, applies the patch set, compiles a zip, and publishes it as a GitHub Actions artifact.

Target GPU: **`gfx1200` (AMD Radeon RX 9060 XT)**. This binary is compiled for `gfx1200` only; an RX 9070 / 9070 XT (`gfx1201`) needs its own build.

## What the workflow does

1. Resolves the latest `stew675/llama-cpp-rdna-boosts` release via GitHub API.
2. Reads that release's `release.json` to get the upstream llama.cpp fork point, then resolves it to a full SHA.
3. Resolves the latest ROCm SDK version from AMD's `whl-next` Python index.
4. Creates a Python venv, installs `rocm==<version>` plus `rocm-sdk-*` and `cmake`/`ninja`, then expands the ROCm devel tree.
5. Fetches llama.cpp at the resolved base, clones the patch release at its tag, and applies the patches with `scripts/apply-all.sh` (`git am`). The resulting tree is verified against `release.json`.
6. Builds `llama-server.exe` and `llama-cli.exe` with AMD clang + Ninja (`GGML_HIP=ON`, `GPU_TARGETS=gfx1200`, `GGML_HIP_RCCL=0`, HIP graphs on).
7. Packages the binaries plus the required ROCm runtime DLL/kernel folders and a `build-info.txt` into a zip and uploads it as an artifact.

Nothing version-specific is hardcoded except `gfx1200`. `GGML_HIP_RCCL=0` is used because AMD's ROCm pip wheels do not ship rccl; single-GPU use is fully supported.

## Schedule and manual runs

- **Automatic**: every **Sunday at 03:00 UTC** via `on.schedule`.
- **Manual**: GitHub repo → **Actions** → **Build llama.cpp RDNA4 boosts (Windows, gfx1200)** → **Run workflow**.

Pushes to `main` do not start a build. Overlapping runs (for example a manual run while the weekly one is active) are cancelled automatically via `concurrency.cancel-in-progress`.

Scheduled workflows only run from the default branch and GitHub may pause them after about 60 days of repository inactivity. A manual run re-arms them. Scheduled runs can also be delayed under GitHub load.

Artifacts are kept for **30 days**.

## Downloading a build

Each successful workflow run also publishes a **GitHub Release** tagged
`rdna-<YYYYMMDD>-<run_number>` with the zip attached, so you can download it
publicly from the **Releases** tab without signing in. A copy is also uploaded
as an Actions artifact (30-day retention).

To get the latest from Actions instead:

1. Open the repo's **Actions** tab.
2. Pick a completed **Build llama.cpp RDNA4 boosts (Windows, gfx1200)** run.
3. Under **Artifacts**, download `llama-rocm-boost-<tag>-gfx1200`.

Both the Release zip and the Actions artifact unpack directly to the backend files (no nested zip).

The zip contains:

- `llama-server.exe`, `llama-cli.exe`, and all `ggml*`, `llama*`, `mtmd` DLLs
- minimal ROCm runtime (`amdhip64_7.dll`, `amd_comgr.dll`, `hipblas.dll`, `rocblas.dll`, `libhipblaslt.dll`, `hipblaslt\`, `rocblas\`, etc.)
- `build-info.txt` with release tag, upstream base, tree, ROCm version and llama.cpp version

## Running it

Extract the zip, then from PowerShell:

```powershell
$env:PATH = "C:\path\to\extracted\folder;" + $env:PATH
.\llama-server.exe -m "C:\path\to\model.gguf" -c 131072 -ngl 999 `
  --flash-attn on --cache-type-k q4_0 --cache-type-v q4_0 `
  --parallel 1 -b 2048 -ub 512 --port 8080
```

Open `http://127.0.0.1:8080` for the web UI, or use the OpenAI-compatible API at `http://127.0.0.1:8080/v1`.

With r422+ patches, a machine that has both an iGPU and the 9060 XT does **not** need `HIP_VISIBLE_DEVICES`; the RX 9060 XT appears as `rocm1`. If you hide the iGPU with `HIP_VISIBLE_DEVICES=1`, it appears as `rocm0`.

### Useful model flags

| Situation | Flags / env |
|---|---|
| Long context that does not fit in VRAM | `--kv-window auto` (or `--kv-window 32768`) spills older KV to pinned RAM |
| LLM with built-in MTP head | `--spec-type draft-mtp --spec-draft-n-max 3` (pure greedy band <= 7) |
| MoE larger than VRAM | `-ncmoe N` offloads N expert layers to CPU; `-lme M` sets host expert budget in **GiB** |
| MoE pinned-pool issues on Windows | `MOE_HOST_POOL_PIN=0` uses the pageable/bounce path |
| Deep-context hipBLASLt OOM | raise `GGML_CUDA_SLAB_HEADROOM_MIB` |
| Windows/WDDM allocation guard | `GGML_CUDA_MIN_FREE_MIB=1024` |

## Using with Lemonade

In `%USERPROFILE%\.config\lemonade\config.json`:

```json
"llamacpp": {
  "backend": "rocm",
  "rocm_bin": "C:\\path\\to\\extracted\\folder"
}
```

In `recipe_options.json`, set the model's `llamacpp_device` to `rocm1` (or `rocm0` if the iGPU is hidden). Do not leave a PCI bus ID such as `0000:03:00.0` there — llama.cpp cannot use that as a device name.

## Notes and troubleshooting

- Builds are tested on Windows with AMD ROCm 10.x wheels and RDNA4 `gfx1200`.
- Model architecture support depends on the upstream llama.cpp commit in the resolved release + the patch set. Models needing custom out-of-tree patches (for example `loyal-6gb` with `prism.hadamard.sign_mode = explicit-post`, or `sensenova_loop` whose upstream PR is still open) will not load unless you build a separate patched backend.
- If a scheduled run disappears, trigger the workflow manually.
- If an artifact is missing, it may have passed the 30-day retention window.
- Build logs are public under each Actions run and include the resolved tag, base commit, and patched tree.

## Credits

Upstream [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp), [stew675/llama-cpp-rdna-boosts](https://github.com/stew675/llama-cpp-rdna-boosts), and AMD ROCm SDK.
