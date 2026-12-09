import 'dart:ui';
import 'package:cake_wallet/themes/core/custom_theme_colors.dart';

class DarkThemeCustomColors extends CustomThemeColors {
  @override
  Color get warningContainerColor => const Color(0xFF4A3300);

  @override
  Color get warningOutlineColor => const Color(0xFFFFB547);

  @override
  Color get backgroundMainColor => const Color(0xFF0A0D0B);

  @override
  Color get backgroundGradientColor => const Color(0xFF0D120E);

  @override
  Color get cardGradientColorPrimary => const Color(0xFF172019);

  @override
  Color get cardGradientColorSecondary => const Color(0xFF111813);

  @override
  Color get toggleKnobStateColor => const Color(0xFFFFFFFF);

  @override
  Color get toggleColorOffState => const Color(0xFF2B3A2F);

  @override
  Color get receivedAmountColor => const Color(0xFF3DF08A);

  @override
  Color get receivedIconColor => const Color(0xFF3DF08A);
}
