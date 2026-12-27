import 'models.dart';
import 'sms_parser.dart';

/// Merges multiple SMS (typically one from the bank, one from the UPI app)
/// into a single transaction row.
class TransactionMerger {
  final List<Transaction> _items = [];

  List<Transaction> get transactions => List.unmodifiable(_items);

  /// Seeds the merger with already-persisted transactions.
  void seed(Transaction txn) => _items.add(txn);

  /// Adds a parsed SMS and returns the updated (new or merged) transaction.
  Transaction add(ParsedSms parsed, {String? suggestedCategoryId, String? suggestionReason}) {
    if (parsed.outcome != ParseOutcome.success) {
      throw ArgumentError('Only successful parses can be added');
    }
    final existing = _findMatch(parsed);
    if (existing != null) {
      final merged = _merge(existing, parsed);
      final idx = _items.indexWhere((t) => t.id == existing.id);
      if (idx >= 0) _items[idx] = merged;
      return merged;
    }
    final txn = Transaction(
      id: 'txn_${DateTime.now().microsecondsSinceEpoch}_${_items.length}',
      dedupKey: parsed.dedupKey,
      ts: parsed.ts,
      tsPrecision: parsed.tsPrecision,
      amountPaise: parsed.amountPaise,
      direction: parsed.direction,
      status: parsed.status,
      txnType: parsed.txnType,
      counterparty: parsed.counterparty,
      counterpartyRaw: parsed.counterpartyRaw,
      accountLast4: parsed.accountLast4,
      bankCode: parsed.bankCode,
      senderId: parsed.senderId,
      upiRef: parsed.upiRef,
      suggestedCategoryId: suggestedCategoryId,
      suggestionReason: suggestionReason,
      categorySource: 'none',
      parseConf: parsed.confidence,
      sourceCount: 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(parsed.smsDate),
    );
    _items.add(txn);
    return txn;
  }

  Transaction? _findMatch(ParsedSms p) {
    // Layer 1: strong key (UPI reference).
    for (final t in _items) {
      if (t.dedupKey == p.dedupKey) return t;
    }
    // Layer 2: fuzzy key when reference is missing.
    // Same day + amount + direction + similar counterparty + account, within +/-10 minutes.
    if (p.ts == null) return null;
    for (final t in _items) {
      if (t.sourceCount >= 3) continue;
      if (t.amountPaise != p.amountPaise || t.direction != p.direction) continue;
      if (t.ts == null) continue;
      if ((t.ts!.difference(p.ts!).abs().inMinutes) > 10) continue;
      if (t.accountLast4 != null &&
          p.accountLast4 != null &&
          t.accountLast4 != p.accountLast4) {
        continue;
      }
      final a = SmsParser.cleanForDedup(t.counterparty);
      final b = SmsParser.cleanForDedup(p.counterparty);
      if (a == b || _similarity(a, b) >= 0.85) return t;
    }
    return null;
  }

  Transaction _merge(Transaction a, ParsedSms b) {
    final earlierTs = (a.ts != null && b.ts != null && b.ts!.isBefore(a.ts!)) ? b.ts : a.ts;
    final betterCounterparty =
        b.counterparty != 'Unknown' && _isMoreSpecific(b.counterparty, a.counterparty)
            ? b.counterparty
            : a.counterparty;
    final betterRaw = b.counterpartyRaw.isNotEmpty && a.counterpartyRaw.isEmpty
        ? b.counterpartyRaw
        : a.counterpartyRaw;
    return a.copyWith(
      ts: earlierTs,
      tsPrecision: a.tsPrecision != 'none' ? a.tsPrecision : b.tsPrecision,
      counterparty: betterCounterparty,
      counterpartyRaw: betterRaw,
      accountLast4: a.accountLast4 ?? b.accountLast4,
      bankCode: a.bankCode ?? b.bankCode,
      upiRef: a.upiRef ?? b.upiRef,
      sourceCount: a.sourceCount + 1,
      isRecurring: a.isRecurring,
    );
  }

  static bool _isMoreSpecific(String candidate, String current) {
    if (current == 'Unknown') return true;
    final generic = {'PhonePe', 'Google Pay', 'Paytm', 'BHIM', 'UPI'};
    if (generic.contains(current) && !generic.contains(candidate)) return true;
    return candidate.length > current.length && !generic.contains(candidate);
  }

  /// Simple normalized Levenshtein similarity in [0, 1].
  static double _similarity(String a, String b) {
    if (a == b) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;
    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = [
          prev[j] + 1,
          curr[j - 1] + 1,
          prev[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y);
      }
      for (var j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    final distance = prev[b.length];
    return 1.0 - distance / (a.length > b.length ? a.length : b.length);
  }
}
