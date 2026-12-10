import 'dart:ui';
import 'package:cake_wallet/themes/core/custom_theme_colors.dart';

class LightThemeCustomColors extends CustomThemeColors {
  @override
  Color get warningContainerColor => const Color(0xFFFFB547);

  @override
  Color get warningOutlineColor => const Color(0xFF312938);

  @override
  Color get backgroundMainColor => const Color(0xFF000000);

  @override
  Color get backgroundGradientColor => const Color(0xFFF3F7F4);

  @override
  Color get cardGradientColorPrimary => const Color(0xFFFFFFFF);

  @override
  Color get cardGradientColorSecondary => const Color(0xFFEEF4EF);

  @override
  Color get toggleKnobStateColor => const Color(0xFFFFFFFF);

  @override
  Color get toggleColorOffState => const Color(0xFFC9D6CC);

  @override
  Color get receivedAmountColor => const Color(0xFF0E8A44);

  @override
  Color get receivedIconColor => const Color(0xFF0E8A44);
}