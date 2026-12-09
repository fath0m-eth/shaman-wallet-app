/// Request and response types for the engine. Amounts are decimal strings
/// (never doubles) so cents are exact; timestamps are UTC.

class LedgerAsset {
  const LedgerAsset(this.symbol, this.network);
  final String symbol;
  final String network;

  Map<String, dynamic> toJson() => {'symbol': symbol, 'network': network};
  factory LedgerAsset.fromJson(Map<String, dynamic> j) => LedgerAsset(j['symbol'] as String, j['network'] as String);
}

/// Where a USD value came from, for the audit trail.
enum PriceSourceType { Execution, KrakenMinute, PropertyReceived, KrakenNearest, DailyAverage, UserEntered }

class LedgerValue {
  const LedgerValue(this.usd, this.source, {this.note});
  final String usd;
  final PriceSourceType source;
  final String? note;

  Map<String, dynamic> toJson() => {
        'usd': usd,
        'source': source == PriceSourceType.UserEntered ? {'type': source.name, 'note': note ?? ''} : {'type': source.name},
      };
}

class LedgerFee {
  const LedgerFee(this.asset, this.qty, this.usd);
  final LedgerAsset asset;
  final String qty;
  final String usd;

  Map<String, dynamic> toJson() => {'asset': asset.toJson(), 'qty': qty, 'usd': usd};
}

/// One stored ledger event. Use the named constructors; `kind` mirrors the
/// engine's `Kind` enum (engine/src/tax.rs).
class LedgerEvent {
  LedgerEvent._(this.id, this.at, this.kind);
  final int id;
  final DateTime at;
  final Map<String, dynamic> kind;

  Map<String, dynamic> toJson() => {'id': id, 'at': at.toUtc().toIso8601String(), 'kind': kind};

  factory LedgerEvent.buy(int id, DateTime at, {required String wallet, required LedgerAsset asset, required String qty, required String cost, String feeUsd = '0'}) =>
      LedgerEvent._(id, at, {'type': 'Buy', 'wallet': wallet, 'asset': asset.toJson(), 'qty': qty, 'cost': cost, 'fee_usd': feeUsd});

  factory LedgerEvent.income(int id, DateTime at, {required String wallet, required LedgerAsset asset, required String qty, LedgerValue? value, bool scheduleC = false}) =>
      LedgerEvent._(id, at, {
        'type': 'Income', 'wallet': wallet, 'asset': asset.toJson(), 'qty': qty, 'value': value?.toJson(),
        'line': scheduleC ? 'ScheduleC' : 'Schedule1Line8v',
      });

  factory LedgerEvent.sell(int id, DateTime at, {required String wallet, required LedgerAsset asset, required String qty, LedgerValue? proceeds, LedgerFee? fee}) =>
      LedgerEvent._(id, at, {'type': 'Sell', 'wallet': wallet, 'asset': asset.toJson(), 'qty': qty, 'proceeds': proceeds?.toJson(), 'fee': fee?.toJson()});

  factory LedgerEvent.swap(int id, DateTime at,
          {required String wallet, required LedgerAsset give, required String giveQty, required LedgerAsset get, required String getQty, LedgerValue? received, LedgerFee? fee}) =>
      LedgerEvent._(id, at, {
        'type': 'Swap', 'wallet': wallet, 'give': give.toJson(), 'give_qty': giveQty, 'get': get.toJson(), 'get_qty': getQty,
        'received': received?.toJson(), 'fee': fee?.toJson(),
      });

  factory LedgerEvent.spend(int id, DateTime at, {required String wallet, required LedgerAsset asset, required String qty, LedgerValue? value, String note = ''}) =>
      LedgerEvent._(id, at, {'type': 'Spend', 'wallet': wallet, 'asset': asset.toJson(), 'qty': qty, 'value': value?.toJson(), 'note': note});

  factory LedgerEvent.transfer(int id, DateTime at, {required String from, required String to, required LedgerAsset asset, required String qty, LedgerFee? fee}) =>
      LedgerEvent._(id, at, {'type': 'Transfer', 'from': from, 'to': to, 'asset': asset.toJson(), 'qty': qty, 'fee': fee?.toJson()});

  /// Any other engine event, passed as its JSON `kind` map.
  factory LedgerEvent.raw(int id, DateTime at, Map<String, dynamic> kind) => LedgerEvent._(id, at, kind);
}

/// Tax settings that change results. Values match the engine's enum names.
class LedgerConfig {
  const LedgerConfig({required this.timeZone, this.bridges = 'Position', this.pools = 'Position', this.perps = 'Capital', this.funding = 'Separate'});
  final String timeZone;
  final String bridges;
  final String pools;
  final String perps;
  final String funding;

  Map<String, dynamic> toJson() => {'time_zone': timeZone, 'bridges': bridges, 'pools': pools, 'perps': perps, 'funding': funding};
}

class Form8949Row {
  Form8949Row.fromJson(Map<String, dynamic> j)
      : event = j['event'] as int,
        wallet = j['wallet'] as String,
        description = j['description'] as String,
        acquired = (j['acquired'] as Map<String, dynamic>)['date'] as String? ?? 'VARIOUS',
        sold = j['sold'] as String,
        proceeds = j['proceeds'] as String,
        cost = j['cost'] as String,
        gain = j['gain'] as String,
        term = j['term'] as String,
        box = j['box'] as String,
        priceSource = (j['price_source'] as Map<String, dynamic>)['type'] as String,
        note = j['note'] as String;

  final int event;
  final String wallet, description, acquired, sold, proceeds, cost, gain, term, box, priceSource, note;
}

class ReviewItem {
  ReviewItem.fromJson(Map<String, dynamic> j)
      : event = j['event'] as int,
        date = j['date'] as String,
        reason = j['reason'] as String,
        note = j['note'] as String;

  final int event;
  final String date, reason, note;

  /// Everything except the collectible check locks the export.
  bool get blocksExport => reason != 'CollectibleCheck';
}

class LedgerReport {
  LedgerReport.fromJson(Map<String, dynamic> j)
      : year = j['year'] as int,
        engineVersion = j['version'] as String,
        rows = ((j['form_8949'] as Map<String, dynamic>)['rows'] as List?)?.map((e) => Form8949Row.fromJson(e as Map<String, dynamic>)).toList(),
        blocked = ((j['form_8949'] as Map<String, dynamic>)['blocked'] as List?)?.map((e) => ReviewItem.fromJson(e as Map<String, dynamic>)).toList(),
        needsReview = (j['needs_review'] as List).map((e) => ReviewItem.fromJson(e as Map<String, dynamic>)).toList(),
        scheduleD = Map<String, String>.from(j['schedule_d'] as Map),
        income = Map<String, String>.from(j['income'] as Map),
        raw = j;

  final int year;
  final String engineVersion;

  /// Form 8949 lines, or null while the export is locked.
  final List<Form8949Row>? rows;

  /// Items locking the export, or null when it's ready.
  final List<ReviewItem>? blocked;
  final List<ReviewItem> needsReview;
  final Map<String, String> scheduleD;
  final Map<String, String> income;

  /// The full response, including lots and perps.
  final Map<String, dynamic> raw;

  bool get exportReady => rows != null;
}

class LedgerException implements Exception {
  LedgerException(this.message);
  final String message;
  @override
  String toString() => 'LedgerException: $message';
}
