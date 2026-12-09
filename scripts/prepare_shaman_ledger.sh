#!/bin/bash
# Fetches the Shaman ledger engine source into scripts/shaman_ledger/src.
# Set SHAMAN_LEDGER_DIR to use a local checkout of the engine instead.
set -x -e
cd "$(dirname "$0")"

REPO=https://github.com/fath0m-eth/shaman-wallet.git
REF=${SHAMAN_LEDGER_REF:-main}

mkdir -p shaman_ledger
if [[ -n "$SHAMAN_LEDGER_DIR" ]]; then
    rm -rf shaman_ledger/src
    ln -s "$(cd "$SHAMAN_LEDGER_DIR" && pwd)" shaman_ledger/src
    exit 0
fi

if [[ ! -d "shaman_ledger/repo/.git" ]]; then
    rm -rf shaman_ledger/repo
    git clone --depth 1 --branch "$REF" "$REPO" shaman_ledger/repo
else
    git -C shaman_ledger/repo fetch --depth 1 origin "$REF"
    git -C shaman_ledger/repo checkout --force FETCH_HEAD
fi
rm -rf shaman_ledger/src
ln -s repo/engine shaman_ledger/src
