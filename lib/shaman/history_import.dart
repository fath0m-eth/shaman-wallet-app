import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/prices/apply_prices.dart';
import 'package:cake_wallet/shaman/prices/kraken_prices.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';

/// Reads transaction history from CSV files the user downloaded (design:
/// ImportHistory.dc.html). Files are read on the device and not kept;
/// Shaman never looks addresses up.

/// Splits CSV text into rows, handling quoted cells and "" escapes.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString());
  if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
  return rows;
}

/// Which column holds each field. Required: date, amount, transaction ID.
class ImportColumns {
  int? date, direction, amount, fee, txid, memo;

  bool get complete => date != null && amount != null && txid != null;

  /// Guesses columns from header names (Monero GUI and Feather exports match).
  static ImportColumns guess(List<String> header) {
    final h = header.map((e) => e.trim().toLowerCase()).toList();
    int? find(List<String> names) {
      for (final n in names) {
        final i = h.indexOf(n);
        if (i >= 0) return i;
      }
      for (final n in names) {
        final i = h.indexWhere((x) => x.contains(n));
        if (i >= 0) return i;
      }
      return null;
    }

    return ImportColumns()
      ..date = find(['date', 'timestamp', 'time', 'epoch'])
      ..direction = find(['direction', 'type', 'in/out'])
      ..amount = find(['amount', 'quantity', 'value'])
      ..fee = find(['fee'])
      ..txid = find(['txid', 'tx id', 'transaction id', 'hash', 'tx hash'])
      ..memo = find(['description', 'label', 'note', 'memo']);
  }
}

class ParsedTx {
  ParsedTx(this.txHash, this.at, this.direction, this.qty, this.fee, this.memo);
  final String txHash;
  final DateTime at;
  final TxDirection direction;
  final String qty;
  final String fee;
  final String memo;
}

class ImportPlan {
  ImportPlan(this.rowsRead, this.parsed, this.newRecords, this.duplicates, this.selfTransfers, this.priced, this.problems);
  final int rowsRead;
  final int parsed;
  final List<WalletTxRecord> newRecords;
  final int duplicates;
  final int selfTransfers;

  /// New records with a Kraken price for their minute.
  final int priced;
  final List<String> problems;
}

DateTime? _parseDate(String s) {
  final t = s.trim();
  if (t.isEmpty) return null;
  final n = int.tryParse(t);
  if (n != null) return DateTime.fromMillisecondsSinceEpoch(n > 100000000000 ? n : n * 1000, isUtc: true);
  return DateTime.tryParse(t) ?? DateTime.tryParse(t.replaceFirst(' ', 'T'));
}

String? _decimal(String s) {
  final t = s.trim().replaceAll(',', '').replaceAll(RegExp(r'[A-Za-z ]'), '');
  if (t.isEmpty) return null;
  final abs = t.startsWith('-') || t.startsWith('+') ? t.substring(1) : t;
  return isDecimal(abs) ? decNormalize(abs) : null;
}

/// Turns CSV rows into ledger records for one wallet, skipping ones already in
/// the ledger. Imported records start unclassified (Needs review).
Future<ImportPlan> planImport({
  required List<List<String>> rows,
  required ImportColumns cols,
  required String walletKey,
  required String walletName,
  required LedgerAsset asset,
  required ShamanLedgerStore store,
}) async {
  final problems = <String>[];
  final txs = <ParsedTx>[];
  for (var i = 1; i < rows.length; i++) {
    final r = rows[i];
    String at(int? c) => c != null && c < r.length ? r[c] : '';
    final date = _parseDate(at(cols.date));
    final rawAmount = at(cols.amount).trim();
    final qty = _decimal(rawAmount);
    final txid = at(cols.txid).trim();
    if (date == null || qty == null || txid.isEmpty) {
      if (problems.length < 5) problems.add('Row ${i + 1}: missing or unreadable date, amount or transaction ID');
      continue;
    }
    final dirText = at(cols.direction).trim().toLowerCase();
    final outgoing = rawAmount.startsWith('-') || dirText.startsWith('out') || dirText.contains('sent') || dirText.contains('send') || dirText.contains('withdraw');
    final fee = _decimal(at(cols.fee)) ?? '0';
    if (qty == '0' && fee == '0') continue;
    txs.add(ParsedTx(txid, date, outgoing ? TxDirection.outgoing : TxDirection.incoming, qty, outgoing ? fee : '0', at(cols.memo).trim()));
  }

  // Rows that share a transaction ID and direction are one transaction.
  final joined = <String, ParsedTx>{};
  for (final t in txs) {
    final k = '${t.txHash}|${t.direction.name}';
    final prev = joined[k];
    joined[k] = prev == null
        ? t
        : ParsedTx(t.txHash, prev.at, t.direction, decNormalize('${double.parse(prev.qty) + double.parse(t.qty)}'), prev.fee == '0' ? t.fee : prev.fee,
            prev.memo.isEmpty ? t.memo : prev.memo);
  }

  final existing = store.records.toList();
  var duplicates = 0;
  final fresh = <WalletTxRecord>[];
  var nextId = await store.peekEventId();
  for (final t in joined.values) {
    final key = WalletTxRecord.recordKey(walletKey, t.txHash, t.direction);
    if (existing.any((e) => e.key == key)) {
      duplicates++;
      continue;
    }
    fresh.add(WalletTxRecord(
      eventId: nextId++,
      walletKey: walletKey,
      walletName: walletName,
      asset: asset,
      txHash: t.txHash,
      at: t.at,
      direction: t.direction,
      qty: t.qty,
      fee: t.fee,
      memo: t.memo,
    ));
  }
  final transfers = buildLedger([...existing, ...fresh]).transfers;
  final self = fresh.where((r) => transfers.contains(r.key)).length;
  await KrakenPrices.instance.load();
  final priced = fresh.where((r) => KrakenPrices.instance.minutePrice(r.asset.symbol, r.at) != null).length;
  return ImportPlan(rows.length - 1, joined.length, fresh, duplicates, self, priced, problems);
}

/// Saves the planned records, taking real event ids from the store.
Future<int> commitImport(ImportPlan plan, ShamanLedgerStore store) async {
  for (final r in plan.newRecords) {
    await store.put(WalletTxRecord(
      eventId: await store.takeEventId(),
      walletKey: r.walletKey,
      walletName: r.walletName,
      asset: r.asset,
      txHash: r.txHash,
      at: r.at,
      direction: r.direction,
      qty: r.qty,
      fee: r.fee,
      memo: r.memo,
    ));
  }
  await applyKrakenPrices(store);
  return plan.newRecords.length;
}
