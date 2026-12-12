import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/shaman/unlock_secret.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Unlock screen (design: Unlock.dc.html). Shown by Cake Wallet's AuthPage on
/// desktop, which still does the checking (lockout after failed tries).
///
/// A PIN / Password toggle picks the field; the app opens with either one
/// (ShamanUnlockSecret). Security-key recovery comes with the
/// password-protected ledger file (PRIVACY_SECURITY.md).
class ShamanUnlockView extends StatefulWidget {
  const ShamanUnlockView({
    super.key,
    required this.pinLength,
    required this.onSubmit,
    required this.busy,
    this.error,
    this.message,
    this.onClose,
    this.title = 'Unlock Shaman',
  });

  final int pinLength;
  final void Function(String secret, bool isPassword) onSubmit;
  final bool busy;
  final String? error;
  final String? message;
  final VoidCallback? onClose;
  final String title;

  @override
  State<ShamanUnlockView> createState() => ShamanUnlockViewState();
}

class ShamanUnlockViewState extends State<ShamanUnlockView> {
  final input = TextEditingController();
  final focus = FocusNode();
  bool password = false;
  bool hasPassword = false;
  bool reveal = false;
  bool showRecovery = false;

  @override
  void initState() {
    super.initState();
    input.addListener(() => setState(() {}));
    ShamanUnlockSecret.hasPassword().then((h) async {
      final m = await ShamanUnlockSecret.mode();
      if (mounted) {
        setState(() {
          hasPassword = h;
          password = m == 'password';
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant ShamanUnlockView old) {
    super.didUpdateWidget(old);
    if (widget.error != null && widget.error != old.error) {
      input.clear();
      focus.requestFocus();
    }
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  bool get _ready => password ? input.text.isNotEmpty : input.text.length == widget.pinLength;

  void _submit() {
    if (widget.busy || !_ready) return;
    ShamanUnlockSecret.setMode(password ? 'password' : 'pin');
    widget.onSubmit(input.text, password);
  }

  void _setMode(bool pw) {
    if (pw == password) return;
    setState(() {
      password = pw;
      reveal = false;
      input.clear();
    });
    focus.requestFocus();
  }

  Widget _toggle() => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.border)),
        child: Row(children: [
          for (final (pw, label) in [(false, 'PIN'), (true, 'Password')])
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: widget.busy ? null : () => _setMode(pw),
                child: Container(
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: password == pw ? SC.green : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                  child: Text(label, style: sBody(13, weight: FontWeight.w700, color: password == pw ? SC.onGreen : SC.muted)),
                ),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Material(
        color: SC.bg,
        child: Stack(children: [
          if (widget.onClose != null)
            Positioned(
              top: 20,
              right: 20,
              child: IconButton(
                onPressed: widget.onClose,
                tooltip: 'Cancel',
                icon: const Icon(Icons.close, size: 18, color: SC.textSoft),
                style: IconButton.styleFrom(side: const BorderSide(color: SC.borderStrong), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
              ),
            ),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 448),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset('assets/images/shaman_app_icon.png', width: 54, height: 54),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(widget.title, textAlign: TextAlign.center, style: sMono(28)),
                  const SizedBox(height: 12),
                  Text('Your wallets and ledger are encrypted on this device.', textAlign: TextAlign.center, style: sBody(14, color: SC.textSoft)),
                  const SizedBox(height: 24),
                  SCard(
                    padding: const EdgeInsets.all(22),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _toggle(),
                      const SizedBox(height: 16),
                      sLabel(password ? 'Password' : 'PIN'),
                      TextField(
                        key: ValueKey(password),
                        controller: input,
                        focusNode: focus,
                        autofocus: true,
                        obscureText: !reveal,
                        enabled: !widget.busy,
                        maxLength: password ? null : widget.pinLength,
                        keyboardType: password ? TextInputType.visiblePassword : TextInputType.number,
                        inputFormatters: password ? null : [FilteringTextInputFormatter.digitsOnly],
                        style: password ? sMono(15, weight: FontWeight.w400) : sMono(18, weight: FontWeight.w400).copyWith(letterSpacing: 6),
                        decoration: sInput('').copyWith(
                          counterText: '',
                          suffixIcon: password
                              ? IconButton(
                                  tooltip: reveal ? 'Hide' : 'Show',
                                  onPressed: () => setState(() => reveal = !reveal),
                                  icon: Icon(reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18, color: SC.muted),
                                )
                              : null,
                        ),
                        onChanged: (v) {
                          if (!password && v.length == widget.pinLength) _submit();
                        },
                        onSubmitted: (_) => _submit(),
                      ),
                      if (password && !hasPassword)
                        sHelp('No password is set yet. Unlock with your PIN, then add a password in Settings → Security.', color: SC.amber),
                      if (widget.error != null) sHelp(widget.error!, color: SC.red),
                      if (widget.message != null) sHelp(widget.message!, color: SC.textSoft),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 46,
                        child: SButton(widget.busy ? 'Unlocking…' : 'Unlock',
                            primary: _ready && !widget.busy, onPressed: _ready && !widget.busy ? _submit : null),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: TextButton(
                          onPressed: () => setState(() => showRecovery = !showRecovery),
                          child: Text(password ? 'Forgot your password?' : 'Forgot your PIN?', style: sBody(13, weight: FontWeight.w600, color: SC.cyan)),
                        ),
                      ),
                      if (showRecovery)
                        Text(
                            '${hasPassword ? 'You can unlock with either your PIN or your password. ' : ''}'
                            'Without them this app can\'t be opened. Your coins are safe as long as you have each wallet\'s '
                            'recovery phrase: reinstall Shaman and add the wallets again. Memos and classifications in the '
                            'ledger would be lost. Security-key recovery comes later.',
                            textAlign: TextAlign.center,
                            style: sBody(12.5, color: SC.muted).copyWith(height: 1.5)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      );
}
