import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Unlock screen (design: Unlock.dc.html). Shown by Cake Wallet's AuthPage on
/// desktop, which still does the checking (PIN hash, failed-attempt lockout).
///
/// Interim: the app is unlocked with the existing PIN. The design's password
/// and security-key recovery (PRIVACY_SECURITY.md) replace it when the
/// password-protected ledger file is built.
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
  final void Function(String pin) onSubmit;
  final bool busy;
  final String? error;
  final String? message;
  final VoidCallback? onClose;
  final String title;

  @override
  State<ShamanUnlockView> createState() => ShamanUnlockViewState();
}

class ShamanUnlockViewState extends State<ShamanUnlockView> {
  final pin = TextEditingController();
  final focus = FocusNode();
  bool showRecovery = false;

  @override
  void initState() {
    super.initState();
    pin.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(covariant ShamanUnlockView old) {
    super.didUpdateWidget(old);
    if (widget.error != null && widget.error != old.error) {
      pin.clear();
      focus.requestFocus();
    }
  }

  @override
  void dispose() {
    pin.dispose();
    focus.dispose();
    super.dispose();
  }

  void clear() => pin.clear();

  void _submit() {
    if (widget.busy || pin.text.length != widget.pinLength) return;
    widget.onSubmit(pin.text);
  }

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
                      sLabel('PIN'),
                      TextField(
                        controller: pin,
                        focusNode: focus,
                        autofocus: true,
                        obscureText: true,
                        enabled: !widget.busy,
                        maxLength: widget.pinLength,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        style: sMono(18, weight: FontWeight.w400).copyWith(letterSpacing: 6),
                        decoration: sInput('').copyWith(counterText: ''),
                        onChanged: (v) {
                          if (v.length == widget.pinLength) _submit();
                        },
                        onSubmitted: (_) => _submit(),
                      ),
                      if (widget.error != null) sHelp(widget.error!, color: SC.red),
                      if (widget.message != null) sHelp(widget.message!, color: SC.textSoft),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 46,
                        child: SButton(widget.busy ? 'Unlocking…' : 'Unlock',
                            primary: pin.text.length == widget.pinLength && !widget.busy, onPressed: pin.text.length == widget.pinLength && !widget.busy ? _submit : null),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: TextButton(
                          onPressed: () => setState(() => showRecovery = !showRecovery),
                          child: Text('Forgot your PIN?', style: sBody(13, weight: FontWeight.w600, color: SC.cyan)),
                        ),
                      ),
                      if (showRecovery)
                        Text(
                            'Without the PIN this app can\'t be opened. Your coins are safe as long as you have each wallet\'s '
                            'recovery phrase: reinstall Shaman and add the wallets again. Memos and classifications in the '
                            'ledger would be lost. A password with security-key recovery replaces the PIN later.',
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
