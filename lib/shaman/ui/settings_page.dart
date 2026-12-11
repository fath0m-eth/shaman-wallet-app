import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/utils/package_info.dart';
import 'package:flutter/material.dart';

/// Settings (design: Settings.dc.html). Only what works today is
/// adjustable; the rest says plainly that it isn't built yet.
class ShamanSettingsPage extends StatefulWidget {
  const ShamanSettingsPage({super.key});

  @override
  State<ShamanSettingsPage> createState() => _ShamanSettingsPageState();
}

class _ShamanSettingsPageState extends State<ShamanSettingsPage> {
  final store = getIt<ShamanLedgerStore>();
  String version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) => mounted ? setState(() => version = p.version) : null);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SPageHeader('Settings'),
        _section('General', [
          _row('Time zone', 'Decides which day and tax year a late-night trade falls in.',
              trailing: _dropdown(store.timeZone, ShamanLedgerStore.usTimeZones, (v) async {
                await store.setTimeZone(v);
                setState(() {});
              })),
          _row('Shaman Wallet', version.isEmpty ? 'Version' : 'Version $version'),
        ]),
        _section('Tax', [
          _row('Lot method', 'Which coins count as sold first.', trailing: const SPill('FIFO')),
          _row('Airdrops & staking', 'Reported as other income.', trailing: const SPill('Schedule 1, line 8v')),
          _row('Missing prices', 'For now you enter the price yourself. The Kraken price history download isn\'t built yet.'),
        ]),
        _section('Privacy & network', [
          _row('Tor', 'Not built yet. Connections currently go out directly.', trailing: const SPill('Not built', color: SC.amber, background: SC.amberBg)),
          _row('Nodes', 'The wallet still uses Cake Wallet\'s default nodes. Pick your own node here.',
              trailing: SButton('Manage nodes', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.manageNodes))),
          _row('Analytics', 'None.', trailing: const SPill('Off')),
        ]),
        _section('Security', [
          _row('PIN, seed and backup', 'Change your PIN, view recovery phrases, back up wallets.',
              trailing: SButton('Open', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.securityBackupPage))),
          _row('Privacy options', 'Auto-lock, screenshots and more.',
              trailing: SButton('Open', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.privacyPage))),
        ]),
        _section('Data', [
          _row('Ledger', 'Your transaction records, classifications, prices and memos are stored encrypted on this device only.'),
          _row('All wallet settings', 'Everything else from the underlying Cake Wallet screens.',
              trailing: SButton('Classic wallet screen', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.shamanClassicDashboard))),
        ]),
      ]);

  Widget _section(String title, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: SCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: sMono(17)),
            const SizedBox(height: 8),
            for (var i = 0; i < rows.length; i++) ...[if (i > 0) const Divider(height: 1, color: SC.border), rows[i]],
          ]),
        ),
      );

  Widget _row(String label, String help, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: sBody(14, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(help, style: sBody(12.5, color: SC.textSoft)),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 16), trailing],
        ]),
      );

  Widget _dropdown(String value, List<String> options, ValueChanged<String> onChanged) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: SC.tile, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.borderStrong)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: value,
            dropdownColor: SC.card,
            style: sBody(13.5, weight: FontWeight.w600),
            iconEnabledColor: SC.green,
            items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
            onChanged: (v) => onChanged(v!),
          ),
        ),
      );
}
