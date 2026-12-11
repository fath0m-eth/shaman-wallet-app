import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/new-ui/modal_navigator.dart';
import 'package:cake_wallet/new-ui/pages/receive_page.dart';
import 'package:cake_wallet/new-ui/pages/send_page.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/view_model/wallet_list/wallet_list_view_model.dart';
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/unspent_coin_type.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

/// Wallets (design: Wallets.dc.html, WalletDetail.dc.html). Lists the wallets
/// on this device, with Send and Receive for the open one. Sending, receiving
/// and creating wallets still use Cake Wallet's screens underneath.
class WalletsPage extends StatefulWidget {
  const WalletsPage({super.key});

  @override
  State<WalletsPage> createState() => _WalletsPageState();
}

class _WalletsPageState extends State<WalletsPage> {
  final appStore = getIt<AppStore>();
  final list = getIt<WalletListViewModel>();

  @override
  void initState() {
    super.initState();
    list.updateList();
  }

  @override
  Widget build(BuildContext context) => Observer(builder: (_) {
        final wallet = appStore.wallet;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SPageHeader('Wallets', trailing: [
            SButton('Add existing wallet', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.restoreOptions, arguments: false)),
            SButton('Create new wallet', small: true, primary: true, onPressed: () => Navigator.of(context).pushNamed(Routes.newWalletType)),
          ]),
          if (wallet != null)
            SCard(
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
                  SButton('Send', primary: true, onPressed: () => _sheet(getIt.get<NewSendPage>(param1: SendPageParams(unspentCoinType: UnspentCoinType.nonMweb)))),
                  SButton('Receive', onPressed: () => _sheet(getIt.get<NewReceivePage>(param1: false))),
                  SButton('Classic wallet screen', onPressed: () => Navigator.of(context).pushNamed(Routes.shamanClassicDashboard)),
                ]),
              ]),
            ),
          const SizedBox(height: 24),
          SCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Text('On this device', style: sMono(18)),
                const Spacer(),
                SButton('Switch wallet', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.walletList)),
              ]),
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
                    if (w.isCurrent) const SPill('Open'),
                    if (w.type == WalletType.monero) ...[
                      const SizedBox(width: 8),
                      const SPill('Recorded in tax ledger', color: SC.cyan, background: SC.cyanBg),
                    ] else ...[
                      const SizedBox(width: 8),
                      const SPill('Not in tax ledger yet', color: SC.amber, background: SC.amberBg),
                    ],
                  ]),
                ),
              ],
              const Divider(height: 1, color: SC.border),
              const SizedBox(height: 12),
              Text('Monero transactions are recorded in your tax ledger as the wallet syncs. Other chains, '
                  'watch-only wallets and history import come later.', style: sBody(12.5, color: SC.muted)),
            ]),
          ),
        ]);
      });

  void _sheet(Widget page) => showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: SC.card,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.border)),
          child: SizedBox(width: 520, height: 760, child: Material(child: ModalNavigator(rootPage: page, parentContext: dialogContext))),
        ),
      );
}
