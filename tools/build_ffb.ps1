# Builds the force feedback helper native/ffb_helper/ffb_helper.cpp into
# bin/ffb_helper.exe (MSVC x64 with the Windows SDK; Visual Studio or the
# Build Tools with the C++ workload). The game finds it there when run from
# the project; tools/build.ps1 puts it next to the exported exe.
#
#   powershell -ExecutionPolicy Bypass -File tools/build_ffb.ps1

$ErrorActionPreference = "Stop"
$Root = Split-Path $PSScriptRoot -Parent
$Src = Join-Path $Root "native\ffb_helper\ffb_helper.cpp"
$OutDir = Join-Path $Root "bin"
$Out = Join-Path $OutDir "ffb_helper.exe"

$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "vswhere not found: install Visual Studio or the Build Tools (C++ workload)." }
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw "No MSVC x64 toolset found (C++ workload missing)." }
$vcvars = Join-Path $vs "VC\Auxiliary\Build\vcvars64.bat"

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$obj = Join-Path $env:TEMP "ffb_helper_build"
New-Item -ItemType Directory -Force -Path $obj | Out-Null
# static runtime: the exe runs without the VC++ redistributable
$env:PATH = "$(Split-Path $vswhere);$env:PATH"
$cmd = "`"$vcvars`" >nul && cl /nologo /O2 /EHsc /MT /W3 /DUNICODE /D_UNICODE /Fo`"$obj\\`" /Fe`"$Out`" `"$Src`" /link /SUBSYSTEM:CONSOLE"
cmd /c $cmd
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Out)) { throw "ffb_helper build failed." }
Write-Host ("ffb_helper: {0} ({1:N0} KB)" -f $Out, ((Get-Item $Out).Length / 1KB))
