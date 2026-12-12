/// Exact decimal arithmetic on strings, so amounts never pass through doubles.

class _Dec {
  _Dec(this.units, this.scale);
  final BigInt units;
  final int scale;

  factory _Dec.parse(String s) {
    final t = s.trim();
    if (!RegExp(r'^-?\d+(\.\d+)?$').hasMatch(t)) throw FormatException('Not a decimal number', s);
    final neg = t.startsWith('-');
    final body = neg ? t.substring(1) : t;
    final dot = body.indexOf('.');
    final digits = dot < 0 ? body : body.substring(0, dot) + body.substring(dot + 1);
    final scale = dot < 0 ? 0 : body.length - dot - 1;
    final v = BigInt.parse(digits);
    return _Dec(neg ? -v : v, scale);
  }

  _Dec rescale(int s) => s == scale ? this : _Dec(units * BigInt.from(10).pow(s - scale), s);

  @override
  String toString() {
    final neg = units.isNegative;
    var d = units.abs().toString().padLeft(scale + 1, '0');
    var out = scale == 0 ? d : '${d.substring(0, d.length - scale)}.${d.substring(d.length - scale)}';
    if (out.contains('.')) out = out.replaceFirst(RegExp(r'\.?0+$'), '');
    return neg && out != '0' ? '-$out' : out;
  }
}

/// True if [s] is a plain decimal number such as `12`, `0.5` or `-3.25`.
bool isDecimal(String s) => RegExp(r'^-?\d+(\.\d+)?$').hasMatch(s.trim());

/// [a] × [b], exact.
String decMul(String a, String b) {
  final x = _Dec.parse(a), y = _Dec.parse(b);
  return _Dec(x.units * y.units, x.scale + y.scale).toString();
}

/// [a] + [b], exact.
String decAdd(String a, String b) {
  final x = _Dec.parse(a), y = _Dec.parse(b);
  final s = x.scale > y.scale ? x.scale : y.scale;
  return _Dec(x.rescale(s).units + y.rescale(s).units, s).toString();
}

/// [a] − [b], exact.
String decSub(String a, String b) => decAdd(a, decMul(b, '-1'));

/// Compares [a] and [b]: negative, zero or positive.
int decCompare(String a, String b) {
  final x = _Dec.parse(a), y = _Dec.parse(b);
  final s = x.scale > y.scale ? x.scale : y.scale;
  return x.rescale(s).units.compareTo(y.rescale(s).units);
}

/// [s] in canonical form (no trailing zeros).
String decNormalize(String s) => _Dec.parse(s).toString();
