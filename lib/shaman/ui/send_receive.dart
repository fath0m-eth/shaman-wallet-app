import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/monero/monero.dart';
import 'package:cake_wallet/shaman/ledger_recorder.dart';
import 'package:cake_wallet/shaman/ledger_snapshot.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/dashboard/fiat_conversion_store.dart';
import 'package:cake_wallet/view_model/send/send_view_model.dart';
import 'package:cake_wallet/view_model/send/send_view_model_state.dart';
import 'package:cw_core/transaction_priority.dart';
import 'package:cw_core/unspent_coin_type.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart' as qr;

// Shared form pieces --------------------------------------------------------

InputDecoration sInput(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: sMono(13, weight: FontWeight.w400, color: SC.muted),
      filled: true,
      fillColor: SC.bg,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: SC.borderStrong)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: SC.green)),
    );

Widget sLabel(String text) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text, style: sBody(12.5, color: SC.textSoft)));

Widget sHelp(String text, {Color color = SC.muted}) =>
    Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, style: sBody(11.5, color: color)));

/// Card with a green border and a title + close button, as in WalletDetail.dc.html.
class SPanel extends StatelessWidget {
  const SPanel({super.key, required this.title, required this.onClose, required this.child});
  final String title;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) => SCard(
        borderColor: SC.green.withValues(alpha: 0.45),
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(title, style: sMono(18)),
            const Spacer(),
            IconButton(
              onPressed: onClose,
              tooltip: 'Close',
              icon: const Icon(Icons.close, size: 18, color: SC.textSoft),
              style: IconButton.styleFrom(side: const BorderSide(color: SC.borderStrong), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            ),
          ]),
          const SizedBox(height: 16),
          child,
        ]),
      );
}

String shortAddress(String a) => a.length <= 18 ? a : '${a.substring(0, 8)}…${a.substring(a.length - 6)}';

double? usdPriceOf(AppStore appStore, FiatConversionStore prices) {
  if (appStore.settingsStore.fiatCurrency != FiatCurrency.usd) return null;
  final w = appStore.wallet;
  return w == null ? null : prices.prices[w.currency];
}

/// FIFO estimate of what selling [qty] coins from this wallet's open lots
/// would cost and how long they were held. Null cost when the lots don't
/// cover [qty] (basis unknown until Needs review is answered).
({double? cost, bool longTerm}) fifoEstimate(LedgerSnapshot snap, String walletKey, String symbol, double qty) {
  final lots = ((snap.report?.raw['lots'] as List?) ?? const [])
      .cast<Map<String, dynamic>>()
      .where((l) => l['wallet'] == walletKey && (l['asset'] as Map<String, dynamic>)['symbol'] == symbol)
      .map((l) {
    final a = l['acquired'];
    final date = DateTime.tryParse(a is Map ? '${a['date']}' : '$a');
    return (qty: double.tryParse('${l['qty']}') ?? 0, cost: double.tryParse('${l['cost']}') ?? 0, at: date);
  }).toList()
    ..sort((x, y) => (x.at ?? DateTime(1970)).compareTo(y.at ?? DateTime(1970)));

  var left = qty, cost = 0.0, allLong = true;
  final now = DateTime.now();
  for (final l in lots) {
    if (left <= 0) break;
    if (l.qty <= 0) continue;
    final take = left < l.qty ? left : l.qty;
    cost += l.cost * take / l.qty;
    left -= take;
    final at = l.at;
    if (at == null || !DateTime(at.year + 1, at.month, at.day).isBefore(now)) allLong = false;
  }
  return (cost: left > 1e-12 ? null : cost, longTerm: allLong && qty > 0);
}

// Send ----------------------------------------------------------------------

enum _Step { form, review, sending, sent }

/// Send panel from WalletDetail.dc.html. Cake Wallet's SendViewModel builds,
/// signs and broadcasts the transaction; this panel adds the tax preview and
/// the private memo, and writes both to the ledger when the transaction goes out.
class SendPanel extends StatefulWidget {
  const SendPanel({super.key, required this.snap, required this.onClose});
  final LedgerSnapshot snap;
  final VoidCallback onClose;

  @override
  State<SendPanel> createState() => _SendPanelState();
}

class _SendPanelState extends State<SendPanel> {
  final appStore = getIt<AppStore>();
  final prices = getIt<FiatConversionStore>();
  final store = getIt<ShamanLedgerStore>();
  late final vm = getIt.get<SendViewModel>(param1: UnspentCoinType.any);

  final amount = TextEditingController();
  final address = TextEditingController();
  final memo = TextEditingController();
  bool sendAll = false;
  TxClass? treatment = TxClass.spend;
  _Step step = _Step.form;
  String? error;
  String? sentId;

  @override
  void initState() {
    super.initState();
    amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    if (step == _Step.review) vm.dismissTransaction();
    amount.dispose();
    address.dispose();
    memo.dispose();
    super.dispose();
  }

  String get symbol => vm.wallet.currency.title;

  double get available => double.tryParse(vm.balance.replaceAll(',', '')) ?? 0;

  double get qty => sendAll ? available : (double.tryParse(amount.text.trim()) ?? 0);

  List<TransactionPriority> get priorities =>
      vm.wallet.type == WalletType.monero ? monero!.getTransactionPriorities() : const [];

  @override
  Widget build(BuildContext context) => SPanel(
        title: switch (step) { _Step.form => 'Send', _Step.review => 'Review and send', _Step.sending => 'Sending…', _Step.sent => 'Sent' },
        onClose: step == _Step.sending ? () {} : widget.onClose,
        child: switch (step) {
          _Step.form => _form(),
          _Step.review || _Step.sending => _review(),
          _Step.sent => _sent(),
        },
      );

  Widget _form() {
    final pri = priorities;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 16, runSpacing: 16, children: [
        SizedBox(
          width: 360,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            sLabel('Asset'),
            InputDecorator(
              decoration: sInput(''),
              child: Text('$symbol on ${walletTypeToString(vm.wallet.type)} · ${vm.balance} $symbol', style: sBody(13.5, weight: FontWeight.w600)),
            ),
          ]),
        ),
        SizedBox(
          width: 360,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            sLabel('Amount'),
            TextField(
              controller: amount,
              enabled: !sendAll,
              style: sMono(13.5, weight: FontWeight.w400),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: sInput(sendAll ? 'Everything, minus the network fee' : '0.0').copyWith(
                suffixIcon: TextButton(
                  onPressed: () => setState(() {
                    sendAll = !sendAll;
                    if (sendAll) amount.clear();
                  }),
                  child: Text(sendAll ? 'Enter amount' : 'Send all', style: sBody(12, weight: FontWeight.w700, color: SC.green)),
                ),
              ),
            ),
            sHelp('Available: ${vm.balance} $symbol'),
          ]),
        ),
      ]),
      const SizedBox(height: 18),
      sLabel('To address'),
      TextField(
        controller: address,
        style: sMono(13, weight: FontWeight.w400),
        decoration: sInput(vm.wallet.type == WalletType.monero ? '4…/8… Monero address' : 'Address'),
      ),
      sHelp('Sending to another of your wallets in Shaman is matched as a self-transfer (not taxable) once both have synced.'),
      if (pri.isNotEmpty) ...[
        const SizedBox(height: 18),
        sLabel('Speed'),
        SizedBox(
          width: 360,
          child: DropdownButtonFormField<TransactionPriority>(
            initialValue: pri.contains(vm.feesViewModel.transactionPriority) ? vm.feesViewModel.transactionPriority : pri.first,
            dropdownColor: SC.card,
            style: sBody(13.5, weight: FontWeight.w600),
            decoration: sInput(''),
            items: [for (final p in pri) DropdownMenuItem(value: p, child: Text(p.toString()))],
            onChanged: (p) {
              if (p != null) vm.feesViewModel.setTransactionPriority(p);
            },
          ),
        ),
      ],
      const SizedBox(height: 18),
      sLabel('Memo (optional)'),
      TextField(controller: memo, style: sMono(13, weight: FontWeight.w400), decoration: sInput('e.g. Rent split with Sam')),
      sHelp('Private note for your records. Shows in Transactions. Saved on this device only, never written to the blockchain.'),
      const SizedBox(height: 18),
      _taxBox(fee: null),
      if (error != null) sHelp(error!, color: SC.red),
      const SizedBox(height: 18),
      Row(children: [
        SButton('Cancel', onPressed: widget.onClose),
        const Spacer(),
        SButton('Review', primary: true, onPressed: _toReview),
      ]),
    ]);
  }

  Widget _taxBox({required String? fee}) {
    final price = usdPriceOf(appStore, prices);
    final walletKey = ledgerWalletKey(vm.wallet);
    final est = fifoEstimate(widget.snap, walletKey, symbol, qty);
    final proceeds = price == null || qty <= 0 ? null : qty * price;
    final gain = proceeds == null || est.cost == null ? null : proceeds - est.cost!;
    final taxable = treatment != null;

    String treatmentText() => switch (treatment) {
          TxClass.spend => 'Payment · ${est.longTerm ? 'long-term · box L' : 'short-term · box I'}',
          TxClass.sell => 'Sale · ${est.longTerm ? 'long-term · box L' : 'short-term · box I'}',
          _ => 'Decide later · goes to Needs review',
        };

    Widget kv(String k, String v, {Color color = SC.text}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(k, style: sBody(13, color: SC.textSoft))),
            Text(v, style: sMono(13, color: color)),
          ]),
        );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.receipt_long_outlined, size: 16, color: SC.green),
          const SizedBox(width: 8),
          Text('How this will be recorded for taxes', style: sBody(13.5, weight: FontWeight.w700, color: SC.green)),
        ]),
        const SizedBox(height: 12),
        if (step == _Step.form)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (c, label) in [(TxClass.spend, 'Paying for something'), (TxClass.sell, 'Sold for dollars'), (null, 'Decide later')])
              ChoiceChip(
                label: Text(label),
                selected: treatment == c,
                onSelected: (_) => setState(() => treatment = c),
                labelStyle: sBody(12.5, weight: FontWeight.w600, color: treatment == c ? SC.onGreen : SC.text),
                selectedColor: SC.green,
                backgroundColor: SC.tile,
                showCheckmark: false,
                side: const BorderSide(color: SC.borderStrong),
              ),
          ]),
        const SizedBox(height: 8),
        kv('Treatment', treatmentText(), color: taxable ? SC.cyan : SC.amber),
        if (taxable) ...[
          kv('Proceeds (estimate)', proceeds == null ? (price == null ? 'Needs a USD price' : '—') : usd('$proceeds')),
          kv('Cost basis (FIFO)', qty <= 0 ? '—' : (est.cost == null ? 'Unknown · answer Needs review first' : usd('${est.cost}')),
              color: est.cost == null && qty > 0 ? SC.amber : SC.text),
          kv('Gain / loss (estimate)', gain == null ? '—' : usd('$gain', signed: true), color: gain == null ? SC.muted : gainColor('$gain')),
        ],
        const Divider(height: 20, color: SC.border),
        Text(fee == null ? 'Network fee: shown on the next step.' : 'Network fee: $fee. Shaman takes no fee.',
            style: sBody(12, color: SC.muted)),
        if (taxable && price != null)
          sHelp('Proceeds use today\'s market price as the sale price. You can change it later in Transactions.'),
      ]),
    );
  }

  Future<void> _toReview() async {
    final to = address.text.trim();
    setState(() => error = null);
    if (!sendAll && qty <= 0) return setState(() => error = 'Enter an amount.');
    if (!sendAll && qty > available) return setState(() => error = 'That\'s more than the available $symbol.');
    if (to.isEmpty) return setState(() => error = 'Enter the address to send to.');
    if (!vm.addressValidator.isValid(to)) return setState(() => error = 'That doesn\'t look like a $symbol address.');

    final out = vm.outputs.first;
    out.address = to;
    out.extractedAddress = to;
    out.note = memo.text.trim();
    if (sendAll) {
      out.setSendAll(vm.balance);
    } else {
      out.sendAll = false;
      out.setCryptoAmount(amount.text.trim());
    }

    setState(() => step = _Step.sending);
    await vm.createTransaction();
    if (!mounted) return;
    final s = vm.state;
    if (s is FailureState || vm.pendingTransaction == null) {
      setState(() {
        step = _Step.form;
        error = s is FailureState ? s.error : 'Couldn\'t prepare the transaction.';
      });
      return;
    }
    setState(() => step = _Step.review);
  }

  Widget _review() {
    final p = vm.pendingTransaction;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 140, child: Text(k, style: sBody(13, color: SC.textSoft))),
            Expanded(child: SelectableText(v, style: sMono(13))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (p != null) ...[
        row('Amount', '${p.amountFormatted} $symbol'),
        row('To', address.text.trim()),
        row('Network fee', p.feeFormatted),
        row('Memo', memo.text.trim().isEmpty ? '—' : memo.text.trim()),
        const SizedBox(height: 12),
        _taxBox(fee: p.feeFormatted),
      ],
      if (error != null) sHelp(error!, color: SC.red),
      const SizedBox(height: 18),
      Row(children: [
        SButton('Back', onPressed: step == _Step.sending ? null : () {
          vm.dismissTransaction();
          setState(() => step = _Step.form);
        }),
        const Spacer(),
        SButton(step == _Step.sending ? 'Working…' : 'Send now', primary: true, onPressed: step == _Step.sending ? null : _commit),
      ]),
    ]);
  }

  Future<void> _commit() async {
    setState(() {
      step = _Step.sending;
      error = null;
    });
    try {
      await vm.commitTransaction(context);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
    if (!mounted) return;
    final s = vm.state;
    if (s is! TransactionCommitted) {
      setState(() {
        step = _Step.review;
        error ??= s is FailureState ? s.error : 'The transaction wasn\'t sent.';
      });
      return;
    }
    final p = vm.pendingTransaction!;
    sentId = p.id.replaceAll('"', '');
    await _record(sentId!, p.amount.toString(), p.fee.toString());
    if (mounted) setState(() => step = _Step.sent);
  }

  /// Writes the sent transaction to the ledger right away, with the chosen
  /// treatment, price and memo. Wallet sync later updates the same record.
  Future<void> _record(String txHash, String sentQty, String fee) async {
    final wallet = vm.wallet;
    if (!isLedgerSupported(wallet.type)) return;
    final walletKey = ledgerWalletKey(wallet);
    final price = usdPriceOf(appStore, prices);
    final key = WalletTxRecord.recordKey(walletKey, txHash, TxDirection.outgoing);
    final r = store.get(key) ??
        WalletTxRecord(
          eventId: await store.takeEventId(),
          walletKey: walletKey,
          walletName: wallet.name,
          asset: ledgerAssetFor(wallet.type)!,
          txHash: txHash,
          at: DateTime.now(),
          direction: TxDirection.outgoing,
          qty: sentQty,
          fee: fee,
          pending: true,
        );
    r.classification = treatment;
    r.memo = memo.text.trim();
    if (treatment != null && price != null) {
      r.usdPrice = price.toString();
      r.priceNote = 'Market price when sent from Shaman';
    }
    await store.put(r);
  }

  Widget _sent() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.check_circle, color: SC.green, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text('Sent. It shows as pending until the network confirms it.', style: sBody(14, weight: FontWeight.w600))),
        ]),
        const SizedBox(height: 12),
        Text('Transaction ID', style: sBody(12.5, color: SC.textSoft)),
        const SizedBox(height: 4),
        SelectableText(sentId ?? '', style: sMono(12.5, weight: FontWeight.w400)),
        const SizedBox(height: 8),
        Text(
            treatment == null
                ? 'Recorded in Transactions under Needs review.'
                : 'Recorded in Transactions${memo.text.trim().isEmpty ? '' : ' with your memo'}.',
            style: sBody(12.5, color: SC.muted)),
        const SizedBox(height: 18),
        Align(alignment: Alignment.centerRight, child: SButton('Done', primary: true, onPressed: widget.onClose)),
      ]);
}

// Receive -------------------------------------------------------------------

/// Receive panel: the wallet's current receive address with a QR code.
class ReceivePanel extends StatefulWidget {
  const ReceivePanel({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  State<ReceivePanel> createState() => _ReceivePanelState();
}

class _ReceivePanelState extends State<ReceivePanel> {
  final appStore = getIt<AppStore>();
  bool copied = false;

  @override
  Widget build(BuildContext context) {
    final wallet = appStore.wallet!;
    final addr = wallet.walletAddresses.address;
    final isSub = wallet.type == WalletType.monero && addr != wallet.walletAddresses.primaryAddress;
    return SPanel(
      title: 'Receive',
      onClose: widget.onClose,
      child: Wrap(spacing: 28, runSpacing: 20, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
          child: qr.QrImageView(data: addr, size: 200, backgroundColor: Colors.white, padding: EdgeInsets.zero),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Your ${wallet.currency.title} address${isSub ? ' (subaddress)' : ''}', style: sBody(12.5, color: SC.textSoft)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.borderStrong)),
              child: SelectableText(addr, style: sMono(13, weight: FontWeight.w400)),
            ),
            const SizedBox(height: 12),
            SButton(copied ? 'Copied' : 'Copy address', primary: true, onPressed: () async {
              await Clipboard.setData(ClipboardData(text: addr));
              if (mounted) setState(() => copied = true);
            }),
            const SizedBox(height: 14),
            Text(
                'Only send ${wallet.currency.title} on ${walletTypeToString(wallet.type)} to this address. '
                'Received coins show in Transactions, where you say what they were (a purchase, income or a move from your own wallet).',
                style: sBody(12.5, color: SC.muted)),
          ]),
        ),
      ]),
    );
  }
}
