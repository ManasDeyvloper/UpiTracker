import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upi_expense_tracker/main.dart';
import 'package:upi_expense_tracker/models.dart';
import 'package:upi_expense_tracker/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'assigning a category from the pending list persists it',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('upi_expense_ui');
      final cat = Category(
        id: 'cat_food',
        name: 'Food & Drinks',
        colorValue: 0xFFFFB74D,
        createdAt: DateTime.now(),
      );
      final txn = Transaction(
        id: 'txn_test_1',
        dedupKey: 'k1',
        ts: DateTime.now(),
        tsPrecision: 'minute',
        amountPaise: 1500,
        direction: 'DEBIT',
        status: 'SUCCESS',
        txnType: 'UPI',
        counterparty: 'Tea Stall',
        counterpartyRaw: '',
        senderId: 'GPAY',
        parseConf: 8,
        createdAt: DateTime.now(),
      );
      File('${dir.path}/categories.json')
          .writeAsStringSync(jsonEncode([cat.toJson()]));
      File('${dir.path}/transactions.json')
          .writeAsStringSync(jsonEncode([txn.toJson()]));
      File('${dir.path}/settings.json')
          .writeAsStringSync(jsonEncode(const AppSettings().toJson()));

      const channel = MethodChannel('upi_expense/sms');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getFilesDir':
            return dir.path;
          case 'hasPermission':
            return true;
          case 'drainAndBackfill':
            return {'messages': [], 'maxDate': 0};
          default:
            return null;
        }
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance
          .defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(const ExpenseApp());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Tea Stall'), findsOneWidget);
      await tester.tap(find.text('Assign category'));
      await tester.pumpAndSettle();

      expect(find.text('Food & Drinks'), findsWidgets);
      await tester.tap(find.text('Food & Drinks').last);
      await tester.pumpAndSettle();
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }

      String? savedCategoryId;
      await tester.runAsync(() async {
        final reloaded = Store(dir);
        await reloaded.load();
        savedCategoryId = reloaded.transactions.single.categoryId;
      });
      expect(savedCategoryId, cat.id,
          reason: 'Assigned category should be persisted');
    },
    timeout: const Timeout(Duration(seconds: 25)),
  );
}
