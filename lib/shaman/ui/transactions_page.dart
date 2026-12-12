import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/shaman/ledger_recorder.dart';
import 'package:cake_wallet/shaman/ledger_snapshot.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/tax_export.dart';
import 'package:cake_wallet/shaman/ui/shell.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/shaman/ui/record_editor_page.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';

/// Personal tax Transactions (design: Ledger.dc.html): year totals, the
/// Needs review queue, the export card and every recorded transaction.
class TransactionsPage extends StatefulWidget {
  const TransactionsPage({super.key});

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  final store = getIt<ShamanLedgerStore>();
  bool exporting = false;

  /// Transaction open in the editor page instead of the list.
  WalletTxRecord? editing;

  Future<void> _export(LedgerSnapshot snap) async {
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Choose where to save the ${snap.year} tax files');
    if (dir == null || !mounted) return;
    setState(() => exporting = true);
    List<String> files = const [];
    String? error;
    try {
      files = await writeTaxExports(snap, dir);
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() => exporting = false);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: SC.card,
        title: Text(error == null ? 'Saved ${files.length} files' : 'Couldn\'t save the files', style: sMono(17)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (error != null) Text(error, style: sBody(13, color: SC.red)),
          for (final p in files) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(p.split(RegExp(r'[\\/]')).last, style: sMono(12.5, weight: FontWeight.w400))),
          if (error == null) ...[const SizedBox(height: 8), Text('In $dir', style: sBody(12, color: SC.muted))],
        ]),
        actions: [
          if (error == null) SButton('Open folder', small: true, onPressed: () => launchUrl(Uri.file(dir))),
          SButton('Done', small: true, primary: true, onPressed: () => Navigator.pop(c)),
        ],
      ),
    );
  }
  int year = DateTime.now().year;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  void initState() {
    super.initState();
    final wallet = getIt<AppStore>().wallet;
    if (wallet != null) recordWalletTransactions(wallet, store);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: store.listenable,
        builder: (context, _, __) => _build(context, LedgerSnapshot.compute(store, year)),
      );

  Widget _build(BuildContext context, LedgerSnapshot snap) {
    final e = editing;
    if (e != null) {
      return RecordEditorPage(
        key: ValueKey(e.key),
        record: e,
        transfer: snap.build.transfers.contains(e.key),
        snap: snap,
        onOtherPriced: (o) => store.put(o),
        onDone: (updated) async {
          setState(() => editing = null);
          if (updated != null) await store.put(updated);
        },
      );
    }
    final years = {DateTime.now().year, ...snap.records.map((r) => r.at.year)}.toList()..sort((a, b) => b - a);
    final review = _reviewCard(snap);
    final export = _exportCard(snap);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SPageHeader(
        'Transactions',
        afterTitle: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: SC.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.border)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: year,
              dropdownColor: SC.card,
              style: sBody(13.5, weight: FontWeight.w600),
              iconEnabledColor: SC.green,
              items: [for (final y in years) DropdownMenuItem(value: y, child: Text('Tax year $y'))],
              onChanged: (y) => setState(() => year = y!),
            ),
          ),
        ),
        trailing: const [privacyPill],
      ),
      if (snap.error != null) ...[
        SCard(color: const Color(0xFF2A1418), borderColor: SC.red, child: Text(snap.error!, style: sBody(13.5, color: SC.red))),
        const SizedBox(height: 16),
      ],
      _totals(snap),
      const SizedBox(height: 24),
      LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 900) return Column(children: [review, const SizedBox(height: 24), export]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 63, child: review),
          const SizedBox(width: 24),
          Expanded(flex: 37, child: export),
        ]);
      }),
      const SizedBox(height: 24),
      _allTransactions(snap),
    ]);
  }

  Widget _totals(LedgerSnapshot snap) {
    Widget tile(String label, String value, Color color, {String? sub}) => Expanded(
          child: SCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: sBody(12.5, color: SC.textSoft)),
              const SizedBox(height: 6),
              Text(value, style: sMono(19, color: color)),
              if (sub != null) ...[const SizedBox(height: 4), Text(sub, style: sBody(11.5, color: SC.muted))],
            ]),
          ),
        );
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        tile('Short-term net · box I', usd(snap.shortGain, signed: true), gainColor(snap.shortGain)),
        const SizedBox(width: 12),
        tile('Long-term net · box L', usd(snap.longGain, signed: true), gainColor(snap.longGain)),
        const SizedBox(width: 12),
        tile('Ordinary income', usd(snap.incomeTotal), SC.purple, sub: 'Sch 1 line 8v ${usd(snap.income8v)} · Sch C ${usd(snap.incomeC)}'),
        const SizedBox(width: 12),
        tile('Ledger entries', '${snap.recordsThisYear.length}', SC.text, sub: '${snap.taxableRows} taxable'),
      ]),
    );
  }

  Widget _reviewCard(LedgerSnapshot snap) {
    final n = snap.reviewCount;
    final byEvent = snap.byEvent;
    final items = <Widget>[
      for (final item in snap.build.review) _reviewItem(item.record, appReasonText(item.reason), item.reason),
      for (final item in snap.engineReview)
        if (byEvent[item.event ~/ 4] case final r?) _reviewItem(r, engineReasonText(item.reason, item.note), null)
        else SCard(color: SC.bg, radius: 12, padding: const EdgeInsets.all(14), child: Text(engineReasonText(item.reason, item.note))),
    ];
    return SCard(
      color: n > 0 ? SC.amberCard : SC.card,
      borderColor: n > 0 ? SC.amberBorder : SC.border,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('Needs review', style: sMono(18, color: n > 0 ? SC.amber : SC.text)),
          const SizedBox(width: 8),
          Icon(Icons.info_outline, size: 16, color: n > 0 ? SC.amber : SC.muted),
          const Spacer(),
          Text(n == 0 ? 'Nothing to review' : '$n ${n == 1 ? 'item blocks' : 'items block'} the export', style: sBody(13, color: n > 0 ? SC.amber : SC.muted)),
        ]),
        const SizedBox(height: 16),
        if (items.isEmpty)
          Text('Every transaction is classified and valued.', style: sBody(13.5, color: SC.textSoft))
        else
          for (final w in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
      ]),
    );
  }

  Widget _reviewItem(WalletTxRecord r, String why, AppReviewReason? reason) {
    final answers = <(String, VoidCallback)>[];
    if (reason == AppReviewReason.Unclassified) {
      if (r.direction == TxDirection.incoming) {
        answers.add(('Bought', () => _edit(r, preset: TxClass.buy)));
        answers.add(('Income', () => _edit(r, preset: TxClass.income)));
      } else {
        answers.add(('Sold', () => _edit(r, preset: TxClass.sell)));
        answers.add(('Payment', () => _edit(r, preset: TxClass.spend)));
      }
    } else {
      answers.add(('Enter price', () => _edit(r)));
    }
    return SCard(
      color: SC.bg.withValues(alpha: 0.6),
      borderColor: SC.border,
      radius: 12,
      padding: const EdgeInsets.all(14),
      child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 10, spacing: 12, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_title(r), style: sBody(14.5, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text('${_date(r.at)} · ${r.walletName}. $why', style: sBody(12.5, color: SC.textSoft)),
          ]),
        ),
        Wrap(spacing: 8, children: [for (final (label, onTap) in answers) SButton(label, onPressed: onTap, small: true)]),
      ]),
    );
  }

  Widget _exportCard(LedgerSnapshot snap) {
    final rows = snap.report?.rows ?? const <Form8949Row>[];
    final boxI = rows.where((r) => r.box == 'I').length;
    final boxL = rows.where((r) => r.box == 'L').length;
    Widget line(String a, String b) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [Expanded(child: Text(a, style: sBody(13.5))), Text(b, style: sMono(12.5, weight: FontWeight.w400, color: SC.muted))]),
        );
    Widget setting(String a, String b) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [Expanded(child: Text(a, style: sBody(12.5, color: SC.muted))), Text(b, style: sBody(12.5))]),
        );
    final n = snap.reviewCount;
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Export ${snap.year}', style: sMono(18)),
        const SizedBox(height: 16),
        line('Form 8949, Part I · box I', snap.exportReady ? '$boxI rows' : '—'),
        line('Form 8949, Part II · box L', snap.exportReady ? '$boxL rows' : '—'),
        line('Schedule D totals', 'Lines 3 and 10'),
        line('Schedule 1, line 8v', usd(snap.income8v)),
        line('Schedule C', usd(snap.incomeC)),
        line('Full audit ledger', 'CSV, every entry and memo'),
        const SizedBox(height: 6),
        SCard(
          color: SC.tile,
          radius: 10,
          padding: const EdgeInsets.all(12),
          child: Text(
            'Trades from your own wallets aren\'t on any 1099-DA, so they go in box I (short-term) and box L (long-term). '
            'Income is valued when received, and that value becomes the coin\'s cost basis for a later sale.',
            style: sBody(12.5, color: SC.textSoft),
          ),
        ),
        const SizedBox(height: 16),
        const Divider(height: 1, color: SC.border),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('Tax settings', style: sBody(14, weight: FontWeight.w600))),
          InkWell(
            onTap: () => ShamanShell.of(context)?.go(ShamanSection.settings),
            child: Text('Change in Settings →', style: sBody(12.5, color: SC.cyan, weight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 8),
        setting('Lot method', 'FIFO'),
        setting('Airdrops & staking', 'Schedule 1, line 8v'),
        setting('Time zone', store.timeZone.split('/').last.replaceAll('_', ' ')),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: SButton(
            n > 0 ? 'Resolve $n ${n == 1 ? 'item' : 'items'} to export' : (exporting ? 'Exporting…' : 'Export ${snap.year} files'),
            primary: n == 0 && snap.exportReady,
            onPressed: n == 0 && snap.exportReady && !exporting ? () => _export(snap) : null,
          ),
        ),
        const SizedBox(height: 8),
        Text('Buying exports (\$9.99 per tax year) isn\'t built yet, so exporting is free in this test build.',
            style: sBody(11.5, color: SC.muted)),
        const SizedBox(height: 12),
        Text('Draft figures from your local ledger. Not tax advice; have a tax professional review before filing.',
            style: sBody(11.5, color: SC.muted)),
      ]),
    );
  }

  Widget _allTransactions(LedgerSnapshot snap) {
    final rowsByRecord = <int, List<Form8949Row>>{};
    for (final row in snap.report?.rows ?? const <Form8949Row>[]) {
      rowsByRecord.putIfAbsent(row.event ~/ 4, () => []).add(row);
    }
    final records = snap.recordsThisYear.toList();
    const cols = [56.0, 260.0, 110.0, 110.0, 110.0, 200.0, 240.0];
    Widget cell(int i, Widget child, {bool end = false}) =>
        SizedBox(width: cols[i], child: Align(alignment: end ? Alignment.centerRight : Alignment.centerLeft, child: child));
    Widget head(int i, String t, {bool end = false}) => cell(i, Text(t, style: sBody(12.5, color: SC.muted)), end: end);
    String sum(List<Form8949Row>? rows, String Function(Form8949Row) f) =>
        rows == null || rows.isEmpty ? '' : '${rows.fold<double>(0, (s, r) => s + (double.tryParse(f(r)) ?? 0))}';

    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('All transactions', style: sMono(18)),
        const SizedBox(height: 4),
        Text('Memos are private notes for your records, saved on this device only. Click a row to classify it or add a memo.',
            style: sBody(12.5, color: SC.textSoft)),
        const SizedBox(height: 16),
        if (records.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('No transactions in ${snap.year} yet. Open a Monero wallet in Wallets and let it sync; '
                'its transactions are recorded here automatically.', style: sBody(13.5, color: SC.textSoft)),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  head(0, 'Date'), head(1, 'Transaction'), head(2, 'Proceeds', end: true), head(3, 'Cost basis', end: true),
                  head(4, 'Gain / loss', end: true), const SizedBox(width: 16), head(5, 'Treatment'), head(6, 'Memo'),
                ]),
              ),
              for (final r in records) ...[
                Container(height: 1, width: cols.fold<double>(16, (a, b) => a + b), color: SC.border),
                InkWell(
                  onTap: r.pending ? null : () => _edit(r),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Builder(builder: (_) {
                      final rows = rowsByRecord[r.eventId];
                      final proceeds = sum(rows, (x) => x.proceeds);
                      final cost = sum(rows, (x) => x.cost);
                      final gain = sum(rows, (x) => x.gain);
                      return Row(children: [
                        cell(0, Text(_date(r.at), style: sMono(13, weight: FontWeight.w400, color: SC.textSoft))),
                        cell(1, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_title(r), style: sBody(13.5, weight: FontWeight.w600)),
                          Text('${r.asset.network} · ${r.walletName}${r.pending ? ' · pending' : ''}', style: sBody(12, color: SC.muted)),
                        ])),
                        cell(2, Text(proceeds.isEmpty ? '—' : usd(proceeds), style: sMono(13)), end: true),
                        cell(3, Text(cost.isEmpty ? '—' : usd(cost), style: sMono(13, weight: FontWeight.w400, color: SC.textSoft)), end: true),
                        cell(4, Text(gain.isEmpty ? '—' : usd(gain, signed: true), style: sMono(13, color: gain.isEmpty ? SC.muted : gainColor(gain))), end: true),
                        const SizedBox(width: 16),
                        cell(5, _treatment(r, snap, rows)),
                        cell(6, Text(r.memo.isEmpty ? 'Add memo' : r.memo, overflow: TextOverflow.ellipsis,
                            style: sBody(12.5, color: r.memo.isEmpty ? SC.muted : SC.text))),
                      ]);
                    }),
                  ),
                ),
              ],
            ]),
          ),
      ]),
    );
  }

  Widget _treatment(WalletTxRecord r, LedgerSnapshot snap, List<Form8949Row>? rows) {
    if (r.pending) return const SPill('Pending', color: SC.muted, background: SC.tile);
    if (snap.build.transfers.contains(r.key)) return const SPill('Self-transfer · not taxable');
    if (snap.build.review.any((i) => i.record.key == r.key) || snap.engineReview.any((i) => i.event ~/ 4 == r.eventId)) {
      return const SPill('Needs review', color: SC.amber, background: SC.amberBg);
    }
    return switch (r.classification) {
      null => const SPill('Needs review', color: SC.amber, background: SC.amberBg),
      TxClass.buy => const SPill('Purchase · basis set', color: SC.textSoft, background: SC.tile),
      TxClass.income => const SPill('Income · Sch 1 · 8v', color: SC.purple, background: SC.purpleBg),
      TxClass.sell || TxClass.spend => (rows?.isNotEmpty ?? false) && rows!.every((x) => x.box == 'L')
          ? const SPill('Long-term · box L', color: SC.cyan, background: SC.cyanBg)
          : const SPill('Short-term · box I', color: SC.cyan, background: SC.cyanBg),
    };
  }

  String _title(WalletTxRecord r) => '${r.direction == TxDirection.incoming ? 'Received' : 'Sent'} ${r.qty} ${r.asset.symbol}';

  String _date(DateTime at) {
    final l = at.toLocal();
    return '${_months[l.month - 1]} ${l.day.toString().padLeft(2, '0')}';
  }

  /// Opens the transaction page (Enter a missing price / Edit transaction).
  void _edit(WalletTxRecord r, {TxClass? preset}) {
    if (preset != null) r.classification = preset;
    setState(() => editing = r);
  }
}
