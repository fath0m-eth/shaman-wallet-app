import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/shaman/ui/shell.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:flutter/material.dart';

/// Empty-state layout from the design (EmptyStates.dc.html): an icon, a
/// heading, why it's empty, one or two next steps, and the privacy line.
class SEmptyState extends StatelessWidget {
  const SEmptyState({super.key, required this.title, required this.icon, required this.heading, required this.body, this.actions = const [], this.steps = const []});
  final String title;
  final IconData icon;
  final String heading;
  final String body;
  final List<Widget> actions;
  final List<(String, String)> steps;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SPageHeader(title),
        SCard(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 44),
          child: Column(children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: SC.greenBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: SC.green.withValues(alpha: 0.5))),
              child: Icon(icon, color: SC.green, size: 28),
            ),
            const SizedBox(height: 20),
            Text(heading, textAlign: TextAlign.center, style: sMono(22)),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Text(body, textAlign: TextAlign.center, style: sBody(15, color: SC.textSoft)),
            ),
            if (actions.isNotEmpty) ...[const SizedBox(height: 24), Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: actions)],
            const SizedBox(height: 22),
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.lock_outline, size: 14, color: SC.green),
              const SizedBox(width: 8),
              Text('Everything stays on this device. Shaman has no accounts and sees nothing.', style: sBody(12.5, color: SC.textSoft)),
            ]),
          ]),
        ),
        if (steps.isNotEmpty) ...[
          const SizedBox(height: 20),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < steps.length; i++) ...[
                if (i > 0) const SizedBox(width: 16),
                Expanded(
                  child: SCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      CircleAvatar(radius: 15, backgroundColor: SC.tile, child: Text('${i + 1}', style: sMono(13, color: SC.green))),
                      const SizedBox(height: 12),
                      Text(steps[i].$1, style: sBody(14.5, weight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(steps[i].$2, style: sBody(12.5, color: SC.textSoft)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ],
      ]);
}

class PortfolioWelcome extends StatelessWidget {
  const PortfolioWelcome({super.key});

  @override
  Widget build(BuildContext context) => SEmptyState(
        title: 'Portfolio',
        icon: Icons.home_outlined,
        heading: 'Welcome to Shaman Wallet',
        body: 'Add your first wallet to see your balances, cost basis and gains. Create a new one, or bring in a wallet you already use.',
        actions: [
          SButton('Create new wallet', primary: true, onPressed: () => Navigator.of(context).pushNamed(Routes.newWalletType)),
          SButton('Add existing wallet', onPressed: () => Navigator.of(context).pushNamed(Routes.restoreOptions, arguments: false)),
        ],
        steps: const [
          ('Add a wallet', 'New, or from a recovery phrase you already have.'),
          ('Import past history', 'Files from explorers or exchanges fill in cost basis for coins you already had. Coming soon.'),
          ('Clear Needs review', 'Answer a few questions Shaman can\'t decide, then your tax exports are ready.'),
        ],
      );
}

class OpenPositionsEmptyPage extends StatelessWidget {
  const OpenPositionsEmptyPage({super.key});

  @override
  Widget build(BuildContext context) => const SEmptyState(
        title: 'Open Positions',
        icon: Icons.trending_up,
        heading: 'No open positions',
        body: 'Hyperliquid and Lighter perps and liquidity pools will show here, with unrealized P&L, funding and how each is reported. '
            'This screen isn\'t built yet.',
      );
}

class AppsEmptyPage extends StatelessWidget {
  const AppsEmptyPage({super.key});

  @override
  Widget build(BuildContext context) => const SEmptyState(
        title: 'Apps',
        icon: Icons.grid_view_outlined,
        heading: 'No apps yet',
        body: 'Web apps like swaps and marketplaces will open here in their own windows, with Shaman as the wallet and every '
            'transaction recorded. This screen isn\'t built yet.',
      );
}

class BusinessComingPage extends StatelessWidget {
  const BusinessComingPage({super.key, required this.section});
  final ShamanSection section;

  @override
  Widget build(BuildContext context) => SEmptyState(
        title: switch (section) {
          ShamanSection.portfolio => 'Profit & Loss',
          ShamanSection.wallets => 'Business Wallets',
          ShamanSection.positions => 'Balance Sheet',
          ShamanSection.apps => 'Business Apps',
          ShamanSection.transactions => 'Business Transactions',
          ShamanSection.settings => 'Business Settings',
        },
        icon: Icons.business_center_outlined,
        heading: 'Your books are empty',
        body: 'Business bookkeeping (Profit & Loss, Balance Sheet, Chart of Accounts and rules) isn\'t built yet. '
            'Switch to Personal to use your wallets and tax ledger.',
        actions: [SButton('Back to Personal', primary: true, onPressed: () => ShamanShell.of(context)?.setBusiness(false))],
      );
}
