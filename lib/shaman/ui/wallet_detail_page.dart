import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/shaman/ledger_recorder.dart';
import 'package:cake_wallet/shaman/ledger_snapshot.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/shell.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/dashboard/fiat_conversion_store.dart';
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

enum _Panel { none, send, receive }

/// Wallet page (design: WalletDetail.dc.html) for the open wallet: Send and
/// Receive panel, balance tiles, assets, addresses, recent activity.
class WalletDetailPage extends StatefulWidget {
  const WalletDetailPage({super.key, required this.onBack, this.startWith});
  final VoidCallback onBack;
  final String? startWith; // 'send' or 'receive'

  @override
  State<WalletDetailPage> createState() => _WalletDetailPageState();
}

class _WalletDetailPageState extends State<WalletDetailPage> {
  final store = getIt<ShamanLedgerStore>();
  final appStore = getIt<AppStore>();
  final prices = getIt<FiatConversionStore>();
  late _Panel panel = switch (widget.startWith) { 'send' => _Panel.send, 'receive' => _Panel.receive, _ => _Panel.none };

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  void initState() {
    super.initState();
    final wallet = appStore.wallet;
    if (wallet != null) recordWalletTransactions(wallet, store);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: store.listenable,
        builder: (context, _, __) => Observer(builder: (_) => _build(LedgerSnapshot.compute(store, DateTime.now().year))),
      );

  Widget _build(LedgerSnapshot snap) {
    final wallet = appStore.wallet;
    if (wallet == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onBack());
      return const SizedBox.shrink();
    }
    final supported = isLedgerSupported(wallet.type);
    final walletKey = ledgerWalletKey(wallet);
    final symbol = wallet.currency.title;
    final qty = double.tryParse(wallet.balance[wallet.currency]?.total.toString() ?? '') ?? 0;
    final price = usdPriceOf(appStore, prices);
    final value = price == null ? null : qty * price;
    final lots = ((snap.report?.raw['lots'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .where((l) => l['wallet'] == walletKey);
    final lotQty = lots.fold<double>(0, (s, l) => s + (double.tryParse('${l['qty']}') ?? 0));
    final lotCost = lots.fold<double>(0, (s, l) => s + (double.tryParse('${l['cost']}') ?? 0));
    final basisKnown = supported && qty > 0 && (lotQty - qty).abs() < 1e-9;
    final unrealized = value != null && basisKnown ? value - lotCost : null;
    final records = snap.records.where((r) => r.walletKey == walletKey).toList();
    final realized = (snap.report?.rows ?? const <Form8949Row>[])
        .where((r) => r.wallet == walletKey)
        .fold<double>(0, (s, r) => s + (double.tryParse(r.gain) ?? 0));
    final taxableHere = (snap.report?.rows ?? const <Form8949Row>[]).where((r) => r.wallet == walletKey).length;
    final first = records.isEmpty ? null : records.map((r) => r.at).reduce((a, b) => a.isBefore(b) ? a : b);
    final synced = wallet.syncStatus is SyncedSyncStatus;
    final progress = (wallet.syncStatus.progress() * 100).clamp(0, 100).toStringAsFixed(0);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Header
      Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 12, spacing: 12, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              onPressed: widget.onBack,
              tooltip: 'Back to Wallets',
              icon: const Icon(Icons.chevron_left, color: SC.text),
              style: IconButton.styleFrom(side: const BorderSide(color: SC.borderStrong), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            ),
            const SizedBox(width: 14),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text(wallet.name, style: sMono(26)),
                const SizedBox(width: 12),
                synced
                    ? const SPill('Synced', icon: Icons.circle)
                    : SPill('Syncing $progress%', icon: Icons.sync, color: SC.amber, background: SC.amberBg),
              ]),
              const SizedBox(height: 2),
              Text(walletTypeToString(wallet.type), style: sBody(13, color: SC.textSoft)),
            ]),
          ]),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _action('Send', Icons.north_east, _Panel.send),
            _action('Receive', Icons.south_west, _Panel.receive),
          ]),
        ]),
      ),

      if (panel == _Panel.send) ...[SendPanel(snap: snap, onClose: () => setState(() => panel = _Panel.none)), const SizedBox(height: 24)],
      if (panel == _Panel.receive) ...[ReceivePanel(onClose: () => setState(() => panel = _Panel.none)), const SizedBox(height: 24)],

      // Tiles
      LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 3 * 16) / 4;
        Widget tile(String label, String big, String small, {Color color = SC.text}) => SizedBox(
              width: c.maxWidth < 760 ? (c.maxWidth - 16) / 2 : w,
              child: SCard(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: sBody(12.5, color: SC.textSoft)),
                  const SizedBox(height: 6),
                  Text(big, style: sMono(22, color: color)),
                  const SizedBox(height: 4),
                  Text(small, style: sBody(12, color: SC.muted)),
                ]),
              ),
            );
        return Wrap(spacing: 16, runSpacing: 16, children: [
          tile('Balance', value == null ? '$qty $symbol' : usd('$value'), value == null ? 'No USD price' : '$qty $symbol'),
          tile('Unrealized', unrealized == null ? '—' : usd('$unrealized', signed: true),
              unrealized == null ? 'Cost basis not known yet' : 'on cost basis ${usd('$lotCost')}',
              color: unrealized == null ? SC.muted : gainColor('$unrealized')),
          tile('${snap.year} realized here', usd('$realized', signed: true), 'from $taxableHere taxable events',
              color: realized == 0 ? SC.text : gainColor('$realized')),
          tile('History', supported ? 'Recorded' : 'Not recorded',
              supported ? (first == null ? 'Nothing yet' : 'Since ${_date(first, year: true)}') : 'This chain isn\'t in the tax ledger yet',
              color: supported ? SC.green : SC.amber),
        ]);
      }),
      const SizedBox(height: 24),

      LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _assets(symbol, qty, value, basisKnown ? lotCost : null, unrealized),
          const SizedBox(height: 24),
          _activity(records, snap),
        ]);
        final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _addresses(),
          const SizedBox(height: 24),
          _settings(supported, first),
        ]);
        return wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 3, child: left),
                const SizedBox(width: 24),
                SizedBox(width: 300, child: right),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 24), right]);
      }),
    ]);
  }

  Widget _action(String label, IconData icon, _Panel p) {
    final active = panel == p || (p == _Panel.send && panel == _Panel.none);
    return TextButton.icon(
      onPressed: () => setState(() => panel = panel == p ? _Panel.none : p),
      icon: Icon(icon, size: 16, color: active ? SC.onGreen : SC.text),
      label: Text(label, style: sBody(14, weight: FontWeight.w700, color: active ? SC.onGreen : SC.text)),
      style: TextButton.styleFrom(
        backgroundColor: active ? SC.green : SC.tile,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: active ? BorderSide.none : const BorderSide(color: SC.borderStrong)),
      ),
    );
  }

  Widget _assets(String symbol, double qty, double? value, double? cost, double? unrealized) {
    Widget h(String t, {bool end = true}) =>
        Expanded(child: Text(t, textAlign: end ? TextAlign.right : TextAlign.left, style: sBody(12.5, color: SC.textSoft)));
    Widget v(String t, {Color color = SC.text, FontWeight weight = FontWeight.w700}) =>
        Expanded(child: Text(t, textAlign: TextAlign.right, style: sMono(13.5, color: color, weight: weight)));
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Assets', style: sMono(18)),
        const SizedBox(height: 16),
        Row(children: [Expanded(flex: 2, child: Text('Asset', style: sBody(12.5, color: SC.textSoft))), h('Balance'), h('Value'), h('Cost basis'), h('Unrealized')]),
        const Divider(height: 20, color: SC.border),
        Row(children: [
          Expanded(
            flex: 2,
            child: Row(children: [
              CircleAvatar(radius: 17, backgroundColor: const Color(0xFFE2580E), child: Text(symbol, style: sMono(9.5, color: Colors.white))),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(appStore.wallet!.currency.fullName ?? symbol, style: sBody(14, weight: FontWeight.w600)),
                Text(walletTypeToString(appStore.wallet!.type), style: sBody(12, color: SC.muted)),
              ]),
            ]),
          ),
          v('$qty $symbol', weight: FontWeight.w400),
          v(value == null ? '—' : usd('$value')),
          v(cost == null ? 'Unknown' : usd('$cost'), color: SC.textSoft, weight: FontWeight.w400),
          v(unrealized == null ? '—' : usd('$unrealized', signed: true), color: unrealized == null ? SC.muted : gainColor('$unrealized')),
        ]),
      ]),
    );
  }

  Widget _activity(List<WalletTxRecord> records, LedgerSnapshot snap) {
    final recent = records.take(8).toList();
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('Recent activity', style: sMono(18)),
          const Spacer(),
          TextButton(
            onPressed: () => ShamanShell.of(context)?.go(ShamanSection.transactions),
            child: Text('Open Transactions', style: sBody(13, weight: FontWeight.w600, color: SC.cyan).copyWith(decoration: TextDecoration.underline, decorationColor: SC.cyan)),
          ),
        ]),
        const SizedBox(height: 8),
        if (recent.isEmpty) Text('No transactions yet. They appear here as the wallet syncs.', style: sBody(13, color: SC.muted)),
        for (final r in recent) ...[
          const Divider(height: 1, color: SC.border),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(children: [
              SizedBox(width: 64, child: Text(_date(r.at), style: sMono(12.5, weight: FontWeight.w400, color: SC.textSoft))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r.direction == TxDirection.incoming ? 'Received' : 'Sent'} ${r.qty} ${r.asset.symbol}', style: sBody(14, weight: FontWeight.w600)),
                  if (r.memo.isNotEmpty) Text(r.memo, overflow: TextOverflow.ellipsis, style: sBody(12, color: SC.muted)),
                ]),
              ),
              _treatment(r, snap),
              const SizedBox(width: 16),
              SizedBox(width: 130, child: Text('${r.qty} ${r.asset.symbol}', textAlign: TextAlign.right, style: sMono(13))),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _treatment(WalletTxRecord r, LedgerSnapshot snap) {
    if (r.pending) return const SPill('Pending', color: SC.muted, background: SC.tile);
    if (snap.build.transfers.contains(r.key)) return const SPill('Self-transfer');
    if (r.classification == null ||
        snap.build.review.any((i) => i.record.key == r.key) ||
        snap.engineReview.any((i) => i.event ~/ 4 == r.eventId)) {
      return const SPill('Needs review', color: SC.amber, background: SC.amberBg);
    }
    return switch (r.classification!) {
      TxClass.buy => const SPill('Purchase', color: SC.textSoft, background: SC.tile),
      TxClass.income => const SPill('Income', color: SC.purple, background: SC.purpleBg),
      TxClass.sell || TxClass.spend => const SPill('Taxable', color: SC.cyan, background: SC.cyanBg),
    };
  }

  Widget _addresses() {
    final wallet = appStore.wallet!;
    final primary = wallet.walletAddresses.primaryAddress;
    final current = wallet.walletAddresses.address;
    Widget item(String label, String a) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: sBody(12, color: SC.textSoft)),
                const SizedBox(height: 2),
                Text(shortAddress(a), style: sMono(13, weight: FontWeight.w400)),
              ]),
            ),
            IconButton(
              tooltip: 'Copy',
              onPressed: () => Clipboard.setData(ClipboardData(text: a)),
              icon: const Icon(Icons.copy, size: 16, color: SC.muted),
            ),
          ]),
        );
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Addresses', style: sMono(18)),
        const SizedBox(height: 6),
        item('Primary address', primary),
        if (current != primary && wallet.type == WalletType.monero) ...[
          const Divider(height: 1, color: SC.border),
          item('Receive address (subaddress)', current),
        ],
      ]),
    );
  }

  Widget _settings(bool supported, DateTime? first) => SCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Wallet settings', style: sMono(18)),
          const SizedBox(height: 12),
          Row(children: [
            Text('History', style: sBody(13, color: SC.textSoft)),
            const Spacer(),
            Text(supported ? (first == null ? 'Recorded from sync' : 'Recorded since ${_date(first, year: true)}') : 'Not recorded yet',
                style: sBody(13, weight: FontWeight.w600, color: supported ? SC.green : SC.amber)),
          ]),
          const SizedBox(height: 12),
          Text('Import history, rename, move to business books and remove come later.', style: sBody(12, color: SC.muted)),
        ]),
      );

  String _date(DateTime at, {bool year = false}) {
    final l = at.toLocal();
    final d = '${_months[l.month - 1]} ${l.day.toString().padLeft(2, '0')}';
    return year ? '$d, ${l.year}' : d;
  }
}
