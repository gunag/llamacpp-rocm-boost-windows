param(
    [Parameter(Mandatory = $true)] [string] $BinDir,
    [Parameter(Mandatory = $true)] [string] $DevelBin,
    [Parameter(Mandatory = $true)] [string] $OutputDir,
    [Parameter(Mandatory = $true)] [string] $Version,
    [Parameter(Mandatory = $true)] [string] $Date,
    [Parameter(Mandatory = $true)] [string] $BaseCommit,
    [Parameter(Mandatory = $true)] [string] $ReleaseTree,
    [Parameter(Mandatory = $true)] [string] $RocmVersion,
    [Parameter(Mandatory = $true)] [string] $LlamaVersion
)

$tmp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [IO.Path]::GetTempPath() }
$stage = Join-Path $tmp 'rdna-boosts-package-stage'
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }

Copy-Item -Path (Join-Path $BinDir '*') -Destination $stage -Recurse -Force

# Minimal ROCm runtime so the artifact runs without a separate SDK install.
$keep = @(
    'amdhip64_7.dll',
    'amd_comgr.dll',
    'hipblas.dll',
    'libhipblaslt.dll',
    'libtensilelite-host.dll',
    'rocblas.dll',
    'rocsolver.dll',
    'origami.dll',
    'rocm_kpack.dll'
)
foreach ($name in $keep) {
    $src = Join-Path $DevelBin $name
    if (-not (Test-Path $src)) { throw "Missing ROCm runtime file: $src" }
    Copy-Item -Path $src -Destination $stage -Force
}
foreach ($dir in @('hipblaslt', 'rocblas')) {
    $src = Join-Path $DevelBin $dir
    if (-not (Test-Path $src)) { throw "Missing ROCm runtime directory: $src" }
    Copy-Item -Path $src -Destination $stage -Recurse -Force
}

$info = @"
Backend: Lemonade llamacpp ROCm (custom rocm_bin)
Patch set: stew675/llama-cpp-rdna-boosts $Version
Upstream base: $BaseCommit
Release tree: $ReleaseTree
llama.cpp version: $LlamaVersion
ROCm SDK: $RocmVersion
GPU target: gfx1200 (RX 9060 XT)
Working args: q4_0/q4_0 cache, flash-attn on, -ngl 999, --spec-type draft-mtp
Runtime note: ROCm runtime DLLs are bundled in this artifact. On machines with
both a gfx1036 iGPU and a gfx1200 dGPU, set HIP_VISIBLE_DEVICES=1 so the
r401 per-arch filter does not hit its mixed-arch assert.
Archived: $Date
"@
Set-Content -Path (Join-Path $stage 'build-info.txt') -Value $info -Encoding UTF8

$zip = Join-Path $OutputDir "llama-rocm-boost-$Version-gfx1200-$Date.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal
Remove-Item -Recurse -Force $stage

$size = [Math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host "Created $zip ($size MB)"
