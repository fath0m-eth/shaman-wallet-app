/// Wallet transactions as the app records them, and how they become engine
/// events. Pure Dart: no Flutter and no engine library needed, so it is unit
/// tested on its own.
///
/// A wallet only knows that coins came in or went out. What that was for tax
/// (a purchase, income, a sale, a payment, a move between the user's own
/// wallets) is a classification the user confirms. Until then the transaction
/// sits in Needs review and locks the export (TAX_RULES.md, "Needs review by
/// default"). One exception is automatic: when the same transaction leaves one
/// of the user's wallets and arrives in another, it is a transfer.
import 'decimal.dart';
import 'models.dart';

enum TxDirection { incoming, outgoing }

/// What a received or sent transaction was. `null` on a record means not
/// classified yet.
enum TxClass {
  /// Received: coins bought with dollars elsewhere and withdrawn here. Needs the dollar cost.
  buy,

  /// Received: payment for work, airdrop or reward. Ordinary income at its value when received.
  income,

  /// Sent: sold for dollars (for example, sent to an exchange and sold there).
  sell,

  /// Sent: paid for goods or services.
  spend,
}

const incomingClasses = [TxClass.buy, TxClass.income];
const outgoingClasses = [TxClass.sell, TxClass.spend];

/// One transaction in one of the user's wallets, with what the user said about it.
class WalletTxRecord {
  WalletTxRecord({
    required this.eventId,
    required this.walletKey,
    required this.walletName,
    required this.asset,
    required this.txHash,
    required this.at,
    required this.direction,
    required this.qty,
    this.fee = '0',
    this.pending = false,
    this.classification,
    this.usdPrice,
    this.priceNote,
    this.priceSource,
    this.buyCost,
    this.memo = '',
  });

  /// Stable number the engine uses to refer to this transaction.
  final int eventId;

  /// Stable id for the wallet (survives renames). Also the engine's wallet id.
  final String walletKey;
  String walletName;
  final LedgerAsset asset;
  final String txHash;
  DateTime at;
  final TxDirection direction;

  /// Amount received or sent, excluding the network fee. Decimal string.
  String qty;

  /// Network fee paid by this wallet (sent transactions only). Decimal string.
  String fee;
  bool pending;

  TxClass? classification;

  /// USD per coin at the time of the transaction, entered by the user. Values
  /// income, sales, payments and fees.
  String? usdPrice;
  String? priceNote;

  /// Where [usdPrice] came from; null means entered by the user.
  PriceSourceType? priceSource;

  PriceSourceType get priceSourceType => priceSource ?? PriceSourceType.UserEntered;

  /// Total dollars paid, for [TxClass.buy].
  String? buyCost;

  /// Private note; never on-chain (D-023).
  String memo;

  String get key => recordKey(walletKey, txHash, direction);

  static String recordKey(String walletKey, String txHash, TxDirection d) => '$walletKey|$txHash|${d.name}';

  Map<String, dynamic> toJson() => {
        'event_id': eventId,
        'wallet_key': walletKey,
        'wallet_name': walletName,
        'asset': asset.toJson(),
        'tx_hash': txHash,
        'at': at.toUtc().toIso8601String(),
        'direction': direction.name,
        'qty': qty,
        'fee': fee,
        'pending': pending,
        'classification': classification?.name,
        'usd_price': usdPrice,
        'price_note': priceNote,
        'price_source': priceSource?.name,
        'buy_cost': buyCost,
        'memo': memo,
      };

  factory WalletTxRecord.fromJson(Map<String, dynamic> j) => WalletTxRecord(
        eventId: j['event_id'] as int,
        walletKey: j['wallet_key'] as String,
        walletName: j['wallet_name'] as String,
        asset: LedgerAsset.fromJson(j['asset'] as Map<String, dynamic>),
        txHash: j['tx_hash'] as String,
        at: DateTime.parse(j['at'] as String).toUtc(),
        direction: TxDirection.values.byName(j['direction'] as String),
        qty: j['qty'] as String,
        fee: j['fee'] as String? ?? '0',
        pending: j['pending'] as bool? ?? false,
        classification: j['classification'] == null ? null : TxClass.values.byName(j['classification'] as String),
        usdPrice: j['usd_price'] as String?,
        priceNote: j['price_note'] as String?,
        priceSource: j['price_source'] == null ? null : PriceSourceType.values.byName(j['price_source'] as String),
        buyCost: j['buy_cost'] as String?,
        memo: j['memo'] as String? ?? '',
      );
}

/// Why the app holds a transaction back from the engine. Each one locks the export.
enum AppReviewReason {
  /// Received or sent, but the user hasn't said what it was.
  Unclassified,

  /// A buy without its dollar cost.
  MissingCost,

  /// A transfer between the user's wallets without a coin price, so its network fee can't be valued.
  MissingFeePrice,
}

class AppReviewItem {
  AppReviewItem(this.record, this.reason);
  final WalletTxRecord record;
  final AppReviewReason reason;
}

class LedgerBuild {
  LedgerBuild(this.events, this.review, this.transfers);

  /// Events for the engine, in time order.
  final List<LedgerEvent> events;

  /// Transactions held back until the user acts. Non-empty means the export is locked.
  final List<AppReviewItem> review;

  /// Records recognized as moves between the user's own wallets.
  final Set<String> transfers;
}

/// Engine event ids: each record gets a block of [_idsPerRecord] so a
/// transaction that becomes two events (a payment and its network fee) keeps
/// stable, unique ids.
const _idsPerRecord = 4;

/// Turns the stored records into engine events plus the items the app itself
/// holds for review. Pending transactions are left out until confirmed.
LedgerBuild buildLedger(Iterable<WalletTxRecord> all) {
  final records = all.where((r) => !r.pending).toList()..sort((a, b) => a.at.compareTo(b.at));
  final events = <LedgerEvent>[];
  final review = <AppReviewItem>[];
  final transfers = <String>{};

  // Same transaction out of one wallet and into another: a transfer between own wallets.
  final incomingByTx = <String, List<WalletTxRecord>>{};
  for (final r in records.where((r) => r.direction == TxDirection.incoming)) {
    incomingByTx.putIfAbsent('${r.asset.network}|${r.txHash}', () => []).add(r);
  }
  final pairedIn = <String>{};
  for (final out in records.where((r) => r.direction == TxDirection.outgoing)) {
    final ins = (incomingByTx['${out.asset.network}|${out.txHash}'] ?? [])
        .where((i) => i.walletKey != out.walletKey && decCompare(i.qty, out.qty) == 0 && !pairedIn.contains(i.key))
        .toList();
    if (ins.isEmpty) continue;
    final inn = ins.first;
    pairedIn.add(inn.key);
    transfers..add(out.key)..add(inn.key);

    LedgerFee? fee;
    if (decCompare(out.fee, '0') > 0) {
      if (out.usdPrice == null) {
        review.add(AppReviewItem(out, AppReviewReason.MissingFeePrice));
        continue;
      }
      fee = LedgerFee(out.asset, out.fee, decMul(out.fee, out.usdPrice!));
    }
    events.add(LedgerEvent.transfer(out.eventId * _idsPerRecord, out.at,
        from: out.walletKey, to: inn.walletKey, asset: out.asset, qty: out.qty, fee: fee));
  }

  for (final r in records) {
    if (transfers.contains(r.key)) continue;
    final id = r.eventId * _idsPerRecord;
    final value = r.usdPrice == null ? null : LedgerValue(decMul(r.qty, r.usdPrice!), r.priceSourceType, note: r.priceNote ?? '');
    final hasFee = decCompare(r.fee, '0') > 0;
    final feeValue = r.usdPrice == null ? null : decMul(r.fee, r.usdPrice!);

    switch (r.classification) {
      case null:
        review.add(AppReviewItem(r, AppReviewReason.Unclassified));
      case TxClass.buy when r.direction == TxDirection.incoming:
        if (r.buyCost == null) {
          review.add(AppReviewItem(r, AppReviewReason.MissingCost));
        } else {
          events.add(LedgerEvent.buy(id, r.at, wallet: r.walletKey, asset: r.asset, qty: r.qty, cost: r.buyCost!));
        }
      case TxClass.income when r.direction == TxDirection.incoming:
        events.add(LedgerEvent.income(id, r.at, wallet: r.walletKey, asset: r.asset, qty: r.qty, value: value));
      case TxClass.sell when r.direction == TxDirection.outgoing:
        // Without a price the engine reports MissingPrice; the fee is added once the price is in.
        final fee = hasFee && feeValue != null ? LedgerFee(r.asset, r.fee, feeValue) : null;
        events.add(LedgerEvent.sell(id, r.at, wallet: r.walletKey, asset: r.asset, qty: r.qty, proceeds: value, fee: fee));
      case TxClass.spend when r.direction == TxDirection.outgoing:
        events.add(LedgerEvent.spend(id, r.at, wallet: r.walletKey, asset: r.asset, qty: r.qty, value: value, note: r.memo));
        if (hasFee) {
          events.add(LedgerEvent.spend(id + 1, r.at,
              wallet: r.walletKey, asset: r.asset, qty: r.fee,
              value: feeValue == null ? null : LedgerValue(feeValue, r.priceSourceType, note: r.priceNote ?? ''),
              note: 'Network fee'));
        }
      default:
        // A class that doesn't fit the direction (data from an older version): ask again.
        review.add(AppReviewItem(r, AppReviewReason.Unclassified));
    }
  }

  events.sort((a, b) {
    final c = a.at.compareTo(b.at);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  return LedgerBuild(events, review, transfers);
}

/// One entry from a wallet's transaction history. A wallet can list one
/// transaction several times (Monero lists it once per receiving subaddress or
/// account).
class WalletTxEntry {
  WalletTxEntry({required this.txHash, required this.direction, required this.qty, this.fee = '0', required this.at, this.pending = false});
  final String txHash;
  final TxDirection direction;
  final String qty;
  final String fee;
  final DateTime at;
  final bool pending;
}

/// What one transaction did to the wallet as a whole.
class WalletTxNet {
  WalletTxNet(this.txHash, this.direction, this.qty, this.fee, this.at, this.pending, {this.internalMove = false});
  final String txHash;
  final TxDirection direction;
  final String qty;
  final String fee;
  final DateTime at;
  final bool pending;

  /// Coins only moved between accounts of this same wallet; only the fee left it.
  final bool internalMove;
}

/// Combines a wallet's history entries into one net amount per transaction.
/// Coins moved between the wallet's own accounts cancel out, leaving the fee.
List<WalletTxNet> netWalletTransactions(Iterable<WalletTxEntry> entries) {
  final byHash = <String, List<WalletTxEntry>>{};
  for (final e in entries) {
    byHash.putIfAbsent(e.txHash, () => []).add(e);
  }
  final out = <WalletTxNet>[];
  byHash.forEach((hash, list) {
    var inQty = '0', outQty = '0', fee = '0';
    for (final e in list) {
      if (e.direction == TxDirection.incoming) {
        inQty = decAdd(inQty, e.qty);
      } else {
        outQty = decAdd(outQty, e.qty);
        if (decCompare(e.fee, fee) > 0) fee = decNormalize(e.fee); // the fee is listed on each entry of a transaction, paid once
      }
    }
    final at = list.map((e) => e.at.toUtc()).reduce((a, b) => a.isBefore(b) ? a : b);
    final pending = list.any((e) => e.pending);
    final net = decSub(outQty, inQty);
    final c = decCompare(net, '0');
    if (c > 0) {
      out.add(WalletTxNet(hash, TxDirection.outgoing, net, fee, at, pending));
    } else if (c < 0) {
      out.add(WalletTxNet(hash, TxDirection.incoming, decNormalize(decMul(net, '-1')), '0', at, pending));
    } else if (decCompare(fee, '0') > 0) {
      // Recorded as the fee leaving the wallet, so it can be classified like any small payment.
      out.add(WalletTxNet(hash, TxDirection.outgoing, fee, '0', at, pending, internalMove: true));
    }
  });
  return out;
}
