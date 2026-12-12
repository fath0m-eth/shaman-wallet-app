import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cake_wallet/shaman/prices/kraken_prices.dart';
import 'package:crypto/crypto.dart';
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Downloads Kraken's published OHLCVT history files (D-039): the full
/// history once (five parts of about 2 GB, every pair, so the download says
/// nothing about what you hold), then each new quarterly ZIP as Kraken
/// releases it. Through Tor when Tor is on. Parts resume after a stop and are
/// checked against Kraken's SHA-256 list. Only the price files Shaman uses are
/// kept; the ZIP is deleted after import.
class KrakenHistoryDownload {
  KrakenHistoryDownload._();
  static final instance = KrakenHistoryDownload._();

  static const _base = 'https://assets.kraken.com/marketing/institutions/';
  static const _fullParts = 5;

  /// Progress text and 0–1 fraction (null fraction: unknown). Null when idle.
  final status = ValueNotifier<({String text, double? fraction})?>(null);
  bool _cancel = false;
  bool get running => status.value != null;

  KrakenPrices get _prices => KrakenPrices.instance;

  /// When the full history was imported, or null.
  DateTime? get fullDone => _prices.meta['history_full_done'] == null ? null : DateTime.tryParse(_prices.meta['history_full_done'] as String);

  /// Quarterly files already imported, like "2026Q4".
  List<String> get quarters => ((_prices.meta['history_quarters'] as List?) ?? const []).cast<String>();

  void cancel() => _cancel = true;

  HttpClient _client(bool torOnly) {
    final tor = CakeTor.instance?.started ?? false;
    if (torOnly && !tor) throw StateError('Tor isn\'t running. Turn on Tor, or allow price data without Tor.');
    // ignore: deprecated_member_use
    return ProxyWrapper().getHttpClient(internal: true)..connectionTimeout = const Duration(seconds: 60);
  }

  Future<Directory> _work() async {
    final t = await getTemporaryDirectory();
    final d = Directory('${t.path}${Platform.pathSeparator}shaman_kraken_history');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  void _set(String text, [double? fraction]) => status.value = (text: text, fraction: fraction);

  /// Size of [url] in bytes, or null when it doesn't exist (yet).
  Future<int?> _size(HttpClient c, String url) async {
    final req = await c.headUrl(Uri.parse(url));
    final res = await req.close();
    await res.drain<void>();
    if (res.statusCode == 404 || res.statusCode == 403) return null;
    if (res.statusCode != 200) throw HttpException('Kraken answered ${res.statusCode} for ${Uri.parse(url).pathSegments.last}');
    return res.contentLength < 0 ? 0 : res.contentLength;
  }

  /// Downloads [url] to [file], resuming a partial download, reporting progress
  /// with [done] bytes already counted out of [total].
  Future<void> _fetch(HttpClient c, String url, File file, {required int done, required int total, required String label}) async {
    final part = File('${file.path}.download');
    var have = part.existsSync() ? part.lengthSync() : 0;
    final req = await c.getUrl(Uri.parse(url));
    if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
    final res = await req.close();
    if (res.statusCode == 200) {
      have = 0; // no resume: start over
    } else if (res.statusCode == 416) {
      await res.drain<void>();
      await part.rename(file.path); // already complete
      return;
    } else if (res.statusCode != 206) {
      await res.drain<void>();
      throw HttpException('Kraken answered ${res.statusCode} for ${Uri.parse(url).pathSegments.last}');
    }
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var got = have;
    var lastShown = 0;
    try {
      await for (final chunk in res) {
        if (_cancel) throw const _Cancelled();
        sink.add(chunk);
        got += chunk.length;
        if (got - lastShown > 4 << 20) {
          lastShown = got;
          _set('$label · ${_gb(done + got)} of ${_gb(total)}', total > 0 ? (done + got) / total : null);
        }
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    await part.rename(file.path);
  }

  static String _gb(int bytes) => '${(bytes / (1 << 30)).toStringAsFixed(2)} GB';

  Future<String> _sha256(File f) async => (await sha256.bind(f.openRead()).first).toString();

  /// Kraken's SHA-256 list: file name → hash. Empty when it can't be read.
  Future<Map<String, String>> _sums(HttpClient c) async {
    try {
      final req = await c.getUrl(Uri.parse('${_base}OHLCVT_Full_PARTS_SHA256SUMS.txt'));
      final res = await req.close();
      if (res.statusCode != 200) return {};
      final text = await res.transform(utf8.decoder).join();
      final out = <String, String>{};
      for (final line in const LineSplitter().convert(text)) {
        final m = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(\S+)\s*$').firstMatch(line.trim());
        if (m != null) out[m.group(2)!.split('/').last] = m.group(1)!.toLowerCase();
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  /// Downloads and imports Kraken's full price history. Returns a summary.
  Future<String> downloadFull({required bool torOnly}) async {
    if (running) throw StateError('A price history download is already running.');
    _cancel = false;
    _set('Connecting to Kraken…');
    final c = _client(torOnly);
    final dir = await _work();
    final joined = File('${dir.path}${Platform.pathSeparator}Kraken_OHLCVT_Full.zip');
    try {
      await _prices.load();
      final names = [for (var i = 0; i < _fullParts; i++) 'Kraken_OHLCVT_Full.zip.part${i.toString().padLeft(2, '0')}'];
      final sizes = <int>[];
      for (final n in names) {
        final s = await _size(c, '$_base$n');
        if (s == null) throw HttpException('Kraken\'s history file $n wasn\'t found. Kraken may have moved its files.');
        sizes.add(s);
      }
      final total = sizes.fold<int>(0, (a, b) => a + b);
      final sums = await _sums(c);

      var done = 0;
      for (var i = 0; i < names.length; i++) {
        final f = File('${dir.path}${Platform.pathSeparator}${names[i]}');
        final label = 'Downloading part ${i + 1} of ${names.length}';
        if (!f.existsSync() || f.lengthSync() != sizes[i]) {
          if (f.existsSync()) f.deleteSync();
          await _fetch(c, '$_base${names[i]}', f, done: done, total: total, label: label);
        }
        final want = sums[names[i]];
        if (want != null) {
          _set('Checking part ${i + 1} of ${names.length}', (done + sizes[i]) / total);
          if (await _sha256(f) != want) {
            f.deleteSync();
            throw StateError('Part ${i + 1} didn\'t match Kraken\'s checksum and was deleted. Try again.');
          }
        }
        done += sizes[i];
      }

      // Join the parts into one ZIP, deleting each part as it's added.
      _set('Joining the parts…');
      if (joined.existsSync()) joined.deleteSync();
      final sink = joined.openWrite();
      for (final n in names) {
        final f = File('${dir.path}${Platform.pathSeparator}$n');
        await sink.addStream(f.openRead());
        await sink.flush();
      }
      await sink.close();
      for (final n in names) {
        File('${dir.path}${Platform.pathSeparator}$n').deleteSync();
      }

      _set('Reading the Monero and daily price files. This can take a few minutes…');
      final summary = await _prices.importFile(joined.path);
      _prices.meta['history_full_done'] = DateTime.now().toUtc().toIso8601String();
      _prices.meta['last_import'] = 'Kraken full history (downloaded)';
      await _prices.saveMeta();
      return summary;
    } on _Cancelled {
      return 'Stopped. The parts downloaded so far are kept, so it picks up where it left off.';
    } finally {
      if (joined.existsSync()) joined.deleteSync();
      c.close(force: true);
      status.value = null;
    }
  }

  /// The quarter after the last imported price, like "2026Q4".
  String? _nextQuarter() {
    final through = _prices.meta['file_through_XMR'] as int?;
    if (through == null) return null;
    final end = DateTime.fromMillisecondsSinceEpoch(through * 60000, isUtc: true);
    final fromFiles = _quarterAfter(end);
    // A quarter without Monero trades doesn't move [end]; go past the last one imported.
    final fromList = quarters.isEmpty ? null : _next(quarters.last);
    return fromList != null && fromList.compareTo(fromFiles) > 0 ? fromList : fromFiles;
  }

  static String _next(String q) {
    final y = int.parse(q.substring(0, 4));
    final n = int.parse(q.substring(5));
    return n == 4 ? '${y + 1}Q1' : '${y}Q${n + 1}';
  }

  static String _quarterAfter(DateTime end) {
    var q = (end.month - 1) ~/ 3 + 1;
    var y = end.year;
    // A quarter is complete only once its last day has data; otherwise fetch it again.
    final lastMonth = q * 3;
    final quarterEnd = DateTime.utc(y, lastMonth + 1, 1).subtract(const Duration(days: 1));
    if (end.isBefore(quarterEnd)) return '${y}Q$q';
    q++;
    if (q == 5) {
      q = 1;
      y++;
    }
    return '${y}Q$q';
  }

  /// Downloads Kraken's next quarterly file if it's out, after the full history.
  /// Returns a summary, or null when there's nothing new.
  Future<String?> downloadNextQuarter({required bool torOnly}) async {
    if (running || fullDone == null) return null;
    await _prices.load();
    final q = _nextQuarter();
    if (q == null || quarters.contains(q)) return null;
    _cancel = false;
    final c = _client(torOnly);
    final dir = await _work();
    final name = 'Kraken_OHLCVT_$q.zip';
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    try {
      final size = await _size(c, '$_base$name');
      if (size == null) return null; // not released yet
      _set('Downloading Kraken prices for $q');
      await _fetch(c, '$_base$name', f, done: 0, total: size, label: 'Downloading Kraken prices for $q');
      _set('Reading the $q price files…');
      final summary = await _prices.importFile(f.path);
      _prices.meta['history_quarters'] = [...quarters, q];
      await _prices.saveMeta();
      return summary;
    } on _Cancelled {
      return null;
    } finally {
      if (f.existsSync()) f.deleteSync();
      c.close(force: true);
      status.value = null;
    }
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
