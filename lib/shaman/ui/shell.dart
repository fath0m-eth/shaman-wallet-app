import 'package:cake_wallet/shaman/ui/empty_page.dart';
import 'package:cake_wallet/shaman/prices/apply_prices.dart';
import 'package:cake_wallet/shaman/ui/portfolio_page.dart';
import 'package:cake_wallet/shaman/ui/settings_page.dart';
import 'package:cake_wallet/shaman/ui/setup_page.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/shaman/ui/transactions_page.dart';
import 'package:cake_wallet/shaman/ui/wallets_page.dart';
import 'package:flutter/material.dart';

enum ShamanSection { portfolio, wallets, positions, apps, transactions, settings }

/// Desktop app frame from the design (Main.dc.html): side menu with the
/// Personal / Business switch, and the selected page.
class ShamanShell extends StatefulWidget {
  const ShamanShell({super.key});

  @override
  State<ShamanShell> createState() => ShamanShellState();

  static ShamanShellState? of(BuildContext context) => context.findAncestorStateOfType<ShamanShellState>();
}

class ShamanShellState extends State<ShamanShell> {
  ShamanSection section = ShamanSection.portfolio;
  bool business = false;

  void go(ShamanSection s) => setState(() => section = s);

  /// Flow the Wallets page opens with: 'create' or 'add'. Taken once.
  String? walletsFlow;

  void openWalletFlow(String flow) => setState(() {
        walletsFlow = flow;
        section = ShamanSection.wallets;
      });

  String? takeWalletsFlow() {
    final f = walletsFlow;
    walletsFlow = null;
    return f;
  }

  void setBusiness(bool value) => setState(() => business = value);

  @override
  void initState() {
    super.initState();
    // Opens in the workspace chosen at setup: Business if that was the only choice.
    ShamanUseType.get().then((u) {
      if (mounted && u == 'business') setState(() => business = true);
    });
    // Kraken price history: download the latest candles and price what it can (D-039).
    refreshPricesIfDue();
  }

  static const _items = [
    (ShamanSection.portfolio, 'Portfolio', Icons.home_outlined),
    (ShamanSection.wallets, 'Wallets', Icons.credit_card_outlined),
    (ShamanSection.positions, 'Open Positions', Icons.trending_up),
    (ShamanSection.apps, 'Apps', Icons.grid_view_outlined),
    (ShamanSection.transactions, 'Transactions', Icons.notes),
    (ShamanSection.settings, 'Settings', Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: SC.bg,
        dividerColor: SC.border,
        textTheme: Theme.of(context).textTheme.apply(bodyColor: SC.text, displayColor: SC.text, fontFamily: 'Inter'),
      ),
      child: Scaffold(
        backgroundColor: SC.bg,
        body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _nav(),
          Expanded(
            child: DefaultTextStyle(
              style: sBody(14),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(32, 28, 32, 40),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180), child: _page()),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _page() {
    if (business && section != ShamanSection.settings) return BusinessComingPage(section: section);
    return switch (section) {
      ShamanSection.portfolio => const PortfolioPage(),
      ShamanSection.wallets => const WalletsPage(),
      ShamanSection.positions => const OpenPositionsEmptyPage(),
      ShamanSection.apps => const AppsEmptyPage(),
      ShamanSection.transactions => const TransactionsPage(),
      ShamanSection.settings => const ShamanSettingsPage(),
    };
  }

  Widget _nav() => Container(
        width: 224,
        color: SC.nav,
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset('assets/images/shaman_app_icon.png', width: 32, height: 32),
              ),
              const SizedBox(width: 10),
              Text('Shaman\nWallet', style: sMono(17, weight: FontWeight.w700).copyWith(height: 1.1)),
            ]),
          ),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: SC.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.border)),
            child: Row(children: [
              _workspace('Personal', !business, () => setState(() => business = false)),
              const SizedBox(width: 4),
              _workspace('Business', business, () => setState(() => business = true)),
            ]),
          ),
          const SizedBox(height: 28),
          for (final (s, label, icon) in _items) _navItem(s, label, icon),
        ]),
      );

  Widget _workspace(String label, bool active, VoidCallback onTap) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: Container(
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: active ? SC.green : Colors.transparent, borderRadius: BorderRadius.circular(7)),
            child: Text(label, style: sBody(13, weight: FontWeight.w700, color: active ? SC.onGreen : SC.muted)),
          ),
        ),
      );

  Widget _navItem(ShamanSection s, String label, IconData icon) {
    final active = section == s;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => go(s),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(color: active ? SC.navActive : Colors.transparent, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Icon(icon, size: 18, color: active ? SC.text : SC.muted),
            const SizedBox(width: 12),
            Text(label, style: sBody(14.5, weight: active ? FontWeight.w600 : FontWeight.w400, color: active ? SC.text : SC.textSoft)),
          ]),
        ),
      ),
    );
  }
}
