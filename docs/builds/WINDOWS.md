# Building for Windows

The build has two halves:

1. **Native libraries, built in WSL (Ubuntu):** Monero and Wownero (monero_c), the Shaman ledger engine, and Litecoin MWEB. Script: `scripts/windows/build_native_wsl.sh`.
2. **The app, built in Windows:** Flutter, code generation and packaging. Script: `scripts/windows/build_windows.ps1`.

The first full build takes about 2–4 hours, most of it the Monero build. Later builds are much faster, because the native libraries only need rebuilding when they change.

## Requirements

- Windows 10 or later, 64-bit (x86-64)
- About 30 GB of free disk space (WSL plus the Windows checkout)
- Flutter **3.41.9** (the version CI uses)

## 1. Install the Windows tools

Run these in PowerShell. Some installers ask for administrator permission.

```powershell
winget install --id Git.Git -e
winget install --id Microsoft.NuGet -e
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --override "--wait --passive --norestart --add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.ATL --add Microsoft.VisualStudio.Component.VC.Llvm.Clang --includeRecommended"
```

You need these Visual Studio components:

- **Desktop development with C++** (`VCTools`), for Flutter Windows builds.
- **C++ ATL**, needed by `flutter_local_notifications_windows` (`atlbase.h`).
- **C++ Clang tools**, which provide `libclang` for generating the MWEB FFI bindings.

If Visual Studio is already installed, add ATL and Clang through the Visual Studio Installer (Modify → Individual components).

Install Flutter 3.41.9 outside OneDrive, in a path without spaces:

```powershell
git clone --branch 3.41.9 --depth 1 https://github.com/flutter/flutter.git C:\src\flutter
```

Add `C:\src\flutter\bin` to your user PATH and open a new terminal.

Then turn on **Developer Mode** (Settings → System → For developers). Flutter needs it for plugin symlinks, and Git needs it to check out this repo's symlinks.

## 2. Configure Git

```powershell
git config --global core.longpaths true
```

Several Flutter packages come from Git repositories with paths longer than the Windows default limit of 260 characters. Without this setting, `flutter pub get` checks them out at the wrong version and then fails with errors like `the pubspec for smooth_page_indicator 1.2.1 from git has version 3.0.0`. If you have already seen that error, also delete the affected folders under `%LOCALAPPDATA%\Pub\Cache\git`.

Clone the repo with symlinks enabled:

```powershell
git clone -c core.symlinks=true https://github.com/fath0m-eth/shaman-wallet-app.git
```

The `pubspec_overrides.yaml` files in the `cw_*` packages are symlinks. If they were checked out as plain text files, `build_windows.ps1` repairs them.

## 3. Set up WSL

```powershell
wsl --install -d Ubuntu
```

Restart if asked, open Ubuntu, and create your Linux user. Then, inside Ubuntu:

```bash
sudo apt update
sudo apt install -y autoconf build-essential ccache cmake curl gcc gcc-mingw-w64-x86-64 git g++ g++-mingw-w64-x86-64 gperf lbzip2 libtool make pkg-config pigz golang-go
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
source ~/.cargo/env
```

Go builds Monero's dependencies (monero_c's `simplybs`) and the MWEB library. Rust builds the ledger engine.

## 4. Build the native libraries (in WSL)

Clone the repo **inside WSL**, not under `/mnt/c`. Building from a Windows folder is very slow, and paths with spaces break the Monero build:

```bash
cd ~
git clone https://github.com/fath0m-eth/shaman-wallet-app.git
cd shaman-wallet-app
./scripts/windows/build_native_wsl.sh --windows-repo "/mnt/c/path/to/your/windows/shaman-wallet-app"
```

Run it as your normal user, **without sudo**: GNU coreutils refuses to build as root. With `--windows-repo`, the script copies its outputs into your Windows checkout:

- `scripts/monero_c/release/x86_64-w64-mingw32/` (Monero and Wownero DLLs)
- `scripts/shaman_ledger/release/x86_64-w64-mingw32/shaman_ledger.dll`
- `scripts/windows/mweb/` (`mweb.dll` and `mweb.h`)

The ledger engine is fetched from the private `shaman-wallet` repo. If WSL has no GitHub access to that repo, point the script at a local copy of the engine:

```bash
SHAMAN_LEDGER_DIR=~/shaman-wallet/engine ./scripts/windows/build_native_wsl.sh --windows-repo "/mnt/c/..."
```

To skip a part, set `SKIP_MONERO=1`, `SKIP_LEDGER=1` or `SKIP_MWEB=1`. Monero is skipped automatically when its DLLs already exist; pass `--force-monero` to rebuild it.

## 5. Build the app (in Windows)

From the Windows checkout, in PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\build_windows.ps1
```

The script checks the toolchain first and tells you exactly what is missing. Then it:

1. repairs symlinks if needed
2. fetches `torch_dart` and `reown_flutter` and runs reown's code generation
3. compiles `res/pictures` into `assets/new-ui` (`compile_graphics.sh`)
4. generates `pubspec.yaml` and configures the app for the Windows coins
5. generates the MWEB FFI bindings
6. runs `build_runner` in every package the Windows build compiles, including `cw_dogecoin` and the root app
7. runs `flutter build windows` and copies the Visual C++ runtime DLLs next to the app

The app is written to `build\windows\x64\runner\Release\`. Run `CakeWallet.exe` there.

For a quicker rebuild after Dart changes that need no code generation:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\build_windows.ps1 -SkipPrepare
```

## Known limitations

- **Tor:** `torch_dart` has no Windows build, so Tor is not available in the Windows app yet.
- **Branding:** `env.json` still uses Cake Wallet's app name and package ID.
- **`cakewallet.bat`:** kept for reference, with its package list fixed. It skips the graphics, MWEB and package-setup steps, so use `build_windows.ps1`.

## Troubleshooting

| Error | Cause and fix |
| --- | --- |
| `$'\r': command not found` | A shell script has Windows line endings. `.gitattributes` now forces LF for `*.sh`. Re-check-out the file, or delete it and run `git checkout -- <file>`. |
| `Please tell me who you are` during the Monero build | monero_c commits its patches locally. `build_native_wsl.sh` sets a temporary identity; set a Git `user.name` and `user.email` in WSL if you build some other way. |
| `you should not run configure as root` | The Monero build was run with sudo. Run `build_native_wsl.sh` as your normal user. |
| `env: 'go': No such file or directory` | Install Go in WSL (`sudo apt install golang-go`). |
| `The pubspec must be a YAML mapping` on `pubspec_overrides.yaml` | Symlinks were checked out as text. Turn on Developer Mode and run `build_windows.ps1`, which repairs them. |
| `Package not available (the pubspec for X from git has version Y)` | Long paths are off. See step 2. |
| `Filename too long` | Same: long paths are off. |
| `Cannot open include file: 'atlbase.h'` | Add the C++ ATL component in Visual Studio. |
| `'MWebFlutter' isn't a type` | The MWEB bindings weren't generated. Build MWEB in WSL (step 4), then run `build_windows.ps1`. |
| `Method not found: '_$...FromJson'` or missing `.g.dart` files | Code generation didn't run for a package. `build_windows.ps1` runs it everywhere it's needed. |
| `unable to find directory entry in pubspec.yaml: ...assets\new-ui\...` | The graphics weren't compiled. `build_windows.ps1` runs `compile_graphics.sh`. |
