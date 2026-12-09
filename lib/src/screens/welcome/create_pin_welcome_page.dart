import 'dart:io';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:cake_wallet/src/widgets/scrollable_with_bottom_section.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/wallet_type_utils.dart';
import '../../widgets/gradient_background.dart';

/// First screen of the app. Shaman branding: the logo tile, the name and the
/// local-first promise (D-001).
class CreatePinWelcomePage extends BasePage {
  CreatePinWelcomePage(this.isWalletPasswordDirectInput);

  final bool isWalletPasswordDirectInput;

  static const contentMaxWidth = 600.0;
  static const appIcon = 'assets/images/shaman_app_icon.png';

  String appTitle(BuildContext context) {
    if (isMoneroOnly) {
      return S.of(context).monero_com;
    }

    return S.of(context).cake_wallet;
  }

  @override
  bool get gradientBackground => true;

  @override
  Widget Function(BuildContext, Widget) get rootWrapper =>
      (BuildContext context, Widget scaffold) => GradientBackground(scaffold: scaffold);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      resizeToAvoidBottomInset: false,
      body: Builder(
        builder: (BuildContext context) {
          return Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              gradient: LinearGradient(
                colors: [
                  Theme.of(context).colorScheme.surface,
                  currentTheme.customColors.backgroundGradientColor,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: body(context),
          );
        },
      ),
    );
  }

  @override
  Widget body(BuildContext context) {
    final theme = Theme.of(context);

    return PopScope(
      canPop: false,
      child: SafeArea(
        top: false,
        bottom: Platform.isAndroid,
        child: ScrollableWithBottomSection(
          contentPadding: EdgeInsets.zero,
          content: Container(
            alignment: Alignment.center,
            padding: EdgeInsets.fromLTRB(16, 72, 16, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: contentMaxWidth),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(36),
                      boxShadow: [
                        BoxShadow(color: theme.colorScheme.primary.withValues(alpha: 0.25), blurRadius: 48),
                      ],
                    ),
                    child: Image.asset(appIcon, width: 160, height: 160, filterQuality: FilterQuality.high),
                  ),
                  SizedBox(height: 40),
                  // A single long word (Tamil "வரவேற்கிறோம்") cannot wrap; shrink instead.
                  AutoSizeText(
                    S.current.welcome,
                    maxLines: 1,
                    minFontSize: 24,
                    wrapWords: false,
                    style: theme.textTheme.displayLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 56,
                      letterSpacing: 1.5,
                      color: theme.colorScheme.primary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(S.current.to.toLowerCase(), style: theme.textTheme.titleMedium),
                        SizedBox(width: 8),
                        Text(
                          appTitle(context),
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 32),
                  Text(
                    'Private, self-custody wallet with your tax ledger built in.',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'No account. Your ledger stays on this computer.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
          bottomSection: Column(
            children: [
              RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                  children: [
                    TextSpan(
                      text: 'By continuing, you agree to our ',
                      style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                    TextSpan(
                      text: 'Terms of Service',
                      style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            decoration: TextDecoration.underline,
                            fontWeight: FontWeight.w700,
                          ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () => Navigator.pushNamed(context, Routes.readDisclaimer),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.only(top: 24),
                child: PrimaryButton(
                  key: ValueKey('create_pin_welcome_page_create_a_pin_button_key'),
                  onPressed: () => Navigator.pushNamed(context, Routes.welcomeWallet),
                  text:
                      isWalletPasswordDirectInput ? S.current.set_up_a_wallet : S.current.set_a_pin,
                  color: theme.colorScheme.primary,
                  textColor: theme.colorScheme.onPrimary,
                ),
              ),
              SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
