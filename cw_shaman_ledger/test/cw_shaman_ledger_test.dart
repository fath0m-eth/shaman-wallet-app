// Runs against a built engine library. Build it with
// scripts/<platform>/build_shaman_ledger.sh, then:
//   SHAMAN_LEDGER_LIB=/path/to/libshaman_ledger.so dart test
import 'dart:io';

import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:test/test.dart';

void main() {
  final lib = Platform.environment['SHAMAN_LEDGER_LIB'];
  final skip = lib == null ? 'Set SHAMAN_LEDGER_LIB to a built engine library' : null;

  const eth = LedgerAsset('ETH', 'Ethereum');
  const usdc = LedgerAsset('USDC', 'Ethereum');
  final config = LedgerConfig(timeZone: 'America/New_York');

  test('T-001 through the bridge', () {
    final ledger = ShamanLedger.open(lib);
    final report = ledger.report(config: config, year: 2026, events: [
      LedgerEvent.buy(1, DateTime.utc(2026, 1, 10, 17), wallet: 'Main vault', asset: eth, qty: '1', cost: '2000'),
      LedgerEvent.swap(2, DateTime.utc(2026, 4, 10, 16),
          wallet: 'Main vault', give: eth, giveQty: '0.5', get: usdc, getQty: '1712.40', received: const LedgerValue('1712.40', PriceSourceType.KrakenMinute)),
    ]);
    expect(report.exportReady, isTrue);
    expect(report.rows!.single.gain, '712.40');
    expect(report.rows!.single.box, 'I');
  }, skip: skip);

  test('missing price locks the export', () {
    final ledger = ShamanLedger.open(lib);
    final report = ledger.report(config: config, year: 2026, events: [
      LedgerEvent.buy(1, DateTime.utc(2026, 1, 10, 17), wallet: 'Main vault', asset: eth, qty: '1', cost: '2000'),
      LedgerEvent.swap(2, DateTime.utc(2026, 4, 10, 16), wallet: 'Main vault', give: eth, giveQty: '0.5', get: usdc, getQty: '1712.40'),
    ]);
    expect(report.exportReady, isFalse);
    expect(report.blocked!.single.reason, 'MissingPrice');
  }, skip: skip);
}
