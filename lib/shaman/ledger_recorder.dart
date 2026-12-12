import 'dart:convert';

import 'package:cake_wallet/shaman/ledger_store.dart';
import 'package:cake_wallet/shaman/prices/apply_prices.dart';
import 'package:crypto/crypto.dart';
import 'package:cw_core/balance.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_history.dart';
import 'package:cw_core/transaction_info.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';

typedef AnyWallet = WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo>;

/// Chains whose transactions are recorded in the tax ledger so far.
const _supported = {WalletType.monero: LedgerAsset('XMR', 'Monero')};

bool isLedgerSupported(WalletType type) => _supported.containsKey(type);

LedgerAsset? ledgerAssetFor(WalletType type) => _supported[type];

/// Stable id for a wallet: a hash of its primary address, so renaming the
/// wallet doesn't split its lots. Stays on the device.
String ledgerWalletKey(AnyWallet wallet) {
  final digest = sha256.convert(utf8.encode('${wallet.type.name}:${wallet.walletAddresses.primaryAddress}'));
  return '${wallet.type.name}:${digest.toString().substring(0, 16)}';
}

/// Copies [wallet]'s transaction history into the ledger. New transactions are
/// added unclassified (Needs review); known ones keep the user's classification
/// and get their confirmation state and wallet name updated. Pending
/// transactions that vanished (never confirmed) are removed.
Future<void> recordWalletTransactions(AnyWallet wallet, ShamanLedgerStore store) async {
  final asset = _supported[wallet.type];
  if (asset == null) return;
  try {
    final walletKey = ledgerWalletKey(wallet);
    final entries = wallet.transactionHistory.transactions.values.map((t) => WalletTxEntry(
          txHash: t.txHash,
          direction: t.direction == TransactionDirection.incoming ? TxDirection.incoming : TxDirection.outgoing,
          qty: t.amount.toString(),
          fee: t.fee?.toString() ?? '0',
          at: t.date,
          pending: t.isPending,
        ));
    final nets = netWalletTransactions(entries);
    final seen = <String>{};

    for (final n in nets) {
      final key = WalletTxRecord.recordKey(walletKey, n.txHash, n.direction);
      seen.add(key);
      final existing = store.get(key);
      if (existing != null) {
        final changed = existing.pending != n.pending ||
            existing.walletName != wallet.name ||
            existing.qty != n.qty ||
            existing.fee != n.fee ||
            !existing.at.isAtSameMomentAs(n.at);
        if (!changed) continue;
        existing
          ..pending = n.pending
          ..walletName = wallet.name
          ..qty = n.qty
          ..fee = n.fee
          ..at = n.at;
        await store.put(existing);
        continue;
      }
      await store.put(WalletTxRecord(
        eventId: await store.takeEventId(),
        walletKey: walletKey,
        walletName: wallet.name,
        asset: asset,
        txHash: n.txHash,
        at: n.at,
        direction: n.direction,
        qty: n.qty,
        fee: n.fee,
        pending: n.pending,
        memo: n.internalMove ? 'Network fee: move between accounts of this wallet' : '',
      ));
    }

    for (final r in store.records.where((r) => r.walletKey == walletKey && r.pending && !seen.contains(r.key))) {
      await store.delete(r.key);
    }
    // Confirmed transactions get the Kraken price for their minute, when the price history has it.
    await applyKrakenPrices(store);
  } catch (e) {
    printV('Shaman ledger: could not record ${wallet.name}: $e');
  }
}
