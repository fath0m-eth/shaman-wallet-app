import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/shaman/ledger_recorder.dart';
import 'package:cake_wallet/shaman/ledger_snapshot.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/ui/empty_page.dart';
import 'package:cake_wallet/shaman/ui/shell.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/dashboard/fiat_conversion_store.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/sync_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

class _AssetRow {
  _AssetRow(this.currency, this.qty, this.value, this.cost);
  final CryptoCurrency currency;
  final double qty;
  final double? value;
  final double? cost; // null when the ledger has no basis for it
  double? get unrealized => value == null || cost == null ? null : value! - cost!;
}

/// Portfolio (design: Main.dc.html). Balances come from the open wallet;
/// cost basis, gains and review counts from the local ledger.
class PortfolioPage extends StatefulWidget {
  const PortfolioPage({super.key});

  @override
  State<PortfolioPage> createState() => _PortfolioPageState();
}

class _PortfolioPageState extends State<PortfolioPage> {
  final store = getIt<ShamanLedgerStore>();
  final appStore = getIt<AppStore>();
  final prices = getIt<FiatConversionStore>();

  @override
  void initState() {
    super.initState();
    final wallet = appStore.wallet;
    if (wallet != null) recordWalletTransactions(wallet, store);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: store.listenable,
        builder: (context, _, __) => Observer(builder: (_) => _build(context, LedgerSnapshot.compute(store, DateTime.now().year))),
      );

  Widget _build(BuildContext context, LedgerSnapshot snap) {
    final wallet = appStore.wallet;
    if (wallet == null) return const PortfolioWelcome();

    final lots = snap.openLots;
    final rows = <_AssetRow>[];
    wallet.balance.forEach((currency, balance) {
      final qty = double.tryParse(balance.total.toString()) ?? 0;
      if (qty == 0 && currency != wallet.currency) return;
      final price = prices.prices[currency];
      final lot = lots[currency.title];
      rows.add(_AssetRow(currency, qty, price == null ? null : qty * price, lot?.cost));
    });

    final total = rows.fold<double>(0, (s, r) => s + (r.value ?? 0));
    final withBasis = rows.where((r) => r.unrealized != null);
    final unrealized = withBasis.fold<double>(0, (s, r) => s + r.unrealized!);
    final basis = withBasis.fold<double>(0, (s, r) => s + r.cost!);
    final synced = wallet.syncStatus is SyncedSyncStatus;
    final progress = (wallet.syncStatus.progress() * 100).clamp(0, 100).toStringAsFixed(0);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SPageHeader('Portfolio', trailing: [
        synced
            ? const SPill('Wallet synced', icon: Icons.circle)
            : SPill('Syncing $progress%', icon: Icons.sync, color: SC.amber, background: SC.amberBg),
        privacyPill,
      ]),
      SCard(
        padding: const EdgeInsets.all(28),
        borderColor: SC.green.withValues(alpha: 0.45),
        color: const Color(0xFF0D1510),
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 16, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Total balance · ${wallet.name}', style: sBody(13.5, color: SC.textSoft)),
            const SizedBox(height: 6),
            Text(usd('$total'), style: sMono(44, color: SC.green)),
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(style: sMono(14, weight: FontWeight.w500, color: SC.textSoft), children: [
                const TextSpan(text: 'Unrealized '),
                TextSpan(text: usd('$unrealized', signed: true), style: sMono(14, color: SC.text)),
                TextSpan(text: ' on cost basis ${usd('$basis')}'),
              ]),
            ),
          ]),
          SCard(
            color: SC.tile,
            radius: 12,
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${snap.year} realized so far', style: sBody(12.5, color: SC.textSoft)),
              const SizedBox(height: 4),
              Text(usd(snap.realized, signed: true), style: sMono(20, color: gainColor(snap.realized))),
              const SizedBox(height: 4),
              Text('from ${snap.taxableRows} taxable events · FIFO', style: sBody(12.5, color: SC.textSoft)),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 24),
      LayoutBuilder(builder: (context, c) {
        final assets = _assets(rows);
        final pnl = _pnl(snap);
        if (c.maxWidth < 900) return Column(children: [assets, const SizedBox(height: 24), pnl]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 7, child: assets),
          const SizedBox(width: 24),
          Expanded(flex: 3, child: pnl),
        ]);
      }),
    ]);
  }

  Widget _assets(List<_AssetRow> rows) {
    Widget head(String t, {bool end = true}) =>
        Expanded(flex: end ? 2 : 3, child: Text(t, textAlign: end ? TextAlign.right : TextAlign.left, style: sBody(12.5, color: SC.muted)));
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Assets', style: sMono(18)),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(children: [head('Asset', end: false), head('Balance'), head('Value'), head('Cost basis'), head('Unrealized')]),
        ),
        for (final r in rows) ...[
          const Divider(height: 1, color: SC.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: Row(children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: const Color(0xFFC2410C),
                    child: Text(r.currency.title, style: sBody(10, weight: FontWeight.w700, color: Colors.white)),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.currency.fullName ?? r.currency.title, style: sBody(14.5, weight: FontWeight.w600)),
                      Text(r.currency.fullName ?? r.currency.title, style: sBody(12.5, color: SC.muted)),
                    ]),
                  ),
                ]),
              ),
              Expanded(flex: 2, child: Text('${_qty(r.qty)} ${r.currency.title}', textAlign: TextAlign.right, style: sMono(14, weight: FontWeight.w500))),
              Expanded(flex: 2, child: Text(r.value == null ? '—' : usd('${r.value}'), textAlign: TextAlign.right, style: sMono(14))),
              Expanded(flex: 2, child: Text(r.cost == null ? 'Unknown' : usd('${r.cost}'), textAlign: TextAlign.right, style: sMono(14, weight: FontWeight.w400, color: SC.textSoft))),
              Expanded(
                flex: 2,
                child: Text(r.unrealized == null ? '—' : usd('${r.unrealized}', signed: true),
                    textAlign: TextAlign.right, style: sMono(14, color: r.unrealized == null ? SC.muted : gainColor('${r.unrealized}'))),
              ),
            ]),
          ),
        ],
        if (rows.any((r) => r.cost == null)) ...[
          const Divider(height: 1, color: SC.border),
          const SizedBox(height: 12),
          Text('Cost basis is unknown until every receipt is classified in Transactions → Needs review.', style: sBody(12.5, color: SC.muted)),
        ],
      ]),
    );
  }

  Widget _pnl(LedgerSnapshot snap) {
    Widget tile(String label, String value, {Color color = SC.text}) => Expanded(
          child: SCard(
            color: SC.tile,
            radius: 12,
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: sBody(12.5, color: SC.textSoft)),
              const SizedBox(height: 4),
              Text(value, style: sMono(17, color: color)),
            ]),
          ),
        );
    final review = snap.reviewCount;
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Text('P&L', style: sMono(18)), const Spacer(), Text('Year to date', style: sBody(13, color: SC.textSoft))]),
        const SizedBox(height: 20),
        Row(children: [
          tile('Short-term net', usd(snap.shortGain, signed: true), color: gainColor(snap.shortGain)),
          const SizedBox(width: 10),
          tile('Long-term net', usd(snap.longGain, signed: true), color: gainColor(snap.longGain)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          tile('Ledger entries', '${snap.recordsThisYear.length}'),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => ShamanShell.of(context)?.go(ShamanSection.transactions),
              child: SCard(
                color: review > 0 ? SC.amberCard : SC.tile,
                borderColor: review > 0 ? SC.amberBorder : SC.border,
                radius: 12,
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Needs review', style: sBody(12.5, color: review > 0 ? SC.amber : SC.textSoft)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text(review == 1 ? '1 item' : '$review items', style: sMono(17, color: review > 0 ? SC.amber : SC.text)),
                    const Spacer(),
                    Icon(Icons.chevron_right, size: 18, color: review > 0 ? SC.amber : SC.muted),
                  ]),
                ]),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 20),
        Text('Lot method', style: sBody(12.5, color: SC.textSoft)),
        const SizedBox(height: 8),
        const Wrap(spacing: 8, children: [
          SPill('FIFO', color: SC.onGreen, background: SC.green),
          SPill('HIFO · later', color: SC.muted, background: SC.tile),
          SPill('Specific ID · later', color: SC.muted, background: SC.tile),
        ]),
        const SizedBox(height: 16),
        Text('Draft figures from your local ledger. Not tax advice; have a tax professional review before filing.',
            style: sBody(12, color: SC.muted)),
      ]),
    );
  }

  String _qty(double q) => q.toStringAsFixed(q >= 1000 ? 2 : 4);
}
