import "dart:async";

import 'package:another_flushbar/flushbar.dart';
import 'package:cake_wallet/new-ui/widgets/modern_button.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/shaman/ui/unlock_view.dart';
import 'package:cake_wallet/shaman/unlock_secret.dart';
import 'package:cake_wallet/utils/device_info.dart';
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import 'package:cake_wallet/utils/show_bar.dart';
import "package:cake_wallet/utils/show_pop_up.dart";
import 'package:mobx/mobx.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/view_model/auth_state.dart';
import 'package:cake_wallet/view_model/auth_view_model.dart';
import 'package:cake_wallet/src/screens/pin_code/pin_code.dart';
import 'package:cake_wallet/src/screens/pin_code/pin_code_widget.dart';
import 'package:cake_wallet/core/execution_state.dart';

typedef OnAuthenticationFinished = void Function(bool, AuthPageState);

abstract class AuthPageState<T extends StatefulWidget> extends State<T> {
  void changeProcessText(String text);
  void hideProgressText();
  Future<void> close({String? route, dynamic arguments});
}

class AuthPage extends StatefulWidget {
  AuthPage(
    this.authViewModel, {
    required this.onAuthenticationFinished,
    this.closable = true,
    this.checkKeychainRestored = false,
  });

  final AuthViewModel authViewModel;
  final OnAuthenticationFinished onAuthenticationFinished;
  final bool closable;

  /// Only the cold-start login page sets this; in-app PIN prompts can't reach that state.
  final bool checkKeychainRestored;

  @override
  AuthPageState createState() => AuthPagePinCodeStateImpl();
}

class AuthPagePinCodeStateImpl extends AuthPageState<AuthPage> {
  final _key = GlobalKey<ScaffoldState>();
  final _pinCodeKey = GlobalKey<PinCodeState>();
  ReactionDisposer? _reaction;
  Flushbar<void>? _authBar;
  Flushbar<void>? _progressBar;

  // Shaman: on desktop the unlock screen from the design replaces the PIN pad,
  // and its own text replaces Cake's toast bars.
  bool get _shaman => DeviceInfo.instance.isDesktop;
  bool _busy = false;
  String? _error;
  String? _message;

  void _shamanState(ExecutionState state) {
    if (!mounted) return;
    setState(() {
      if (state is IsExecutingState) {
        _busy = true;
        _error = null;
      } else if (state is AuthenticationBanned) {
        _busy = false;
        _error = state.error;
      } else if (state is FailureState) {
        _busy = false;
        _error = state.error == S.current.auth_store_incorrect_password ? 'That doesn\'t match. Try again.' : state.error;
      }
    });
  }

  @override
  void initState() {
    _reaction ??= reaction((_) => widget.authViewModel.state, (ExecutionState state) {
      if (_shaman) {
        _shamanState(state);
        if (state is ExecutedSuccessfullyState) {
          WidgetsBinding.instance.addPostFrameCallback((_) => widget.onAuthenticationFinished(true, this));
        } else if (state is FailureState || state is AuthenticationBanned) {
          WidgetsBinding.instance.addPostFrameCallback((_) => widget.onAuthenticationFinished(false, this));
        }
        return;
      }
      if (state is ExecutedSuccessfullyState) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onAuthenticationFinished(true, this);
        });
        setState(() {});
      }

      if (state is IsExecutingState) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) {
            // null duration to make it indefinite until its disposed
            _authBar = createBar<void>(S.of(context).authentication, context, duration: null)
              ..show(context);
          },
        );
      }

      if (state is FailureState) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          _pinCodeKey.currentState?.clear();
          dismissFlushBar(_authBar);
          if (context.mounted) {
            showBar<void>(context, S.of(context).failed_authentication(state.error));
          }
          widget.onAuthenticationFinished(false, this);
        });
      }

      if (state is AuthenticationBanned) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          _pinCodeKey.currentState?.clear();
          dismissFlushBar(_authBar);
          showBar<void>(context, S.of(context).failed_authentication(state.error));
          widget.onAuthenticationFinished(false, this);
        });
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Checked before the PIN pad or biometrics are used: neither can work when this device has
      // none of the Keychain secrets (e.g. it was set up from an iCloud backup).
      if (widget.checkKeychainRestored && await widget.authViewModel.isKeychainNotRestored()) {
        if (mounted) {
          await _showKeychainNotRestoredAlert();
        }
        return;
      }

      // Shaman: on desktop the app always asks for the PIN or password at launch
      // (checkKeychainRestored marks the launch login); no silent Windows Hello unlock.
      if (widget.authViewModel.isBiometricalAuthenticationAllowed && !(_shaman && widget.checkKeychainRestored)) {
        await Future<void>.delayed(Duration(milliseconds: 100));
        await widget.authViewModel.biometricAuth();
      }
    });

    super.initState();
  }

  Future<void> _showKeychainNotRestoredAlert() => showPopUp<void>(
        context: context,
        builder: (dialogContext) => AlertWithTwoActions(
          alertTitle: S.of(dialogContext).keychain_not_restored_title,
          alertContent: S.of(dialogContext).keychain_not_restored_content,
          leftButtonText: S.of(dialogContext).cancel,
          rightButtonText: S.of(dialogContext).restore_recover,
          actionLeftButton: () => Navigator.of(dialogContext).pop(),
          actionRightButton: () {
            Navigator.of(dialogContext).pop();
            unawaited(widget.authViewModel.resetAfterKeychainLoss());
          },
        ),
      );

  @override
  void dispose() {
    _reaction?.reaction.dispose();
    super.dispose();
  }

  @override
  void changeProcessText(String text) {
    if (_shaman) {
      if (mounted) setState(() => _message = text);
      return;
    }
    dismissFlushBar(_authBar);
    _progressBar = createBar<void>(text, context, duration: null)..show(_key.currentContext!);
  }

  @override
  void hideProgressText() {
    if (_shaman) {
      if (mounted) setState(() => _message = null);
      return;
    }
    dismissFlushBar(_progressBar);
    _progressBar = null;
  }

  @override
  Future<void> close({String? route, dynamic arguments}) async {
    if (_key.currentContext == null) {
      // throw Exception('Key context is null. Should be not happened');
      // flutter can happen, so safe to just return
      return;
    }

    /// not the best scenario, but WidgetsBinding is not behaving correctly on Android
    await Future<void>.delayed(Duration(milliseconds: 50));
    await _removeBar(_authBar);
    await Future<void>.delayed(Duration(milliseconds: 50));
    await _removeBar(_progressBar);
    await Future<void>.delayed(Duration(milliseconds: 50));
    if (route != null) {
      Navigator.of(_key.currentContext!).pushReplacementNamed(route, arguments: arguments);
    } else {
      Navigator.of(_key.currentContext!).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_shaman) {
      return Scaffold(
        key: _key,
        backgroundColor: SC.bg,
        body: ShamanUnlockView(
          pinLength: widget.authViewModel.pinLength,
          busy: _busy,
          error: _error,
          message: _message,
          title: widget.closable ? 'Confirm it\'s you' : 'Unlock Shaman',
          onClose: widget.closable ? Navigator.of(context).pop : null,
          onSubmit: (secret, isPassword) async {
            // A correct password stands in for the PIN; a wrong one counts as a failed try.
            final pin = isPassword ? await ShamanUnlockSecret.pinFor(secret) : null;
            await widget.authViewModel.auth(password: pin ?? secret);
          },
        ),
      );
    }
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.only(top: 16.0),
        child: Scaffold(
            key: _key,
            appBar: CupertinoNavigationBar(
                leading: widget.closable
                    ? ModernButton(
                        size: 36,
                        icon: Icon(Icons.close),
                        onPressed: Navigator.of(context).pop,
                        semanticLabel: S.of(context).close,
                        iconColor: Theme.of(context).colorScheme.onSurfaceVariant)
                    : Container(),
                backgroundColor: Theme.of(context).colorScheme.surface,
                border: null),
            resizeToAvoidBottomInset: false,
            body: PinCode((pin, _) => widget.authViewModel.auth(password: pin), (_) => null,
                widget.authViewModel.pinLength, false, _pinCodeKey)),
      ),
    );
  }

  Future<void> _removeBar(Flushbar<void>? bar) async {
    final barRoute = bar?.flushbarRoute;

    if (bar == null || barRoute == null || !barRoute.isActive) {
      return;
    }

    if (bar.isShowing()) {
      await bar.dismiss();
      return;
    }

    barRoute.navigator?.removeRoute(barRoute);
  }

  void dismissFlushBar(Flushbar<dynamic>? bar) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await bar?.dismiss();
    });
  }
}
