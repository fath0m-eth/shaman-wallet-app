import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';

/// One read of the ledger: stored records, the events built from them and the
/// engine's report for [year]. Screens rebuild it whenever the store changes.
class LedgerSnapshot {
  LedgerSnapshot._(this.year, this.records, this.build, this.report, this.error);

  final int year;
  final List<WalletTxRecord> records; // newest first
  final LedgerBuild build;
  final LedgerReport? report;
  final String? error;

  static ShamanLedger? _engine;
  static String? _engineError;

  static LedgerSnapshot compute(ShamanLedgerStore store, int year) {
    if (_engine == null && _engineError == null) {
      try {
        _engine = ShamanLedger.open();
      } catch (e) {
        _engineError = 'The tax engine (shaman_ledger) could not be loaded: $e';
      }
    }
    final records = store.records.toList()..sort((a, b) => b.at.compareTo(a.at));
    final build = buildLedger(records);
    LedgerReport? report;
    var error = _engineError;
    if (_engine != null) {
      try {
        report = _engine!.report(config: store.config, events: build.events, year: year);
      } catch (e) {
        error = '$e';
      }
    }
    return LedgerSnapshot._(year, records, build, report, error);
  }

  Map<int, WalletTxRecord> get byEvent => {for (final r in records) r.eventId: r};

  List<ReviewItem> get engineReview => report?.needsReview.where((i) => i.blocksExport).toList() ?? const [];

  int get reviewCount => build.review.length + engineReview.length;

  bool get exportReady => report != null && reviewCount == 0;

  /// Records whose year is [year].
  Iterable<WalletTxRecord> get recordsThisYear => records.where((r) => r.at.year == year);

  /// Remaining quantity and cost basis per asset symbol, from the engine's open lots.
  Map<String, ({double qty, double cost})> get openLots {
    final out = <String, ({double qty, double cost})>{};
    final lots = (report?.raw['lots'] as List?) ?? const [];
    for (final l in lots.cast<Map<String, dynamic>>()) {
      final sym = (l['asset'] as Map<String, dynamic>)['symbol'] as String;
      final q = double.tryParse('${l['qty']}') ?? 0;
      final c = double.tryParse('${l['cost']}') ?? 0;
      final prev = out[sym] ?? (qty: 0.0, cost: 0.0);
      out[sym] = (qty: prev.qty + q, cost: prev.cost + c);
    }
    return out;
  }

  String get shortGain => report?.scheduleD['short_gain'] ?? '0';
  String get longGain => report?.scheduleD['long_gain'] ?? '0';
  String get realized => '${(double.tryParse(shortGain) ?? 0) + (double.tryParse(longGain) ?? 0)}';
  String get income8v => report?.income['schedule_1_line_8v'] ?? '0';
  String get incomeC => report?.income['schedule_c'] ?? '0';
  String get incomeTotal => '${(double.tryParse(income8v) ?? 0) + (double.tryParse(incomeC) ?? 0)}';
  int get taxableRows => report?.rows?.length ?? 0;
}

String appReasonText(AppReviewReason r) => switch (r) {
      AppReviewReason.Unclassified => 'What was this? Shaman can\'t tell whether it was a purchase, income or a payment.',
      AppReviewReason.MissingCost => 'Bought with dollars: enter what you paid.',
      AppReviewReason.MissingFeePrice => 'Moved between your wallets: enter the price to value the network fee.',
    };

String engineReasonText(String reason, String note) => switch (reason) {
      'MissingPrice' => 'No price for this transaction. Proceeds need a price.',
      'NotEnoughLots' => 'Spends more than this wallet holds on record. Classify earlier receipts first.',
      _ => '$reason${note.isEmpty ? '' : ': $note'}',
    };
