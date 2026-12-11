import 'package:flutter/material.dart';

/// Colors, type and small building blocks from the Shaman design
/// (shaman-wallet/docs/design/screens/*.dc.html).
class SC {
  static const bg = Color(0xFF0A0D0B);
  static const nav = Color(0xFF070908);
  static const navActive = Color(0xFF16241A);
  static const card = Color(0xFF111813);
  static const tile = Color(0xFF172019);
  static const border = Color(0xFF223026);
  static const borderStrong = Color(0xFF2B3A2F);
  static const text = Color(0xFFE6F2E9);
  static const textSoft = Color(0xFFB8C7BC);
  static const muted = Color(0xFF8FA396);
  static const green = Color(0xFF3DF08A);
  static const onGreen = Color(0xFF06120A);
  static const greenBg = Color(0xFF0F2A1A);
  static const amber = Color(0xFFFFB547);
  static const amberBg = Color(0xFF2A2212);
  static const amberCard = Color(0xFF15130C);
  static const amberBorder = Color(0xFF5C4718);
  static const red = Color(0xFFFF6B78);
  static const cyan = Color(0xFF5CE1E6);
  static const cyanBg = Color(0xFF10292A);
  static const purple = Color(0xFFC9A7FF);
  static const purpleBg = Color(0xFF1F1530);
}

const mono = 'JetBrains Mono';

TextStyle sMono(double size, {Color color = SC.text, FontWeight weight = FontWeight.w700}) => TextStyle(
      fontFamily: mono,
      fontSize: size,
      color: color,
      fontWeight: weight,
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: -0.2,
    );

TextStyle sBody(double size, {Color color = SC.text, FontWeight weight = FontWeight.w400}) =>
    TextStyle(fontFamily: 'Inter', fontSize: size, color: color, fontWeight: weight, height: 1.45);

/// Rounded panel with the design's border.
class SCard extends StatelessWidget {
  const SCard({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.color = SC.card, this.borderColor = SC.border, this.radius = 16});
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final Color borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius), border: Border.all(color: borderColor)),
        child: child,
      );
}

/// Small rounded label, e.g. "Short-term · box I".
class SPill extends StatelessWidget {
  const SPill(this.label, {super.key, this.color = SC.green, this.background = SC.greenBg, this.icon});
  final String label;
  final Color color;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 6)],
          Text(label, style: sBody(12, color: color, weight: FontWeight.w600)),
        ]),
      );
}

class SButton extends StatelessWidget {
  const SButton(this.label, {super.key, required this.onPressed, this.primary = false, this.small = false});
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool small;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          backgroundColor: primary ? SC.green : SC.tile,
          foregroundColor: primary ? SC.onGreen : SC.text,
          disabledBackgroundColor: SC.tile,
          disabledForegroundColor: SC.muted,
          padding: EdgeInsets.symmetric(horizontal: small ? 12 : 20, vertical: small ? 10 : 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(small ? 99 : 10),
            side: primary ? BorderSide.none : const BorderSide(color: SC.borderStrong),
          ),
        ),
        child: Text(label, style: sBody(small ? 12.5 : 14, weight: FontWeight.w700, color: primary ? SC.onGreen : SC.text)),
      );
}

/// Page title row with optional trailing pills.
class SPageHeader extends StatelessWidget {
  const SPageHeader(this.title, {super.key, this.trailing = const [], this.afterTitle});
  final String title;
  final List<Widget> trailing;
  final Widget? afterTitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 12,
          spacing: 12,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: sMono(26)),
              if (afterTitle != null) ...[const SizedBox(width: 16), afterTitle!],
            ]),
            Wrap(spacing: 8, runSpacing: 8, children: trailing),
          ],
        ),
      );
}

const privacyPill = SPill('No data shared · ledger stays on this device', icon: Icons.lock_outline);

/// Formats a decimal string as dollars: 1234.5 -> $1,234.50, with optional sign.
String usd(String? value, {bool signed = false}) {
  final v = double.tryParse(value ?? '') ?? 0;
  final abs = v.abs().toStringAsFixed(2);
  final parts = abs.split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final sign = v < 0 ? '−' : (signed ? '+' : '');
  return '$sign\$$whole.${parts[1]}';
}

Color gainColor(String? value) => (double.tryParse(value ?? '') ?? 0) < 0 ? SC.red : SC.green;
