import 'dart:math';

import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/shaman/ui/wallet_flows.dart';
import 'package:cake_wallet/shaman/unlock_secret.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the wallet will be used, saved on this device (design: Welcome.dc.html).
class ShamanUseType {
  static const _key = 'shaman_use_type';
  static Future<String> get() async => (await SharedPreferences.getInstance()).getString(_key) ?? 'individual';
  static Future<void> set(String v) async => (await SharedPreferences.getInstance()).setString(_key, v);
}

enum _Step { use, unlock, wallet }

/// First run on desktop, in place of Cake Wallet's welcome and PIN setup:
/// 1. How will you use Shaman Wallet (Individual / Business / Both).
/// 2. How to unlock: a PIN or a password.
/// 3. First wallet: create a new one or add an existing one.
class ShamanSetupPage extends StatefulWidget {
  const ShamanSetupPage({super.key});

  @override
  State<ShamanSetupPage> createState() => _ShamanSetupPageState();
}

class _ShamanSetupPageState extends State<ShamanSetupPage> {
  _Step step = _Step.use;
  String use = 'individual';
  bool password = false;
  int pinLength = 6;
  String? walletFlow; // 'create' or 'add'
  final secret = TextEditingController();
  final again = TextEditingController();
  String? error;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    secret.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    secret.dispose();
    again.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: SC.bg,
        body: DefaultTextStyle(
          style: sBody(14),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: step == _Step.use ? 1000 : (step == _Step.wallet && walletFlow != null ? 1000 : 520)),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(
                    child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset('assets/images/shaman_app_icon.png', width: 54, height: 54)),
                  ),
                  const SizedBox(height: 22),
                  switch (step) { _Step.use => _use(), _Step.unlock => _unlock(), _Step.wallet => _wallet() },
                  const SizedBox(height: 18),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.lock_outline, size: 14, color: SC.green),
                    const SizedBox(width: 8),
                    Text('No account to create. Everything is saved on this computer.', style: sBody(12.5, color: SC.muted)),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      );

  // Step 1 ------------------------------------------------------------------

  Widget _useCard(String id, String title, String body, List<String> points, String foot) {
    final on = use == id;
    return SizedBox(
      width: 310,
      height: 290,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => use = id),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: SC.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? SC.green : SC.border, width: on ? 2 : 1),
            boxShadow: on ? [BoxShadow(color: SC.green.withValues(alpha: 0.12), blurRadius: 18)] : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, style: sMono(19))),
              Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, color: on ? SC.green : SC.muted, size: 20),
            ]),
            const SizedBox(height: 12),
            Text(body, style: sBody(13.5, color: SC.textSoft).copyWith(height: 1.5)),
            const SizedBox(height: 12),
            for (final p in points)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.check, size: 14, color: SC.green)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(p, style: sBody(13))),
                ]),
              ),
            const Spacer(),
            Text(foot, style: sBody(12.5, weight: FontWeight.w600, color: SC.cyan)),
          ]),
        ),
      ),
    );
  }

  Widget _use() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('How will you use Shaman Wallet?', textAlign: TextAlign.center, style: sMono(32)),
        const SizedBox(height: 14),
        Text('This sets up your ledger. You can change it later in Settings.', textAlign: TextAlign.center, style: sBody(15, color: SC.textSoft)),
        const SizedBox(height: 32),
        Wrap(alignment: WrapAlignment.center, spacing: 16, runSpacing: 16, children: [
          _useCard('individual', 'Individual', 'For your own trading and holdings.',
              ['Cost basis on every asset', 'P&L by day, week, month or year', 'Form 8949 and Schedule D export'], 'Free wallet · paid tax export'),
          _useCard('business', 'Business', 'For wallets your business pays and gets paid from.',
              ['Income and expense categories', 'P&L statement with period comparison', 'QuickBooks and Xero exports'], 'Business books · coming later'),
          _useCard('both', 'Both', 'You trade personally and run a business on chain.',
              ['Separate personal and business ledgers', 'Switch between them in the menu', 'Owner draws and contributions tracked'], 'Business books · coming later'),
        ]),
        if (use != 'individual') ...[
          const SizedBox(height: 16),
          Text('Business books aren\'t built yet. Your wallets and personal tax ledger work now; the business side shows when it\'s ready.',
              textAlign: TextAlign.center, style: sBody(13, color: SC.amber)),
        ],
        const SizedBox(height: 28),
        Center(
          child: SizedBox(
            width: 320,
            height: 52,
            child: TextButton(
              onPressed: () async {
                await ShamanUseType.set(use);
                setState(() => step = _Step.unlock);
              },
              style: TextButton.styleFrom(backgroundColor: SC.green, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              child: Text('Continue as ${use == 'both' ? 'both' : use}  →', style: sBody(15, weight: FontWeight.w700, color: SC.onGreen)),
            ),
          ),
        ),
      ]);

  // Step 2 ------------------------------------------------------------------

  Widget _unlock() {
    final (strength, okStrength) = ShamanUnlockSecret.strength(secret.text);
    TextField field(TextEditingController c, {bool autofocus = false}) => TextField(
          key: ValueKey('$password${c.hashCode}$pinLength'),
          controller: c,
          autofocus: autofocus,
          obscureText: true,
          maxLength: password ? null : pinLength,
          keyboardType: password ? TextInputType.visiblePassword : TextInputType.number,
          inputFormatters: password ? null : [FilteringTextInputFormatter.digitsOnly],
          style: password ? sMono(15, weight: FontWeight.w400) : sMono(18, weight: FontWeight.w400).copyWith(letterSpacing: 6),
          decoration: sInput('').copyWith(counterText: ''),
          onSubmitted: (_) => _saveUnlock(),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Choose how to unlock', textAlign: TextAlign.center, style: sMono(28)),
      const SizedBox(height: 12),
      Text('Shaman asks for this every time it starts and before sensitive actions.', textAlign: TextAlign.center, style: sBody(14, color: SC.textSoft)),
      const SizedBox(height: 24),
      SCard(
        padding: const EdgeInsets.all(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.border)),
            child: Row(children: [
              for (final (pw, label) in [(false, 'PIN'), (true, 'Password')])
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(7),
                    onTap: () => setState(() {
                      password = pw;
                      secret.clear();
                      again.clear();
                      error = null;
                    }),
                    child: Container(
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: password == pw ? SC.green : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                      child: Text(label, style: sBody(13, weight: FontWeight.w700, color: password == pw ? SC.onGreen : SC.muted)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          if (!password) ...[
            Wrap(spacing: 8, children: [
              for (final n in [4, 6])
                ChoiceChip(
                  label: Text('$n digits'),
                  selected: pinLength == n,
                  showCheckmark: false,
                  selectedColor: SC.green,
                  backgroundColor: SC.tile,
                  side: const BorderSide(color: SC.borderStrong),
                  labelStyle: sBody(12.5, weight: FontWeight.w600, color: pinLength == n ? SC.onGreen : SC.text),
                  onSelected: (_) => setState(() {
                    pinLength = n;
                    secret.clear();
                    again.clear();
                  }),
                ),
            ]),
            const SizedBox(height: 14),
          ],
          sLabel(password ? 'Password' : 'PIN'),
          field(secret, autofocus: true),
          if (password && secret.text.isNotEmpty) sHelp(strength, color: okStrength ? (strength == 'Strong' ? SC.green : SC.amber) : SC.red),
          const SizedBox(height: 12),
          sLabel('Type it again'),
          field(again),
          if (error != null) sHelp(error!, color: SC.red),
          const SizedBox(height: 12),
          Text(
              password
                  ? 'You can add a PIN later in Settings → Security and unlock with either.'
                  : 'You can add a password later in Settings → Security and unlock with either.',
              style: sBody(12, color: SC.muted)),
          const SizedBox(height: 16),
          Row(children: [
            SButton('Back', onPressed: saving ? null : () => setState(() => step = _Step.use)),
            const Spacer(),
            SButton(saving ? 'Saving…' : 'Continue', primary: true, onPressed: saving ? null : _saveUnlock),
          ]),
        ]),
      ),
    ]);
  }

  Future<void> _saveUnlock() async {
    final s = secret.text;
    if (password) {
      if (!ShamanUnlockSecret.strength(s).$2) return setState(() => error = 'Use at least ${ShamanUnlockSecret.minLength} characters.');
    } else if (s.length != pinLength) {
      return setState(() => error = 'Enter $pinLength digits.');
    }
    if (s != again.text) return setState(() => error = 'The two ${password ? 'passwords' : 'PINs'} don\'t match.');

    setState(() {
      saving = true;
      error = null;
    });
    final auth = getIt<AuthService>();
    final settings = getIt<SettingsStore>();
    if (password) {
      // Cake's sign-in needs a PIN underneath; make a random one the password stands in for.
      final rnd = Random.secure();
      final pin = List.generate(6, (_) => rnd.nextInt(10)).join();
      await auth.setPassword(pin);
      settings.pinCodeLength = 6;
      await ShamanUnlockSecret.setPassword(s);
    } else {
      await auth.setPassword(s);
      settings.pinCodeLength = pinLength;
      await ShamanUnlockSecret.setMode('pin');
    }
    if (!mounted) return;
    setState(() {
      saving = false;
      step = _Step.wallet;
    });
  }

  // Step 3 ------------------------------------------------------------------

  void _toDashboard() => Navigator.of(context).pushNamedAndRemoveUntil(Routes.dashboard, (_) => false);

  Widget _wallet() {
    if (walletFlow == 'create') {
      return CreateWalletPanel(onClose: () => setState(() => walletFlow = null), onOpenWallet: _toDashboard);
    }
    if (walletFlow == 'add') {
      return AddWalletPanel(onClose: () => setState(() => walletFlow = null), onOpenWallet: _toDashboard);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Add your first wallet', textAlign: TextAlign.center, style: sMono(28)),
      const SizedBox(height: 12),
      Text('Create a new one, or bring in a wallet you already use.', textAlign: TextAlign.center, style: sBody(14, color: SC.textSoft)),
      const SizedBox(height: 24),
      SCard(
        padding: const EdgeInsets.all(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 48, child: SButton('Create new wallet', primary: true, onPressed: () => setState(() => walletFlow = 'create'))),
          const SizedBox(height: 12),
          SizedBox(height: 48, child: SButton('Add existing wallet', onPressed: () => setState(() => walletFlow = 'add'))),
          const SizedBox(height: 14),
          Text('Monero for now. Other chains come later.', textAlign: TextAlign.center, style: sBody(12.5, color: SC.muted)),
        ]),
      ),
    ]);
  }
}
