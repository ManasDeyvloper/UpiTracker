import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:upi_expense_tracker/models.dart';
import 'package:upi_expense_tracker/store.dart';
import 'package:upi_expense_tracker/ui/widgets.dart';

void main() {
  test('theme colour and mode persist across store reloads', () async {
    final dir = Directory.systemTemp.createTempSync('upi_expense_theme');
    final store = Store(dir);
    await store.load();
    expect(store.settings.themeSeed, kDefaultThemeSeed);
    expect(store.settings.themeMode, 'system');

    await store.setTheme(seed: kThemeSeeds[3].seed, mode: 'dark');
    final reloaded = Store(dir);
    await reloaded.load();
    expect(reloaded.settings.themeSeed, kThemeSeeds[3].seed);
    expect(reloaded.settings.themeMode, 'dark');
  });

  test('repairs previously stored future-dated transactions', () async {
    final dir = Directory.systemTemp.createTempSync('upi_expense_fix');
    final now = DateTime.now();
    final txn = Transaction(
      id: 'future_1',
      dedupKey: 'k1',
      ts: now.add(const Duration(days: 2)),
      tsPrecision: 'minute',
      amountPaise: 1500,
      direction: 'DEBIT',
      status: 'SUCCESS',
      txnType: 'UPI',
      counterparty: 'Shop',
      counterpartyRaw: '',
      senderId: 'TEST',
      parseConf: 8,
      createdAt: now.subtract(const Duration(minutes: 2)),
    );
    File('${dir.path}/transactions.json')
        .writeAsStringSync('[${jsonEncode(txn.toJson())}]');
    final store = Store(dir);
    await store.load();
    final fixed = await store.repairFutureDates();
    expect(fixed, 1);
    expect(
      store.transactions.single.ts!.millisecondsSinceEpoch,
      txn.createdAt.millisecondsSinceEpoch,
    );
  });
}
