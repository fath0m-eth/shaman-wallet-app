# cw_shaman_ledger

Dart bindings for the Shaman Wallet ledger, tax and books engine. The engine is a Rust library (`shaman_ledger`) loaded with `dart:ffi`; it runs only on the device and makes no network calls.

The app stores ledger events and calls `ShamanLedger.report(...)` whenever it needs Form 8949 lines, Schedule D totals, income totals or the Needs review list. The engine rebuilds everything from the events each time, so a corrected price or classification updates every later gain.

## Wallet transactions to events

`lib/src/records.dart` turns a wallet's history into engine events without needing the engine:

- `netWalletTransactions` combines a wallet's history entries into one net amount per transaction (Monero lists a transaction once per subaddress or account).
- `WalletTxRecord` is one stored transaction plus what the user said it was (`TxClass`: buy, income, sell, spend), the USD price and a private memo.
- `buildLedger` produces the events, plus `AppReviewItem`s the app holds back until the user acts (not classified, a buy without its cost, a transfer fee without a price). The same transaction leaving one of the user's wallets and arriving in another becomes a `Transfer` automatically.

In the app, `lib/shaman/ledger_recorder.dart` records Monero transactions after each sync into an encrypted local box (`lib/shaman/ledger_store.dart`), and the Tax ledger screen (menu → Tax ledger) shows Needs review, totals and Form 8949 lines.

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

Without `SHAMAN_LEDGER_LIB` the tests that need the engine are skipped; the rest still run. On Windows, point it at `shaman_ledger.dll` (for example in `build\windows\x64\runner\Release`).

The tax rules themselves are tested in the engine repo (`cargo test`), by test-plan case ID.
