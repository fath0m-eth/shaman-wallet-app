# cw_shaman_ledger

Dart bindings for the Shaman Wallet ledger, tax and books engine. The engine is a Rust library (`shaman_ledger`) loaded with `dart:ffi`; it runs only on the device and makes no network calls.

The app stores ledger events and calls `ShamanLedger.report(...)` whenever it needs Form 8949 lines, Schedule D totals, income totals or the Needs review list. The engine rebuilds everything from the events each time, so a corrected price or classification updates every later gain.

## Build the library

The engine source lives in the private `fath0m-eth/shaman-wallet` repo (`engine/`).

```sh
# Linux or macOS
./scripts/linux/build_shaman_ledger.sh      # or scripts/macos/
# Windows (from WSL, like the Monero libraries)
./scripts/windows/build_shaman_ledger.sh
```

Set `SHAMAN_LEDGER_DIR` to a local checkout of `engine/` to build from it instead of cloning. The Windows and Linux CMake files bundle the library with the app when it has been built.

## Test

```sh
cd cw_shaman_ledger
SHAMAN_LEDGER_LIB=../scripts/shaman_ledger/release/x86_64-unknown-linux-gnu/libshaman_ledger.so dart test
```

The tax rules themselves are tested in the engine repo (`cargo test`), by test-plan case ID.
