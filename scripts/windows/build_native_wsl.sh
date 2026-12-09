#!/bin/bash
# Builds the native libraries the Windows app needs, inside WSL (Ubuntu):
#   - Monero and Wownero wallet libraries (monero_c), cross-compiled with mingw
#   - shaman_ledger.dll (the Shaman ledger engine)
#   - mweb.dll and mweb.h (Litecoin MWEB, from cw_mweb/go)
#
# Run it from a clone of this repo on the WSL (Linux) filesystem, as your normal
# user, not root: building under /mnt/c is very slow, paths with spaces break the
# Monero build, and GNU coreutils refuses to configure as root.
#
#   ./scripts/windows/build_native_wsl.sh [--windows-repo /mnt/c/path/to/windows/checkout] [--force-monero]
#
# With --windows-repo, the outputs are copied into that checkout, where
# scripts/windows/build_windows.ps1 and windows/CMakeLists.txt expect them.
#
# Environment:
#   SHAMAN_LEDGER_DIR  Path to a local checkout of the engine (shaman-wallet/engine).
#                      Needed when WSL has no GitHub access to the private repo.
#   SKIP_MONERO=1      Skip the Monero/Wownero build (the slow part: 1-3 hours).
#   SKIP_LEDGER=1      Skip the ledger build.
#   SKIP_MWEB=1        Skip the MWEB build.
set -e -o pipefail

WINDOWS_REPO=""
FORCE_MONERO=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --windows-repo) WINDOWS_REPO="$2"; shift 2 ;;
    --force-monero) FORCE_MONERO=1; shift ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPTS_DIR/.." && pwd)"
HOST=x86_64-w64-mingw32

if [[ "$(uname)" != "Linux" ]]; then
  echo "Run this inside WSL (Ubuntu), not in Windows." >&2; exit 1
fi
if [[ "$EUID" -eq 0 ]]; then
  echo "Run this as your normal user, not root (GNU coreutils refuses to configure as root)." >&2; exit 1
fi
case "$REPO_ROOT" in
  /mnt/*) echo "Warning: building from a Windows folder ($REPO_ROOT) is very slow and paths with spaces break the Monero build. Clone the repo inside WSL instead." >&2 ;;
esac

missing=()
for tool in git go cargo rustup make cmake gperf "$HOST-gcc" "$HOST-g++"; do
  command -v "$tool" >/dev/null || missing+=("$tool")
done
if [[ ${#missing[@]} -gt 0 ]]; then
  echo "Missing tools: ${missing[*]}" >&2
  echo "See docs/builds/WINDOWS.md, step 3 (WSL packages, Go and Rust)." >&2
  exit 1
fi

# monero_c commits its patches locally; give git an identity if none is set.
if [[ -z "$(git config user.name || true)" ]]; then
  export GIT_AUTHOR_NAME="Windows Build" GIT_COMMITTER_NAME="Windows Build"
fi
if [[ -z "$(git config user.email || true)" ]]; then
  export GIT_AUTHOR_EMAIL="build@localhost" GIT_COMMITTER_EMAIL="build@localhost"
fi

# Sets MAKE_JOB_COUNT from CPU count and memory.
source "$SCRIPTS_DIR/functions.sh"

MONERO_OUT="$SCRIPTS_DIR/monero_c/release/$HOST"
LEDGER_OUT="$SCRIPTS_DIR/shaman_ledger/release/$HOST"
MWEB_OUT="$SCRIPTS_DIR/windows/mweb"

# --- Monero and Wownero ------------------------------------------------------
if [[ "${SKIP_MONERO:-0}" == "1" ]]; then
  echo "== Skipping Monero/Wownero (SKIP_MONERO=1)"
elif [[ "$FORCE_MONERO" == "0" && -f "$MONERO_OUT/libmonero_wallet2_api_c.dll" && -f "$MONERO_OUT/libwownero_wallet2_api_c.dll" ]]; then
  echo "== Monero/Wownero already built in $MONERO_OUT (use --force-monero to rebuild)"
else
  echo "== Building Monero and Wownero with $MAKE_JOB_COUNT jobs (1-3 hours on a first run)"
  # Clear a half-finished patch run from an earlier attempt.
  for r in monero wownero beldex zano; do
    [[ -d "$SCRIPTS_DIR/monero_c/$r" ]] && git -C "$SCRIPTS_DIR/monero_c/$r" am --abort 2>/dev/null || true
  done
  "$SCRIPTS_DIR/prepare_moneroc.sh"
  pushd "$SCRIPTS_DIR/monero_c" >/dev/null
  for COIN in monero wownero; do
    ./build_single.sh "$COIN" "$HOST" -j"$MAKE_JOB_COUNT"
  done
  # build_single.sh writes to release/<monero_c version>/<host>/; copy to the fixed path CMake reads.
  VERSIONED="release/$(git describe --tags)/$HOST"
  mkdir -p "$MONERO_OUT"
  for COIN in monero wownero; do
    if [[ -f "$VERSIONED/lib${COIN}_wallet2_api_c.dll" ]]; then
      cp "$VERSIONED/lib${COIN}_wallet2_api_c.dll" "$MONERO_OUT/"
    elif [[ -f "$VERSIONED/lib${COIN}_wallet2_api_c.dll.xz" ]]; then
      unxz -fk "$VERSIONED/lib${COIN}_wallet2_api_c.dll.xz"
      cp "$VERSIONED/lib${COIN}_wallet2_api_c.dll" "$MONERO_OUT/"
    else
      echo "Missing $VERSIONED/lib${COIN}_wallet2_api_c.dll" >&2; exit 1
    fi
  done
  popd >/dev/null
fi

# --- Shaman ledger engine ----------------------------------------------------
if [[ "${SKIP_LEDGER:-0}" == "1" ]]; then
  echo "== Skipping the ledger engine (SKIP_LEDGER=1)"
else
  echo "== Building shaman_ledger.dll"
  "$SCRIPTS_DIR/windows/build_shaman_ledger.sh"
fi

# --- Litecoin MWEB -----------------------------------------------------------
if [[ "${SKIP_MWEB:-0}" == "1" ]]; then
  echo "== Skipping MWEB (SKIP_MWEB=1)"
else
  echo "== Building mweb.dll"
  mkdir -p "$MWEB_OUT"
  pushd "$REPO_ROOT/cw_mweb/go" >/dev/null
  CGO_ENABLED=1 GOOS=windows GOARCH=amd64 CC="$HOST-gcc" CGO_LDFLAGS="-O2 -s -w" \
    go build -buildmode=c-shared -o "$MWEB_OUT/mweb.dll" .
  popd >/dev/null
fi

# --- Copy into the Windows checkout ------------------------------------------
if [[ -n "$WINDOWS_REPO" ]]; then
  echo "== Copying outputs to $WINDOWS_REPO"
  for d in "scripts/monero_c/release/$HOST" "scripts/shaman_ledger/release/$HOST" "scripts/windows/mweb"; do
    if [[ -d "$REPO_ROOT/$d" ]]; then
      mkdir -p "$WINDOWS_REPO/$d"
      cp "$REPO_ROOT/$d"/* "$WINDOWS_REPO/$d/"
    fi
  done
fi

echo "== Done:"
ls -la "$MONERO_OUT" "$LEDGER_OUT" "$MWEB_OUT" 2>/dev/null || true
