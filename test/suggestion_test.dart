import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:upi_expense_tracker/models.dart';
import 'package:upi_expense_tracker/store.dart';
import 'package:upi_expense_tracker/suggestions.dart';

import 'fixtures/sms_samples.dart';

void main() {
  test('₹15 recurring payment suggests the category assigned last time', () async {
    final store = Store(Directory.systemTemp.createTempSync('upi_expense_test'));
    await store.load();
    final food = await store.createCategory('Food & Drinks');

    // Ingest the first ₹15 payment (18 Dec) and assign it to Food.
    await store.ingest([sampleMessages[18]]);
    final first = store.transactions.single;
    await store.assignCategory(first.id, food.id);

    // A different ₹15 payment arrives later (same amount, different payee).
    await store.ingest([sampleMessages[19]]);
    expect(store.transactions.length, 2);
    final second = store.transactions.firstWhere((t) => t.id != first.id);
    expect(second.amountPaise, 1500);
    expect(second.categoryId, isNull, reason: 'Never auto-assign silently');
    expect(second.suggestedCategoryId, food.id);
    expect(second.suggestionReason, contains('₹15'));
  });

  test('exact merchant memory gets highest confidence', () {
    final now = DateTime.now();
    final cat = Category(id: 'food', name: 'Food', colorValue: 0xFFFFB74D, createdAt: now);
    final prev = Transaction(
      id: 't1',
      dedupKey: 'k1',
      ts: now.subtract(const Duration(days: 2)),
      tsPrecision: 'minute',
      amountPaise: 50000,
      direction: 'DEBIT',
      status: 'SUCCESS',
      txnType: 'UPI',
      counterparty: 'Swiggy',
      counterpartyRaw: 'SWIGGY@UPI',
      senderId: 'HDFCBK',
      categoryId: 'food',
      parseConf: 8,
      createdAt: now,
    );
    final memory = {
      'swiggy': MerchantMemory(
        alias: 'swiggy',
        categoryId: 'food',
        hitCount: 1,
        lastSeenTs: now,
      ),
    };
    final current = Transaction(
      id: 't2',
      dedupKey: 'k2',
      ts: now,
      tsPrecision: 'minute',
      amountPaise: 60000,
      direction: 'DEBIT',
      status: 'SUCCESS',
      txnType: 'UPI',
      counterparty: 'Swiggy',
      counterpartyRaw: 'SWIGGY@UPI',
      senderId: 'HDFCBK',
      parseConf: 8,
      createdAt: now,
    );
    final s = SuggestionEngine.suggest(
      txn: current,
      history: [prev],
      memory: memory,
      categories: [cat],
    );
    expect(s, isNotNull);
    expect(s!.categoryId, 'food');
    expect(s.confidence, 0.95);
  });

  test('bank + UPI app SMS for one payment merge into one transaction', () async {
    final store = Store(Directory.systemTemp.createTempSync('upi_expense_dedup'));
    await store.load();
    await store.ingest([sampleMessages[0], sampleMessages[17]]);
    expect(store.transactions.length, 1);
    final t = store.transactions.single;
    expect(t.amountPaise, 50000);
    expect(t.sourceCount, 2);
    expect(t.upiRef, '418926741032');
  });

  test('export produces valid JSON and CSV', () async {
    final store = Store(Directory.systemTemp.createTempSync('upi_expense_export'));
    await store.load();
    await store.createCategory('Food');
    await store.ingest([sampleMessages[7]]);
    await store.assignCategory(store.transactions.single.id, 'Food');
    expect(store.exportJson(), contains('Rahul Sharma'));
    expect(store.exportCsv(), contains('amount_paise'));
    expect(store.exportCsv(), contains('1500'));
  });
}
