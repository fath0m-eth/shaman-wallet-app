import 'package:cw_shaman_ledger/cw_shaman_ledger.dart';
import 'package:test/test.dart';

WalletTxEntry e(String hash, TxDirection d, String qty, {String fee = '0', int min = 0, bool pending = false}) =>
    WalletTxEntry(txHash: hash, direction: d, qty: qty, fee: fee, at: DateTime.utc(2026, 3, 1, 12, min), pending: pending);

void main() {
  test('entries for several subaddresses add up to one receipt', () {
    final n = netWalletTransactions([e('h', TxDirection.incoming, '0.5'), e('h', TxDirection.incoming, '0.25', min: 1)]).single;
    expect([n.direction, n.qty, n.at.minute], [TxDirection.incoming, '0.75', 0]);
  });

  test('the fee is counted once', () {
    final n = netWalletTransactions([
      e('h', TxDirection.outgoing, '1', fee: '0.0001'),
      e('h', TxDirection.outgoing, '2', fee: '0.0001'),
    ]).single;
    expect([n.qty, n.fee], ['3', '0.0001']);
  });

  test('a move between accounts of the same wallet leaves only the fee', () {
    final n = netWalletTransactions([
      e('h', TxDirection.outgoing, '1', fee: '0.0001'),
      e('h', TxDirection.incoming, '1'),
    ]).single;
    expect([n.direction, n.qty, n.fee, n.internalMove], [TxDirection.outgoing, '0.0001', '0', true]);
  });

  test('pending if any entry is pending', () {
    expect(netWalletTransactions([e('h', TxDirection.incoming, '1', pending: true)]).single.pending, isTrue);
  });
}
