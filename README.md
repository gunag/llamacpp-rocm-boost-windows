# Windows CI build for the RDNA4 llama.cpp ROCm backend

Copy this directory's contents into the root of a GitHub repository. The workflow
at `.github/workflows/build-windows.yml` builds the exact backend currently used
by Lemonade on the RX 9060 XT and uploads a ready-to-use zip as an Actions
artifact.

## Resolved inputs

Nothing version-specific is hardcoded. At each run the workflow resolves:

- latest `stew675/llama-cpp-rdna-boosts` release tag via the GitHub API;
- the upstream llama.cpp base commit from that release's `release.json`
  (short base resolved to a full SHA via the GitHub API);
- the latest ROCm SDK version available on AMD's `whl-next` Python index;
- cmake and ninja from PyPI (unpinned).

The only fixed choice is the GPU target, `gfx1200` (RX 9060 XT).

## Schedule

The workflow runs automatically every Sunday at 03:00 UTC (`schedule` cron in
`.github/workflows/build-windows.yml`), plus on pushes to `main` and via manual
`workflow_dispatch`. Scheduled workflows only run from the default branch, and
GitHub may disable them after ~60 days of repository inactivity. Artifacts are
kept for 30 days.

The patch set is applied with its own `scripts/apply-all.sh` (`git am`, not
`git apply`), and the resulting tree is checked against the fetched
`release.json`. The resolved tag, base commit, tree, llama.cpp version and
ROCm version are written into `build-info.txt` inside the artifact.

## Windows-specific workarounds encoded here

- CMake's clang rules call `lib qc ...`; MSVC `lib.exe` does not accept `qc`.
  `scripts/setup-msvc-tools.ps1` writes a `lib.bat` shim into the venv `Scripts`
  directory that translates it to `/OUT:`.
- `lld-link` needs `mt.exe` from the Windows SDK on `PATH`.
- ROCm's Python wheels do not ship `rccl`, so the build uses
  `-DGGML_HIP_RCCL=0`.
- `CC`/`CXX`/`RC` are set to AMD clang from the ROCm SDK, and Ninja is used as
  the generator (the Visual Studio generator ignores CC/CXX and fails on HIP
  headers).

## Output

The artifact is named like:

```
llama-rocm-boost-<latest-tag>-gfx1200-<date>.zip
```

It contains `llama-server.exe`, `llama-cli.exe`, all `ggml*/llama/mtmd` DLLs,
the minimal ROCm runtime, and `build-info.txt`.

## Runtime note

On a machine with both the gfx1036 iGPU and the gfx1200 dGPU, set:

```
HIP_VISIBLE_DEVICES=1
```

Otherwise this patch set's per-arch device filter asserts during model load.
For Lemonade, point `llamacpp.rocm_bin` at the extracted folder.
