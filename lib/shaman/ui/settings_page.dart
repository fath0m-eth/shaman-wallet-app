import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/unlock_secret.dart';
import 'package:cake_wallet/store/settings_store.dart';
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
  bool hasPassword = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) => mounted ? setState(() => version = p.version) : null);
    ShamanUnlockSecret.hasPassword().then((h) => mounted ? setState(() => hasPassword = h) : null);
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
          _row('Unlock password', hasPassword
                  ? 'Set. You can unlock with your password or your PIN; pick which on the unlock screen.'
                  : 'Optional. Add a password, then unlock with either it or your PIN.',
              trailing: Wrap(spacing: 8, children: [
                SButton(hasPassword ? 'Change password' : 'Add password', small: true, onPressed: () => _confirmed(_setPassword)),
                if (hasPassword) SButton('Remove', small: true, onPressed: () => _confirmed(_removePassword)),
              ])),
          _row('PIN, seed and backup', 'Change your PIN, view recovery phrases, back up wallets.',
              trailing: SButton('Open', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.securityBackupPage))),
          _row('Privacy options', 'Auto-lock, screenshots and more.',
              trailing: SButton('Open', small: true, onPressed: () => Navigator.of(context).pushNamed(Routes.privacyPage))),
        ]),
        _section('Data', [
          _row('Ledger', 'Your transaction records, classifications, prices and memos are stored encrypted on this device only.'),
        ]),
      ]);

  /// Runs [action] after the unlock screen confirms it's the owner.
  Future<void> _confirmed(Future<void> Function() action) => getIt<AuthService>().authenticateAction(
        context,
        conditionToDetermineIfToUse2FA: getIt<SettingsStore>().shouldRequireTOTP2FAForAllSecurityAndBackupSettings,
        onAuthSuccess: (ok) async {
          if (ok && mounted) await action();
        },
      );

  Future<void> _removePassword() async {
    await ShamanUnlockSecret.removePassword();
    if (mounted) setState(() => hasPassword = false);
  }

  Future<void> _setPassword() async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const _PasswordDialog());
    if (saved == true && mounted) setState(() => hasPassword = true);
  }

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

/// Add or change the unlock password, with a strength check (Settings.dc.html → Security).
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final pw = TextEditingController();
  final again = TextEditingController();
  String? error;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    pw.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    pw.dispose();
    again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final (_, ok) = ShamanUnlockSecret.strength(pw.text);
    if (!ok) return setState(() => error = 'Use at least ${ShamanUnlockSecret.minLength} characters.');
    if (pw.text != again.text) return setState(() => error = 'The two passwords don\'t match.');
    setState(() => saving = true);
    await ShamanUnlockSecret.setPassword(pw.text);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final (label, ok) = ShamanUnlockSecret.strength(pw.text);
    return Dialog(
      backgroundColor: SC.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.border)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Unlock password', style: sMono(18)),
            const SizedBox(height: 6),
            Text('You can then unlock with this password or your PIN.', style: sBody(13, color: SC.textSoft)),
            const SizedBox(height: 18),
            sLabel('New password'),
            TextField(controller: pw, obscureText: true, autofocus: true, style: sMono(14, weight: FontWeight.w400), decoration: sInput('')),
            if (pw.text.isNotEmpty) sHelp(label, color: ok ? (label == 'Strong' ? SC.green : SC.amber) : SC.red),
            const SizedBox(height: 14),
            sLabel('Type it again'),
            TextField(controller: again, obscureText: true, style: sMono(14, weight: FontWeight.w400), decoration: sInput(''), onSubmitted: (_) => _save()),
            if (error != null) sHelp(error!, color: SC.red),
            const SizedBox(height: 10),
            Text('There\'s no way to recover a forgotten password yet; your PIN still works.', style: sBody(12, color: SC.muted)),
            const SizedBox(height: 18),
            Row(children: [
              SButton('Cancel', onPressed: () => Navigator.pop(context, false)),
              const Spacer(),
              SButton(saving ? 'Saving…' : 'Save password', primary: true, onPressed: saving ? null : _save),
            ]),
          ]),
        ),
      ),
    );
  }
}
