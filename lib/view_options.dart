import 'models.dart';

/// Sort and filter options for transaction lists.
/// Stored in AppSettings so choices survive app restarts.
class ViewOptions {
  static const String sortLatest = 'latest';
  static const String sortOldest = 'oldest';
  static const String sortAmountDesc = 'amount_desc';
  static const String sortAmountAsc = 'amount_asc';

  static const List<({String value, String label})> sortChoices = [
    (value: sortLatest, label: 'Latest first'),
    (value: sortOldest, label: 'Oldest first'),
    (value: sortAmountDesc, label: 'Amount: high to low'),
    (value: sortAmountAsc, label: 'Amount: low to high'),
  ];

  static const List<({String value, String label})> directionChoices = [
    (value: 'all', label: 'All'),
    (value: 'DEBIT', label: 'Paid'),
    (value: 'CREDIT', label: 'Received'),
  ];

  /// Stable key for an account: "BANK|last4" (or "|last4" when bank is unknown).
  static String accountKey(Transaction t) => '${t.bankCode ?? ''}|${t.accountLast4 ?? ''}';

  static String accountLabel(String key) {
    final parts = key.split('|');
    final bank = parts.isNotEmpty ? parts[0] : '';
    final last4 = parts.length > 1 ? parts[1] : '';
    if (last4.isEmpty) return bank.isEmpty ? 'Unknown account' : bank;
    return '${bank.isEmpty ? 'Account' : bank} ••••$last4';
  }

  /// Returns distinct account keys present in the transaction list, sorted for display.
  static List<String> accountOptions(List<Transaction> transactions) {
    final keys = <String>{};
    for (final t in transactions) {
      final k = accountKey(t);
      if (k != '|') keys.add(k);
    }
    final list = keys.toList()..sort();
    return list;
  }

  static List<Transaction> apply(
    List<Transaction> input, {
    required String sortBy,
    String accountFilter = '',
    String directionFilter = 'all',
  }) {
    final filtered = input.where((t) {
      if (t.status != 'SUCCESS') return false;
      if (accountFilter.isNotEmpty && accountKey(t) != accountFilter) return false;
      if (directionFilter != 'all' && t.direction != directionFilter) return false;
      return true;
    }).toList();

    int byDateDesc(Transaction a, Transaction b) =>
        (b.ts ?? b.createdAt).compareTo(a.ts ?? a.createdAt);

    filtered.sort((a, b) {
      switch (sortBy) {
        case sortOldest:
          final c = (a.ts ?? a.createdAt).compareTo(b.ts ?? b.createdAt);
          return c != 0 ? c : a.amountPaise.compareTo(b.amountPaise);
        case sortAmountDesc:
          final c = b.amountPaise.compareTo(a.amountPaise);
          return c != 0 ? c : byDateDesc(a, b);
        case sortAmountAsc:
          final c = a.amountPaise.compareTo(b.amountPaise);
          return c != 0 ? c : byDateDesc(a, b);
        case sortLatest:
        default:
          final c = byDateDesc(a, b);
          return c != 0 ? c : b.amountPaise.compareTo(a.amountPaise);
      }
    });
    return filtered;
  }
}
