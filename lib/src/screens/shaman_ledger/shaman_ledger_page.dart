import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/shaman/ledger_recorder.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:flutter/material.dart';

/// Shaman tax ledger: what needs review, this year's Form 8949 lines and
/// totals, and every recorded transaction with what it was. Interim screen
/// until the designed Transactions screen (Ledger.dc.html) is built.
class ShamanLedgerPage extends BasePage {
  @override
  String get title => 'Tax ledger';

  @override
  Widget body(BuildContext context) => const _LedgerBody();
}

class _LedgerBody extends StatefulWidget {
  const _LedgerBody();

  @override
  State<_LedgerBody> createState() => _LedgerBodyState();
}

class _LedgerBodyState extends State<_LedgerBody> {
  final store = getIt<ShamanLedgerStore>();
  int year = DateTime.now().year;
  ShamanLedger? _engine;
  String? _engineError;

  @override
  void initState() {
    super.initState();
    try {
      _engine = ShamanLedger.open();
    } catch (e) {
      _engineError = 'The tax engine (shaman_ledger) could not be loaded: $e';
    }
    final wallet = getIt<AppStore>().wallet;
    if (wallet != null) recordWalletTransactions(wallet, store);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: store.listenable,
      builder: (context, _, __) {
        final records = store.records.toList()..sort((a, b) => b.at.compareTo(a.at));
        final build = buildLedger(records);
        LedgerReport? report;
        String? error = _engineError;
        if (_engine != null) {
          try {
            report = _engine!.report(config: store.config, events: build.events, year: year);
          } catch (e) {
            error = '$e';
          }
        }
        final byEvent = {for (final r in records) r.eventId: r};
        final engineReview = report?.needsReview.where((i) => i.blocksExport).toList() ?? [];
        final locked = build.review.isNotEmpty || engineReview.isNotEmpty || report == null;
        final years = {DateTime.now().year, ...records.map((r) => r.at.year)}.toList()..sort((a, b) => b - a);

        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            Wrap(spacing: 24, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              _labeled(context, 'Tax year', DropdownButton<int>(
                value: year,
                items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y'))],
                onChanged: (y) => setState(() => year = y!),
              )),
              _labeled(context, 'Time zone', DropdownButton<String>(
                value: store.timeZone,
                items: [for (final tz in ShamanLedgerStore.usTimeZones) DropdownMenuItem(value: tz, child: Text(tz))],
                onChanged: (tz) => store.setTimeZone(tz!),
              )),
            ]),
            const SizedBox(height: 12),
            if (error != null) _card(context, Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            _card(
              context,
              Text(
                locked
                    ? 'Export locked: ${build.review.length + engineReview.length} item(s) need review.'
                    : 'Ready: every transaction for $year is classified and valued.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            Text('Records stay on this device, encrypted. Prices are entered by you for now; '
                'the Kraken price download is not built yet.',
                style: Theme.of(context).textTheme.bodySmall),
            _section(context, 'Needs review'),
            if (build.review.isEmpty && engineReview.isEmpty) const Text('Nothing to review.'),
            for (final item in build.review)
              _txTile(context, item.record, subtitle: _appReason(item.reason), action: 'Review'),
            for (final item in engineReview)
              byEvent[item.event ~/ 4] == null
                  ? ListTile(title: Text(item.reason), subtitle: Text(item.note))
                  : _txTile(context, byEvent[item.event ~/ 4]!, subtitle: _engineReason(item.reason, item.note), action: 'Fix'),
            if (report != null) ..._totals(context, report),
            if (report?.rows != null && report!.rows!.isNotEmpty) ..._form8949(context, report.rows!, records),
            _section(context, 'All transactions'),
            if (records.isEmpty) const Text('No transactions recorded yet. Open a Monero wallet and let it sync.'),
            for (final r in records)
              _txTile(context, r, subtitle: _describe(r, build, records), action: build.transfers.contains(r.key) ? 'Price' : 'Edit'),
          ],
        );
      },
    );
  }

  Widget _labeled(BuildContext context, String label, Widget child) =>
      Row(mainAxisSize: MainAxisSize.min, children: [Text('$label  '), child]);

  Widget _card(BuildContext context, Widget child) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
        child: child,
      );

  Widget _section(BuildContext context, String title) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      );

  Widget _txTile(BuildContext context, WalletTxRecord r, {required String subtitle, required String action}) {
    final sign = r.direction == TxDirection.incoming ? 'Received' : 'Sent';
    final date = r.at.toLocal().toString().substring(0, 16);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('$sign ${r.qty} ${r.asset.symbol} · ${r.walletName}${r.pending ? ' · pending' : ''}'),
      subtitle: Text('$date · $subtitle'),
      trailing: r.pending ? null : TextButton(onPressed: () => _edit(context, r), child: Text(action)),
    );
  }

  List<Widget> _totals(BuildContext context, LedgerReport report) {
    final d = report.scheduleD;
    String line(String label, String key) => '$label: \$${d[key] ?? '0'}';
    return [
      _section(context, 'Totals for $year'),
      Text(line('Short-term proceeds', 'short_proceeds')),
      Text(line('Short-term cost', 'short_cost')),
      Text(line('Short-term gain or loss', 'short_gain')),
      Text(line('Long-term proceeds', 'long_proceeds')),
      Text(line('Long-term cost', 'long_cost')),
      Text(line('Long-term gain or loss', 'long_gain')),
      const SizedBox(height: 8),
      Text('Income, Schedule 1 line 8v: \$${report.income['schedule_1_line_8v'] ?? '0'}'),
      Text('Income, Schedule C: \$${report.income['schedule_c'] ?? '0'}'),
    ];
  }

  List<Widget> _form8949(BuildContext context, List<Form8949Row> rows, List<WalletTxRecord> records) {
    final names = {for (final r in records) r.walletKey: r.walletName};
    return [
      _section(context, 'Form 8949 lines'),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Description')),
            DataColumn(label: Text('Acquired')),
            DataColumn(label: Text('Sold')),
            DataColumn(label: Text('Proceeds'), numeric: true),
            DataColumn(label: Text('Cost'), numeric: true),
            DataColumn(label: Text('Gain'), numeric: true),
            DataColumn(label: Text('Box')),
            DataColumn(label: Text('Wallet')),
          ],
          rows: [
            for (final r in rows)
              DataRow(cells: [
                DataCell(Text(r.description)),
                DataCell(Text(r.acquired)),
                DataCell(Text(r.sold)),
                DataCell(Text(r.proceeds)),
                DataCell(Text(r.cost)),
                DataCell(Text(r.gain)),
                DataCell(Text(r.box)),
                DataCell(Text(names[r.wallet] ?? r.wallet)),
              ]),
          ],
        ),
      ),
    ];
  }

  String _appReason(AppReviewReason r) => switch (r) {
        AppReviewReason.Unclassified => 'What was this? Not classified yet.',
        AppReviewReason.MissingCost => 'Bought: enter what you paid in dollars.',
        AppReviewReason.MissingFeePrice => 'Transfer between your wallets: enter the price to value its network fee.',
      };

  String _engineReason(String reason, String note) => switch (reason) {
        'MissingPrice' => 'Missing price: enter the USD price at the time.',
        'NotEnoughLots' => 'Spends more than this wallet holds on record. Classify earlier receipts first.',
        _ => '$reason${note.isEmpty ? '' : ': $note'}',
      };

  String _describe(WalletTxRecord r, LedgerBuild build, List<WalletTxRecord> all) {
    if (build.transfers.contains(r.key)) {
      final other = all.where((o) => o.txHash == r.txHash && o.key != r.key && build.transfers.contains(o.key));
      final name = other.isEmpty ? 'another wallet' : other.first.walletName;
      return r.direction == TxDirection.outgoing ? 'Transfer to $name' : 'Transfer from $name';
    }
    final price = r.usdPrice == null ? 'no price' : '\$${r.usdPrice}/${r.asset.symbol}';
    final what = switch (r.classification) {
      null => 'Not classified',
      TxClass.buy => 'Bought for \$${r.buyCost ?? '?'}',
      TxClass.income => 'Income · $price',
      TxClass.sell => 'Sold · $price',
      TxClass.spend => 'Payment · $price',
    };
    return r.memo.isEmpty ? what : '$what · ${r.memo}';
  }

  Future<void> _edit(BuildContext context, WalletTxRecord r) async {
    final transfer = buildLedger(store.records).transfers.contains(r.key);
    final updated = await showDialog<WalletTxRecord>(
      context: context,
      builder: (_) => _ClassifyDialog(record: r, transfer: transfer),
    );
    if (updated != null) await store.put(updated);
  }
}

class _ClassifyDialog extends StatefulWidget {
  const _ClassifyDialog({required this.record, required this.transfer});
  final WalletTxRecord record;
  final bool transfer;

  @override
  State<_ClassifyDialog> createState() => _ClassifyDialogState();
}

class _ClassifyDialogState extends State<_ClassifyDialog> {
  late TxClass? cls = widget.record.classification;
  late final price = TextEditingController(text: widget.record.usdPrice ?? '');
  late final priceNote = TextEditingController(text: widget.record.priceNote ?? '');
  late final cost = TextEditingController(text: widget.record.buyCost ?? '');
  late final memo = TextEditingController(text: widget.record.memo);
  String? error;

  static const _labels = {
    TxClass.buy: 'Bought with dollars (withdrawn from an exchange)',
    TxClass.income: 'Income (payment for work, reward, airdrop)',
    TxClass.sell: 'Sold for dollars',
    TxClass.spend: 'Paid for goods or services',
  };

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final choices = r.direction == TxDirection.incoming ? incomingClasses : outgoingClasses;
    return AlertDialog(
      title: Text('${r.direction == TxDirection.incoming ? 'Received' : 'Sent'} ${r.qty} ${r.asset.symbol}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r.walletName} · ${r.at.toLocal().toString().substring(0, 16)}'
                '${r.fee == '0' ? '' : ' · network fee ${r.fee} ${r.asset.symbol}'}'),
            const SizedBox(height: 12),
            if (widget.transfer)
              const Text('A move between two of your wallets: not a sale. Basis and dates move with the coins. '
                  'A price is only needed to value the network fee.')
            else
              for (final c in choices)
                RadioListTile<TxClass>(
                  contentPadding: EdgeInsets.zero,
                  value: c,
                  groupValue: cls,
                  title: Text(_labels[c]!),
                  onChanged: (v) => setState(() => cls = v),
                ),
            if (!widget.transfer && cls == TxClass.buy)
              TextField(controller: cost, decoration: const InputDecoration(labelText: 'Total paid in USD, including fees')),
            TextField(controller: price, decoration: InputDecoration(labelText: 'USD price per ${r.asset.symbol} at the time')),
            TextField(controller: priceNote, decoration: const InputDecoration(labelText: 'Where the price came from (saved in the audit trail)')),
            TextField(controller: memo, decoration: const InputDecoration(labelText: 'Memo (private, never on-chain)')),
            if (error != null) Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }

  void _save() {
    String? num(TextEditingController c, String label) {
      final t = c.text.trim().replaceAll(',', '').replaceAll(r'$', '');
      if (t.isEmpty) return null;
      if (!isDecimal(t) || t.startsWith('-')) throw FormatException('$label must be a number like 154.20');
      return decNormalize(t);
    }

    try {
      final r = widget.record;
      r
        ..classification = widget.transfer ? r.classification : cls
        ..usdPrice = num(price, 'Price')
        ..priceNote = priceNote.text.trim().isEmpty ? null : priceNote.text.trim()
        ..buyCost = cls == TxClass.buy ? num(cost, 'Total paid') : r.buyCost
        ..memo = memo.text.trim();
      Navigator.pop(context, r);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }
}
