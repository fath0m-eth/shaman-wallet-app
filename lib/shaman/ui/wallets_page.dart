import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/shaman/ledger_recorder.dart';
import 'package:cake_wallet/shaman/ui/wallet_detail_page.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/view_model/wallet_list/wallet_list_view_model.dart';
import 'package:cake_wallet/view_model/wallet_list/wallet_list_item.dart';
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

/// Wallets (design: Wallets.dc.html). Lists the wallets on this device; the
/// open one leads to its Wallet page (WalletDetail.dc.html) with Send and
/// Receive. Creating and adding wallets still use Cake Wallet's screens until
/// the designed three-step flows are built.
class WalletsPage extends StatefulWidget {
  const WalletsPage({super.key});

  @override
  State<WalletsPage> createState() => _WalletsPageState();
}

class _WalletsPageState extends State<WalletsPage> {
  final appStore = getIt<AppStore>();
  final list = getIt<WalletListViewModel>();

  /// Wallet page shown instead of the list, with the panel to open first.
  bool detail = false;
  String? startWith;
  String? loading;
  String? error;

  @override
  void initState() {
    super.initState();
    list.updateList();
  }

  void _open([String? panel]) => setState(() {
        detail = true;
        startWith = panel;
      });

  @override
  Widget build(BuildContext context) {
    if (detail && appStore.wallet != null) {
      return WalletDetailPage(key: ValueKey(startWith), startWith: startWith, onBack: () => setState(() => detail = false));
    }
    return Observer(builder: (_) {
      final wallet = appStore.wallet;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SPageHeader('Wallets', trailing: [
          SButton('Add existing wallet', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.restoreOptions, arguments: false)),
          SButton('Create new wallet', small: true, primary: true, onPressed: () => Navigator.of(context).pushNamed(Routes.newWalletType)),
        ]),
        if (wallet != null)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _open,
            child: SCard(
              borderColor: SC.green.withValues(alpha: 0.45),
              padding: const EdgeInsets.all(24),
              child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 16, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Open wallet', style: sBody(12.5, color: SC.textSoft)),
                  const SizedBox(height: 4),
                  Text(wallet.name, style: sMono(22)),
                  const SizedBox(height: 4),
                  Text('${walletTypeToString(wallet.type)} · '
                      '${wallet.balance[wallet.currency]?.total.toString() ?? '0'} ${wallet.currency.title} · '
                      '${wallet.syncStatus is SyncedSyncStatus ? 'synced' : 'syncing'}',
                      style: sMono(13, weight: FontWeight.w400, color: SC.textSoft)),
                ]),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  SButton('Send', primary: true, onPressed: () => _open('send')),
                  SButton('Receive', onPressed: () => _open('receive')),
                  SButton('Wallet page', onPressed: _open),
                ]),
              ]),
            ),
          ),
        const SizedBox(height: 24),
        SCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('On this device', style: sMono(18)),
            const SizedBox(height: 12),
            if (list.wallets.isEmpty) Text('No wallets yet.', style: sBody(13.5, color: SC.textSoft)),
            for (final w in list.wallets) ...[
              const Divider(height: 1, color: SC.border),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(children: [
                  Icon(Icons.account_balance_wallet_outlined, size: 20, color: w.isCurrent ? SC.green : SC.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(w.name, style: sBody(14.5, weight: FontWeight.w600)),
                      Text('${walletTypeToString(w.type)}${w.isHardware ? ' · hardware' : ''}', style: sBody(12.5, color: SC.muted)),
                    ]),
                  ),
                  isLedgerSupported(w.type)
                      ? const SPill('Recorded in tax ledger', color: SC.cyan, background: SC.cyanBg)
                      : const SPill('Not in tax ledger yet', color: SC.amber, background: SC.amberBg),
                  const SizedBox(width: 8),
                  if (w.isCurrent)
                    SButton('Wallet page', small: true, onPressed: _open)
                  else
                    SButton(loading == w.name ? 'Opening…' : 'Open', small: true, onPressed: loading != null ? null : () => _switch(w)),
                ]),
              ),
            ],
            if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: sBody(12.5, color: SC.red))),
            const Divider(height: 1, color: SC.border),
            const SizedBox(height: 12),
            Text('Monero transactions are recorded in your tax ledger as the wallet syncs. Other chains, '
                'watch-only wallets and history import come later.', style: sBody(12.5, color: SC.muted)),
          ]),
        ),
      ]);
    });
  }

  /// Opens another wallet on this device after the PIN check.
  Future<void> _switch(WalletListItem w) async {
    setState(() => error = null);
    if (await list.requireHardwareWalletConnection(w)) {
      setState(() => error = 'Opening hardware wallets from here isn\'t built yet.');
      return;
    }
    if (!mounted) return;
    await getIt<AuthService>().authenticateAction(
      context,
      conditionToDetermineIfToUse2FA: list.shouldRequireTOTP2FAForAccessingWallet,
      onAuthSuccess: (ok) async {
        if (!ok) return;
        setState(() => loading = w.name);
        try {
          await list.loadWallet(w);
        } catch (e) {
          if (mounted) setState(() => error = 'Couldn\'t open ${w.name}: $e');
        } finally {
          if (mounted) setState(() => loading = null);
        }
      },
    );
  }
}
