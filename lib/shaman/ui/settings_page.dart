import 'dart:async';

import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/entities/fiat_api_mode.dart';
import 'package:cake_wallet/entities/pin_code_required_duration.dart';
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/monero/monero.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/prices/apply_prices.dart';
import 'package:cake_wallet/shaman/prices/kraken_history_download.dart';
import 'package:cake_wallet/shaman/prices/kraken_prices.dart';
import 'package:cake_wallet/shaman/ui/send_receive.dart';
import 'package:cake_wallet/shaman/ui/shell.dart';
import 'package:cake_wallet/shaman/ui/tokens.dart';
import 'package:cake_wallet/shaman/unlock_secret.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cake_wallet/utils/package_info.dart';
import 'package:cake_wallet/utils/tor.dart';
import 'package:cw_core/node.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

enum _Tab { general, tax, privacy, security, data }

/// Settings (design: Settings.dc.html): a side menu of sections, one shown at
/// a time. Settings that work today are real controls on Cake Wallet's
/// settings; the rest says plainly that it isn't built yet.
class ShamanSettingsPage extends StatefulWidget {
  const ShamanSettingsPage({super.key});

  @override
  State<ShamanSettingsPage> createState() => _ShamanSettingsPageState();
}

class _ShamanSettingsPageState extends State<ShamanSettingsPage> {
  final store = getIt<ShamanLedgerStore>();
  final settings = getIt<SettingsStore>();
  final appStore = getIt<AppStore>();
  String version = '';
  bool hasPassword = false;
  _Tab tab = _Tab.general;
  List<Node> moneroNodes = const [];
  bool torBusy = false;

  static const _tabs = [
    (_Tab.general, 'General'),
    (_Tab.tax, 'Tax'),
    (_Tab.privacy, 'Privacy & network'),
    (_Tab.security, 'Security'),
    (_Tab.data, 'Data'),
  ];

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) => mounted ? setState(() => version = p.version) : null);
    ShamanUnlockSecret.hasPassword().then((h) => mounted ? setState(() => hasPassword = h) : null);
    _loadNodes();
  }

  Future<void> _loadNodes() async {
    final n = await Node.getAllForWalletType(WalletType.monero);
    if (mounted) setState(() => moneroNodes = n);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SPageHeader('Settings', trailing: const [SPill('Stored on this device only', icon: Icons.lock_outline)]),
        LayoutBuilder(builder: (context, c) {
          final menu = SCard(
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final (t, label) in _tabs) _menuItem(t, label)]),
          );
          final body = Observer(builder: (_) => _body());
          return c.maxWidth >= 820
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 200, child: menu),
                  const SizedBox(width: 24),
                  Expanded(child: body),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [menu, const SizedBox(height: 16), body]);
        }),
      ]);

  Widget _menuItem(_Tab t, String label) {
    final on = tab == t;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => tab = t),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: on ? SC.navActive : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: on ? const Border(left: BorderSide(color: SC.green, width: 2)) : null,
        ),
        child: Text(label, style: sBody(14, weight: on ? FontWeight.w600 : FontWeight.w400, color: on ? SC.text : SC.textSoft)),
      ),
    );
  }

  Widget _body() => switch (tab) {
        _Tab.general => _section('General', 'How Shaman shows dates and figures.', [
            _row('Time zone', 'Decides which day and tax year a late-night trade falls in.',
                trailing: _dropdown(store.timeZone, ShamanLedgerStore.usTimeZones, (v) async {
                  await store.setTimeZone(v);
                  setState(() {});
                })),
            _row('Shaman Wallet', version.isEmpty ? 'Version' : 'Version $version. Updates aren\'t checked automatically.'),
          ]),
        _Tab.tax => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_section('Tax', 'How your Form 8949 and income figures are worked out. Personal workspace only.', [
            _row('Lot method', 'Which coins count as sold first.', trailing: const SPill('FIFO')),
            _row('Airdrops & staking', 'Reported as other income.', trailing: const SPill('Schedule 1, line 8v')),
            _row('Missing prices', 'A transaction in a minute with no Kraken trade goes to Needs review, where you pick the nearest Kraken price, the daily average or your own.'),
          ]), const SizedBox(height: 20), _priceHistory()]),
        _Tab.privacy => _privacy(),
        _Tab.security => _security(),
        _Tab.data => _section('Data', 'What Shaman keeps on this device.', [
            _row('Ledger', 'Your transaction records, classifications, prices and memos are stored encrypted on this device only.'),
            _row('Wallet files', 'Each wallet is stored encrypted on this device. Its recovery phrase is the backup: see Security → Recovery phrase.'),
            _row('Encrypted backup and restore', 'One file with your ledger and wallets, opened with your password.', trailing: _later()),
            _row('Erase everything', 'Removes all wallets and the ledger from this device.', trailing: _later()),
          ]),
      };

  // Price history -----------------------------------------------------------

  bool priceBusy = false;
  String? priceMessage;
  bool priceError = false;

  String _day(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final l = d.toLocal();
    return '${m[l.month - 1]} ${l.day}, ${l.year}';
  }

  Widget _priceHistory() => FutureBuilder(
        future: KrakenPrices.instance.load(),
        builder: (context, _) => ValueListenableBuilder(
          valueListenable: KrakenPrices.instance.changes,
          builder: (context, __, ___) {
            final k = KrakenPrices.instance;
            final minute = k.minuteRange('XMR');
            final daily = k.dailyRange('XMR');
            final last = k.lastDownload;
            final off = settings.fiatApiMode == FiatApiMode.disabled;
            return _section('Price history', 'Kraken\'s prices, kept on this device. They value income, sales, payments and fees.', [
              _row(
                'Monero 1-minute prices',
                minute == null
                    ? 'None yet. Recent minutes download on their own; for older history, import Kraken\'s price file below.'
                    : '${_day(minute.$1)} to ${_day(minute.$2)} · ${minute.$3} minutes with a trade.',
              ),
              _row('Monero daily averages', daily == null ? 'None yet.' : '${_day(daily.$1)} to ${_day(daily.$2)}.'),
              _row(
                'Latest prices',
                off
                    ? 'Price data is off in Privacy & network, so nothing is downloaded.'
                    : 'The last 12 hours of 1-minute prices and about 2 years of daily averages, for XMR, BTC, ETH, SOL, ZEC, LTC and USDC. '
                        'Every copy of Shaman downloads the same list, so it says nothing about what you hold. '
                        '${last == null ? 'Not downloaded yet.' : 'Last downloaded ${_day(last)}.'}'
                        '${lastPriceError == null ? '' : ' Last try failed: $lastPriceError'}',
                trailing: SButton(priceBusy ? 'Working…' : 'Download now', small: true, onPressed: off || priceBusy ? null : _downloadPrices),
              ),
              _fullHistoryRow(off),
              _row(
                'Import a price file instead',
                'Kraken\'s history ZIP or a single file like XMRUSD_1.csv that you downloaded yourself. Read on this device; nothing is sent.'
                    '${k.lastImportName == null ? '' : ' Last imported: ${k.lastImportName}.'}',
                trailing: SButton('Import price file', small: true, onPressed: priceBusy || history.running ? null : _importPrices),
              ),
              if (priceMessage != null)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(priceMessage!, style: sBody(12.5, color: priceError ? SC.red : SC.green))),
            ]);
          },
        ),
      );

  KrakenHistoryDownload get history => KrakenHistoryDownload.instance;

  Widget _fullHistoryRow(bool off) => ValueListenableBuilder(
        valueListenable: history.status,
        builder: (context, s, _) {
          final done = history.fullDone;
          if (s != null) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text('Full history from Kraken', style: sBody(14, weight: FontWeight.w600))),
                  SButton('Stop', small: true, onPressed: history.cancel),
                ]),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: s.fraction, minHeight: 6, backgroundColor: SC.tile, color: SC.green),
                ),
                const SizedBox(height: 6),
                Text(s.text, style: sBody(12.5, color: SC.textSoft)),
                Text('You can keep using Shaman. Stopping keeps what\'s downloaded so far.', style: sBody(12, color: SC.muted)),
              ]),
            );
          }
          final quarters = history.quarters;
          return _row(
            'Full history from Kraken',
            done == null
                ? 'Every 1-minute price Kraken has, for every coin it lists, so the download says nothing about what you hold. '
                    'About 10 GB in five parts from Kraken\'s website${off ? '' : ', through Tor when it\'s on'}. '
                    'Needs about 12 GB free while it runs; only the Monero and daily prices are kept (a few MB). New quarters download on their own after this.'
                : 'Downloaded ${_day(done)}.'
                    '${quarters.isEmpty ? ' New quarters download on their own when Kraken releases them.' : ' Quarterly updates: ${quarters.join(', ')}.'}',
            trailing: SButton(done == null ? 'Download full history' : 'Download again', small: true, primary: done == null && !off,
                onPressed: off || priceBusy ? null : _downloadFullHistory),
          );
        },
      );

  Future<void> _downloadFullHistory() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: SC.card,
        title: Text('Download Kraken\'s full price history?', style: sMono(17)),
        content: SizedBox(
          width: 440,
          child: Text(
            'About 10 GB from assets.kraken.com${settings.fiatApiMode == FiatApiMode.torOnly ? ', only through Tor' : ', through Tor when it\'s on'}. '
            'It can take hours over Tor. It needs about 12 GB of free space on this drive while it runs, and deletes the download when done.',
            style: sBody(13.5, color: SC.textSoft),
          ),
        ),
        actions: [
          SButton('Cancel', small: true, onPressed: () => Navigator.pop(c, false)),
          SButton('Download', small: true, primary: true, onPressed: () => Navigator.pop(c, true)),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() => priceMessage = null);
    try {
      final summary = await history.downloadFull(torOnly: settings.fiatApiMode == FiatApiMode.torOnly);
      final priced = await applyKrakenPrices(store);
      priceMessage = '$summary\n$priced ${priced == 1 ? 'transaction' : 'transactions'} priced.';
      priceError = false;
    } catch (e) {
      priceMessage = '$e';
      priceError = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _downloadPrices() async {
    setState(() {
      priceBusy = true;
      priceMessage = null;
    });
    try {
      final n = await KrakenPrices.instance.downloadLatest(torOnly: settings.fiatApiMode == FiatApiMode.torOnly);
      lastPriceError = null;
      final priced = await applyKrakenPrices(store);
      priceMessage = 'Downloaded $n new prices. $priced ${priced == 1 ? 'transaction' : 'transactions'} priced.';
      priceError = false;
    } catch (e) {
      priceMessage = '$e';
      priceError = true;
    }
    if (mounted) setState(() => priceBusy = false);
  }

  Future<void> _importPrices() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip', 'csv'],
      dialogTitle: 'Choose Kraken\'s price file (ZIP or XMRUSD_1.csv)',
    );
    final path = res?.files.single.path;
    if (path == null) return;
    setState(() {
      priceBusy = true;
      priceMessage = 'Reading the file. A full ZIP can take a few minutes…';
      priceError = false;
    });
    try {
      final summary = await KrakenPrices.instance.importFile(path);
      final priced = await applyKrakenPrices(store);
      priceMessage = '$summary\n$priced ${priced == 1 ? 'transaction' : 'transactions'} priced.';
      priceError = false;
    } catch (e) {
      priceMessage = e is FormatException ? e.message : '$e';
      priceError = true;
    }
    if (mounted) setState(() => priceBusy = false);
  }

  // Privacy & network -------------------------------------------------------

  Widget _privacy() {
    final tor = settings.currentBuiltinTor;
    final current = settings.nodes[WalletType.monero];
    final nodeUris = moneroNodes.map((n) => n.uriRaw).toSet().toList();
    final currentUri = current != null && nodeUris.contains(current.uriRaw) ? current.uriRaw : null;
    return _section('Privacy & network', 'Where Shaman gets blockchain data. Nothing about you is sent to Shaman.', [
      _row(
        'Tor',
        tor
            ? 'On. Wallet connections go through Shaman\'s own Tor connection, so nodes don\'t see your IP address. Syncing is slower over Tor.'
            : 'Off. Connections go out directly, so the node you use can see your IP address. Turn on to route them through Tor (built in, nothing to install).',
        trailing: torBusy
            ? Text(tor ? 'Starting…' : 'Stopping…', style: sBody(13, color: SC.textSoft))
            : Switch(value: tor, activeThumbColor: SC.onGreen, activeTrackColor: SC.green, onChanged: _setTor),
      ),
      _row('Monero node', 'The node your Monero wallets sync from. Run your own node to rely on no one else.',
          trailing: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (nodeUris.isNotEmpty)
              _dropdown(currentUri ?? nodeUris.first, nodeUris, (uri) async {
                final n = moneroNodes.firstWhere((x) => x.uriRaw == uri);
                settings.nodes[WalletType.monero] = n;
                setState(() {});
              }, label: (uri) => _nodeLabel(moneroNodes.firstWhere((x) => x.uriRaw == uri))),
            SButton('Use my own node', small: true, onPressed: _addNode),
          ])),
      _row('Other chains', 'Bitcoin, Ethereum, Solana and other node choices appear here when those chains are added.'),
      _row('Price data', switch (settings.fiatApiMode) {
            FiatApiMode.disabled => 'Off. No prices are fetched; dollar values show as unknown until you enter them.',
            FiatApiMode.torOnly => 'Downloaded only when Tor is on. Kraken price history for tax values; current prices from Cake Wallet\'s price service for now.',
            _ => 'Kraken price history for tax values, through Tor when it\'s on. Current prices come from Cake Wallet\'s price service for now, which sees which coins you look up.',
          },
          trailing: _dropdown(settings.fiatApiMode.raw.toString(), [for (final m in FiatApiMode.all) m.raw.toString()], (v) {
            settings.fiatApiMode = FiatApiMode.deserialize(raw: int.parse(v));
          }, label: (v) => switch (int.parse(v)) { 1 => 'Only over Tor', 2 => 'Off', _ => 'On' })),
      _row('Usage data', 'Shaman adds no analytics or accounts.', trailing: Text('None sent', style: sBody(13, weight: FontWeight.w600, color: SC.green))),
    ]);
  }

  String _nodeLabel(Node n) {
    final host = n.uriRaw;
    final l = n.label;
    return l == null || l.isEmpty ? host : '$l · $host';
  }

  Future<void> _setTor(bool value) async {
    setState(() => torBusy = true);
    settings.currentBuiltinTor = value;
    try {
      if (value) {
        await ensureTorStarted(context: null);
      } else {
        await ensureTorStopped(context: null);
      }
      final wallet = appStore.wallet;
      if (wallet != null) {
        final chainId = isEVMCompatibleChain(wallet.type) ? evm!.getSelectedChainId(wallet) : null;
        unawaited(wallet.connectToNode(node: settings.getCurrentNode(wallet.type, chainId: chainId)));
      }
    } finally {
      if (mounted) setState(() => torBusy = false);
    }
  }

  Future<void> _addNode() async {
    final node = await showDialog<Node>(context: context, builder: (_) => const _NodeDialog());
    if (node == null) return;
    await node.save();
    settings.nodes[WalletType.monero] = node;
    await _loadNodes();
  }

  // Security ----------------------------------------------------------------

  Widget _security() {
    final wallet = appStore.wallet;
    return _section('Security', 'Protects this device. Recovery phrases never leave it.', [
      _row('Lock after', 'Asks for your PIN or password again when you come back after this long. The app always asks when it starts.',
          trailing: _dropdown(settings.pinTimeOutDuration.value.toString(), [for (final d in PinCodeRequiredDuration.values) d.value.toString()], (v) {
            settings.pinTimeOutDuration = PinCodeRequiredDuration.deserialize(raw: int.parse(v));
          }, label: (v) => switch (int.parse(v)) { 0 => 'Every time', 60 => '1 hour idle', final m => '$m minutes idle' })),
      _row('PIN', 'Unlocks Shaman. ${settings.pinCodeLength} digits.',
          trailing: SButton('Change PIN', small: true, onPressed: () => _confirmed(_changePin))),
      _row('Password', hasPassword
              ? 'Set. You can unlock with your password or your PIN; pick which on the unlock screen.'
              : 'Optional. Add a password, then unlock with either it or your PIN.',
          trailing: Wrap(spacing: 8, children: [
            SButton(hasPassword ? 'Change password' : 'Add password', small: true, onPressed: () => _confirmed(_setPassword)),
            if (hasPassword) SButton('Remove', small: true, onPressed: () => _confirmed(_removePassword)),
          ])),
      _row('Recovery security keys', 'A YubiKey or other FIDO2 key to unlock if you forget your password.', trailing: _later()),
      _row('Hardware wallets', 'Sign with a Ledger or Trezor; its keys never touch this computer.', trailing: _later()),
      _row('Recovery phrase', wallet == null ? 'No wallet is open.' : 'Shown for the open wallet (${wallet.name}), after your PIN or password.',
          trailing: SButton('Show', small: true, onPressed: wallet == null ? null : () => _confirmed(_showPhrase))),
      _row('Wallets', 'Recovery phrases are shown one wallet at a time. Open another wallet in Wallets to see its phrase.',
          trailing: SButton('Go to Wallets', small: true, onPressed: () => ShamanShell.of(context)?.go(ShamanSection.wallets))),
    ]);
  }

  /// Runs [action] after the unlock screen confirms it's the owner.
  Future<void> _confirmed(Future<void> Function() action) => getIt<AuthService>().authenticateAction(
        context,
        conditionToDetermineIfToUse2FA: settings.shouldRequireTOTP2FAForAllSecurityAndBackupSettings,
        onAuthSuccess: (ok) async {
          if (ok && mounted) await action();
        },
      );

  Future<void> _removePassword() async {
    await ShamanUnlockSecret.removePassword();
    if (mounted) setState(() => hasPassword = false);
  }

  Future<void> _setPassword() async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const _PasswordDialog());
    if (saved == true && mounted) setState(() => hasPassword = true);
  }

  Future<void> _changePin() async {
    final pin = await showDialog<String>(context: context, builder: (_) => const _PinDialog());
    if (pin == null) return;
    await getIt<AuthService>().setPassword(pin);
    settings.pinCodeLength = pin.length;
    if (mounted) setState(() {});
  }

  Future<void> _showPhrase() async {
    final wallet = appStore.wallet;
    if (wallet == null) return;
    final keys = wallet.type == WalletType.monero ? monero!.getKeys(wallet) : const <String, String>{};
    await showDialog<void>(context: context, builder: (_) => _PhraseDialog(name: wallet.name, seed: wallet.seed ?? '', keys: keys));
  }

  // Building blocks ---------------------------------------------------------

  Widget _later() => const SPill('Coming later', color: SC.muted, background: SC.tile);

  Widget _section(String title, String sub, List<Widget> rows) => SCard(
        padding: const EdgeInsets.all(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: sMono(18)),
          const SizedBox(height: 4),
          Text(sub, style: sBody(13, color: SC.textSoft)),
          const SizedBox(height: 8),
          for (final r in rows) ...[const Divider(height: 1, color: SC.border), r],
        ]),
      );

  Widget _row(String label, String help, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: sBody(14, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(help, style: sBody(12.5, color: SC.textSoft)),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 16), Flexible(child: Align(alignment: Alignment.centerRight, child: trailing))],
        ]),
      );

  Widget _dropdown(String value, List<String> options, ValueChanged<String> onChanged, {String Function(String)? label}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: SC.tile, borderRadius: BorderRadius.circular(10), border: Border.all(color: SC.borderStrong)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: value,
            isDense: true,
            dropdownColor: SC.card,
            style: sBody(13.5, weight: FontWeight.w600),
            iconEnabledColor: SC.green,
            items: [
              for (final o in options)
                DropdownMenuItem(value: o, child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(label?.call(o) ?? o, overflow: TextOverflow.ellipsis))),
            ],
            onChanged: (v) => onChanged(v!),
          ),
        ),
      );
}

/// Change PIN: 4 or 6 digits, typed twice.
class _PinDialog extends StatefulWidget {
  const _PinDialog();

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  int length = 6;
  final pin = TextEditingController();
  final again = TextEditingController();
  String? error;

  @override
  void dispose() {
    pin.dispose();
    again.dispose();
    super.dispose();
  }

  void _save() {
    if (pin.text.length != length) return setState(() => error = 'Enter $length digits.');
    if (pin.text != again.text) return setState(() => error = 'The two PINs don\'t match.');
    Navigator.pop(context, pin.text);
  }

  @override
  Widget build(BuildContext context) {
    TextField field(TextEditingController c, {bool autofocus = false}) => TextField(
          controller: c,
          autofocus: autofocus,
          obscureText: true,
          maxLength: length,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: sMono(18, weight: FontWeight.w400).copyWith(letterSpacing: 6),
          decoration: sInput('').copyWith(counterText: ''),
          onSubmitted: (_) => _save(),
        );
    return Dialog(
      backgroundColor: SC.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.border)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Change PIN', style: sMono(18)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, children: [
              for (final n in [4, 6])
                ChoiceChip(
                  label: Text('$n digits'),
                  selected: length == n,
                  showCheckmark: false,
                  selectedColor: SC.green,
                  backgroundColor: SC.tile,
                  side: const BorderSide(color: SC.borderStrong),
                  labelStyle: sBody(12.5, weight: FontWeight.w600, color: length == n ? SC.onGreen : SC.text),
                  onSelected: (_) => setState(() {
                    length = n;
                    pin.clear();
                    again.clear();
                  }),
                ),
            ]),
            const SizedBox(height: 14),
            sLabel('New PIN'),
            field(pin, autofocus: true),
            const SizedBox(height: 12),
            sLabel('Type it again'),
            field(again),
            if (error != null) sHelp(error!, color: SC.red),
            const SizedBox(height: 18),
            Row(children: [
              SButton('Cancel', onPressed: () => Navigator.pop(context)),
              const Spacer(),
              SButton('Save PIN', primary: true, onPressed: _save),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Use my own node: address and port, SSL, trusted.
class _NodeDialog extends StatefulWidget {
  const _NodeDialog();

  @override
  State<_NodeDialog> createState() => _NodeDialogState();
}

class _NodeDialogState extends State<_NodeDialog> {
  final address = TextEditingController();
  final port = TextEditingController(text: '18081');
  final label = TextEditingController();
  bool ssl = false;
  bool trusted = true;
  String? error;

  @override
  void dispose() {
    address.dispose();
    port.dispose();
    label.dispose();
    super.dispose();
  }

  void _save() {
    final host = address.text.trim().replaceFirst(RegExp(r'^https?://'), '').replaceAll(RegExp(r'/+$'), '');
    final p = int.tryParse(port.text.trim());
    if (host.isEmpty || host.contains(' ')) return setState(() => error = 'Enter the node\'s address, e.g. 192.168.1.10 or node.example.onion.');
    if (p == null || p <= 0 || p > 65535) return setState(() => error = 'Enter a port between 1 and 65535.');
    Navigator.pop(
      context,
      Node(uri: '$host:$p', type: WalletType.monero, useSSL: ssl, trusted: trusted, label: label.text.trim().isEmpty ? 'My node' : label.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: SC.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.border)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Use my own Monero node', style: sMono(18)),
              const SizedBox(height: 6),
              Text('Your wallets will sync from this node instead of a public one.', style: sBody(13, color: SC.textSoft)),
              const SizedBox(height: 16),
              sLabel('Address'),
              TextField(controller: address, autofocus: true, style: sMono(13.5, weight: FontWeight.w400), decoration: sInput('192.168.1.10 or xyz….onion')),
              const SizedBox(height: 12),
              Row(children: [
                SizedBox(
                  width: 140,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    sLabel('Port'),
                    TextField(
                      controller: port,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: sMono(13.5, weight: FontWeight.w400),
                      decoration: sInput(''),
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    sLabel('Name (optional)'),
                    TextField(controller: label, style: sBody(14), decoration: sInput('My node')),
                  ]),
                ),
              ]),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: ssl,
                onChanged: (v) => setState(() => ssl = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                activeColor: SC.green,
                checkColor: SC.onGreen,
                title: Text('Use SSL', style: sBody(13.5)),
              ),
              CheckboxListTile(
                value: trusted,
                onChanged: (v) => setState(() => trusted = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                activeColor: SC.green,
                checkColor: SC.onGreen,
                title: Text('This is my own node (trusted)', style: sBody(13.5)),
                subtitle: Text('Trusted nodes sync faster. Leave off for someone else\'s node.', style: sBody(12, color: SC.muted)),
              ),
              if (error != null) sHelp(error!, color: SC.red),
              const SizedBox(height: 16),
              Row(children: [
                SButton('Cancel', onPressed: () => Navigator.pop(context)),
                const Spacer(),
                SButton('Use this node', primary: true, onPressed: _save),
              ]),
            ]),
          ),
        ),
      );
}

/// The open wallet's recovery phrase (and Monero keys), blurred until shown.
class _PhraseDialog extends StatefulWidget {
  const _PhraseDialog({required this.name, required this.seed, required this.keys});
  final String name;
  final String seed;
  final Map<String, String> keys;

  @override
  State<_PhraseDialog> createState() => _PhraseDialogState();
}

class _PhraseDialogState extends State<_PhraseDialog> {
  bool show = false;

  @override
  Widget build(BuildContext context) {
    final words = widget.seed.trim().isEmpty ? <String>[] : widget.seed.trim().split(RegExp(r'\s+'));
    final viewKey = widget.keys['privateViewKey'] ?? '';
    final spendKey = widget.keys['privateSpendKey'] ?? '';
    Widget key(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: sBody(12.5, color: SC.textSoft)),
            const SizedBox(height: 4),
            SelectableText(show ? value : '••••••••••••••••', style: sMono(12, weight: FontWeight.w400)),
          ]),
        );
    return Dialog(
      backgroundColor: SC.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.border)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Recovery phrase · ${widget.name}', style: sMono(18)),
              const SizedBox(height: 6),
              Text('Anyone with these words can take the coins. Make sure no one can see your screen.', style: sBody(13, color: SC.amber)),
              const SizedBox(height: 16),
              if (words.isEmpty)
                Text('This wallet has no recovery phrase (it was added watch-only or from keys).', style: sBody(13.5, color: SC.textSoft))
              else
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < words.length; i++)
                    Container(
                      width: 140,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(color: SC.tile, borderRadius: BorderRadius.circular(8)),
                      child: Text(show ? '${i + 1}. ${words[i]}' : '${i + 1}. ••••••', style: sMono(13, weight: FontWeight.w400)),
                    ),
                ]),
              if (viewKey.isNotEmpty) key('Private view key', viewKey),
              if (spendKey.isNotEmpty && !RegExp(r'^0*$').hasMatch(spendKey)) key('Private spend key', spendKey),
              const SizedBox(height: 20),
              Row(children: [
                SButton(show ? 'Hide' : 'Show', onPressed: () => setState(() => show = !show)),
                const Spacer(),
                SButton('Done', primary: true, onPressed: () => Navigator.pop(context)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Add or change the unlock password, with a strength check (Settings.dc.html → Security).
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final pw = TextEditingController();
  final again = TextEditingController();
  String? error;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    pw.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    pw.dispose();
    again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final (_, ok) = ShamanUnlockSecret.strength(pw.text);
    if (!ok) return setState(() => error = 'Use at least ${ShamanUnlockSecret.minLength} characters.');
    if (pw.text != again.text) return setState(() => error = 'The two passwords don\'t match.');
    setState(() => saving = true);
    await ShamanUnlockSecret.setPassword(pw.text);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final (label, ok) = ShamanUnlockSecret.strength(pw.text);
    return Dialog(
      backgroundColor: SC.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.border)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Unlock password', style: sMono(18)),
            const SizedBox(height: 6),
            Text('You can then unlock with this password or your PIN.', style: sBody(13, color: SC.textSoft)),
            const SizedBox(height: 18),
            sLabel('New password'),
            TextField(controller: pw, obscureText: true, autofocus: true, style: sMono(14, weight: FontWeight.w400), decoration: sInput('')),
            if (pw.text.isNotEmpty) sHelp(label, color: ok ? (label == 'Strong' ? SC.green : SC.amber) : SC.red),
            const SizedBox(height: 14),
            sLabel('Type it again'),
            TextField(controller: again, obscureText: true, style: sMono(14, weight: FontWeight.w400), decoration: sInput(''), onSubmitted: (_) => _save()),
            if (error != null) sHelp(error!, color: SC.red),
            const SizedBox(height: 10),
            Text('There\'s no way to recover a forgotten password yet; your PIN still works.', style: sBody(12, color: SC.muted)),
            const SizedBox(height: 18),
            Row(children: [
              SButton('Cancel', onPressed: () => Navigator.pop(context, false)),
              const Spacer(),
              SButton(saving ? 'Saving…' : 'Save password', primary: true, onPressed: saving ? null : _save),
            ]),
          ]),
        ),
      ),
    );
  }
}
