import 'models.dart';

enum ParseOutcome { success, ignored, unparsed }

class ParsedSms {
  final ParseOutcome outcome;
  final String reason;
  final String dedupKey;
  final DateTime? ts;
  final String tsPrecision;
  final int amountPaise;
  final String direction;
  final String status;
  final String txnType;
  final String counterparty;
  final String counterpartyRaw;
  final String? accountLast4;
  final String? bankCode;
  final String senderId;
  final String? upiRef;
  final int confidence;
  final int smsDate;

  const ParsedSms({
    required this.outcome,
    required this.reason,
    required this.smsDate,
    required this.senderId,
    this.dedupKey = '',
    this.ts,
    this.tsPrecision = 'none',
    this.amountPaise = 0,
    this.direction = 'DEBIT',
    this.status = 'SUCCESS',
    this.txnType = 'UNKNOWN',
    this.counterparty = 'Unknown',
    this.counterpartyRaw = '',
    this.accountLast4,
    this.bankCode,
    this.upiRef,
    this.confidence = 0,
  });

  factory ParsedSms.ignored(String reason, String sender, int date) => ParsedSms(
        outcome: ParseOutcome.ignored,
        reason: reason,
        senderId: sender,
        smsDate: date,
      );

  factory ParsedSms.unparsed(String reason, String sender, int date) => ParsedSms(
        outcome: ParseOutcome.unparsed,
        reason: reason,
        senderId: sender,
        smsDate: date,
      );
}

const Map<String, String> _bankBySender = {
  'HDFCBK': 'HDFC',
  'HDFC': 'HDFC',
  'SBIBNK': 'SBI',
  'SBI': 'SBI',
  'ICICIB': 'ICICI',
  'ICICI': 'ICICI',
  'AXISBK': 'AXIS',
  'UTIB': 'AXIS',
  'KKBK': 'KOTAK',
  'KOTAK': 'KOTAK',
  'UCOBNK': 'UCO',
  'CNRBK': 'CANARA',
  'CANARABANK': 'CANARA',
  'CANARA': 'CANARA',
  'PNB': 'PNB',
  'BARODA': 'BOB',
  'GPAY': 'GPAY',
  'PHNPE': 'PHONEPE',
  'PYTM': 'PAYTM',
  'BHIM': 'BHIM',
  'NPCI': 'NPCI',
  'MOBIKW': 'MOBIKWIK',
};

const Map<String, int> _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

class _Span {
  final int start;
  final int end;
  const _Span(this.start, this.end);
}

/// Pure-Dart, offline parser for Indian UPI/bank SMS.
class SmsParser {
  static final RegExp _amountRe = RegExp(
    r'(?:₹|\b(?:rs\.?|inr)\s*)([0-9][0-9,]*(?:\.[0-9]{1,2})?)\s*(?:/-)?',
    caseSensitive: false,
  );
  static final RegExp _amountFallbackRe = RegExp(
    r'\b(?:debited|paid|credited|received|transferred)\s+(?:by|for|of)\s+([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );
  static final RegExp _balanceRe = RegExp(
    r'(?:avl(?:ailable)?\.?\s*(?:bal(?:ance)?)|bal(?:ance)?|closing\s*bal(?:ance)?)\s*[:\-]?\s*(?:₹|\b(?:rs\.?|inr)\s*)?([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );
  static final RegExp _accountRe = RegExp(
    r'(?:a\/c|account(?:\s*(?:no\.?|number))?|acct)\s*(?:no\.?|#)?\s*[:\-]?\s*([x*#\d][x*#\d\s-]{0,22}\d{3,4})',
    caseSensitive: false,
  );
  static final RegExp _bareMaskedAccountRe = RegExp(r'\b(?:x{1,4}|\*{1,4})\s*(\d{3,4})\b', caseSensitive: false);
  static final RegExp _drRe = RegExp(r'\bdr\.?\b', caseSensitive: false);
  static final RegExp _crRe = RegExp(r'\bcr\.?\b', caseSensitive: false);
  static final RegExp _refRe = RegExp(
    r'(?:(?:upi|txn|transaction|ref(?:erence)?|rrn|utr)\s*(?:ref(?:erence)?\s*)?(?:no\.?|number|id)?|rrn|utr)\s*[:\-]?\s*([a-z0-9]{8,24})',
    caseSensitive: false,
  );
  static final RegExp _dateNumericRe = RegExp(r'\b(\d{1,2})[-/](\d{1,2})[-/](\d{2,4})\b');
  static final RegExp _dateIsoRe = RegExp(r'\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b');
  static final RegExp _dateNamedRe = RegExp(
    r'\b(\d{1,2})\s*(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s,]*(\d{2,4})?\b',
    caseSensitive: false,
  );
  static final RegExp _dateCompactRe = RegExp(
    r'\b(\d{1,2})(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)(\d{2})\b',
    caseSensitive: false,
  );
  static final RegExp _timeRe = RegExp(
    r'\b(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(am|pm|ist)?\b',
    caseSensitive: false,
  );
  static final RegExp _vpaRe = RegExp(
    r'([A-Za-z0-9._-]{2,40})@(?:ok[A-Za-z]+|upi|paytm|ibl|axisbank|ybl|hdfcbank|icici)',
    caseSensitive: false,
  );
  static final RegExp _promoOnlyRe = RegExp(
    r'\b(?:congrats|you won|click here|unsubscribe|lottery|free gift|offer)\b',
    caseSensitive: false,
  );
  static final RegExp _anyTransactionVerbRe = RegExp(
    r'\b(?:debited|paid|credited|received|refund|reversed|sent|transferred|autopay|withdrawn|spent)\b',
    caseSensitive: false,
  );
  static final RegExp _stopCutRe = RegExp(
    r'(?:\s+(?:on|via|from|to|ref(?:no)?|upi|a\/c|acct|account|for|towards|at|if\s+not|call|sms)\b|[\(\.,;:]).*$',
    caseSensitive: false,
  );
  static final RegExp _failureRe = RegExp(
    r'\b(?:failed|declined|rejected|not debited|will be debited|under process|pending|requested|initiated|otp|one time password|balance enquiry|will be reversed)\b|\bmandate\b.{0,60}\b(?:created|registered|enabled|set up)\b',
    caseSensitive: false,
  );
  static final RegExp _reversalRe = RegExp(
    r'(?:reversed\s+and\s+credited|credited\s+back|reversal\s+of)',
    caseSensitive: false,
  );

  static const List<String> _debitWords = [
    'debited',
    'paid',
    'sent',
    'transferred',
    'spent',
    'withdrawn',
    'towards',
  ];
  static const List<String> _creditWords = [
    'credited',
    'received',
    'refund',
    'reversed',
    'deposited',
    'cashback',
    'you got',
  ];

  ParsedSms parse(RawSms sms) {
    final sender = sms.sender.trim();
    final date = sms.date;
    final normalized = normalize(sms.body);
    final lower = normalized.toLowerCase();

    // Status gate before direction/amount.
    if (_failureRe.hasMatch(lower)) {
      return ParsedSms.ignored('Non-successful or non-transaction SMS', sender, date);
    }
    if (_promoOnlyRe.hasMatch(lower) && !_anyTransactionVerbRe.hasMatch(lower)) {
      return ParsedSms.ignored('Promotional SMS', sender, date);
    }

    final spans = <_Span>[];
    String? accountLast4;
    String? upiRef;
    DateTime? parsedDate;
    String precision = 'minute';

    // Mask balance so its numbers are never mistaken for the transaction amount.
    // Balance values are intentionally not stored (privacy / user preference).
    final balanceMatch = _balanceRe.firstMatch(normalized);
    if (balanceMatch != null) {
      spans.add(_Span(balanceMatch.start, balanceMatch.end));
    }

    // Account (keep only last 4 digits).
    final accountMatch = _accountRe.firstMatch(normalized);
    if (accountMatch != null) {
      accountLast4 = _last4(accountMatch.group(1)!);
      spans.add(_Span(accountMatch.start, accountMatch.end));
    } else {
      final bare = _bareMaskedAccountRe.firstMatch(normalized);
      if (bare != null) {
        accountLast4 = bare.group(1);
        spans.add(_Span(bare.start, bare.end));
      }
    }

    // UPI reference.
    final refMatch = _refRe.firstMatch(normalized);
    if (refMatch != null) {
      final candidate = refMatch.group(1)!.toUpperCase();
      final looksLikeDate =
          RegExp(r'^\d{1,2}[-/]\d{1,2}[-/]\d{2,4}$').hasMatch(candidate);
      if (!looksLikeDate) {
        upiRef = candidate;
        spans.add(_Span(refMatch.start, refMatch.end));
      }
    }

    // Date (numeric DD-MM-YY default, named, compact, ISO).
    final iso = _dateIsoRe.firstMatch(normalized);
    final numeric = _dateNumericRe.firstMatch(normalized);
    final named = _dateNamedRe.firstMatch(normalized);
    final compact = _dateCompactRe.firstMatch(normalized);
    if (iso != null) {
      parsedDate = _tryDate(int.parse(iso.group(1)!), int.parse(iso.group(2)!), int.parse(iso.group(3)!));
      spans.add(_Span(iso.start, iso.end));
    } else if (numeric != null) {
      final d = int.parse(numeric.group(1)!);
      final m = int.parse(numeric.group(2)!);
      final y = _expandYear(int.parse(numeric.group(3)!));
      parsedDate = _tryDate(y, m, d);
      spans.add(_Span(numeric.start, numeric.end));
    } else if (named != null) {
      final d = int.parse(named.group(1)!);
      final m = _months[named.group(2)!.toLowerCase()] ?? 0;
      final y = named.group(3) != null ? _expandYear(int.parse(named.group(3)!)) : DateTime.now().year;
      parsedDate = _tryDate(y, m, d);
      spans.add(_Span(named.start, named.end));
    } else if (compact != null) {
      final d = int.parse(compact.group(1)!);
      final m = _months[compact.group(2)!.toLowerCase()] ?? 0;
      final y = _expandYear(int.parse(compact.group(3)!));
      parsedDate = _tryDate(y, m, d);
      spans.add(_Span(compact.start, compact.end));
    }

    // Time.
    final time = _timeRe.firstMatch(normalized);
    if (time != null) {
      spans.add(_Span(time.start, time.end));
    }

    // Mask labeled fields so their numbers cannot be mistaken for amount/counterparty.
    final masked = _maskSpans(normalized, spans);
    final maskedLower = masked.toLowerCase();

    // Direction scoring.
    int debitScore = 0;
    int creditScore = 0;
    for (final w in _debitWords) {
      if (maskedLower.contains(w)) debitScore++;
    }
    for (final w in _creditWords) {
      if (maskedLower.contains(w)) creditScore++;
    }
    if (_drRe.hasMatch(maskedLower)) debitScore += 2;
    if (_crRe.hasMatch(maskedLower)) creditScore += 2;
    String direction;
    if (_reversalRe.hasMatch(maskedLower)) {
      direction = 'CREDIT';
    } else if (creditScore > debitScore) {
      direction = 'CREDIT';
    } else if (debitScore > creditScore) {
      direction = 'DEBIT';
    } else {
      return ParsedSms.unparsed('No clear debit/credit direction', sender, date);
    }

    // Amount: prefer currency-anchored match closest to a direction verb.
    int? amountPaise;
    final amounts = _amountRe.allMatches(masked).toList();
    if (amounts.isNotEmpty) {
      final verbMatches = <int>[];
      for (final w in direction == 'DEBIT' ? _debitWords : _creditWords) {
        final re = RegExp(r'\b' + RegExp.escape(w) + r'\b', caseSensitive: false);
        for (final m in re.allMatches(maskedLower)) {
          verbMatches.add(m.start);
        }
      }
      Match? best;
      var bestDistance = 1 << 30;
      for (final m in amounts) {
        final d = verbMatches.isEmpty
            ? m.start
            : verbMatches.map((v) => (m.start - v).abs()).reduce((a, b) => a < b ? a : b);
        if (d < bestDistance) {
          bestDistance = d;
          best = m;
        }
      }
      if (best != null) amountPaise = toPaise(best.group(1)!);
    } else {
      final fallback = _amountFallbackRe.firstMatch(masked);
      if (fallback != null) amountPaise = toPaise(fallback.group(1)!);
    }
    if (amountPaise == null || amountPaise <= 0 || amountPaise > 100000000000) {
      return ParsedSms.unparsed('No valid transaction amount', sender, date);
    }

    // Counterparty.
    final cp = _extractCounterparty(masked, direction);

    // The Android SMS receive timestamp is authoritative. Bank SMS templates
    // occasionally contain year typos (e.g. "On 29/12/26" in a message received
    // on 29/12/25), so we never use body dates for the transaction timestamp.
    // Body dates are still parsed/masked for confidence scoring only.
    final finalTs = DateTime.fromMillisecondsSinceEpoch(date);
    precision = 'minute';

    // Confidence score.
    int conf = 0;
    conf += amounts.isNotEmpty ? 2 : 1;
    conf += (debitScore + creditScore) >= 2 ? 2 : 1;
    if (parsedDate != null) conf += 1;
    if (accountLast4 != null || upiRef != null) conf += 1;
    if (cp.$1 != 'Unknown') conf += 1;
    if (conf < 5) {
      return ParsedSms.unparsed('Low parse confidence ($conf)', sender, date);
    }

    final bankCode = _inferBank(sender, maskedLower);
    final txnType = _inferType(maskedLower, cp.$2);
    final dedupKey = upiRef != null
        ? 'REF:${upiRef.toUpperCase()}|$direction|$amountPaise|SUCCESS'
        : 'FUZZY:${_dayKey(finalTs)}|$amountPaise|$direction|${cleanForDedup(cp.$1)}|${accountLast4 ?? ''}';

    return ParsedSms(
      outcome: ParseOutcome.success,
      reason: 'parsed',
      smsDate: date,
      senderId: sender,
      dedupKey: dedupKey,
      ts: finalTs,
      tsPrecision: precision,
      amountPaise: amountPaise,
      direction: direction,
      status: 'SUCCESS',
      txnType: txnType,
      counterparty: cp.$1,
      counterpartyRaw: cp.$2,
      accountLast4: accountLast4,
      bankCode: bankCode,
      upiRef: upiRef,
      confidence: conf,
    );
  }

  static String normalize(String body) {
    var s = body;
    s = s.replaceAll('₹', 'Rs ');
    s = s.replaceAll('\u2018', "'").replaceAll('\u2019', "'");
    s = s.replaceAll('\u201c', "'").replaceAll('\u201d', "'");
    s = s.replaceAll('\u2013', '-').replaceAll('\u2014', '-');
    s = s.replaceAll('\u00a0', ' ');
    // Strip common DLT headers/footers.
    s = s.replaceAll(RegExp(r'^\s*[-]?[A-Za-z0-9 ]{2,20}[-:]\s*(?=Dear|Rs\.?|You|Your|A/c|Transaction)', caseSensitive: false), '');
    s = s.replaceAll(
      RegExp(
        r'\b(?:call[\s\-]+1800[^\n\.]*|not\s+you\?[^\n\.]*|if\s+not\s+u\?[^\n\.]*|sms\s+block\s*upi[^\n\.]*|to\s+opt\s+out[^\n\.]*|t&c\s+apply[^\n\.]*)\.?$',
        caseSensitive: false,
      ),
      '',
    );
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  static int toPaise(String raw) {
    final cleaned = raw.replaceAll(',', '').trim();
    final parts = cleaned.split('.');
    final rupees = int.tryParse(parts[0]) ?? 0;
    int paise = 0;
    if (parts.length > 1) {
      var frac = parts[1];
      if (frac.length == 1) frac += '0';
      if (frac.length > 2) frac = frac.substring(0, 2);
      paise = int.tryParse(frac) ?? 0;
    }
    return rupees * 100 + paise;
  }

  static String formatRupees(int paise, {bool signed = false, String? direction}) {
    final sign = signed ? (direction == 'CREDIT' ? '+' : '-') : '';
    final rupees = paise ~/ 100;
    final frac = paise % 100;
    final withCommas = _indianGroup(rupees.toString());
    return '$sign₹$withCommas${frac == 0 ? '' : '.${frac.toString().padLeft(2, '0')}'}';
  }

  static String _indianGroup(String digits) {
    if (digits.length <= 3) return digits;
    final last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '${parts.join(',')},$last3';
  }

  static String _last4(String raw) {
    final m = RegExp(r'(\d{3,4})\s*$').firstMatch(raw);
    return m?.group(1) ?? '';
  }

  static String _maskSpans(String input, List<_Span> spans) {
    if (spans.isEmpty) return input;
    final chars = input.split('');
    for (final s in spans) {
      for (var i = s.start; i < s.end && i < chars.length; i++) {
        if (chars[i] != '\n') chars[i] = ' ';
      }
    }
    return chars.join();
  }

  static (String, String) _extractCounterparty(String masked, String direction) {
    final vpa = _vpaRe.firstMatch(masked);
    if (vpa != null) {
      final raw = vpa.group(0)!.trim();
      final display = _cleanCounterparty(vpa.group(1)!);
      if (display.isNotEmpty && display.length >= 2) {
        return (display, raw);
      }
    }

    const q = '[\'"]?';
    final patterns = direction == 'DEBIT'
        ? [
            RegExp(r'(?:paid|transferred|sent)\s+to\s+' + q + r'(.{2,60})', caseSensitive: false),
            RegExp(r'(?:debited|paid)\s+(?:towards|for)\s+' + q + r'(.{2,60})', caseSensitive: false),
            RegExp(r'\bto\s+' + q + r'([A-Za-z][A-Za-z0-9 .&_-]{2,50})', caseSensitive: false),
          ]
        : [
            RegExp(r'(?:received|credited|refund)\s+(?:from|by)\s+' + q + r'(.{2,60})', caseSensitive: false),
            RegExp(r'\bfrom\s+' + q + r'([A-Za-z0-9][A-Za-z0-9 .&_-]{2,50})', caseSensitive: false),
          ];
    for (final re in patterns) {
      final m = re.firstMatch(masked);
      if (m != null) {
        final trimmed = m.group(1)!.replaceAll(_stopCutRe, '');
        final name = _cleanCounterparty(trimmed);
        if (name.isNotEmpty && name.length >= 2 && !_looksLikeAccount(name)) {
          return (name, '');
        }
      }
    }
    return ('Unknown', vpa?.group(0)?.trim() ?? '');
  }

  static String _cleanCounterparty(String raw) {
    var s = raw.trim().replaceAll(RegExp(r"^['\x22\s:]+|['\x22\s.,;:]+$"), '');
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    s = s.replaceAll(RegExp(r'\b(?:pvt\.?\s*ltd\.?|ltd\.?|india|payments?|services?)\b', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\b(?:upi|ref|no|number|id|a\/c|account)\b.*$', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r"^['\x22\s:]+|['\x22\s.,;:\-]+$"), '');
    return s.trim();
  }

  static bool _looksLikeAccount(String s) {
    final lower = s.toLowerCase();
    return lower == 'a/c' ||
        lower == 'ac' ||
        lower == 'account' ||
        lower.contains('xxxx') ||
        RegExp(r'^\d+$').hasMatch(s.trim());
  }

  static String? _inferBank(String sender, String lowerBody) {
    final key = sender.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    for (final entry in _bankBySender.entries) {
      if (key.contains(entry.key)) return entry.value;
    }
    for (final entry in _bankBySender.entries) {
      if (lowerBody.contains(entry.key.toLowerCase()) && entry.value.length <= 6) {
        return entry.value;
      }
    }
    return null;
  }

  static String _inferType(String lowerBody, String rawCounterparty) {
    if (lowerBody.contains('autopay')) return 'AUTOPAY';
    if (lowerBody.contains('refund') || lowerBody.contains('reversed') || lowerBody.contains('cashback')) {
      return 'REFUND';
    }
    if (lowerBody.contains('upi') || rawCounterparty.contains('@')) return 'UPI';
    return 'UNKNOWN';
  }

  static String _dayKey(DateTime? dt) {
    if (dt == null) return 'none';
    return '${dt.year}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}';
  }

  static String cleanForDedup(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  static int _expandYear(int yy) => yy < 100 ? 2000 + yy : yy;

  static DateTime? _tryDate(int year, int month, int day) {
    if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    try {
      final dt = DateTime(year, month, day);
      final now = DateTime.now();
      // Reject future dates (allow only tiny clock skew).
      if (dt.isAfter(now.add(const Duration(minutes: 5)))) return null;
      if (dt.isBefore(now.subtract(const Duration(days: 3650)))) return null;
      return dt;
    } catch (_) {
      return null;
    }
  }
}
