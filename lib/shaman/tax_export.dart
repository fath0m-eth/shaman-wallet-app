import 'dart:io';

import 'package:cake_wallet/shaman/ledger_snapshot.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';

/// Writes the tax files for [snap]'s year into [dir] and returns their paths.
/// Files are written only where the user chose; nothing is uploaded (D-001).
///
/// - form-8949-YEAR.csv: one line per sale, Part I box I / Part II box L
/// - schedule-d-YEAR.csv: lines 3 and 10 totals and the net
/// - income-YEAR.csv: Schedule 1 line 8v and Schedule C totals, plus each income item
/// - audit-ledger-YEAR.csv: every ledger entry with its classification, price source and memo
/// - READ-ME-YEAR.txt: what each file is and the disclaimer
Future<List<String>> writeTaxExports(LedgerSnapshot snap, String dir) async {
  final report = snap.report;
  final rows = report?.rows;
  if (report == null || rows == null) throw StateError('The export is locked until Needs review is empty.');
  final y = snap.year;
  final out = <String>[];

  Future<void> write(String name, String text) async {
    final f = File('$dir${Platform.pathSeparator}$name');
    await f.writeAsString(text);
    out.add(f.path);
  }

  final byEvent = snap.byEvent;
  String walletOf(int event) => byEvent[event ~/ 4]?.walletName ?? '';

  // Form 8949
  final f8949 = StringBuffer()
    ..writeln(_csv([
      'Part', 'Box', '(a) Description', '(b) Date acquired', '(c) Date sold', '(d) Proceeds', '(e) Cost basis',
      '(f) Code', '(g) Adjustment', '(h) Gain or (loss)', 'Term', 'Wallet', 'Price source', 'Note',
    ]));
  final sorted = [...rows]..sort((a, b) => a.box == b.box ? a.sold.compareTo(b.sold) : a.box.compareTo(b.box));
  for (final r in sorted) {
    f8949.writeln(_csv([
      r.box == 'L' ? 'II' : 'I', r.box, r.description, r.acquired, r.sold, _money(r.proceeds), _money(r.cost),
      '', '', _money(r.gain), r.term, walletOf(r.event), r.priceSource, r.note,
    ]));
  }
  await write('form-8949-$y.csv', f8949.toString());

  // Schedule D
  final d = report.scheduleD;
  final sched = StringBuffer()
    ..writeln(_csv(['Line', 'Description', 'Proceeds', 'Cost basis', 'Gain or (loss)']))
    ..writeln(_csv(['3', 'Short-term from Form 8949 box I', _money(d['short_proceeds']), _money(d['short_cost']), _money(d['short_gain'])]))
    ..writeln(_csv(['10', 'Long-term from Form 8949 box L', _money(d['long_proceeds']), _money(d['long_cost']), _money(d['long_gain'])]))
    ..writeln(_csv(['7', 'Net short-term gain or (loss)', '', '', _money(d['short_gain'])]))
    ..writeln(_csv(['15', 'Net long-term gain or (loss)', '', '', _money(d['long_gain'])]))
    ..writeln(_csv(['16', 'Total', '', '', _money(snap.realized)]));
  await write('schedule-d-$y.csv', sched.toString());

  // Income
  final inc = StringBuffer()
    ..writeln(_csv(['Form', 'Line', 'Amount']))
    ..writeln(_csv(['Schedule 1', '8v (digital assets received as ordinary income)', _money(snap.income8v)]))
    ..writeln(_csv(['Schedule C', 'Gross receipts', _money(snap.incomeC)]))
    ..writeln()
    ..writeln(_csv(['Date received', 'Wallet', 'Asset', 'Quantity', 'USD price', 'Value when received', 'Price source', 'Memo']));
  for (final r in snap.recordsThisYear.where((r) => r.classification == TxClass.income && !r.pending).toList()..sort((a, b) => a.at.compareTo(b.at))) {
    final value = (double.tryParse(r.qty) ?? 0) * (double.tryParse(r.usdPrice ?? '') ?? 0);
    inc.writeln(_csv([_date(r.at), r.walletName, r.asset.symbol, r.qty, r.usdPrice ?? '', value.toStringAsFixed(2), r.priceNote ?? '', r.memo]));
  }
  await write('income-$y.csv', inc.toString());

  // Audit ledger: every entry this year, with what the user said about it.
  final transfers = snap.build.transfers;
  final audit = StringBuffer()
    ..writeln(_csv([
      'Date', 'Wallet', 'Asset', 'Network', 'Direction', 'Quantity', 'Network fee', 'Transaction ID', 'Treatment',
      'USD price', 'Price source', 'Purchase cost (USD)', 'Pending', 'Memo',
    ]));
  for (final r in snap.recordsThisYear.toList()..sort((a, b) => a.at.compareTo(b.at))) {
    final treatment = transfers.contains(r.key)
        ? 'Self-transfer (not taxable)'
        : switch (r.classification) {
            TxClass.buy => 'Bought (cost basis)',
            TxClass.income => 'Income',
            TxClass.sell => 'Sold',
            TxClass.spend => 'Payment (disposal)',
            null => 'Unclassified',
          };
    audit.writeln(_csv([
      r.at.toUtc().toIso8601String(), r.walletName, r.asset.symbol, r.asset.network, r.direction.name, r.qty, r.fee, r.txHash, treatment,
      r.usdPrice ?? '', r.priceNote ?? '', r.buyCost ?? '', r.pending ? 'yes' : 'no', r.memo,
    ]));
  }
  await write('audit-ledger-$y.csv', audit.toString());

  await write('READ-ME-$y.txt', '''
Shaman Wallet tax export, tax year $y
Made ${DateTime.now().toIso8601String()} with engine ${report.engineVersion}. Lot method: FIFO.

form-8949-$y.csv    One line per sale or payment. Self-custody trades aren't reported on a 1099-DA,
                    so short-term sales go in Part I box I and long-term sales in Part II box L.
schedule-d-$y.csv   Totals for Schedule D lines 3, 10, 7, 15 and 16.
income-$y.csv       Schedule 1 line 8v and Schedule C totals, and each income item valued when received.
audit-ledger-$y.csv Every ledger entry this year: classification, price and its source, and your memos.

Draft figures from your local ledger. Not tax advice; have a tax professional review before filing.
''');
  return out;
}

String _csv(List<String> cells) => cells.map((c) {
      final s = c.replaceAll('\r', ' ').replaceAll('\n', ' ');
      // Quote when needed; a leading = + - @ is prefixed so spreadsheets don't run it as a formula.
      final safe = RegExp(r'^[=+\-@]').hasMatch(s) && double.tryParse(s) == null ? "'$s" : s;
      return safe.contains(',') || safe.contains('"') || safe != s.trim() ? '"${safe.replaceAll('"', '""')}"' : safe;
    }).join(',');

String _money(String? v) => (double.tryParse(v ?? '') ?? 0).toStringAsFixed(2);

String _date(DateTime at) {
  final l = at.toLocal();
  return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
}
