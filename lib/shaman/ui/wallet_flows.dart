import 'dart:math';

import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/core/new_wallet_arguments.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/seed_type.dart';
import 'package:cake_wallet/monero/monero.dart';
import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/view_model/restore/restore_mode.dart';
import 'package:cake_wallet/view_model/wallet_new_vm.dart';
import 'package:cake_wallet/view_model/wallet_restore_view_model.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';

/// True while a create or add flow is on screen. Cake's authentication
/// reaction then doesn't jump to the dashboard when the wallet is made, so
/// the flow can show the recovery phrase and its check (see
/// on_authentication_state_change.dart).
bool shamanWalletFlowOpen = false;

mixin _HoldsFlowOpen<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    shamanWalletFlowOpen = true;
  }

  @override
  void dispose() {
    shamanWalletFlowOpen = false;
    super.dispose();
  }
}

/// Panel frame for the wallet flows: title, "Step n of 3", close.
class _FlowPanel extends StatelessWidget {
  const _FlowPanel({required this.title, required this.step, required this.onClose, required this.child});
  final String title;
  final int step;
  final VoidCallback? onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) => SCard(
        borderColor: SC.green.withValues(alpha: 0.45),
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(title, style: sMono(18)),
            const Spacer(),
            Text('Step $step of 3', style: sBody(12.5, color: SC.textSoft)),
            const SizedBox(width: 12),
            IconButton(
              onPressed: onClose,
              tooltip: 'Close',
              icon: const Icon(Icons.close, size: 18, color: SC.textSoft),
              style: IconButton.styleFrom(side: const BorderSide(color: SC.borderStrong), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            ),
          ]),
          const SizedBox(height: 18),
          child,
        ]),
      );
}

Widget _note(String text) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: SC.tile, borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: sBody(13, color: SC.textSoft).copyWith(height: 1.5)),
    );

/// Chain tile with a checkbox, as in the design. Only Monero can be picked so far.
Widget _chainTile(String name, String sub, {required bool on, required bool available}) => Container(
      width: 300,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? SC.green.withValues(alpha: 0.5) : SC.border)),
      child: Row(children: [
        Icon(on ? Icons.check_box : Icons.check_box_outline_blank, size: 20, color: on ? SC.green : SC.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: sBody(14, weight: FontWeight.w600, color: available ? SC.text : SC.muted)),
            Text(available ? sub : 'Coming later', style: sMono(11.5, weight: FontWeight.w400, color: SC.muted)),
          ]),
        ),
      ]),
    );

const _laterChains = [
  ('Bitcoin', '24-word phrase'),
  ('Ethereum and EVM', 'Base, Arbitrum · 24-word phrase'),
  ('Solana', '24-word phrase'),
  ('XRP Ledger', '24-word phrase'),
  ('Zcash', '24-word phrase'),
];

String? _validName(String name) {
  if (name.trim().isEmpty) return 'Give the wallet a name.';
  if (!RegExp(r'^[a-zA-Z0-9 _-]+$').hasMatch(name.trim())) return 'Use letters, numbers, spaces, - and _ only.';
  return null;
}

// Create new wallet ---------------------------------------------------------

/// Create new wallet (design: Wallets.dc.html, D-044). Step 1 makes the keys
/// (Cake Wallet's WalletNewVM, legacy 25-word Monero phrase), step 2 shows
/// the phrase, step 3 checks the paper copy.
class CreateWalletPanel extends StatefulWidget {
  const CreateWalletPanel({super.key, required this.onClose, required this.onOpenWallet});
  final VoidCallback onClose;
  final VoidCallback onOpenWallet;

  @override
  State<CreateWalletPanel> createState() => _CreateWalletPanelState();
}

class _CreateWalletPanelState extends State<CreateWalletPanel> with _HoldsFlowOpen {
  final name = TextEditingController();
  int step = 1;
  bool busy = false;
  bool show = false;
  bool written = false;
  bool done = false;
  String? error;
  List<String> words = const [];
  late List<int> checkIdx;
  final checks = List.generate(3, (_) => TextEditingController());

  @override
  void dispose() {
    name.dispose();
    for (final c in checks) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _close() async {
    if (step == 1 || done) return widget.onClose();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: SC.card,
        title: Text('Close without checking?', style: sMono(16)),
        content: Text('The wallet is already made. If you haven\'t written down the recovery phrase, '
            'you could lose the coins in it if this computer fails.', style: sBody(13.5, color: SC.textSoft)),
        actions: [
          SButton('Keep going', small: true, onPressed: () => Navigator.pop(c, false)),
          SButton('Close anyway', small: true, onPressed: () => Navigator.pop(c, true)),
        ],
      ),
    );
    if (ok == true) widget.onClose();
  }

  @override
  Widget build(BuildContext context) => _FlowPanel(
        title: 'Create new wallet',
        step: step,
        onClose: busy ? null : _close,
        child: switch (step) { 1 => _step1(), 2 => _step2(), _ => _step3() },
      );

  Widget _step1() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        sLabel('Wallet name'),
        SizedBox(width: 420, child: TextField(controller: name, style: sBody(14), decoration: sInput('e.g. Savings'))),
        const SizedBox(height: 18),
        sLabel('Chains in this wallet'),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _chainTile('Monero', '25-word Monero phrase', on: true, available: true),
          for (final (n, s) in _laterChains) _chainTile(n, s, on: false, available: false),
        ]),
        const SizedBox(height: 16),
        _note('Keys are made on this computer and stored encrypted on it. Nothing is sent anywhere. '
            'A new wallet has no past activity, so its ledger is complete from the start.'),
        if (error != null) sHelp(error!, color: SC.red),
        const SizedBox(height: 18),
        Row(children: [
          SButton('Cancel', onPressed: busy ? null : widget.onClose),
          const Spacer(),
          SButton(busy ? 'Making keys…' : 'Make keys', primary: true, onPressed: busy ? null : _make),
        ]),
      ]);

  Future<void> _make() async {
    final bad = _validName(name.text);
    if (bad != null) return setState(() => error = bad);
    setState(() {
      busy = true;
      error = null;
    });
    final vm = getIt.get<WalletNewVM>(param1: NewWalletArguments(type: WalletType.monero));
    if (await vm.nameExists(name.text.trim())) {
      return setState(() {
        busy = false;
        error = 'A wallet with that name is already on this computer.';
      });
    }
    vm.name = name.text.trim();
    await vm.create(options: ['English', MoneroSeedType.legacy]);
    if (!mounted) return;
    final s = vm.state;
    final seed = getIt<AppStore>().wallet?.seed ?? '';
    if (s is FailureState || seed.isEmpty) {
      return setState(() {
        busy = false;
        error = s is FailureState ? s.error : 'Couldn\'t make the wallet.';
      });
    }
    final rnd = Random.secure();
    final w = seed.split(' ');
    final idx = <int>{};
    while (idx.length < 3) {
      idx.add(rnd.nextInt(w.length));
    }
    setState(() {
      busy = false;
      words = w;
      checkIdx = idx.toList()..sort();
      step = 2;
    });
  }

  Widget _step2() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Write down your recovery phrase', style: sBody(15, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('These ${words.length} words are the only way to get this wallet back if this computer is lost. '
            'Write them on paper in order. Don\'t take a screenshot or store them online.', style: sBody(13, color: SC.textSoft)),
        const SizedBox(height: 16),
        Text('Monero · ${words.length} words', style: sBody(12.5, color: SC.textSoft)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.border)),
          child: Stack(alignment: Alignment.center, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < words.length; i++)
                Container(
                  width: 150,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: SC.tile, borderRadius: BorderRadius.circular(8)),
                  child: Text(show ? '${i + 1}. ${words[i]}' : '${i + 1}. ••••••', style: sMono(13, weight: FontWeight.w400)),
                ),
            ]),
            if (!show) SButton('Show words', primary: true, onPressed: () => setState(() => show = true)),
          ]),
        ),
        const SizedBox(height: 10),
        _note('For large amounts, a hardware wallet keeps keys off this computer. Watch-only wallets come later.'),
        const SizedBox(height: 10),
        CheckboxListTile(
          value: written,
          onChanged: show ? (v) => setState(() => written = v ?? false) : null,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          activeColor: SC.green,
          checkColor: SC.onGreen,
          title: Text('I\'ve written them down', style: sBody(13.5, weight: FontWeight.w600)),
        ),
        const SizedBox(height: 8),
        Row(children: [
          const Spacer(),
          SButton('Continue', primary: true, onPressed: written ? () => setState(() => step = 3) : null),
        ]),
      ]);

  Widget _step3() {
    if (done) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.check_circle, color: SC.green, size: 20),
          const SizedBox(width: 10),
          Text('${name.text.trim()} is ready', style: sBody(15, weight: FontWeight.w700)),
          const SizedBox(width: 12),
          const SPill('History complete'),
        ]),
        const SizedBox(height: 8),
        Text('A new wallet has no earlier history, so its ledger is complete from today.', style: sBody(13, color: SC.textSoft)),
        const SizedBox(height: 18),
        Row(children: [const Spacer(), SButton('Open wallet', primary: true, onPressed: widget.onOpenWallet)]),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Check your paper copy', style: sBody(15, weight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text('Type these words from what you wrote down.', style: sBody(13, color: SC.textSoft)),
      const SizedBox(height: 16),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (var i = 0; i < 3; i++)
          SizedBox(
            width: 220,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              sLabel('Word ${checkIdx[i] + 1}'),
              TextField(controller: checks[i], style: sMono(13.5, weight: FontWeight.w400), decoration: sInput('')),
            ]),
          ),
      ]),
      if (error != null) sHelp(error!, color: SC.red),
      const SizedBox(height: 18),
      Row(children: [
        SButton('Back', onPressed: () => setState(() {
              step = 2;
              error = null;
            })),
        const Spacer(),
        SButton('Create wallet', primary: true, onPressed: () {
          final ok = List.generate(3, (i) => checks[i].text.trim().toLowerCase() == words[checkIdx[i]].toLowerCase()).every((x) => x);
          setState(() {
            if (ok) {
              done = true;
              error = null;
            } else {
              error = 'One or more words don\'t match. Check your paper copy.';
            }
          });
        }),
      ]),
    ]);
  }
}

// Add existing wallet -------------------------------------------------------

enum _AddKind { phrase, watch }

/// Add existing wallet (design: Wallets.dc.html). Step 1 picks recovery
/// phrase or watch-only, step 2 takes the Monero details, step 3 confirms.
/// Cake Wallet's WalletRestoreViewModel restores the wallet.
class AddWalletPanel extends StatefulWidget {
  const AddWalletPanel({super.key, required this.onClose, required this.onOpenWallet});
  final VoidCallback onClose;
  final VoidCallback onOpenWallet;

  @override
  State<AddWalletPanel> createState() => _AddWalletPanelState();
}

class _AddWalletPanelState extends State<AddWalletPanel> with _HoldsFlowOpen {
  int step = 1;
  _AddKind kind = _AddKind.phrase;
  final name = TextEditingController();
  final phrase = TextEditingController();
  final address = TextEditingController();
  final viewKey = TextEditingController();
  DateTime? restoreDate;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    for (final c in [name, phrase, address, viewKey]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FlowPanel(
        title: 'Add existing wallet',
        step: step,
        onClose: busy ? null : widget.onClose,
        child: switch (step) { 1 => _step1(), 2 => _step2(), _ => _step3() },
      );

  Widget _kindCard(_AddKind k, String title, String body, String best) {
    final on = kind == k;
    return SizedBox(
      width: 440,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => kind = k),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: SC.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? SC.green : SC.borderStrong, width: on ? 2 : 1)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, style: sMono(16))),
              Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, color: on ? SC.green : SC.muted, size: 20),
            ]),
            const SizedBox(height: 8),
            Text(body, style: sBody(13, color: SC.textSoft).copyWith(height: 1.5)),
            const SizedBox(height: 10),
            Text(best, style: sBody(12.5, weight: FontWeight.w600, color: SC.cyan)),
          ]),
        ),
      ),
    );
  }

  Widget _step1() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 16, runSpacing: 16, children: [
          _kindCard(_AddKind.phrase, 'Recovery phrase',
              'Enter the 25 words (or 16-word Polyseed) for a Monero wallet you already use. Shaman can send and sign with it.',
              'Best for wallets you want to use day to day in Shaman'),
          _kindCard(_AddKind.watch, 'Watch-only',
              'Add a Monero address and its private view key. Shaman tracks the wallet for your ledger but can never spend from it.',
              'Best for hardware wallets and wallets kept in other apps'),
        ]),
        const SizedBox(height: 18),
        Row(children: [
          SButton('Cancel', onPressed: widget.onClose),
          const Spacer(),
          SButton('Continue', primary: true, onPressed: () => setState(() => step = 2)),
        ]),
      ]);

  Widget _step2() {
    final watch = kind == _AddKind.watch;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sLabel('Chain'),
      Wrap(spacing: 12, runSpacing: 12, children: [
        _chainTile('Monero', watch ? 'Address + private view key' : '25 or 16 words', on: true, available: true),
        for (final (n, _) in _laterChains) _chainTile(n, '', on: false, available: false),
      ]),
      const SizedBox(height: 18),
      sLabel('Wallet name'),
      SizedBox(width: 420, child: TextField(controller: name, style: sBody(14), decoration: sInput(watch ? 'e.g. Cold storage' : 'e.g. Spending'))),
      const SizedBox(height: 18),
      if (watch) ...[
        sLabel('Monero address'),
        TextField(controller: address, style: sMono(13, weight: FontWeight.w400), decoration: sInput('4…')),
        const SizedBox(height: 18),
        sLabel('Private view key'),
        TextField(controller: viewKey, style: sMono(13, weight: FontWeight.w400), decoration: sInput('64 hex characters')),
        sHelp('In Feather or Monero GUI: Wallet → Keys. The view key lets Shaman see incoming and outgoing transactions; it can\'t spend.'),
      ] else ...[
        sLabel('Recovery phrase'),
        TextField(
          controller: phrase,
          minLines: 3,
          maxLines: 4,
          obscureText: false,
          style: sMono(13, weight: FontWeight.w400),
          decoration: sInput('word1 word2 word3 …'),
        ),
        sHelp('Stored encrypted on this computer. For large amounts, a hardware wallet is safer.'),
      ],
      const SizedBox(height: 18),
      sLabel('Restore date (optional)'),
      Row(children: [
        SButton(restoreDate == null ? 'Pick the date the wallet was first used' : _fmt(restoreDate!), small: true, onPressed: _pickDate),
        if (restoreDate != null) ...[
          const SizedBox(width: 8),
          TextButton(onPressed: () => setState(() => restoreDate = null), child: Text('Clear', style: sBody(12.5, color: SC.muted))),
        ],
      ]),
      sHelp('Shaman scans the blockchain from this date. Earlier is safer; without a date the whole chain is scanned, which takes longer.'),
      if (error != null) sHelp(error!, color: SC.red),
      const SizedBox(height: 18),
      Row(children: [
        SButton('Back', onPressed: busy ? null : () => setState(() => step = 1)),
        const Spacer(),
        SButton(busy ? 'Adding…' : 'Add wallet', primary: true, onPressed: busy ? null : _add),
      ]),
    ]);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2014, 5),
      lastDate: DateTime.now(),
      initialDate: restoreDate ?? DateTime.now().subtract(const Duration(days: 365)),
    );
    if (d != null) setState(() => restoreDate = d);
  }

  String _fmt(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _add() async {
    final watch = kind == _AddKind.watch;
    final bad = _validName(name.text);
    if (bad != null) return setState(() => error = bad);
    final words = phrase.text.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (!watch && ![25, 16].contains(words.length)) {
      return setState(() => error = 'A Monero phrase has 25 words (or 16 for Polyseed). You entered ${words.length}.');
    }
    if (watch && address.text.trim().length < 90) return setState(() => error = 'Enter the full Monero address.');
    if (watch && !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(viewKey.text.trim())) {
      return setState(() => error = 'The private view key is 64 characters, 0–9 and a–f.');
    }

    setState(() {
      busy = true;
      error = null;
    });
    final vm = getIt.get<WalletRestoreViewModel>(param1: WalletType.monero);
    if (await vm.nameExists(name.text.trim())) {
      return setState(() {
        busy = false;
        error = 'A wallet with that name is already on this computer.';
      });
    }
    final height = restoreDate == null ? 0 : monero!.getHeightByDate(date: restoreDate!);
    if (watch) {
      vm.mode = WalletRestoreMode.keys;
      await vm.create(options: {
        'name': name.text.trim(),
        'viewKey': viewKey.text.trim(),
        'spendKey': '',
        'address': address.text.trim(),
        'height': height,
      });
    } else {
      vm.mode = WalletRestoreMode.seed;
      await vm.create(options: {'name': name.text.trim(), 'seed': words.join(' '), 'height': height, 'passphrase': ''});
    }
    if (!mounted) return;
    final s = vm.state;
    setState(() {
      busy = false;
      if (s is FailureState) {
        error = s.error;
      } else {
        step = 3;
      }
    });
  }

  Widget _step3() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.check_circle, color: SC.green, size: 20),
          const SizedBox(width: 10),
          Text('${name.text.trim()} added', style: sBody(15, weight: FontWeight.w700)),
          const SizedBox(width: 12),
          kind == _AddKind.watch
              ? const SPill('Watch-only · view key', color: SC.cyan, background: SC.cyanBg)
              : const SPill('Recovery phrase'),
        ]),
        const SizedBox(height: 10),
        Text(
            'Shaman is scanning the blockchain from ${restoreDate == null ? 'the start' : _fmt(restoreDate!)}. '
            'Transactions it finds are recorded in your ledger and go to Transactions → Needs review, '
            'where you say what each one was. Cost basis for coins you had before that date needs a history import, which comes later.',
            style: sBody(13, color: SC.textSoft).copyWith(height: 1.5)),
        const SizedBox(height: 18),
        Row(children: [const Spacer(), SButton('Open wallet', primary: true, onPressed: widget.onOpenWallet)]),
      ]);
}
