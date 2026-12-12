import 'package:cake_wallet/shaman/ledger_snapshot.dart';
import 'package:cake_wallet/shaman/prices/apply_prices.dart';
import 'package:cake_wallet/shaman/prices/kraken_prices.dart';
import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:flutter/material.dart';

/// "Enter a missing price" and transaction editing (design: MissingPrice.dc.html).
/// Says what a transaction was, its USD price and where the price came from,
/// and shows how it will be recorded before saving.
///
/// Not built yet from the design: valuing a swap by what was received (no swaps yet).
enum _Method { minute, nearest, daily, manual }

PriceSourceType _sourceType(_Method m) => switch (m) {
      _Method.minute => PriceSourceType.KrakenMinute,
      _Method.nearest => PriceSourceType.KrakenNearest,
      _Method.daily => PriceSourceType.DailyAverage,
      _Method.manual => PriceSourceType.UserEntered,
    };

class RecordEditorPage extends StatefulWidget {
  const RecordEditorPage({super.key, required this.record, required this.transfer, required this.snap, required this.onDone, this.onOtherPriced});
  final WalletTxRecord record;
  final bool transfer;
  final LedgerSnapshot snap;

  /// Called with the updated record, or null on cancel.
  final void Function(WalletTxRecord? updated) onDone;

  /// Saves another record priced with the same method.
  final void Function(WalletTxRecord other)? onOtherPriced;

  @override
  State<RecordEditorPage> createState() => _RecordEditorPageState();
}

class _RecordEditorPageState extends State<RecordEditorPage> {
  late TxClass? cls = widget.record.classification;
  late final price = TextEditingController(text: widget.record.usdPrice ?? '');
  late final cost = TextEditingController(text: widget.record.buyCost ?? '');
  late final memo = TextEditingController(text: widget.record.memo);
  late final note = TextEditingController(text: _splitNote(widget.record.priceNote).$2);
  late String source = _splitNote(widget.record.priceNote).$1;
  String? error;

  final k = KrakenPrices.instance;
  late _Method method = _initialMethod();
  bool applyToOthers = true;

  double? get _minute => k.minutePrice(r.asset.symbol, r.at);
  (({DateTime at, double price})?, ({DateTime at, double price})?) get _near => k.nearest(r.asset.symbol, r.at);
  ({DateTime at, double price})? get _nearestOne {
    final (b, a) = _near;
    if (b == null) return a;
    if (a == null) return b;
    return r.at.difference(b.at).abs() <= a.at.difference(r.at).abs() ? b : a;
  }

  double? get _daily => k.dailyAverage(r.asset.symbol, r.at);

  double? priceFor(_Method m) => switch (m) {
        _Method.minute => _minute,
        _Method.nearest => _nearestOne?.price,
        _Method.daily => _daily,
        _Method.manual => priceValue,
      };

  /// The price the chosen method gives.
  double? get chosenPrice => cls == TxClass.buy ? priceValue : priceFor(method);

  _Method _initialMethod() {
    final s = widget.record.priceSource;
    if (s == PriceSourceType.KrakenMinute && _minute != null) return _Method.minute;
    if (s == PriceSourceType.KrakenNearest && _nearestOne != null) return _Method.nearest;
    if (s == PriceSourceType.DailyAverage && _daily != null) return _Method.daily;
    if (widget.record.usdPrice != null) return _Method.manual;
    if (_minute != null) return _Method.minute;
    if (_nearestOne != null) return _Method.nearest;
    return _Method.manual;
  }

  /// Other transactions this year still missing a price that [method] can price.
  List<WalletTxRecord> get _others => method == _Method.nearest || method == _Method.daily
      ? widget.snap.records
          .where((o) => o.key != r.key && !o.pending && o.usdPrice == null && o.at.year == r.at.year)
          .where((o) => _priceOther(o) != null)
          .toList()
      : const [];

  double? _priceOther(WalletTxRecord o) {
    if (method == _Method.daily) return k.dailyAverage(o.asset.symbol, o.at);
    final (b, a) = k.nearest(o.asset.symbol, o.at);
    if (b == null) return a?.price;
    if (a == null) return b.price;
    return o.at.difference(b.at).abs() <= a.at.difference(o.at).abs() ? b.price : a.price;
  }

  String _time(DateTime at) {
    final l = at.toLocal();
    final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
    return '$h:${l.minute.toString().padLeft(2, '0')} ${l.hour < 12 ? 'am' : 'pm'}';
  }

  static const _sources = ['Swap or exchange receipt', 'Another exchange\'s price', 'Statement', 'Other'];
  static const _labels = {
    TxClass.buy: ('Bought with dollars', 'Withdrawn from an exchange where you paid USD. Sets the cost basis.'),
    TxClass.income: ('Income', 'Payment for work, a reward or an airdrop. Ordinary income at its value when received.'),
    TxClass.sell: ('Sold for dollars', 'For example, sent to an exchange and sold there. A capital gain or loss.'),
    TxClass.spend: ('Paid for something', 'Spent on goods or services. Counts as a sale at the coins\' value.'),
  };
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// Saved notes look like "Source: note"; older ones are just text.
  static (String, String) _splitNote(String? n) {
    if (n == null || n.isEmpty) return (_sources.first, '');
    for (final s in _sources) {
      if (n.startsWith('$s: ')) return (s, n.substring(s.length + 2));
      if (n == s) return (s, '');
    }
    return ('Other', n);
  }

  @override
  void initState() {
    super.initState();
    for (final c in [price, cost]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [price, cost, memo, note]) {
      c.dispose();
    }
    super.dispose();
  }

  WalletTxRecord get r => widget.record;
  bool get incoming => r.direction == TxDirection.incoming;
  double get qty => double.tryParse(r.qty) ?? 0;
  double? get priceValue => double.tryParse(price.text.trim().replaceAll(',', '').replaceAll(r'$', ''));
  bool get needsPrice => !widget.transfer && cls != null && cls != TxClass.buy && (r.usdPrice == null || r.usdPrice!.isEmpty);

  String _when(DateTime at) {
    final l = at.toLocal();
    final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
    return '${_months[l.month - 1]} ${l.day}, ${l.year} · $h:${l.minute.toString().padLeft(2, '0')} ${l.hour < 12 ? 'am' : 'pm'}';
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => widget.onDone(null),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.arrow_back, size: 15, color: SC.cyan),
            const SizedBox(width: 6),
            Text('Transactions · Needs review', style: sBody(13, weight: FontWeight.w600, color: SC.cyan)),
          ]),
        ),
        const SizedBox(height: 8),
        SPageHeader(needsPrice ? 'Enter a missing price' : 'Edit transaction', trailing: const [privacyPill]),
        _summary(),
        const SizedBox(height: 24),
        LayoutBuilder(builder: (context, c) {
          final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!widget.transfer) ...[_whatWasIt(), const SizedBox(height: 24)],
            _valueIt(),
            if (cls != TxClass.buy) ...[const SizedBox(height: 24), _pricesAround()],
          ]);
          final right = _recorded();
          return c.maxWidth >= 900
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 55, child: left),
                  const SizedBox(width: 24),
                  Expanded(flex: 45, child: right),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 24), right]);
        }),
      ]);

  Widget _summary() {
    final amber = needsPrice || cls == null;
    Widget fact(String k, String v) => Padding(
          padding: const EdgeInsets.only(left: 28),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: sBody(12.5, color: SC.textSoft)),
            const SizedBox(height: 4),
            Text(v, style: sMono(13.5, weight: FontWeight.w400)),
          ]),
        );
    return SCard(
      color: amber ? SC.amberCard : SC.card,
      borderColor: amber ? SC.amberBorder : SC.border,
      child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 14, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${incoming ? 'Received' : 'Sent'} ${r.qty} ${r.asset.symbol}', style: sBody(17, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('${_when(r.at)} · ${r.walletName}${r.fee == '0' ? '' : ' · network fee ${r.fee} ${r.asset.symbol}'}', style: sBody(13, color: SC.textSoft)),
          if (widget.transfer)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('A move between two of your wallets: not a sale.', style: sBody(13, color: SC.green)))
          else if (cls == null)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('Shaman can\'t tell what this was. Choose below.', style: sBody(13, color: SC.amber)))
          else if (needsPrice)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('No USD price for this ${r.asset.symbol} yet, so it can\'t be valued.', style: sBody(13, color: SC.amber)),
            ),
        ]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          fact(incoming ? 'Received' : 'Sent', '${r.qty} ${r.asset.symbol}'),
          fact('Transaction', shortAddress(r.txHash)),
        ]),
      ]),
    );
  }

  Widget _choice({required bool on, required String title, required String body, String? trailing, VoidCallback? onTap, bool enabled = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: SC.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: on ? SC.green : SC.border, width: on ? 1.5 : 1),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: !enabled ? SC.border : (on ? SC.green : SC.muted)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: sBody(14, weight: FontWeight.w600, color: enabled ? SC.text : SC.muted)),
                  const SizedBox(height: 3),
                  Text(body, style: sBody(12.5, color: SC.textSoft)),
                ]),
              ),
              if (trailing != null) Text(trailing, style: sMono(13.5, color: enabled ? SC.text : SC.muted)),
            ]),
          ),
        ),
      );

  Widget _whatWasIt() => SCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('What was this?', style: sMono(18)),
          const SizedBox(height: 14),
          for (final c in incoming ? incomingClasses : outgoingClasses)
            _choice(on: cls == c, title: _labels[c]!.$1, body: _labels[c]!.$2, onTap: () => setState(() => cls = c)),
        ]),
      );

  Widget _valueIt() => SCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(cls == TxClass.buy ? 'What you paid' : 'How to value it', style: sMono(18)),
          const SizedBox(height: 14),
          if (cls == TxClass.buy) ...[
            sLabel('Total paid in USD, including fees'),
            TextField(controller: cost, style: sMono(14, weight: FontWeight.w400), decoration: sInput('e.g. 1250.00')),
            sHelp('From the exchange\'s receipt or statement. This is the coins\' cost basis.'),
            const SizedBox(height: 16),
          ] else ...[
            if (_minute != null)
              _choice(
                on: method == _Method.minute,
                title: 'Kraken price that minute',
                body: 'Close of Kraken\'s ${r.asset.symbol}/USD 1-minute candle at ${_time(r.at)}.',
                trailing: usd('$_minute'),
                onTap: () => setState(() => method = _Method.minute),
              ),
            _choice(
              on: method == _Method.nearest,
              enabled: _nearestOne != null,
              title: 'Nearest Kraken ${r.asset.symbol} price',
              body: _nearestOne == null
                  ? 'No Kraken trade within 2 hours in the price history on this computer.'
                  : 'From the closest minutes with a trade: ${[_near.$1, _near.$2].whereType<({DateTime at, double price})>().map((e) => _time(e.at)).join(' and ')}.',
              trailing: _nearestOne == null ? null : usd('${_nearestOne!.price}'),
              onTap: () => setState(() => method = _Method.nearest),
            ),
            _choice(
              on: method == _Method.daily,
              enabled: _daily != null,
              title: 'Daily average',
              body: _daily == null ? 'No Kraken prices for that day on this computer yet.' : 'Kraken\'s average ${r.asset.symbol}/USD price for that day (UTC).',
              trailing: _daily == null ? null : usd('$_daily'),
              onTap: () => setState(() => method = _Method.daily),
            ),
            _choice(
              on: method == _Method.manual,
              title: 'Enter it myself',
              body: 'Type a price and say where it comes from. Saved with your note for the audit trail.',
              trailing: priceValue == null ? null : usd('$priceValue'),
              onTap: () => setState(() => method = _Method.manual),
            ),
            const SizedBox(height: 6),
          ],
          if (cls == TxClass.buy || method == _Method.manual) ...[
          sLabel(cls == TxClass.buy ? 'USD price per ${r.asset.symbol} (optional)' : 'USD price per ${r.asset.symbol} at ${_when(r.at)}'),
          TextField(controller: price, style: sMono(14, weight: FontWeight.w400), decoration: sInput('e.g. 154.20')),
          if (_offWarning != null) sHelp(_offWarning!, color: SC.amber),
          const SizedBox(height: 14),
          Wrap(spacing: 16, runSpacing: 14, children: [
            SizedBox(
              width: 260,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                sLabel('Where the price comes from'),
                DropdownButtonFormField<String>(
                  initialValue: source,
                  dropdownColor: SC.card,
                  style: sBody(13.5, weight: FontWeight.w600),
                  decoration: sInput(''),
                  items: [for (final s in _sources) DropdownMenuItem(value: s, child: Text(s))],
                  onChanged: (v) => setState(() => source = v ?? source),
                ),
              ]),
            ),
            SizedBox(
              width: 320,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                sLabel('Note (optional)'),
                TextField(controller: note, style: sBody(14), decoration: sInput('e.g. Trocador receipt #4821')),
              ]),
            ),
          ]),
          ],
          const SizedBox(height: 16),
          sLabel('Memo (optional)'),
          TextField(controller: memo, style: sBody(14), decoration: sInput('Private note. Saved on this device, never on-chain.')),
        ]),
      );

  /// Warning when a typed price is more than 5% from the nearby Kraken price (D-045).
  String? get _offWarning {
    final p = priceValue;
    final ref = _minute ?? _nearestOne?.price ?? _daily;
    if (p == null || ref == null || ref == 0 || cls == TxClass.buy) return null;
    final off = (p - ref) / ref * 100;
    if (off.abs() <= 5) return null;
    return '${off.abs().toStringAsFixed(1)}% ${off > 0 ? 'above' : 'below'} the nearby Kraken price (${usd('$ref')}). Check it, and say where it comes from.';
  }

  Widget _pricesAround() {
    final list = k.around(r.asset.symbol, r.at);
    final txMinute = DateTime.fromMillisecondsSinceEpoch(r.at.toUtc().millisecondsSinceEpoch ~/ 60000 * 60000, isUtc: true);
    final (b, a) = _near;
    final rows = <(DateTime, double?, String)>[
      for (final (t, v) in list) if (t.isBefore(txMinute)) (t, v, t == b?.at ? 'nearest trade' : ''),
      (txMinute, _minute, 'your transaction'),
      for (final (t, v) in list) if (t.isAfter(txMinute)) (t, v, t == a?.at ? 'nearest trade' : ''),
    ];
    final daily = _daily;
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 6, children: [
          Text('Prices around ${_time(r.at)}', style: sMono(18)),
          Text('Kraken ${r.asset.symbol}/USD, 1-minute candles', style: sBody(12.5, color: SC.muted)),
        ]),
        const SizedBox(height: 12),
        if (list.isEmpty && _minute == null)
          Text('No Kraken prices for this time on this computer. Recent prices download on their own; for older history, '
              'import Kraken\'s price file in Settings → Tax.', style: sBody(13, color: SC.textSoft))
        else
          for (final (t, v, label) in rows)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              decoration: BoxDecoration(
                color: label == 'your transaction' ? SC.amberCard : null,
                border: const Border(top: BorderSide(color: SC.border)),
              ),
              child: Row(children: [
                SizedBox(width: 90, child: Text(_time(t), style: sMono(13, weight: FontWeight.w400))),
                Expanded(child: Text(label, textAlign: TextAlign.center, style: sBody(12.5, color: SC.textSoft))),
                Text(v == null ? 'no trade' : usd('$v'), style: sMono(13, weight: FontWeight.w400, color: v == null ? SC.amber : SC.text)),
              ]),
            ),
        if (daily != null) ...[
          const SizedBox(height: 10),
          Text('Daily average (UTC day): ${usd('$daily')}', style: sBody(12.5, color: SC.textSoft)),
        ],
      ]),
    );
  }

  String get _sourceText => switch (method) {
        _ when cls == TxClass.buy => source,
        _Method.minute => 'Kraken ${r.asset.symbol}/USD 1-minute close, ${utcMinute(r.at)}',
        _Method.nearest => 'Kraken ${r.asset.symbol}/USD nearest trade, ${_nearestOne == null ? '' : utcMinute(_nearestOne!.at)}',
        _Method.daily => 'Kraken ${r.asset.symbol}/USD daily average, ${utcMinute(r.at).substring(0, 10)}',
        _Method.manual => source,
      };

  Widget _recorded() {
    final p = chosenPrice;
    final value = p == null ? null : qty * p;
    final est = fifoEstimate(widget.snap, r.walletKey, r.asset.symbol, qty);
    final paid = double.tryParse(cost.text.trim().replaceAll(',', '').replaceAll(r'$', ''));
    Widget kv(String k, String v, {Color color = SC.text}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [Expanded(child: Text(k, style: sBody(13.5, color: SC.textSoft))), Text(v, style: sMono(13.5, color: color))]),
        );
    final rows = <Widget>[];
    if (widget.transfer) {
      rows.addAll([
        kv('Treatment', 'Self-transfer · not taxable', color: SC.green),
        kv('Network fee value', p == null || r.fee == '0' ? '—' : usd('${(double.tryParse(r.fee) ?? 0) * p}')),
      ]);
    } else {
      switch (cls) {
        case null:
          rows.add(kv('Treatment', 'Choose what this was', color: SC.amber));
        case TxClass.buy:
          rows.addAll([
            kv('Treatment', 'Purchase · not taxable'),
            kv('Cost basis', paid == null ? 'Enter what you paid' : usd('$paid'), color: paid == null ? SC.amber : SC.text),
            kv('Per ${r.asset.symbol}', paid == null || qty == 0 ? '—' : usd('${paid / qty}')),
          ]);
        case TxClass.income:
          rows.addAll([
            kv('Treatment', 'Ordinary income', color: SC.purple),
            kv('${r.asset.symbol} price used', p == null ? 'Enter a price' : usd('$p'), color: p == null ? SC.amber : SC.text),
            kv('Income (${r.qty} ${r.asset.symbol})', value == null ? '—' : usd('$value')),
            kv('Reported on', 'Schedule 1, line 8v', color: SC.cyan),
            kv('New ${r.asset.symbol} lot basis', value == null ? '—' : usd('$value')),
          ]);
        case TxClass.sell || TxClass.spend:
          final gain = value == null || est.cost == null ? null : value - est.cost!;
          rows.addAll([
            kv('${r.asset.symbol} price used', p == null ? 'Enter a price' : usd('$p'), color: p == null ? SC.amber : SC.text),
            kv('Proceeds (${r.qty} ${r.asset.symbol})', value == null ? '—' : usd('$value')),
            kv('Cost basis (FIFO, estimate)', est.cost == null ? 'Unknown until earlier items are answered' : usd('${est.cost}'),
                color: est.cost == null ? SC.amber : SC.text),
            kv('Gain / loss', gain == null ? '—' : usd('$gain', signed: true), color: gain == null ? SC.muted : gainColor('$gain')),
            kv('Held', est.longTerm ? 'More than a year · long-term' : 'A year or less · short-term'),
            kv('Form 8949', est.longTerm ? 'Part II · box L' : 'Part I · box I', color: SC.cyan),
          ]);
      }
    }
    return SCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('How it will be recorded', style: sMono(18)),
        const SizedBox(height: 10),
        ...rows,
        const Divider(height: 24, color: SC.border),
        if (_others.isNotEmpty) ...[
          InkWell(
            onTap: () => setState(() => applyToOthers = !applyToOthers),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(applyToOthers ? Icons.check_box : Icons.check_box_outline_blank, size: 20, color: applyToOthers ? SC.green : SC.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Use this method for the ${_others.length} other ${_others.length == 1 ? 'transaction' : 'transactions'} missing a price in ${r.at.year}',
                    style: sBody(13.5)),
              ),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: SC.tile, borderRadius: BorderRadius.circular(10)),
          child: Text(
              'Saved with the transaction and shown in the audit CSV: price source = $_sourceText'
              '${(method == _Method.manual || cls == TxClass.buy) && note.text.trim().isNotEmpty ? ' (${note.text.trim()})' : ''}. '
              'The exact gain is worked out from all your lots when you save.',
              style: sBody(12.5, color: SC.textSoft)),
        ),
        if (error != null) sHelp(error!, color: SC.red),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: SizedBox(height: 48, child: SButton('Cancel', onPressed: () => widget.onDone(null)))),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: SizedBox(height: 48, child: SButton('Save', primary: true, onPressed: _save))),
        ]),
        const SizedBox(height: 12),
        Text('Draft figures from your local ledger. Not tax advice; have a tax professional review before filing.', style: sBody(11.5, color: SC.muted)),
      ]),
    );
  }

  void _save() {
    String? num(TextEditingController c, String label) {
      final t = c.text.trim().replaceAll(',', '').replaceAll(r'$', '');
      if (t.isEmpty) return null;
      if (!isDecimal(t) || t.startsWith('-')) throw FormatException('$label must be a number like 154.20');
      return decNormalize(t);
    }

    try {
      final manual = cls == TxClass.buy || method == _Method.manual;
      final n = note.text.trim();
      if (manual) {
        final p = num(price, 'Price');
        r
          ..usdPrice = p
          ..priceSource = null
          ..priceNote = p == null && n.isEmpty ? null : (n.isEmpty ? source : '$source: $n');
      } else {
        final p = chosenPrice;
        if (p == null) throw const FormatException('Choose a way to value it.');
        r
          ..usdPrice = decNormalize(p.toStringAsFixed(8))
          ..priceSource = _sourceType(method)
          ..priceNote = _sourceText;
        if (applyToOthers) {
          for (final o in _others) {
            final op = _priceOther(o)!;
            o
              ..usdPrice = decNormalize(op.toStringAsFixed(8))
              ..priceSource = _sourceType(method)
              ..priceNote = method == _Method.daily
                  ? 'Kraken ${o.asset.symbol}/USD daily average, ${utcMinute(o.at).substring(0, 10)}'
                  : 'Kraken ${o.asset.symbol}/USD nearest trade to ${utcMinute(o.at)}';
            widget.onOtherPriced?.call(o);
          }
        }
      }
      r
        ..classification = widget.transfer ? r.classification : cls
        ..buyCost = cls == TxClass.buy ? num(cost, 'Total paid') : r.buyCost
        ..memo = memo.text.trim();
      widget.onDone(r);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }
}
