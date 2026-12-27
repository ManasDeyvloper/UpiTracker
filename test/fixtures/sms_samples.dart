import 'package:upi_expense_tracker/models.dart';

/// Synthetic, representative UPI/bank SMS modeled on common Indian message templates.
/// Used for offline unit tests; not copies of real personal SMS.
const List<RawSms> sampleMessages = [
  RawSms(
    sender: 'SBIBNK',
    body: 'Dear Customer, Rs.500.00 debited from A/c ****1234 on 12-01-26 at 14:32:10 IST to SWIGGY@UPI (UPI Ref No 418926741032). Available Bal: Rs.12,345.67.',
    date: 1768195320000,
  ),
  RawSms(
    sender: 'HDFCBK',
    body: "HDFC Bank: You paid Rs.1,250.00 to 'AMAZON PAY' via UPI on 12 Jan 2026, 08:15 PM from A/c XXXX4567. UPI Ref: 414245667788. Avl Bal: Rs.8,900.50",
    date: 1768195500000,
  ),
  RawSms(
    sender: 'ICICIB',
    body: 'ICICI Bank: Rs.99.00 debited from A/c ****7890 to NETFLIX@UPI on 12-01-26 09:10 AM. UPI Ref 419876543210. Bal Rs.4,321.00',
    date: 1768195800000,
  ),
  RawSms(
    sender: 'AXISBK',
    body: 'Axis Bank: A/c XX1234 debited by Rs.2,400.00 on 12Jan26; To: BIGBASKET@UPI; Ref No 416789012345; Avail Bal: Rs.15,600.00',
    date: 1768196100000,
  ),
  RawSms(
    sender: 'KKBK',
    body: 'Kotak Bank: Rs.350.00 debited from A/c XXXX1111 on 12-01-26 to CAB@OKAXIS (UPI Ref: 417788990011). Available balance: Rs.6,700.00',
    date: 1768196400000,
  ),
  RawSms(
    sender: 'UCOBNK',
    body: 'UCO Bank: Your A/c XXXX2222 is debited for Rs.150.00 on 12-01-26 towards UPI payment to RAHUL@OKHDFCBANK Ref: 419988776655. Bal: Rs.3,400.00',
    date: 1768196700000,
  ),
  RawSms(
    sender: 'UCOBNK',
    body: 'UCO Bank: Rs.1,000.00 credited to A/c XXXX2222 on 12-01-26 from 9012345678@UPI Ref: 419988776654. Bal: Rs.4,400.00',
    date: 1768196800000,
  ),
  RawSms(
    sender: 'GPAY',
    body: 'GPay: You paid ₹15 to Rahul Sharma on 12 Jan, 8:42 pm via Google Pay. UPI Ref: 418273645192',
    date: 1768197000000,
  ),
  RawSms(
    sender: 'PHNPE',
    body: 'PhonePe: Paid ₹249.00 to Zepto from HDFC Bank ****1234 on 12-01-26, 11:05 AM. UPI Ref: 412345678901. Not you? Visit phonepe.com',
    date: 1768197300000,
  ),
  RawSms(
    sender: 'PYTM',
    body: 'Paytm: Refund of ₹1,199.00 credited to A/c XXXX7890 on 13-01-26 04:20 PM from FLIPKART REFUND. UPI Ref 418765432109. Bal ₹2,300.50',
    date: 1768282800000,
  ),
  RawSms(
    sender: 'BHIM',
    body: 'BHIM: Rs.75.00 paid to SHOP@UPI from SBI A/c ****1234 on 12-01-26 07:30 PM. UPI Ref: 419012345678. Bal: Rs.1,110.00',
    date: 1768207800000,
  ),
  RawSms(
    sender: 'HDFCBK',
    body: 'HDFC Bank: AutoPay Rs.199.00 debited from A/c XXXX4567 on 12-01-26 towards RELIANCE JIO (UPI AutoPay). Ref: 419900001111. Avl Bal: Rs.8,701.50',
    date: 1768197600000,
  ),
  RawSms(
    sender: 'SBI',
    body: 'SBI: Your UPI payment of Rs.250.00 to COFFEE@UPI on 12-01-26 has FAILED. Reason: Insufficient funds. Ref: 417700112233. Amount not debited.',
    date: 1768197900000,
  ),
  RawSms(
    sender: 'ICICIB',
    body: 'ICICI Bank: Rs.150.00 reversed and credited back to A/c ****7890 on 13-01-26 for UPI Ref 419876543210. Bal Rs.4,471.00',
    date: 1768283000000,
  ),
  RawSms(
    sender: 'GPAY',
    body: 'GPAY: Your OTP for UPI payment is 482913. Do not share it with anyone.',
    date: 1768198000000,
  ),
  RawSms(
    sender: 'OFFERS',
    body: 'Congrats! You won Rs.500 cashback. Click here to claim your offer.',
    date: 1768198100000,
  ),
  RawSms(
    sender: 'HDFCBK',
    body: 'HDFC Bank: UPI AutoPay mandate of Rs.199.00 created for RELIANCE JIO. Ref: 419900001100.',
    date: 1768198200000,
  ),
  // Second SMS for the same payment as sample #1 (different wording, same UPI ref).
  RawSms(
    sender: 'GPAY',
    body: 'GPay: You paid Rs.500 to Swiggy on 12 Jan, 2:32 pm via Google Pay. UPI Ref: 418926741032',
    date: 1768195325000,
  ),
  // The recurring ₹15 payments for suggestion testing.
  RawSms(
    sender: 'GPAY',
    body: 'GPay: You paid ₹15 to Tea Stall on 18 Dec, 9:10 am via Google Pay. UPI Ref: 418273645200',
    date: DateTime(2026, 12, 18, 9, 10).millisecondsSinceEpoch,
  ),
  RawSms(
    sender: 'GPAY',
    body: 'GPay: You paid ₹15 to Rahul Sharma on 20 Dec, 9:05 am via Google Pay. UPI Ref: 418273645250',
    date: DateTime(2026, 12, 20, 9, 5).millisecondsSinceEpoch,
  ),
  // Personalised templates (anonymised) — Canara "Dr. INR ... on DD/MM/YY"
  RawSms(
    sender: 'CNRBK',
    body: 'Dear Customer, Acct XXXX0000 Dr. INR 15.00 on 26/12/26 to TESTPAYEE; UPI: 111111111111; Bal INR 2,961.51.Not you?SMS BLOCKUPI to 9901771222-CanaraBank ',
    date: DateTime(2026, 12, 26, 16, 18).millisecondsSinceEpoch,
  ),
  // Personalised template (anonymised) — HDFC multiline "Sent Rs... From ... A/C *...."
  RawSms(
    sender: 'HDFCBK',
    body: 'Sent Rs.35.00\nFrom HDFC Bank A/C *0000\nTo TESTPAYEE\nOn 23/12/26\nRef 222222222222\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808',
    date: DateTime(2026, 12, 23, 10, 19).millisecondsSinceEpoch,
  ),
  // Personalised template (anonymised) — SBI "A/C X.... debited by ... Refno ..."
  RawSms(
    sender: 'SBI',
    body: 'Dear UPI user A/C X0000 debited by 10.00 on date 12Dec26 trf to TESTPAYEE Refno 333333333333 If not u? call-1800111109 for other services-18001234-SBI',
    date: DateTime(2026, 12, 12, 19, 30).millisecondsSinceEpoch,
  ),
];
