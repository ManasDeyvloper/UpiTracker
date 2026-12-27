import 'package:flutter_test/flutter_test.dart';
import 'package:upi_expense_tracker/models.dart';
import 'package:upi_expense_tracker/view_options.dart';

Transaction _txn(String id, int amount, DateTime ts, {String? bank, String? last4, String direction = 'DEBIT'}) =>
    Transaction(
      id: id,
      dedupKey: id,
      ts: ts,
      tsPrecision: 'minute',
      amountPaise: amount,
      direction: direction,
      status: 'SUCCESS',
      txnType: 'UPI',
      counterparty: 'Shop $id',
      counterpartyRaw: '',
      accountLast4: last4,
      bankCode: bank,
      senderId: 'TEST',
      parseConf: 8,
      createdAt: ts,
    );

void main() {
  final now = DateTime(2026, 12, 27, 12);
  final items = [
    _txn('a', 1500, now.subtract(const Duration(days: 1)), bank: 'HDFC', last4: '1234'),
    _txn('b', 50000, now.subtract(const Duration(days: 3)), bank: 'SBI', last4: '5678'),
    _txn('c', 1500, now.subtract(const Duration(hours: 2)), bank: 'HDFC', last4: '1234'),
    _txn('d', 9900, now.subtract(const Duration(days: 2)), bank: 'SBI', last4: '5678', direction: 'CREDIT'),
  ];

  test('default sort is latest first with deterministic tie-break', () {
    final sorted = ViewOptions.apply(items, sortBy: ViewOptions.sortLatest);
    expect(sorted.map((t) => t.id).toList(), ['c', 'a', 'd', 'b']);
  });

  test('sort by amount descending and ascending', () {
    expect(
      ViewOptions.apply(items, sortBy: ViewOptions.sortAmountDesc).map((t) => t.id).toList(),
      ['b', 'd', 'c', 'a'],
    );
    expect(
      ViewOptions.apply(items, sortBy: ViewOptions.sortAmountAsc).map((t) => t.id).toList(),
      ['c', 'a', 'd', 'b'],
    );
  });

  test('filter by account and direction', () {
    final hdfc = ViewOptions.apply(items,
        sortBy: ViewOptions.sortLatest, accountFilter: 'HDFC|1234');
    expect(hdfc.map((t) => t.id).toList(), ['c', 'a']);

    final credits = ViewOptions.apply(items,
        sortBy: ViewOptions.sortLatest, directionFilter: 'CREDIT');
    expect(credits.map((t) => t.id).toList(), ['d']);
  });

  test('account options are distinct and labelled', () {
    expect(ViewOptions.accountOptions(items), ['HDFC|1234', 'SBI|5678']);
    expect(ViewOptions.accountLabel('HDFC|1234'), 'HDFC ••••1234');
  });
}
