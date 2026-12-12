import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Kraken price history kept on this computer (D-039). Two sources:
///
/// - The live feed: Kraken's public OHLC endpoint, downloaded by the app for a
///   fixed list of assets (the same for every user, so it says nothing about
///   what you hold). Through Tor when Tor is on. Kraken returns at most 720
///   candles per request: 12 hours of 1-minute candles and about 2 years of
///   daily candles.
/// - Kraken's downloadable OHLCVT files (a ZIP of every pair, or single
///   PAIR_1.csv / PAIR_1440.csv files), imported from disk for full
///   1-minute history.
///
/// A price is the close of the 1-minute candle containing the time. Kraken
/// only has a candle for minutes with a trade.
class KrakenPrices {
  KrakenPrices._();
  static final KrakenPrices instance = KrakenPrices._();

  /// Assets downloaded from the live feed, Shaman symbol → Kraken pair.
  static const pairs = {
    'XMR': 'XMRUSD',
    'BTC': 'XBTUSD',
    'ETH': 'ETHUSD',
    'SOL': 'SOLUSD',
    'ZEC': 'ZECUSD',
    'LTC': 'LTCUSD',
    'USDC': 'USDCUSD',
  };

  /// Assets whose full 1-minute history is taken from an imported ZIP.
  /// The other assets' minute files are large and not used by the ledger yet.
  static const minuteFromZip = {'XMR'};

  /// Older Kraken pair names, as used in some history files.
  static const legacyPairs = {'XMR': 'XXMRZUSD', 'BTC': 'XXBTZUSD', 'ETH': 'XETHZUSD', 'ZEC': 'XZECZUSD', 'LTC': 'XLTCZUSD'};

  final changes = ValueNotifier<int>(0);
  final Map<String, _Series> _minute = {};
  final Map<String, _Series> _daily = {};
  Map<String, dynamic> _meta = {};
  bool _loaded = false;
  Directory? _dir;

  Future<Directory> _folder() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}shaman_prices');
    if (!d.existsSync()) d.createSync(recursive: true);
    return _dir = d;
  }

  File _file(Directory d, String name) => File('${d.path}${Platform.pathSeparator}$name');

  /// Loads the saved price files. Safe to call more than once.
  Future<void> load() async {
    if (_loaded) return;
    final d = await _folder();
    for (final s in pairs.keys) {
      final m = _file(d, '$s-1m.bin');
      if (m.existsSync()) _minute[s] = _Series.fromBytes(await m.readAsBytes());
      final day = _file(d, '$s-1d.bin');
      if (day.existsSync()) _daily[s] = _Series.fromBytes(await day.readAsBytes());
    }
    final meta = _file(d, 'meta.json');
    if (meta.existsSync()) {
      try {
        _meta = jsonDecode(await meta.readAsString()) as Map<String, dynamic>;
      } catch (_) {}
    }
    _loaded = true;
  }

  Future<void> _save(String symbol) async {
    final d = await _folder();
    final m = _minute[symbol];
    if (m != null) await _file(d, '$symbol-1m.bin').writeAsBytes(m.toBytes());
    final day = _daily[symbol];
    if (day != null) await _file(d, '$symbol-1d.bin').writeAsBytes(day.toBytes());
  }

  Future<void> _saveMeta() async => _file(await _folder(), 'meta.json').writeAsString(jsonEncode(_meta));

  /// Saved state shared with the history download.
  Map<String, dynamic> get meta => _meta;
  Future<void> saveMeta() async {
    await _saveMeta();
    changes.value++;
  }

  DateTime? get lastDownload => _meta['last_download'] == null ? null : DateTime.tryParse(_meta['last_download'] as String);
  String? get lastImportName => _meta['last_import'] as String?;

  /// First and last minute with a price, or null.
  (DateTime, DateTime, int)? minuteRange(String symbol) {
    final s = _minute[symbol];
    if (s == null || s.length == 0) return null;
    return (_fromMinute(s.keys.first), _fromMinute(s.keys.last), s.length);
  }

  (DateTime, DateTime)? dailyRange(String symbol) {
    final s = _daily[symbol];
    if (s == null || s.length == 0) return null;
    return (_fromDay(s.keys.first), _fromDay(s.keys.last));
  }

  static int _minuteOf(DateTime t) => t.toUtc().millisecondsSinceEpoch ~/ 60000;
  static int _dayOf(DateTime t) => t.toUtc().millisecondsSinceEpoch ~/ 86400000;
  static DateTime _fromMinute(int m) => DateTime.fromMillisecondsSinceEpoch(m * 60000, isUtc: true);
  static DateTime _fromDay(int d) => DateTime.fromMillisecondsSinceEpoch(d * 86400000, isUtc: true);

  /// Close of the 1-minute candle containing [at], or null when Kraken had no trade that minute
  /// (or the price history doesn't cover it).
  double? minutePrice(String symbol, DateTime at) => _minute[symbol]?.at(_minuteOf(at));

  /// Candles from [before] minutes before [at] to [after] minutes after it.
  List<(DateTime, double)> around(String symbol, DateTime at, {int before = 10, int after = 10}) {
    final s = _minute[symbol];
    if (s == null) return const [];
    final m = _minuteOf(at);
    return [for (final (k, v) in s.range(m - before, m + after)) (_fromMinute(k), v)];
  }

  /// The nearest minute with a trade on each side of [at], within [window] minutes.
  (({DateTime at, double price})?, ({DateTime at, double price})?) nearest(String symbol, DateTime at, {int window = 120}) {
    final s = _minute[symbol];
    if (s == null) return (null, null);
    final m = _minuteOf(at);
    final b = s.before(m);
    final a = s.after(m);
    return (
      b == null || m - b.$1 > window ? null : (at: _fromMinute(b.$1), price: b.$2),
      a == null || a.$1 - m > window ? null : (at: _fromMinute(a.$1), price: a.$2),
    );
  }

  /// Kraken's volume-weighted average for the UTC day of [at] from the daily
  /// candles, or else the average of that day's 1-minute closes.
  double? dailyAverage(String symbol, DateTime at) {
    final d = _daily[symbol]?.at(_dayOf(at));
    if (d != null) return d;
    final s = _minute[symbol];
    if (s == null) return null;
    final start = _dayOf(at) * 1440;
    final day = s.range(start, start + 1439).toList();
    if (day.isEmpty) return null;
    return day.map((e) => e.$2).reduce((a, b) => a + b) / day.length;
  }

  // Live feed ---------------------------------------------------------------

  /// Downloads the latest candles for every asset in [pairs]. With [torOnly],
  /// refuses to connect unless Tor is running.
  Future<int> downloadLatest({required bool torOnly}) async {
    await load();
    final torOn = CakeTor.instance?.started ?? false;
    if (torOnly && !torOn) throw StateError('Tor isn\'t running. Turn on Tor in Settings, or allow price data without Tor.');
    var added = 0;
    for (final MapEntry(key: symbol, value: pair) in pairs.entries) {
      for (final interval in const [1, 1440]) {
        final uri = Uri.https('api.kraken.com', '/0/public/OHLC', {'pair': pair, 'interval': '$interval'});
        final res = await ProxyWrapper().get(clearnetUri: uri);
        if (res.statusCode != 200) throw HttpException('Kraken answered ${res.statusCode}');
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final errors = (body['error'] as List?) ?? const [];
        if (errors.isNotEmpty) throw HttpException('Kraken: ${errors.join(', ')}');
        final result = body['result'] as Map<String, dynamic>;
        final rows = result.entries.firstWhere((e) => e.key != 'last').value as List;
        final keys = <int>[];
        final values = <double>[];
        for (final r in rows.cast<List<dynamic>>()) {
          final t = (r[0] as num).toInt();
          final count = (r[7] as num).toInt();
          if (count == 0) continue; // no trade that minute: Kraken repeats the last close
          keys.add(interval == 1 ? t ~/ 60 : t ~/ 86400);
          // Daily: Kraken's volume-weighted average. Minute: the close.
          values.add(double.parse((interval == 1 ? r[4] : r[5]) as String));
        }
        added += _merge(interval == 1 ? _minute : _daily, symbol, _Series.sorted(keys, values));
      }
      await _save(symbol);
    }
    _meta['last_download'] = DateTime.now().toUtc().toIso8601String();
    await _saveMeta();
    changes.value++;
    return added;
  }

  // Imported files ----------------------------------------------------------

  /// Imports a Kraken OHLCVT ZIP or a single PAIR_1.csv / PAIR_1440.csv file.
  /// Returns a short summary of what was added.
  Future<String> importFile(String path) async {
    await load();
    final name = path.split(RegExp(r'[\\/]')).last;
    final parts = <String>[];
    if (name.toLowerCase().endsWith('.zip')) {
      final tmp = await getTemporaryDirectory();
      final wanted = <String, (String, int)>{}; // entry file name → (symbol, interval)
      for (final MapEntry(key: symbol, value: pair) in pairs.entries) {
        wanted['${pair}_1440.csv'] = (symbol, 1440);
        if (minuteFromZip.contains(symbol)) wanted['${pair}_1.csv'] = (symbol, 1);
      }
      // Kraken has used both short (XMRUSD) and long (XXMRZUSD) pair names.
      for (final MapEntry(key: symbol, value: pair) in legacyPairs.entries) {
        wanted['${pair}_1440.csv'] = (symbol, 1440);
        if (minuteFromZip.contains(symbol)) wanted['${pair}_1.csv'] = (symbol, 1);
      }
      final tmpPath = tmp.path;
      final found = await Isolate.run(() => _extractWanted(path, wanted, tmpPath));
      for (final (out, symbol, interval) in found) {
        parts.add(await _importCsv(out, symbol, interval));
        File(out).deleteSync();
      }
      if (parts.isEmpty) throw const FormatException('No Kraken USD price files for the supported assets in that ZIP.');
    } else {
      final m = RegExp(r'^([A-Z0-9]+)_(\d+)\.csv$', caseSensitive: false).firstMatch(name);
      final symbol = m == null ? null : pairs.entries.where((e) => e.value == m.group(1)!.toUpperCase()).map((e) => e.key).firstOrNull;
      final interval = m == null ? null : int.parse(m.group(2)!);
      if (symbol == null || (interval != 1 && interval != 1440)) {
        throw FormatException('Choose Kraken\'s ZIP or a file named like XMRUSD_1.csv (1-minute) or XMRUSD_1440.csv (daily). '
            '"$name" isn\'t one of the supported pairs: ${pairs.values.join(', ')}.');
      }
      parts.add(await _importCsv(path, symbol, interval!));
    }
    _meta['last_import'] = name;
    await _saveMeta();
    changes.value++;
    return parts.join('\n');
  }

  Future<String> _importCsv(String path, String symbol, int interval) async {
    final series = await Isolate.run(() => _parseOhlcvt(path, interval));
    final added = _merge(interval == 1 ? _minute : _daily, symbol, series);
    if (interval == 1 && series.length > 0) {
      // How far the imported files reach, so the next quarterly file is known.
      final prev = (_meta['file_through_$symbol'] as int?) ?? 0;
      if (series.keys.last > prev) _meta['file_through_$symbol'] = series.keys.last;
    }
    await _save(symbol);
    return '$symbol ${interval == 1 ? '1-minute' : 'daily'}: ${series.length} candles read, $added new';
  }

  int _merge(Map<String, _Series> into, String symbol, _Series add) {
    final old = into[symbol];
    if (old == null) {
      into[symbol] = add;
      return add.length;
    }
    final merged = _Series.merge(old, add);
    into[symbol] = merged;
    return merged.length - old.length;
  }
}

/// Kraken OHLCVT lines: timestamp, open, high, low, close, volume, trades.
/// Daily files have no average price, so the daily value is (high + low + close) / 3.
_Series _parseOhlcvt(String path, int interval) {
  final keys = <int>[];
  final values = <double>[];
  for (final line in File(path).readAsLinesSync()) {
    final c = line.split(',');
    if (c.length < 5) continue;
    final t = int.tryParse(c[0].trim());
    final close = double.tryParse(c[4].trim());
    if (t == null || close == null) continue;
    if (interval == 1) {
      keys.add(t ~/ 60);
      values.add(close);
    } else {
      final high = double.tryParse(c[2].trim()) ?? close;
      final low = double.tryParse(c[3].trim()) ?? close;
      keys.add(t ~/ 86400);
      values.add((high + low + close) / 3);
    }
  }
  return _Series.sorted(keys, values);
}

/// Sorted (key, price) pairs: minute or day numbers since 1970.
class _Series {
  _Series(this.keys, this.values);
  final Int32List keys;
  final Float64List values;

  int get length => keys.length;

  factory _Series.sorted(List<int> k, List<double> v) {
    final idx = List.generate(k.length, (i) => i)..sort((a, b) => k[a].compareTo(k[b]));
    final keys = <int>[];
    final values = <double>[];
    for (final i in idx) {
      if (keys.isNotEmpty && keys.last == k[i]) {
        values[values.length - 1] = v[i];
      } else {
        keys.add(k[i]);
        values.add(v[i]);
      }
    }
    return _Series(Int32List.fromList(keys), Float64List.fromList(values));
  }

  /// Both sorted; [b] wins where both have a key.
  factory _Series.merge(_Series a, _Series b) {
    final keys = <int>[];
    final values = <double>[];
    var i = 0, j = 0;
    while (i < a.length || j < b.length) {
      if (j >= b.length || (i < a.length && a.keys[i] < b.keys[j])) {
        keys.add(a.keys[i]);
        values.add(a.values[i++]);
      } else {
        if (i < a.length && a.keys[i] == b.keys[j]) i++;
        keys.add(b.keys[j]);
        values.add(b.values[j++]);
      }
    }
    return _Series(Int32List.fromList(keys), Float64List.fromList(values));
  }

  factory _Series.fromBytes(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final n = data.getInt32(0, Endian.little);
    final keys = Int32List(n);
    final values = Float64List(n);
    for (var i = 0; i < n; i++) {
      keys[i] = data.getInt32(4 + i * 12, Endian.little);
      values[i] = data.getFloat64(8 + i * 12, Endian.little);
    }
    return _Series(keys, values);
  }

  Uint8List toBytes() {
    final data = ByteData(4 + length * 12)..setInt32(0, length, Endian.little);
    for (var i = 0; i < length; i++) {
      data
        ..setInt32(4 + i * 12, keys[i], Endian.little)
        ..setFloat64(8 + i * 12, values[i], Endian.little);
    }
    return data.buffer.asUint8List();
  }

  /// Index of the first key >= [k].
  int _lower(int k) {
    var lo = 0, hi = length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (keys[mid] < k) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  double? at(int k) {
    final i = _lower(k);
    return i < length && keys[i] == k ? values[i] : null;
  }

  (int, double)? before(int k) {
    final i = _lower(k) - 1;
    return i >= 0 ? (keys[i], values[i]) : null;
  }

  (int, double)? after(int k) {
    var i = _lower(k);
    if (i < length && keys[i] == k) i++;
    return i < length ? (keys[i], values[i]) : null;
  }

  Iterable<(int, double)> range(int from, int to) sync* {
    for (var i = _lower(from); i < length && keys[i] <= to; i++) {
      yield (keys[i], values[i]);
    }
  }
}

/// Extracts the wanted entries of a (possibly very large) Kraken ZIP into
/// [tmpDir], off the main thread. Returns (file, symbol, interval) for each.
List<(String, String, int)> _extractWanted(String zip, Map<String, (String, int)> wanted, String tmpDir) {
  final out = <(String, String, int)>[];
  final input = InputFileStream(zip);
  try {
    final archive = ZipDecoder().decodeStream(input);
    for (final f in archive.files) {
      final base = f.name.split(RegExp(r'[\\/]')).last;
      final hit = wanted[base];
      if (hit == null || !f.isFile) continue;
      final path = '$tmpDir${Platform.pathSeparator}shaman_$base';
      final os = OutputFileStream(path);
      f.writeContent(os);
      os.closeSync();
      out.add((path, hit.$1, hit.$2));
    }
  } finally {
    input.closeSync();
  }
  return out;
}
