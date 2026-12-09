<#
.SYNOPSIS
  Builds the Windows desktop app. Run after scripts/windows/build_native_wsl.sh.

.DESCRIPTION
  Does what cakewallet.bat does, plus the steps it misses, and stops at the first
  failure instead of carrying on:
    - checks the toolchain (Flutter, Git Bash, Visual Studio C++ with ATL and Clang)
    - repairs the repo's symlinked pubspec_overrides.yaml files if Git checked them
      out as plain text (core.symlinks off)
    - fetches torch_dart and reown_flutter and runs reown's code generation
    - compiles res/pictures into assets/new-ui (compile_graphics.sh)
    - generates the cw_mweb FFI bindings from the mweb.h built in WSL
    - runs build_runner in every package the Windows build compiles, including
      cw_dogecoin and the root app, which cakewallet.bat skips
    - builds the app and copies the Visual C++ runtime next to it

.PARAMETER SkipPrepare
  Skip the one-time steps (symlinks, torch_dart, reown_flutter, graphics, MWEB
  bindings, code generation) and only build. Use for a quick rebuild after Dart
  changes that don't need code generation.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\windows\build_windows.ps1
#>
param(
  [switch]$SkipPrepare
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$AppConfig = @('--monero', '--bitcoin', '--ethereum', '--polygon', '--nano', '--bitcoinCash', '--solana',
  '--tron', '--dogecoin', '--base', '--arbitrum', '--bsc', '--robinhood')
# Packages with build_runner code generation that the Windows config compiles.
$CodegenPackages = @('cw_core', 'cw_monero', 'cw_bitcoin', 'cw_evm', 'cw_nano', 'cw_bitcoin_cash',
  'cw_solana', 'cw_tron', 'cw_dogecoin', '.')
$Host_ = 'x86_64-w64-mingw32'

function Write-Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }

function Invoke-Native {
  # Runs a native command and stops the build if it fails.
  param([string]$Exe, [string[]]$Arguments, [string]$Dir = $RepoRoot)
  Push-Location $Dir
  # Windows PowerShell can turn a native tool's stderr output into a terminating
  # error under 'Stop'; judge success by the exit code instead.
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & $Exe @Arguments
    $code = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previous
    Pop-Location
  }
  if ($code -ne 0) { throw "'$Exe $($Arguments -join ' ')' failed in $Dir (exit code $code)" }
}

# Pick up tools installed since this shell started.
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

# --- Toolchain checks --------------------------------------------------------
Write-Step 'Checking the toolchain'
$problems = @()
foreach ($tool in 'flutter', 'dart', 'git') {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { $problems += "$tool is not on PATH" }
}
# Git Bash, not WSL's bash.exe from System32: the prepare scripts need Windows Flutter.
$GitBash = Join-Path $env:ProgramFiles 'Git\bin\bash.exe'
if (-not (Test-Path $GitBash)) { $problems += "Git Bash not found at $GitBash" }

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$VsPath = $null
if (Test-Path $vswhere) {
  $VsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
}
if (-not $VsPath) {
  $problems += 'Visual Studio 2022 (or Build Tools) with the C++ desktop workload is not installed'
} else {
  foreach ($c in 'Microsoft.VisualStudio.Component.VC.ATL', 'Microsoft.VisualStudio.Component.VC.Llvm.Clang') {
    if (-not (& $vswhere -latest -products * -requires $c -property installationPath)) { $problems += "Visual Studio component missing: $c" }
  }
}

if ((git config --global core.longpaths) -ne 'true') {
  $problems += "Git long paths are off. Run: git config --global core.longpaths true   (pub's git checkouts fail without it)"
}

foreach ($f in "scripts\monero_c\release\$Host_\libmonero_wallet2_api_c.dll",
               "scripts\monero_c\release\$Host_\libwownero_wallet2_api_c.dll",
               "scripts\windows\mweb\mweb.h") {
  if (-not (Test-Path (Join-Path $RepoRoot $f))) { $problems += "Missing $f. Run scripts/windows/build_native_wsl.sh in WSL first." }
}
if ($problems.Count -gt 0) {
  $problems | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
  throw 'Fix the problems above, then run this again. See docs/builds/WINDOWS.md.'
}
Write-Host 'OK'

if (-not $SkipPrepare) {
  # --- Symlinks --------------------------------------------------------------
  Write-Step 'Checking symlinked files'
  Invoke-Native git @('config', 'core.symlinks', 'true')
  $links = git -C $RepoRoot ls-files -s | Where-Object { $_ -match '^120000 ' } | ForEach-Object { ($_ -split "`t", 2)[1] }
  $broken = @($links | Where-Object {
      $item = Get-Item -LiteralPath (Join-Path $RepoRoot $_) -Force -ErrorAction SilentlyContinue
      -not $item -or -not $item.LinkType
    })
  if ($broken.Count -gt 0) {
    Write-Host "Re-creating $($broken.Count) symlinks that Git checked out as plain files"
    foreach ($l in $broken) { Remove-Item -LiteralPath (Join-Path $RepoRoot $l) -Force -ErrorAction SilentlyContinue }
    Invoke-Native git (@('checkout', '--') + $broken)
  }

  # --- Third-party packages fetched by script ---------------------------------
  # Clone them with LF line endings (so their shell scripts run) and long paths on.
  $env:GIT_CONFIG_COUNT = '2'
  $env:GIT_CONFIG_KEY_0 = 'core.longpaths'; $env:GIT_CONFIG_VALUE_0 = 'true'
  $env:GIT_CONFIG_KEY_1 = 'core.autocrlf'; $env:GIT_CONFIG_VALUE_1 = 'false'
  try {
    if (-not (Test-Path (Join-Path $RepoRoot 'scripts\torch_dart\pubspec.yaml'))) {
      Write-Step 'Fetching torch_dart'
      Invoke-Native $GitBash @('-o', 'igncr', 'scripts/prepare_torch.sh')
    }
    $reownMarker = Join-Path $RepoRoot 'scripts\reown_flutter\.windows-prepared'
    if (-not (Test-Path $reownMarker)) {
      Write-Step 'Fetching reown_flutter and generating its code (several minutes)'
      Invoke-Native $GitBash @('-o', 'igncr', 'scripts/prepare_reown.sh')
      Set-Content -Path $reownMarker -Value (Get-Date -Format o)
    }
  } finally {
    Remove-Item Env:GIT_CONFIG_COUNT, Env:GIT_CONFIG_KEY_0, Env:GIT_CONFIG_VALUE_0, Env:GIT_CONFIG_KEY_1, Env:GIT_CONFIG_VALUE_1 -ErrorAction SilentlyContinue
  }

  Write-Step 'Compiling graphics (res/pictures -> assets/new-ui)'
  Invoke-Native $GitBash @('-o', 'igncr', 'compile_graphics.sh')
}

# --- pubspec and app configuration (as cakewallet.bat) -------------------------
Write-Step 'Generating pubspec.yaml'
Copy-Item (Join-Path $RepoRoot 'pubspec_description.yaml') (Join-Path $RepoRoot 'pubspec.yaml') -Force
Invoke-Native flutter @('pub', 'get')
Invoke-Native dart @('run', 'tool\generate_pubspec.dart')
Invoke-Native flutter @('pub', 'get')
Invoke-Native dart (@('run', 'tool\configure.dart') + $AppConfig)

if (-not (Test-Path (Join-Path $RepoRoot 'lib\.secrets.g.dart'))) {
  Write-Step 'Generating a new secrets file'
  Invoke-Native dart @('run', 'tool\generate_new_secrets.dart')
}

if (-not $SkipPrepare) {
  Write-Step 'Generating MWEB bindings'
  $mwebDir = Join-Path $RepoRoot 'cw_mweb'
  $llvm = (Join-Path $VsPath 'VC\Tools\Llvm\x64') -replace '\\', '/'
  $config = Get-Content (Join-Path $mwebDir 'ffigen_config.yaml') -Raw
  $config = $config -replace 'android/src/main/jniLibs/arm64-v8a/libmweb.h', '../scripts/windows/mweb/mweb.h'
  $config = $config -replace '(?m)^headers:', "llvm-path:`n  - '$llvm'`nheaders:"
  $winConfig = Join-Path $mwebDir '.ffigen_config.windows.yaml'
  Set-Content -Path $winConfig -Value $config -Encoding ascii
  try {
    Invoke-Native flutter @('pub', 'get') $mwebDir
    Invoke-Native dart @('run', 'ffigen', '--config', '.ffigen_config.windows.yaml') $mwebDir
  } finally { Remove-Item $winConfig -ErrorAction SilentlyContinue }

  Write-Step 'Generating code (build_runner)'
  foreach ($pkg in $CodegenPackages) {
    $dir = (Resolve-Path (Join-Path $RepoRoot $pkg)).Path
    Write-Host "-- $pkg"
    Invoke-Native flutter @('pub', 'get') $dir
    Invoke-Native dart @('run', 'build_runner', 'build', '--delete-conflicting-outputs') $dir
  }
}

Write-Step 'Generating localization files'
Invoke-Native dart @('run', 'tool\generate_localization.dart')

# --- Build -------------------------------------------------------------------
Write-Step 'Building the app (flutter build windows)'
Invoke-Native flutter @('build', 'windows', '--dart-define-from-file=env.json', '--release')

$release = Join-Path $RepoRoot 'build\windows\x64\runner\Release'
$crt = Get-ChildItem (Join-Path $VsPath 'VC\Redist\MSVC') -Directory -ErrorAction SilentlyContinue |
  Sort-Object Name -Descending |
  ForEach-Object { Join-Path $_.FullName 'x64\Microsoft.VC143.CRT' } |
  Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $crt) { throw "Visual C++ runtime DLLs not found under $VsPath\VC\Redist\MSVC" }
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $crt $dll) $release -Force
}

Write-Step 'Done'
Get-ChildItem $release -Filter *.exe | ForEach-Object { Write-Host $_.FullName -ForegroundColor Green }
