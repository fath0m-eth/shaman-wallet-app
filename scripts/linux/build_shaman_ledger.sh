#!/bin/bash
set -x -e
cd "$(dirname "$0")"

../prepare_shaman_ledger.sh

TRIPLET=$(rustc -vV | sed -n 's/^host: //p')
pushd ../shaman_ledger/src
  cargo build --release --lib
popd
mkdir -p ../shaman_ledger/release/$TRIPLET
for f in libshaman_ledger.so libshaman_ledger.dylib libshaman_ledger.a; do
  [[ -f ../shaman_ledger/src/target/release/$f ]] && cp ../shaman_ledger/src/target/release/$f ../shaman_ledger/release/$TRIPLET/
done
true
