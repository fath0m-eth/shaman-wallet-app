import 'dart:io';

import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/shaman/history_import.dart';
import 'package:cake_wallet/shaman/ledger_recorder.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/shell.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

enum _Source { moneroApp, otherCsv }

/// Import history (design: ImportHistory.dc.html): Source, Files, Columns,
/// Review, Done. Monero is the only chain in the tax ledger so far, so the
/// Monero wallet app and Other CSV sources work; the rest show as coming later.
class ImportHistoryPage extends StatefulWidget {
  const ImportHistoryPage({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  State<ImportHistoryPage> createState() => _ImportHistoryPageState();
}

class _ImportHistoryPageState extends State<ImportHistoryPage> {
  final store = getIt<ShamanLedgerStore>();
  final appStore = getIt<AppStore>();
  int step = 1;
  _Source source = _Source.moneroApp;

  /// Wallet choices: (key, name). The last choice is a wallet not in Shaman.
  late final List<(String, String)> wallets = _wallets();
  late String walletKey = wallets.isEmpty ? '' : wallets.first.$1;
  final otherName = TextEditingController();

  final files = <String>[];
  List<List<String>> rows = const [];
  ImportColumns cols = ImportColumns();
  ImportPlan? plan;
  int imported = 0;
  bool busy = false;
  String? error;

  static const _newWallet = '__new__';
  static const _asset = LedgerAsset('XMR', 'Monero');

  List<(String, String)> _wallets() {
    final out = <(String, String)>[];
    final w = appStore.wallet;
    if (w != null && w.type == WalletType.monero) out.add((ledgerWalletKey(w), '${w.name} · open wallet'));
    for (final r in store.records) {
      if (r.asset.symbol == 'XMR' && !out.any((e) => e.$1 == r.walletKey)) out.add((r.walletKey, r.walletName));
    }
    return out;
  }

  @override
  void dispose() {
    otherName.dispose();
    super.dispose();
  }

  String get chosenKey => walletKey == _newWallet
      ? 'monero:import-${otherName.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}'
      : walletKey;

  String get chosenName =>
      walletKey == _newWallet ? otherName.text.trim() : wallets.firstWhere((e) => e.$1 == walletKey).$2.replaceAll(' · open wallet', '');

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 12, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                onPressed: widget.onClose,
                tooltip: 'Back to Wallets',
                icon: const Icon(Icons.chevron_left, color: SC.text),
                style: IconButton.styleFrom(side: const BorderSide(color: SC.borderStrong), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
              ),
              const SizedBox(width: 14),
              Text('Import history', style: sMono(26)),
            ]),
            const SPill('Files are read on this computer only', icon: Icons.lock_outline),
          ]),
        ),
        _stepper(),
        const SizedBox(height: 20),
        SCard(
          padding: const EdgeInsets.all(24),
          child: switch (step) { 1 => _sourceStep(), 2 => _filesStep(), 3 => _columnsStep(), 4 => _reviewStep(), _ => _doneStep() },
        ),
      ]);

  Widget _stepper() => LayoutBuilder(builder: (context, c) {
        const names = ['Source', 'Files', 'Columns', 'Review', 'Done'];
        final w = (c.maxWidth - 4 * 10) / 5;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (var i = 0; i < 5; i++)
            Container(
              width: w < 120 ? 120 : w,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: SC.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: step == i + 1 ? SC.green : SC.border, width: step == i + 1 ? 1.5 : 1),
              ),
              child: Row(children: [
                CircleAvatar(
                  radius: 11,
                  backgroundColor: step > i + 1 || step == i + 1 ? SC.green : SC.tile,
                  child: step > i + 1
                      ? const Icon(Icons.check, size: 13, color: SC.onGreen)
                      : Text('${i + 1}', style: sBody(11.5, weight: FontWeight.w700, color: step == i + 1 ? SC.onGreen : SC.muted)),
                ),
                const SizedBox(width: 10),
                Text(names[i], style: sBody(13.5, weight: FontWeight.w600, color: step >= i + 1 ? SC.text : SC.muted)),
              ]),
            ),
        ]);
      });

  Widget _title(String t, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: sMono(18)),
          const SizedBox(height: 4),
          Text(sub, style: sBody(13, color: SC.textSoft)),
        ]),
      );

  Widget _nav({VoidCallback? back, required String next, VoidCallback? onNext}) => Column(children: [
        if (error != null) Align(alignment: Alignment.centerLeft, child: sHelp(error!, color: SC.red)),
        const Divider(height: 32, color: SC.border),
        Row(children: [
          SButton(back == null ? 'Cancel' : 'Back', onPressed: busy ? null : (back ?? widget.onClose)),
          const Spacer(),
          SButton(busy ? 'Working…' : next, primary: onNext != null && !busy, onPressed: busy ? null : onNext),
        ]),
      ]);

  // 1. Source ---------------------------------------------------------------

  Widget _sourceCard(String kind, Color kindColor, String name, String sub, {_Source? value}) {
    final on = value != null && source == value;
    return SizedBox(
      width: 250,
      height: 112,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: value == null ? null : () => setState(() => source = value),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: SC.bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? SC.green : SC.border, width: on ? 2 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(kind, style: sBody(11, weight: FontWeight.w700, color: value == null ? SC.muted : kindColor).copyWith(letterSpacing: 0.8)),
            const SizedBox(height: 6),
            Text(name, style: sBody(14.5, weight: FontWeight.w700, color: value == null ? SC.muted : SC.text)),
            const SizedBox(height: 4),
            Text(value == null ? 'Coming later' : sub, style: sBody(12.5, color: SC.muted)),
          ]),
        ),
      ),
    );
  }

  Widget _sourceStep() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title('Choose a wallet and source', 'Pick where the history comes from. You can import from several sources, one at a time.'),
        sLabel('Wallet'),
        SizedBox(
          width: 420,
          child: DropdownButtonFormField<String>(
            initialValue: walletKey.isEmpty ? _newWallet : walletKey,
            dropdownColor: SC.card,
            style: sBody(13.5, weight: FontWeight.w600),
            decoration: sInput(''),
            items: [
              for (final (k, n) in wallets) DropdownMenuItem(value: k, child: Text('$n · Monero')),
              const DropdownMenuItem(value: _newWallet, child: Text('A Monero wallet that isn\'t in Shaman')),
            ],
            onChanged: (v) => setState(() => walletKey = v ?? walletKey),
          ),
        ),
        if (walletKey == _newWallet || walletKey.isEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(width: 420, child: TextField(controller: otherName, style: sBody(14), decoration: sInput('Name it, e.g. Old GUI wallet'))),
          sHelp('Its history goes in your ledger so coins you moved from it keep their dates and cost basis.'),
        ],
        const SizedBox(height: 20),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _sourceCard('EXPLORER', SC.cyan, 'Etherscan', 'Also Basescan and Arbiscan'),
          _sourceCard('EXPLORER', SC.cyan, 'Solscan', 'Solana transfers and swaps'),
          _sourceCard('YOUR WALLET APP', SC.green, 'Monero GUI or Feather', 'Full history from your wallet', value: _Source.moneroApp),
          _sourceCard('YOUR WALLET APP', SC.green, 'Sparrow or Electrum', 'Every address in a Bitcoin wallet'),
          _sourceCard('EXCHANGE', SC.purple, 'Coinbase', 'Purchases and cost basis'),
          _sourceCard('EXCHANGE', SC.purple, 'Kraken', 'Purchases and cost basis'),
          _sourceCard('ANYTHING ELSE', SC.textSoft, 'Other CSV', 'Any Monero file with dates and amounts; you match the columns', value: _Source.otherCsv),
        ]),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: SC.tile, borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(source == _Source.moneroApp ? 'How to get the file from Monero GUI or Feather' : 'What the file needs',
                style: sBody(14, weight: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final (i, s) in (source == _Source.moneroApp
                    ? [
                        'Feather: open the wallet, then File → Export → Export history to CSV.',
                        'Monero GUI: open the wallet, go to Transactions and use Export to CSV.',
                        'Save the file somewhere on this computer. Nothing goes online.',
                      ]
                    : [
                        'One row per transaction, with a header row.',
                        'A date, an amount in XMR, and a transaction ID. A direction (in/out) or negative amounts for sends.',
                        'You match the columns on the next steps.',
                      ])
                .indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 22, child: Text('${i + 1}.', style: sMono(13, weight: FontWeight.w400, color: SC.green))),
                  Expanded(child: Text(s, style: sBody(13.5))),
                ]),
              ),
          ]),
        ),
        _nav(
          next: 'Continue',
          onNext: () {
            if ((walletKey == _newWallet || walletKey.isEmpty) && otherName.text.trim().isEmpty) {
              return setState(() => error = 'Name the wallet this history is from.');
            }
            if (walletKey.isEmpty) walletKey = _newWallet;
            setState(() {
              error = null;
              step = 2;
            });
          },
        ),
      ]);

  // 2. Files ----------------------------------------------------------------

  Widget _filesStep() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title('Choose the file', 'Read on this computer, never uploaded. The original file isn\'t kept.'),
        Row(children: [
          SButton(files.isEmpty ? 'Choose CSV file' : 'Choose a different file', primary: files.isEmpty, onPressed: _pick),
          const SizedBox(width: 14),
          if (files.isNotEmpty)
            Expanded(child: Text('${files.first.split(RegExp(r'[\\/]')).last} · ${rows.length > 1 ? rows.length - 1 : 0} rows', style: sMono(13, weight: FontWeight.w400))),
        ]),
        if (rows.length > 1) ...[
          const SizedBox(height: 16),
          Text('First rows', style: sBody(12.5, color: SC.textSoft)),
          const SizedBox(height: 6),
          _preview(),
        ],
        _nav(
          back: () => setState(() => step = 1),
          next: 'Continue',
          onNext: rows.length > 1
              ? () => setState(() {
                    cols = ImportColumns.guess(rows.first);
                    error = null;
                    step = 3;
                  })
              : null,
        ),
      ]);

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt'], dialogTitle: 'Choose the history CSV');
    final path = res?.files.single.path;
    if (path == null) return;
    try {
      final text = await File(path).readAsString();
      final parsed = parseCsv(text);
      setState(() {
        files
          ..clear()
          ..add(path);
        rows = parsed;
        error = parsed.length < 2 ? 'That file has no rows to import.' : null;
      });
    } catch (e) {
      setState(() => error = 'Couldn\'t read that file: $e');
    }
  }

  Widget _preview() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Container(
          decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.border)),
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, r) in rows.take(4).indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  for (final c in r.take(8))
                    SizedBox(width: 130, child: Text(c, overflow: TextOverflow.ellipsis, style: sMono(11.5, weight: i == 0 ? FontWeight.w700 : FontWeight.w400, color: i == 0 ? SC.text : SC.textSoft))),
                ]),
              ),
          ]),
        ),
      );

  // 3. Columns --------------------------------------------------------------

  Widget _columnsStep() {
    final header = rows.first;
    Widget pick(String label, int? value, ValueChanged<int?> set, {bool required = false}) => SizedBox(
          width: 250,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            sLabel('$label${required ? '' : ' (optional)'}'),
            DropdownButtonFormField<int?>(
              initialValue: value,
              dropdownColor: SC.card,
              style: sBody(13.5, weight: FontWeight.w600),
              decoration: sInput(''),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('—')),
                for (final (i, h) in header.indexed) DropdownMenuItem<int?>(value: i, child: Text(h.isEmpty ? 'Column ${i + 1}' : h, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => set(v)),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title('Check the columns', source == _Source.moneroApp
          ? 'Matched from the Monero wallet export. Check them, then continue.'
          : 'Match the date, amount and transaction ID columns. The rest are optional.'),
      Wrap(spacing: 16, runSpacing: 16, children: [
        pick('Date', cols.date, (v) => cols.date = v, required: true),
        pick('Amount (XMR)', cols.amount, (v) => cols.amount = v, required: true),
        pick('Transaction ID', cols.txid, (v) => cols.txid = v, required: true),
        pick('Direction (in / out)', cols.direction, (v) => cols.direction = v),
        pick('Network fee', cols.fee, (v) => cols.fee = v),
        pick('Description or label', cols.memo, (v) => cols.memo = v),
      ]),
      sHelp('Without a direction column, negative amounts count as sent. Descriptions become memos.'),
      _nav(
        back: () => setState(() => step = 2),
        next: 'Continue',
        onNext: cols.complete ? _plan : null,
      ),
    ]);
  }

  Future<void> _plan() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final p = await planImport(rows: rows, cols: cols, walletKey: chosenKey, walletName: chosenName, asset: _asset, store: store);
      setState(() {
        plan = p;
        step = 4;
      });
    } catch (e) {
      setState(() => error = 'Couldn\'t read the rows: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // 4. Review ---------------------------------------------------------------

  Widget _reviewStep() {
    final p = plan!;
    Widget tile(String n, String label, String sub, {Color color = SC.text}) => SizedBox(
          width: 250,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n, style: sMono(22, color: color)),
              const SizedBox(height: 4),
              Text(label, style: sBody(13.5, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(sub, style: sBody(12, color: SC.muted)),
            ]),
          ),
        );
    final review = p.newRecords.length - p.selfTransfers;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title('Review before importing', 'Nothing is in your ledger yet. Check the numbers, then import into $chosenName.'),
      Wrap(spacing: 12, runSpacing: 12, children: [
        tile('${p.rowsRead}', 'Rows read', '1 file'),
        tile('${p.parsed}', 'Transactions', 'After joining rows that share a transaction ID'),
        tile('${p.duplicates}', 'Already in your ledger', 'Skipped as duplicates', color: SC.muted),
        tile('${p.selfTransfers}', 'Moves between your wallets', 'Matched as self-transfers, not taxable', color: SC.green),
        tile('$review', 'Needs Review', 'You say what each one was next', color: SC.amber),
        tile('${p.priced}', 'Priced', 'From the Kraken price history on this computer', color: SC.cyan),
        tile('${p.newRecords.length - p.priced}', 'Missing a price', 'No Kraken trade that minute, or no price history yet', color: SC.amber),
      ]),
      if (p.problems.isNotEmpty) ...[
        const SizedBox(height: 14),
        for (final s in p.problems) Text(s, style: sBody(12.5, color: SC.amber)),
      ],
      _nav(
        back: () => setState(() => step = 3),
        next: p.newRecords.isEmpty ? 'Nothing new to import' : 'Import ${p.newRecords.length} transactions',
        onNext: p.newRecords.isEmpty ? null : _commit,
      ),
    ]);
  }

  Future<void> _commit() async {
    setState(() => busy = true);
    try {
      final n = await commitImport(plan!, store);
      setState(() {
        imported = n;
        step = 5;
        rows = const [];
        files.clear();
      });
    } catch (e) {
      setState(() => error = 'Import stopped: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // 5. Done -----------------------------------------------------------------

  Widget _doneStep() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.check_circle, color: SC.green, size: 22),
          const SizedBox(width: 10),
          Text('Imported $imported transactions into $chosenName', style: sBody(16, weight: FontWeight.w700)),
        ]),
        const SizedBox(height: 10),
        Text('They\'re in Transactions → Needs review, where you say what each one was and enter prices. '
            'The original file wasn\'t kept.', style: sBody(13.5, color: SC.textSoft)),
        const Divider(height: 32, color: SC.border),
        Row(children: [
          SButton('Import another file', onPressed: () => setState(() {
                step = 1;
                plan = null;
              })),
          const Spacer(),
          SButton('Go to Needs review', primary: true, onPressed: () => ShamanShell.of(context)?.go(ShamanSection.transactions)),
        ]),
      ]);
}
