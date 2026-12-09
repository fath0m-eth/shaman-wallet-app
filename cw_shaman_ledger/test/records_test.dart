// Wallet transactions to engine events. The first group needs no engine; the
// second runs the events through it when SHAMAN_LEDGER_LIB is set (see
// cw_shaman_ledger_test.dart).
import 'dart:io';

import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:cw_shaman_ledger/src/decimal.dart';
import 'package:test/test.dart';

const xmr = LedgerAsset('XMR', 'Monero');

WalletTxRecord rec(int id, String wallet, String hash, TxDirection d, String qty,
        {DateTime? at, String fee = '0', TxClass? cls, String? price, String? cost, bool pending = false}) =>
    WalletTxRecord(
      eventId: id,
      walletKey: wallet,
      walletName: wallet,
      asset: xmr,
      txHash: hash,
      at: at ?? DateTime.utc(2026, 3, 1).add(Duration(hours: id)),
      direction: d,
      qty: qty,
      fee: fee,
      classification: cls,
      usdPrice: price,
      buyCost: cost,
      pending: pending,
    );

void main() {
  group('decimal', () {
    test('multiplies exactly', () {
      expect(decMul('0.000030000000', '150.25'), '0.0045075');
      expect(decMul('2.5', '160'), '400');
      expect(decAdd('0.1', '0.2'), '0.3');
      expect(decSub('1', '1.000000000001'), '-0.000000000001');
      expect(decCompare('1.50', '1.5'), 0);
    });
    test('rejects non-numbers', () {
      expect(() => decMul('1e5', '2'), throwsFormatException);
      expect(isDecimal('12.'), isFalse);
    });
  });

  group('buildLedger', () {
    test('unclassified transactions wait in review and send nothing to the engine', () {
      final b = buildLedger([rec(1, 'A', 'h1', TxDirection.incoming, '2')]);
      expect(b.events, isEmpty);
      expect(b.review.single.reason, AppReviewReason.Unclassified);
    });

    test('pending transactions are left out', () {
      final b = buildLedger([rec(1, 'A', 'h1', TxDirection.incoming, '2', pending: true)]);
      expect(b.events, isEmpty);
      expect(b.review, isEmpty);
    });

    test('a buy needs its dollar cost', () {
      final b = buildLedger([rec(1, 'A', 'h1', TxDirection.incoming, '2', cls: TxClass.buy)]);
      expect(b.review.single.reason, AppReviewReason.MissingCost);
      final ok = buildLedger([rec(1, 'A', 'h1', TxDirection.incoming, '2', cls: TxClass.buy, cost: '300')]);
      expect(ok.events.single.kind, containsPair('type', 'Buy'));
      expect(ok.events.single.kind['cost'], '300');
    });

    test('income is valued at quantity times the price', () {
      final b = buildLedger([rec(1, 'A', 'h1', TxDirection.incoming, '1.5', cls: TxClass.income, price: '160.10')]);
      expect((b.events.single.kind['value'] as Map)['usd'], '240.15');
    });

    test('a payment and its network fee are two disposals', () {
      final b = buildLedger([rec(2, 'A', 'h2', TxDirection.outgoing, '1', fee: '0.0001', cls: TxClass.spend, price: '200')]);
      expect(b.events.map((e) => e.kind['qty']), ['1', '0.0001']);
      expect(b.events.map((e) => e.id), [8, 9]);
      expect((b.events.last.kind['value'] as Map)['usd'], '0.02');
    });

    test('same transaction out of one wallet and into another is a transfer', () {
      final b = buildLedger([
        rec(1, 'A', 'h1', TxDirection.outgoing, '1', fee: '0.0001', price: '200'),
        rec(2, 'B', 'h1', TxDirection.incoming, '1'),
      ]);
      expect(b.review, isEmpty);
      final t = b.events.single.kind;
      expect(t['type'], 'Transfer');
      expect([t['from'], t['to']], ['A', 'B']);
      expect((t['fee'] as Map)['usd'], '0.02');
    });

    test('a transfer with a fee but no price waits for the price', () {
      final b = buildLedger([
        rec(1, 'A', 'h1', TxDirection.outgoing, '1', fee: '0.0001'),
        rec(2, 'B', 'h1', TxDirection.incoming, '1'),
      ]);
      expect(b.events, isEmpty);
      expect(b.review.single.reason, AppReviewReason.MissingFeePrice);
    });

    test('amounts that differ are not treated as a transfer', () {
      final b = buildLedger([
        rec(1, 'A', 'h1', TxDirection.outgoing, '1'),
        rec(2, 'B', 'h1', TxDirection.incoming, '0.4'),
      ]);
      expect(b.transfers, isEmpty);
      expect(b.review.length, 2);
    });

    test('records survive a JSON round trip', () {
      final r = rec(3, 'A', 'h3', TxDirection.outgoing, '1', fee: '0.01', cls: TxClass.sell, price: '150')..memo = 'rent';
      final back = WalletTxRecord.fromJson(r.toJson());
      expect(back.toJson(), r.toJson());
    });
  });

  group('through the engine', () {
    final lib = Platform.environment['SHAMAN_LEDGER_LIB'];
    final skip = lib == null ? 'Set SHAMAN_LEDGER_LIB to a built engine library' : null;
    const config = LedgerConfig(timeZone: 'America/New_York');

    test('buy, move to a second wallet, then sell: one Form 8949 line in the selling wallet', () {
      final records = [
        rec(1, 'A', 'h1', TxDirection.incoming, '2', at: DateTime.utc(2026, 1, 5, 15), cls: TxClass.buy, cost: '300'),
        rec(2, 'A', 'h2', TxDirection.outgoing, '2', at: DateTime.utc(2026, 2, 1, 15), fee: '0', price: '160'),
        rec(3, 'B', 'h2', TxDirection.incoming, '2', at: DateTime.utc(2026, 2, 1, 15, 2)),
        rec(4, 'B', 'h4', TxDirection.outgoing, '1', at: DateTime.utc(2026, 6, 1, 15), fee: '0.0001', cls: TxClass.sell, price: '200'),
      ];
      final b = buildLedger(records);
      expect(b.review, isEmpty);
      final report = ShamanLedger.open(lib).report(config: config, events: b.events, year: 2026);
      expect(report.exportReady, isTrue);
      final sale = report.rows!.firstWhere((r) => r.note == 'Sale');
      expect(sale.wallet, 'B');
      expect(sale.cost, '150.00');
      expect(sale.proceeds, '199.98'); // 200 less the 0.02 fee
      expect(sale.box, 'I');
    }, skip: skip);

    test('a sale without a price locks the export', () {
      final b = buildLedger([
        rec(1, 'A', 'h1', TxDirection.incoming, '2', cls: TxClass.buy, cost: '300'),
        rec(2, 'A', 'h2', TxDirection.outgoing, '1', fee: '0.0001', cls: TxClass.sell),
      ]);
      final report = ShamanLedger.open(lib).report(config: config, events: b.events, year: 2026);
      expect(report.exportReady, isFalse);
      expect(report.blocked!.single.reason, 'MissingPrice');
    }, skip: skip);
  });
}
