import 'dart:convert';

import 'package:cake_wallet/core/secure_storage.dart';
import 'package:cake_wallet/entities/get_encryption_key.dart';
import 'package:cw_core/cake_hive.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// The user's ledger records (one per wallet transaction) and tax settings,
/// kept in an encrypted local box. Nothing here leaves the device (D-001).
///
/// Interim storage: the spec's single password-protected ledger file
/// (PRIVACY_SECURITY.md) replaces this box when it is built.
class ShamanLedgerStore {
  ShamanLedgerStore._(this._box);

  static const boxName = 'ShamanLedger';
  static const _recordPrefix = 'r:';
  static const _nextIdKey = 'meta:next_event_id';
  static const _timeZoneKey = 'meta:time_zone';

  /// Time zones offered for deciding which day and tax year a transaction falls in.
  static const usTimeZones = [
    'America/New_York',
    'America/Chicago',
    'America/Denver',
    'America/Phoenix',
    'America/Los_Angeles',
    'America/Anchorage',
    'Pacific/Honolulu',
  ];

  final Box<String> _box;

  static Future<ShamanLedgerStore> open(SecureStorage secureStorage) async {
    final key = await getEncryptionKey(secureStorage: secureStorage, forKey: boxName);
    return ShamanLedgerStore._(await CakeHive.openBox<String>(boxName, encryptionKey: key));
  }

  /// Notifies on every change, for screens.
  ValueListenable<Box<String>> get listenable => _box.listenable();

  Iterable<WalletTxRecord> get records => _box.keys
      .whereType<String>()
      .where((k) => k.startsWith(_recordPrefix))
      .map((k) => WalletTxRecord.fromJson(jsonDecode(_box.get(k)!) as Map<String, dynamic>));

  WalletTxRecord? get(String recordKey) {
    final raw = _box.get('$_recordPrefix$recordKey');
    return raw == null ? null : WalletTxRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> put(WalletTxRecord r) => _box.put('$_recordPrefix${r.key}', jsonEncode(r.toJson()));

  Future<void> delete(String recordKey) => _box.delete('$_recordPrefix$recordKey');

  /// The id [takeEventId] would return next, without reserving it (for previews).
  Future<int> peekEventId() async => int.parse(_box.get(_nextIdKey) ?? '1');

  /// Reserves the next event id. Ids are never reused, so engine results stay matched to records.
  Future<int> takeEventId() async {
    final id = int.parse(_box.get(_nextIdKey) ?? '1');
    await _box.put(_nextIdKey, '${id + 1}');
    return id;
  }

  String get timeZone => _box.get(_timeZoneKey) ?? usTimeZones.first;

  Future<void> setTimeZone(String tz) => _box.put(_timeZoneKey, tz);

  LedgerConfig get config => LedgerConfig(timeZone: timeZone);
}
