# llamacpp-rocm-boost

Automated Windows builds of a standalone **llama.cpp ROCm (HIP) backend** for the
**AMD Radeon RX 9060 XT (`gfx1200`)**, with the
[stew675/llama-cpp-rdna-boosts](https://github.com/stew675/llama-cpp-rdna-boosts)
patch set applied.

This repository contains **CI configuration only**: one GitHub Actions workflow and
two PowerShell helper scripts. It does not host llama.cpp source code, model weights,
or compiled binaries. Each build fetches upstream llama.cpp and the rdna-boosts
release from their own repositories, applies the patch set, compiles a Windows
backend, and publishes the result as a GitHub Release and an Actions artifact.

This project is independent of AMD, Lemonade, ggml-org, and stew675.

## Target hardware and scope

| Item | Value |
|---|---|
| GPU target | `gfx1200` (Radeon RX 9060 XT) |
| Operating system | Windows x64 (tested on Windows 11) |
| Backend | ROCm / HIP via AMD ROCm Python wheels |
| Runtime libraries | Bundled with the archive |
| Upstream source | [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp), commit from the resolved rdna-boosts `release.json` |
| Patch set | [stew675/llama-cpp-rdna-boosts](https://github.com/stew675/llama-cpp-rdna-boosts), latest published release |

The binary is compiled for `gfx1200` only. RX 9070 / 9070 XT (`gfx1201`), RDNA3, and
other GPUs require a separate build with the matching `GPU_TARGETS`.

CI compiles on GitHub-hosted `windows-latest` runners and does **not** execute GPU
inference tests. Runtime validation is performed separately on RX 9060 XT hardware.

## How the build works

The workflow resolves its inputs at run time; no release version is hardcoded.

A lightweight `check` job runs first:

1. Resolve the latest published `stew675/llama-cpp-rdna-boosts` release tag via the GitHub API and the latest `rocm` package version from AMD's `whl-next` Python package index.
2. Compare both against the last Release published by this repository. On scheduled runs, if neither changed, the build job is skipped (no duplicate Release). Manual runs always build.

When a build is needed, the `build` job:

3. Read the resolved release's `release.json` for the upstream llama.cpp fork point, and resolve it to a full commit SHA.
4. Create a Python 3.12 virtual environment, install `rocm`, `rocm-sdk-*`, `cmake`, and `ninja`, then expand the ROCm devel tree.
5. Fetch llama.cpp at the resolved base and clone the rdna-boosts tag.
6. Apply the patch set using `scripts/apply-all.sh` (`git am`, not `git apply`) and verify the resulting git tree hash against `release.json`.
7. Configure and build `llama-server.exe` and `llama-cli.exe` with AMD clang and Ninja:
   `GGML_HIP=ON`, `GPU_TARGETS=gfx1200`, `GGML_HIP_GRAPHS=ON`, `GGML_HIP_RCCL=0`.
8. Package the binaries, minimal ROCm runtime, and `build-info.txt` into a zip.
9. Upload the package as an Actions artifact and publish a GitHub Release.

`GGML_HIP_RCCL=0` is required because AMD's ROCm Python wheels do not ship rccl.
Single-GPU inference is fully supported. Multi-GPU RCCL-dependent communication
paths are excluded; some internal all-reduce paths remain available.

Python 3.12 and `gfx1200` are the only fixed build inputs.

## Schedule and manual runs

- **Every two days**: at 00:00 UTC (`on.schedule`, cron `0 0 */2 * *`, odd calendar days).
  A scheduled run only builds when the latest rdna-boosts tag or ROCm wheel version
  differs from the last published Release; otherwise the build job is skipped.
- **Manual**: Actions -> **Build llama.cpp RDNA4 boosts (Windows, gfx1200)** -> **Run workflow**.
  Manual runs always build, even if upstream has not changed.

Because the cron uses odd calendar days, the interval across a month boundary can be
one or three days rather than exactly 48 hours. Pushes to `main` do not trigger builds.
`concurrency.cancel-in-progress` cancels overlapping runs of the same workflow.

Scheduled workflows run only from the default branch. GitHub may delay scheduled
runs under load and may disable them after roughly 60 days of repository inactivity;
a manual run re-arms the schedule.

## Downloading a build

### GitHub Releases (recommended)

Successful runs publish a release tagged `rdna-<YYYYMMDD>-<run_number>` with a
single zip attached. Releases are public and require no GitHub sign-in.

### Actions artifacts

1. Open the **Actions** tab.
2. Select a completed **Build llama.cpp RDNA4 boosts (Windows, gfx1200)** run.
3. Under **Artifacts**, download `llama-rocm-boost-<boost-tag>-gfx1200`.

Artifacts are retained for 30 days. GitHub wraps Actions artifacts in its own zip;
the downloaded archive unpacks directly to the backend files, with no nested zip.

Both the Release zip and the Actions artifact contain:

- `llama-server.exe`, `llama-cli.exe`, and the `ggml*`, `llama*`, `mtmd` DLLs
- minimal ROCm runtime DLLs and kernel folders (`amdhip64_7.dll`, `amd_comgr.dll`,
  `hipblas.dll`, `rocblas.dll`, `libhipblaslt.dll`, `hipblaslt\`, `rocblas\`, and others)
- `build-info.txt` containing the rdna-boosts tag, upstream base commit, release tree,
  ROCm SDK version, and llama.cpp version

To identify a build after extraction:

```powershell
.\llama-server.exe --version
```

## Running the backend

Extract the entire archive into one folder. Keep all DLLs and subfolders together.

```powershell
cd "C:\path\to\extracted\folder"
.\llama-server.exe `
  -m "C:\path\to\model.gguf" `
  -c 65536 -ngl 999 `
  --flash-attn on --cache-type-k q4_0 --cache-type-v q4_0 `
  --parallel 1 -b 2048 -ub 512 `
  --host 127.0.0.1 --port 8080
```

Open `http://127.0.0.1:8080` for the built-in web UI, or call the OpenAI-compatible
API at `http://127.0.0.1:8080/v1`.

Notes:
- Start with `-c 8192` or `-c 65536`, then increase once you know the model fits.
  131072 context is possible on smaller models or with the KV window below.
- For a multimodal model, pass its projector explicitly with `-mm "path\to\mmproj.gguf"`.
- The RX 9060 XT appears as `ROCm1` (`--device rocm1`) when an integrated GPU is
  also present, or `ROCm0` (`--device rocm0`) when the iGPU is hidden. With
  rdna-boosts r422 and newer, `HIP_VISIBLE_DEVICES` is not required to avoid the
  mixed-architecture device-table assert.

### Common tuning options

These are opt-in. Defaults are suitable for most single-GPU setups.

| Goal | Option or environment variable |
|---|---|
| Fit a long context in limited VRAM | `--kv-window auto` or `--kv-window 32768` moves older attention KV cells to pinned system RAM |
| Built-in MTP speculative decoding | `--spec-type draft-mtp --spec-draft-n-max 3` (depth <= 7 preserves greedy output) |
| Reduce GPU memory for a large MoE | `-ncmoe N` offloads N expert layers to CPU; `-lme M` sets the host expert budget in **GiB** |
| Avoid Windows HIP pinned-pool failures | `MOE_HOST_POOL_PIN=0` uses the pageable/bounce path |
| Deep-context hipBLASLt OOM | Increase `GGML_CUDA_SLAB_HEADROOM_MIB` |
| Windows/WDDM out-of-memory guard | `GGML_CUDA_MIN_FREE_MIB=1024` (verbose refusal before paging faults) |

## Using with Lemonade

To use the extracted build as Lemonade's custom ROCm backend, edit
`%USERPROFILE%\.config\lemonade\config.json`:

```json
"llamacpp": {
  "backend": "rocm",
  "rocm_bin": "C:\\path\\to\\extracted\\folder"
}
```

In `%USERPROFILE%\.config\lemonade\recipe_options.json`, set the model's
`llamacpp_device` to `rocm1` (or `rocm0` if the iGPU is hidden). Use the
`ROCmN` device name, not a PCI address such as `0000:03:00.0`; llama.cpp does
not accept PCI bus IDs as `--device` values.

Avoid leaving tuning environment variables set globally for unrelated models.
For example, `GGML_CUDA_MIN_FREE_MIB` or `MOE_EXPERT_CACHE_MIB` intended for one
large MoE can reduce headroom for smaller models.

## Model compatibility

Model support is determined by the upstream llama.cpp commit pinned in the
resolved rdna-boosts release plus that patch set. Standard GGUF architectures
supported at that commit load normally.

GGUFs that require out-of-tree runtime patches are **not** supported by these
builds. Examples include models using `prism.hadamard.sign_mode = explicit-post`
or architectures whose upstream support remains in an unmerged pull request.
Such models need a separate, model-specific build.

## Troubleshooting

| Symptom | Likely cause and action |
|---|---|
| `cudaMalloc failed: out of memory` or KV allocation failure at load | Context, parallel slots, projector, or draft reserve exceed VRAM. Lower `-c`, use `--parallel 1`, add `--kv-window auto`, or use a smaller quant. |
| `invalid device` | Use `rocm1` or `rocm0`, not a PCI bus ID. Run `--list-devices` to see the names visible to this build. |
| Missing DLL error on launch | Extract the whole archive into one folder; do not copy individual executables out of it. |
| Release zip missing | Check the **Releases** tab; Actions artifacts expire after 30 days. |
| Scheduled run did not produce a build | Either no new upstream rdna-boosts / ROCm version was found (the `check` job skipped the build), or GitHub delayed/paused scheduled runs after inactivity. Trigger a manual run from the Actions tab to force a build. |
| Model architecture error | Check `general.architecture` in the GGUF against the upstream llama.cpp commit listed in `build-info.txt`. |

## License and attribution

The compiled backend combines code from:

- [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp)
- [stew675/llama-cpp-rdna-boosts](https://github.com/stew675/llama-cpp-rdna-boosts)
- [AMD ROCm SDK](https://github.com/ROCm/ROCm)

Each upstream project retains its own license and copyright. The workflow and
helper scripts in this repository are provided as-is for building a local backend.

## AI assistance

This README and the accompanying workflow and helper scripts were created and
maintained with the assistance of AI. All build outputs are produced from the
upstream sources listed above.
