#!/bin/bash
# Run from WSL, like the Monero library builds. Needs gcc-mingw-w64-x86-64
# (installed by docs/builds/WINDOWS.md) and the Rust mingw target.
set -x -e
cd "$(dirname "$0")"

../prepare_shaman_ledger.sh

rustup target add x86_64-pc-windows-gnu
pushd ../shaman_ledger/src
  cargo build --release --lib --target x86_64-pc-windows-gnu
popd
mkdir -p ../shaman_ledger/release/x86_64-w64-mingw32
cp ../shaman_ledger/src/target/x86_64-pc-windows-gnu/release/shaman_ledger.dll ../shaman_ledger/release/x86_64-w64-mingw32/
