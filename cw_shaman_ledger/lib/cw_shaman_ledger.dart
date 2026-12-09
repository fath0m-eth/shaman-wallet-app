/// Shaman Wallet ledger engine for the app. Runs entirely on the device.
///
/// ```dart
/// final ledger = ShamanLedger.open();
/// final report = ledger.report(config: LedgerConfig(timeZone: 'America/New_York'), events: events, year: 2026);
/// if (report.exportReady) { ... report.rows ... } else { ... report.blocked ... }
/// ```
library cw_shaman_ledger;

import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'src/library.dart';
import 'src/models.dart';

export 'src/library.dart' show shamanLedgerLibPath;
export 'src/models.dart';
export 'src/records.dart';
export 'src/decimal.dart' show isDecimal, decNormalize;

class ShamanLedger {
  ShamanLedger._(this._b);
  final ShamanLedgerBindings _b;

  /// Opens the bundled engine library, or the one at [path].
  factory ShamanLedger.open([String? path]) => ShamanLedger._(ShamanLedgerBindings(DynamicLibrary.open(path ?? shamanLedgerLibPath())));

  String get version {
    final p = _b.version();
    try {
      return p.cast<Utf8>().toDartString();
    } finally {
      _b.free(p);
    }
  }

  /// Sends a raw JSON request and returns the decoded JSON response.
  Map<String, dynamic> runJson(Map<String, dynamic> request) {
    final input = jsonEncode(request).toNativeUtf8();
    try {
      final p = _b.run(input.cast<Char>());
      try {
        return jsonDecode(p.cast<Utf8>().toDartString()) as Map<String, dynamic>;
      } finally {
        _b.free(p);
      }
    } finally {
      malloc.free(input);
    }
  }

  /// Rebuilds the report for [year] from every stored event.
  LedgerReport report({required LedgerConfig config, required List<LedgerEvent> events, required int year}) {
    final out = runJson({'config': config.toJson(), 'events': events.map((e) => e.toJson()).toList(), 'year': year});
    if (out['ok'] != true) throw LedgerException(out['error'] as String? ?? 'unknown error');
    return LedgerReport.fromJson(out);
  }
}
