param(
    [Parameter(Mandatory = $true)]
    [string] $VenvPath
)

# CMake's Windows clang rules call `lib qc <archive> <objects>` verbatim. MSVC's
# lib.exe rejects `qc`, so a PATH shim named lib.bat translates it to /OUT:.
$vsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path $vsWhere)) {
    throw "vswhere.exe not found at $vsWhere"
}
$vsRoot = & $vsWhere -latest -property installationPath
if (-not $vsRoot) { throw 'No Visual Studio installation found' }
$msvc = Get-ChildItem (Join-Path $vsRoot 'VC\Tools\MSVC') -Directory |
    Sort-Object Name -Descending |
    Select-Object -First 1
if (-not $msvc) { throw "No MSVC toolset under $vsRoot\VC\Tools\MSVC" }
$libExe = Join-Path $msvc.FullName 'bin\Hostx64\x64\lib.exe'
if (-not (Test-Path $libExe)) { throw "lib.exe not found at $libExe" }

$mt = Get-ChildItem (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin') -Recurse -Filter mt.exe -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\x64\\' } |
    Sort-Object FullName -Descending |
    Select-Object -First 1
if (-not $mt) { throw 'Windows SDK mt.exe not found' }
$mtDir = Split-Path $mt.FullName
if ($env:GITHUB_PATH) { $mtDir | Out-File -FilePath $env:GITHUB_PATH -Append -Encoding utf8 }

$scripts = Join-Path $VenvPath 'Scripts'
if (-not (Test-Path $scripts)) { throw "Venv Scripts directory not found: $scripts" }

$libBat = @"
@echo off
setlocal
set "args=%*"
set "args=%args:qc =%"
for /f "tokens=1,*" %%A in ("%args%") do (
  "$libExe" /OUT:%%A %%B
  exit /b %ERRORLEVEL%
)
exit /b 1
"@
Set-Content -Path (Join-Path $scripts 'lib.bat') -Value $libBat -Encoding ASCII

$arBat = @"
@echo off
setlocal
set "args=%*"
set "args=%args:qc =%"
for /f "tokens=1,*" %%A in ("%args%") do (
  "$libExe" /OUT:%%A %%B
  exit /b %ERRORLEVEL%
)
exit /b 1
"@
Set-Content -Path (Join-Path $scripts 'ar-wrapper.bat') -Value $arBat -Encoding ASCII

# Must precede the MSVC bin directory in PATH so `lib` resolves to lib.bat.
if ($env:GITHUB_PATH) { $scripts | Out-File -FilePath $env:GITHUB_PATH -Append -Encoding utf8 }

Write-Host "lib.exe: $libExe"
Write-Host "mt.exe:  $($mt.FullName)"
Write-Host "lib.bat written to $scripts"
