import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/fiat_api_mode.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/prices/kraken_history_download.dart';
import 'package:cake_wallet/shaman/prices/kraken_prices.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';

/// Gives every recorded transaction without a price the Kraken 1-minute close
/// for that minute, when the price history has one. Transactions in a minute
/// with no Kraken trade stay in Needs review (TAX_RULES: missing price).
/// Prices the user entered are never replaced.
Future<int> applyKrakenPrices(ShamanLedgerStore store) async {
  final k = KrakenPrices.instance;
  await k.load();
  var n = 0;
  for (final r in store.records.toList()) {
    if (r.usdPrice != null || r.pending) continue;
    final p = k.minutePrice(r.asset.symbol, r.at);
    if (p == null) continue;
    r
      ..usdPrice = decNormalize(p.toStringAsFixed(8))
      ..priceSource = PriceSourceType.KrakenMinute
      ..priceNote = 'Kraken ${r.asset.symbol}/USD 1-minute close, ${utcMinute(r.at)}';
    await store.put(r);
    n++;
  }
  return n;
}

String utcMinute(DateTime at) {
  final u = at.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.year}-${two(u.month)}-${two(u.day)} ${two(u.hour)}:${two(u.minute)} UTC';
}

/// Last background download problem, shown in Settings.
String? lastPriceError;

/// Downloads the live feed when price data is allowed and the last download
/// is more than [every] old, then prices what it can. Never throws.
Future<void> refreshPricesIfDue({Duration every = const Duration(hours: 6)}) async {
  try {
    final mode = getIt<SettingsStore>().fiatApiMode;
    if (mode == FiatApiMode.disabled) return;
    final k = KrakenPrices.instance;
    await k.load();
    final last = k.lastDownload;
    if (last != null && DateTime.now().toUtc().difference(last) < every) {
      await applyKrakenPrices(getIt<ShamanLedgerStore>());
      return;
    }
    final torOnly = mode == FiatApiMode.torOnly;
    await k.downloadLatest(torOnly: torOnly);
    lastPriceError = null;
    await applyKrakenPrices(getIt<ShamanLedgerStore>());
    // After the full history: fetch each quarterly file once Kraken releases it.
    await KrakenHistoryDownload.instance.downloadNextQuarter(torOnly: torOnly);
    await applyKrakenPrices(getIt<ShamanLedgerStore>());
  } catch (e) {
    lastPriceError = '$e';
  }
}
