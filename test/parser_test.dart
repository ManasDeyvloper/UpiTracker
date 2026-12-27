import 'package:flutter_test/flutter_test.dart';
import 'package:upi_expense_tracker/models.dart';
import 'package:upi_expense_tracker/sms_parser.dart';

import 'fixtures/sms_samples.dart';

void main() {
  final parser = SmsParser();

  test('parses SBI UPI debit with all fields', () {
    final p = parser.parse(sampleMessages[0]);
    expect(p.outcome, ParseOutcome.success);
    expect(p.amountPaise, 50000);
    expect(p.direction, 'DEBIT');
    expect(p.accountLast4, '1234');
    expect(p.bankCode, 'SBI');
    expect(p.upiRef, '418926741032');
    expect(p.counterparty, 'SWIGGY');
    expect(p.confidence, greaterThanOrEqualTo(5));
  });

  test('parses HDFC friendly-name debit with Indian comma grouping', () {
    final p = parser.parse(sampleMessages[1]);
    expect(p.outcome, ParseOutcome.success);
    expect(p.amountPaise, 125000);
    expect(p.counterparty, 'AMAZON PAY');
    expect(p.accountLast4, '4567');
    expect(p.upiRef, '414245667788');
  });

  test('parses ICICI, Axis, Kotak, UCO debits', () {
    for (final idx in [2, 3, 4, 5]) {
      final p = parser.parse(sampleMessages[idx]);
      expect(p.outcome, ParseOutcome.success, reason: 'index $idx');
      expect(p.direction, 'DEBIT', reason: 'index $idx');
    }
    expect(parser.parse(sampleMessages[2]).amountPaise, 9900);
    expect(parser.parse(sampleMessages[3]).amountPaise, 240000);
    expect(parser.parse(sampleMessages[4]).amountPaise, 35000);
    expect(parser.parse(sampleMessages[5]).amountPaise, 15000);
  });

  test('parses credits: UCO incoming and Paytm refund', () {
    final p1 = parser.parse(sampleMessages[6]);
    expect(p1.outcome, ParseOutcome.success);
    expect(p1.direction, 'CREDIT');
    expect(p1.amountPaise, 100000);

    final p2 = parser.parse(sampleMessages[9]);
    expect(p2.outcome, ParseOutcome.success);
    expect(p2.direction, 'CREDIT');
    expect(p2.amountPaise, 119900);
    expect(p2.txnType, 'REFUND');
  });

  test('parses minimal GPay ₹15 and PhonePe messages', () {
    final p = parser.parse(sampleMessages[7]);
    expect(p.outcome, ParseOutcome.success);
    expect(p.amountPaise, 1500);
    expect(p.direction, 'DEBIT');
    expect(p.counterparty, 'Rahul Sharma');

    final p2 = parser.parse(sampleMessages[8]);
    expect(p2.outcome, ParseOutcome.success);
    expect(p2.amountPaise, 24900);
    expect(p2.counterparty, 'Zepto');
  });

  test('parses BHIM and AutoPay debit', () {
    final p = parser.parse(sampleMessages[10]);
    expect(p.outcome, ParseOutcome.success);
    expect(p.amountPaise, 7500);

    final auto = parser.parse(sampleMessages[11]);
    expect(auto.outcome, ParseOutcome.success);
    expect(auto.amountPaise, 19900);
    expect(auto.txnType, 'AUTOPAY');
  });

  test('ignores failed, OTP, promo and mandate-created SMS', () {
    for (final idx in [12, 14, 15, 16]) {
      final p = parser.parse(sampleMessages[idx]);
      expect(p.outcome, ParseOutcome.ignored, reason: 'index $idx: ${p.reason}');
    }
  });

  test('parses reversal as CREDIT', () {
    final p = parser.parse(sampleMessages[13]);
    expect(p.outcome, ParseOutcome.success);
    expect(p.direction, 'CREDIT');
    expect(p.amountPaise, 15000);
  });

  test('parses personalised Canara Dr. INR template', () {
    final p = parser.parse(sampleMessages[20]);
    expect(p.outcome, ParseOutcome.success, reason: p.reason);
    expect(p.direction, 'DEBIT');
    expect(p.amountPaise, 1500);
    expect(p.accountLast4, '0000');
    expect(p.counterparty, 'TESTPAYEE');
    expect(p.upiRef, '111111111111');
    expect(p.bankCode, 'CANARA');
    expect(p.ts!.toString().substring(0, 10), '2026-12-26');
  });

  test('parses personalised HDFC multiline Sent template', () {
    final p = parser.parse(sampleMessages[21]);
    expect(p.outcome, ParseOutcome.success, reason: p.reason);
    expect(p.direction, 'DEBIT');
    expect(p.amountPaise, 3500);
    expect(p.accountLast4, '0000');
    expect(p.counterparty, 'TESTPAYEE');
    expect(p.upiRef, '222222222222');
    expect(p.bankCode, 'HDFC');
    expect(p.ts, DateTime(2026, 12, 23, 10, 19));
  });

  test('parses personalised SBI debited by / Refno template', () {
    final p = parser.parse(sampleMessages[22]);
    expect(p.outcome, ParseOutcome.success, reason: p.reason);
    expect(p.direction, 'DEBIT');
    expect(p.amountPaise, 1000);
    expect(p.accountLast4, '0000');
    expect(p.counterparty, 'TESTPAYEE');
    expect(p.upiRef, '333333333333');
    expect(p.bankCode, 'SBI');
    expect(p.ts, DateTime(2026, 12, 12, 19, 30));
  });

  test('ignores future dates embedded in SMS and uses actual receive time', () {
    final now = DateTime.now();
    final future = now.add(const Duration(days: 2));
    final dd = future.day.toString().padLeft(2, '0');
    final mm = future.month.toString().padLeft(2, '0');
    final yy = (future.year % 100).toString().padLeft(2, '0');
    final p = parser.parse(RawSms(
      sender: 'CNRBK',
      body: 'Dear Customer, Acct XXXX0000 Dr. INR 15.00 on $dd/$mm/$yy to SHOP; UPI: 999999999999',
      date: now.millisecondsSinceEpoch,
    ));
    expect(p.outcome, ParseOutcome.success, reason: p.reason);
    expect(p.ts!.year, now.year);
    expect(p.ts!.month, now.month);
    expect(p.ts!.day, now.day);
  });

  test(' rupee formatting', () {
    expect(SmsParser.formatRupees(1500), '₹15');
    expect(SmsParser.formatRupees(1234567), '₹12,345.67');
    expect(SmsParser.formatRupees(1500, signed: true, direction: 'DEBIT'), '-₹15');
    expect(SmsParser.formatRupees(1500, signed: true, direction: 'CREDIT'), '+₹15');
  });
}
