import 'models.dart';
import 'sms_parser.dart';

/// Deterministic, offline category suggestion engine.
/// Never auto-assigns: the UI always asks the user to accept or pick a category.
class SuggestionEngine {
  static const double minDisplayConfidence = 0.55;

  static String normalizeMerchant(String raw) {
    var s = raw.toLowerCase();
    s = s.replaceAll(RegExp(r'@.*$'), '');
    s = s.replaceAll(RegExp(r'\b(?:pvt\.?\s*ltd\.?|ltd\.?|india|payments?|services?|upi|pay)\b'), ' ');
    s = s.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return s.replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Key for amount-only recurrence, e.g. the same ₹15 debit repeated.
  static String amountKey(String direction, int amountPaise) =>
      'amt:$direction:$amountPaise';

  static Suggestion? suggest({
    required Transaction txn,
    required List<Transaction> history,
    required Map<String, MerchantMemory> memory,
    required List<Category> categories,
  }) {
    if (txn.status != 'SUCCESS') return null;
    final validIds = categories.where((c) => !c.archived).map((c) => c.id).toSet();
    if (validIds.isEmpty) return null;

    final normMerchant = normalizeMerchant(txn.counterparty);
    final others = history
        .where((t) => t.id != txn.id && t.status == 'SUCCESS' && t.direction == txn.direction)
        .toList()
      ..sort((a, b) => (b.ts?.millisecondsSinceEpoch ?? b.createdAt.millisecondsSinceEpoch)
          .compareTo(a.ts?.millisecondsSinceEpoch ?? a.createdAt.millisecondsSinceEpoch));

    // Tier A: exact user-confirmed memory for this merchant or amount bucket.
    final exactMemory = memory[normMerchant] ??
        (normMerchant.isNotEmpty ? memory['exact:$normMerchant'] : null) ??
        memory[amountKey(txn.direction, txn.amountPaise)];
    if (exactMemory != null && validIds.contains(exactMemory.categoryId)) {
      final isAmountMemory = exactMemory.alias.startsWith('amt:');
      String reason = 'You categorised this before';
      if (isAmountMemory) {
        final matches = others.where((t) => _amountClose(t.amountPaise, txn.amountPaise));
        final last = matches.isEmpty ? null : matches.first;
        if (last != null) {
          reason = 'Last ${SmsParser.formatRupees(txn.amountPaise)} went to ${last.counterparty}';
        }
      }
      return Suggestion(
        categoryId: exactMemory.categoryId,
        confidence: 0.95,
        reason: reason,
      );
    }

    // Tier B: fuzzy merchant memory.
    for (final entry in memory.entries) {
      if (!validIds.contains(entry.value.categoryId) || entry.key.startsWith('amt:')) continue;
      final key = entry.key.replaceFirst('exact:', '');
      if (key.isEmpty || normMerchant.isEmpty) continue;
      if (jaroWinkler(key, normMerchant) >= 0.90) {
        return Suggestion(
          categoryId: entry.value.categoryId,
          confidence: 0.88,
          reason: 'Similar to a merchant you categorised',
        );
      }
    }

    // Tier C / D: weighted history (same merchant, or same amount).
    final merchantMatches = <Transaction>[];
    final amountMatches = <Transaction>[];
    for (final t in others) {
      final tNorm = normalizeMerchant(t.counterparty);
      final sameMerchant = normMerchant.isNotEmpty &&
          tNorm.isNotEmpty &&
          jaroWinkler(tNorm, normMerchant) >= 0.85;
      final sameAmount = _amountClose(t.amountPaise, txn.amountPaise);
      if (sameMerchant) merchantMatches.add(t);
      if (sameAmount && (sameMerchant || txn.amountPaise == t.amountPaise)) {
        amountMatches.add(t);
      }
    }

    // Tier C: same merchant + amount (±₹1), highest confidence from history.
    final sameMerchantAndAmount =
        merchantMatches.where((t) => _amountClose(t.amountPaise, txn.amountPaise)).toList();
    if (sameMerchantAndAmount.isNotEmpty) {
      final s = _weightedCategory(sameMerchantAndAmount, validIds, txn.ts);
      if (s != null) {
        return Suggestion(
          categoryId: s.$1,
          confidence: 0.82,
          reason: 'Last ${SmsParser.formatRupees(txn.amountPaise)} to ${txn.counterparty}',
        );
      }
    }

    // Tier D: amount-only recurrence — the core ₹15 example.
    if (amountMatches.isNotEmpty) {
      final s = _weightedCategory(amountMatches, validIds, txn.ts);
      if (s != null) {
        final regular = _isRegularInterval(amountMatches, txn.ts);
        final conf = regular ? 0.72 : 0.65;
        final last = amountMatches.first;
        return Suggestion(
          categoryId: s.$1,
          confidence: conf,
          reason: 'Last ${SmsParser.formatRupees(txn.amountPaise)} went to ${last.counterparty}',
        );
      }
    }

    // Tier C2: same merchant, any amount.
    if (merchantMatches.isNotEmpty) {
      final s = _weightedCategory(merchantMatches, validIds, txn.ts);
      if (s != null && s.$2 >= 0.55) {
        return Suggestion(
          categoryId: s.$1,
          confidence: 0.70,
          reason: 'Usually this merchant',
        );
      }
    }

    // Tier E: offline keyword bootstrap.
    final kw = _keywordCategory(normMerchant, validIds);
    if (kw != null) {
      return Suggestion(
        categoryId: kw,
        confidence: 0.55,
        reason: 'Matched merchant name',
      );
    }
    return null;
  }

  static (String, double)? _weightedCategory(
      List<Transaction> items, Set<String> validIds, DateTime? now) {
    final ref = now ?? DateTime.now();
    final weights = <String, double>{};
    var total = 0.0;
    for (final t in items) {
      final id = t.categoryId;
      if (id == null || !validIds.contains(id)) continue;
      final ts = t.ts ?? t.createdAt;
      final ageDays = ref.difference(ts).inDays.abs().toDouble();
      final w = _exp(-ageDays / 90.0);
      weights[id] = (weights[id] ?? 0) + w;
      total += w;
    }
    if (total <= 0 || weights.isEmpty) return null;
    var best = '';
    var bestW = 0.0;
    for (final e in weights.entries) {
      if (e.value > bestW) {
        bestW = e.value;
        best = e.key;
      }
    }
    final consistency = bestW / total;
    if (consistency < 0.70) return null;
    return (best, consistency);
  }

  static bool _amountClose(int a, int b) {
    final diff = (a - b).abs();
    return diff <= 100 || diff <= b * 0.01;
  }

  static bool _isRegularInterval(List<Transaction> items, DateTime? now) {
    if (items.length < 3) return false;
    final sorted = [...items]
        .map((t) => t.ts ?? t.createdAt)
        .toList()
      ..sort();
    final gaps = <double>[];
    for (var i = 1; i < sorted.length; i++) {
      gaps.add(sorted[i].difference(sorted[i - 1]).inDays.abs().toDouble());
    }
    if (gaps.isEmpty) return false;
    final mean = gaps.reduce((a, b) => a + b) / gaps.length;
    if (mean <= 0) return false;
    final variance = gaps.map((g) => (g - mean) * (g - mean)).reduce((a, b) => a + b) / gaps.length;
    final cv = _sqrt(variance) / mean;
    return cv < 0.25;
  }

  static String? _keywordCategory(String norm, Set<String> validIds) {
    final byName = <String, List<String>>{
      'food': ['swiggy', 'zomato', 'zepto', 'blinkit', 'coffee', 'tea', 'restaurant', 'cafe', 'pizza', 'dominos', 'kfc', 'mc donald'],
      'groceries': ['bigbasket', 'dmart', 'fresh', 'grocery', 'vegetable', 'milk', 'atta'],
      'transport': ['uber', 'ola', 'rapido', 'metro', 'petrol', 'fuel', 'irctc', 'railway', 'bus', 'auto'],
      'recharge': ['jio', 'airtel', 'vodafone', 'idea', 'recharge', 'broadband', 'fiber'],
      'bills': ['electricity', 'water bill', 'gas', 'broadband', 'rent', 'maintenance'],
      'entertainment': ['netflix', 'prime video', 'spotify', 'hotstar', 'bookmyshow', 'cinema', 'youtube'],
      'health': ['pharmacy', 'medicine', 'hospital', 'clinic', 'apollo', 'lab'],
      'shopping': ['amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'nykaa'],
      'income': ['salary', 'refund', 'cashback'],
    };
    for (final entry in byName.entries) {
      if (validIds.contains(entry.key) &&
          entry.value.any((kw) => norm.contains(kw))) {
        return entry.key;
      }
    }
    return null;
  }

  static double _exp(double x) {
    // Small Taylor series is enough for x <= 0 (ageDays / 90).
    var term = 1.0;
    var sum = 1.0;
    for (var i = 1; i <= 12; i++) {
      term *= x / i;
      sum += term;
    }
    return sum < 0 ? 0 : sum;
  }

  static double _sqrt(double x) {
    if (x <= 0) return 0;
    var guess = x / 2 + 1;
    for (var i = 0; i < 30; i++) {
      guess = (guess + x / guess) / 2;
    }
    return guess;
  }

  /// Standard Jaro-Winkler similarity in [0, 1].
  static double jaroWinkler(String s1, String s2) {
    if (s1 == s2) return 1.0;
    if (s1.isEmpty || s2.isEmpty) return 0.0;
    final maxLen = s1.length > s2.length ? s1.length : s2.length;
    final matchDistance = (maxLen ~/ 2) - 1;
    if (matchDistance < 0) return 0.0;

    final m1 = List<bool>.filled(s1.length, false);
    final m2 = List<bool>.filled(s2.length, false);
    var matches = 0;
    for (var i = 0; i < s1.length; i++) {
      final start = i > matchDistance ? i - matchDistance : 0;
      final end = i + matchDistance + 1 < s2.length ? i + matchDistance + 1 : s2.length;
      for (var j = start; j < end; j++) {
        if (!m2[j] && s1.codeUnitAt(i) == s2.codeUnitAt(j)) {
          m1[i] = true;
          m2[j] = true;
          matches++;
          break;
        }
      }
    }
    if (matches == 0) return 0.0;
    var transpositions = 0;
    var k = 0;
    for (var i = 0; i < s1.length; i++) {
      if (!m1[i]) continue;
      while (!m2[k]) k++;
      if (s1.codeUnitAt(i) != s2.codeUnitAt(k)) transpositions++;
      k++;
    }
    final m = matches.toDouble();
    final jaro = (m / s1.length + m / s2.length + (m - transpositions / 2) / m) / 3;
    var prefix = 0;
    final maxPrefix = 4;
    for (var i = 0; i < s1.length && i < s2.length && i < maxPrefix; i++) {
      if (s1.codeUnitAt(i) == s2.codeUnitAt(i)) prefix++;
      else break;
    }
    return jaro + prefix * 0.1 * (1 - jaro);
  }
}
