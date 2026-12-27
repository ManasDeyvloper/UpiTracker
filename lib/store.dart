import 'dart:convert';
import 'dart:io';

import 'dedup.dart';
import 'models.dart';
import 'sms_parser.dart';
import 'suggestions.dart';
import 'view_options.dart';

/// Local-only JSON store in the app's private files directory.
/// Writes are atomic (write .tmp, then rename). No network, no raw SMS bodies.
class Store {
  final Directory dir;
  late final File _txnsFile;
  late final File _catsFile;
  late final File _memFile;
  late final File _settingsFile;

  List<Transaction> _transactions = [];
  List<Category> _categories = [];
  Map<String, MerchantMemory> _memory = {};
  AppSettings _settings = const AppSettings();

  Store(this.dir) {
    _txnsFile = File('${dir.path}/transactions.json');
    _catsFile = File('${dir.path}/categories.json');
    _memFile = File('${dir.path}/merchant_memory.json');
    _settingsFile = File('${dir.path}/settings.json');
  }

  List<Transaction> get transactions => List.unmodifiable(_transactions);
  List<Category> get categories => List.unmodifiable(_categories);
  Map<String, MerchantMemory> get memory => Map.unmodifiable(_memory);
  AppSettings get settings => _settings;

  Future<void> load() async {
    if (!dir.existsSync()) dir.createSync(recursive: true);
    _transactions = _readList(_txnsFile)
        .map((e) => Transaction.fromJson(e as Map<String, dynamic>))
        .toList();
    _transactions.sort((a, b) => (b.ts ?? b.createdAt).compareTo(a.ts ?? a.createdAt));
    _categories = _readList(_catsFile)
        .map((e) => Category.fromJson(e as Map<String, dynamic>))
        .toList();
    final memRaw = _readMap(_memFile);
    _memory = memRaw.map((k, v) => MapEntry(
          k,
          MerchantMemory.fromJson(v as Map<String, dynamic>),
        ));
    final settingsRaw = _readMap(_settingsFile);
    if (settingsRaw.isNotEmpty) {
      _settings = AppSettings.fromJson(settingsRaw.cast<String, dynamic>());
    }
  }

  Future<void> _saveAll() async {
    await _writeJson(_txnsFile, _transactions.map((t) => t.toJson()).toList());
    await _writeJson(_catsFile, _categories.map((c) => c.toJson()).toList());
    await _writeJson(
        _memFile, _memory.map((k, v) => MapEntry(k, v.toJson())));
    await _writeJson(_settingsFile, _settings.toJson());
  }

  /// Parses, deduplicates, computes suggestions, and persists incoming SMS.
  /// Returns the number of newly added transactions (excluding merges).
  Future<int> ingest(List<RawSms> messages, {int? maxDate}) async {
    final parser = SmsParser();
    final merger = TransactionMerger();
    for (final t in _transactions) {
      // Seed merger with existing rows so incoming SMS merge across app restarts.
      merger.seed(t);
    }
    var added = 0;
    final minDate = _settings.minSmsDate;
    for (final sms in messages) {
      // Never include payments from before the app was installed.
      if (minDate > 0 && sms.date < minDate) continue;
      final parsed = parser.parse(sms);
      if (parsed.outcome != ParseOutcome.success) continue;
      final before = merger.transactions.length;
      final candidateDraft = Transaction(
        id: 'draft',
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
        parseConf: parsed.confidence,
        createdAt: DateTime.fromMillisecondsSinceEpoch(parsed.smsDate),
      );
      final suggestion = SuggestionEngine.suggest(
        txn: candidateDraft,
        history: _transactions,
        memory: _memory,
        categories: _categories,
      );
      merger.add(
        parsed,
        suggestedCategoryId: suggestion != null &&
                suggestion.confidence >= SuggestionEngine.minDisplayConfidence
            ? suggestion.categoryId
            : null,
        suggestionReason: suggestion?.reason,
      );
      if (merger.transactions.length > before) added++;
    }

    // Preserve user-confirmed categories on merged rows.
    final oldById = {for (final t in _transactions) t.id: t};
    final finalList = merger.transactions.map((t) {
      final old = oldById[t.id];
      if (old != null && old.categoryId != null && t.categoryId == null) {
        return t.copyWith(
          categoryId: old.categoryId,
          categorySource: old.categorySource,
        );
      }
      return t;
    }).toList();
    _transactions = ViewOptions.apply(finalList, sortBy: ViewOptions.sortLatest);
    _refreshRecurringFlags();
    if (maxDate != null && maxDate > _settings.lastSyncTs) {
      _settings = _settings.copyWith(lastSyncTs: maxDate);
    }
    await _saveAll();
    return added;
  }

  /// Repairs previously stored entries whose parsed date was in the future
  /// (e.g. a value/validity date embedded in an SMS). Uses the time the SMS
  /// was ingested (createdAt) as the closest available receive timestamp.
  Future<int> repairFutureDates() async {
    final limit = DateTime.now().add(const Duration(minutes: 5));
    var fixed = 0;
    _transactions = _transactions.map((t) {
      final ts = t.ts;
      if (ts != null && ts.isAfter(limit)) {
        fixed++;
        return t.copyWith(ts: t.createdAt, tsPrecision: 'minute');
      }
      return t;
    }).toList();
    if (fixed > 0) await _saveAll();
    return fixed;
  }

  Future<void> setTheme({required int seed, String? mode}) async {
    _settings = _settings.copyWith(themeSeed: seed, themeMode: mode);
    await _saveAll();
  }

  Future<void> setMinSmsDate(int minDate) async {
    _settings = _settings.copyWith(minSmsDate: minDate);
    await _saveAll();
  }

  Future<void> setViewOptions({
    String? sortBy,
    String? accountFilter,
    String? directionFilter,
  }) async {
    _settings = _settings.copyWith(
      sortBy: sortBy,
      accountFilter: accountFilter,
      directionFilter: directionFilter,
    );
    await _saveAll();
  }

  /// Rebuilds every transaction from the SMS inbox while preserving user-assigned
  /// categories (matched by UPI ref, then amount + counterparty + day).
  Future<int> rebuildFromSms(
    List<RawSms> messages, {
    required int minSmsDate,
    required int maxDate,
    required int rebuildVersion,
  }) async {
    final byRef = <String, String>{};
    final byFallback = <String, String>{};
    for (final t in _transactions) {
      if (t.categoryId == null) continue;
      if (t.upiRef != null && t.upiRef!.isNotEmpty) {
        byRef[t.upiRef!] = t.categoryId!;
      }
      final day = t.ts == null
          ? ''
          : '${t.ts!.year}${t.ts!.month.toString().padLeft(2, '0')}${t.ts!.day.toString().padLeft(2, '0')}';
      byFallback[
          '${t.direction}|${t.amountPaise}|${SmsParser.cleanForDedup(t.counterparty)}|$day'] =
          t.categoryId!;
    }

    _transactions = [];
    _memory = {};
    _settings = _settings.copyWith(
      lastSyncTs: 0,
      minSmsDate: minSmsDate,
      rebuildVersion: rebuildVersion,
    );
    await ingest(messages, maxDate: maxDate);

    var restored = 0;
    _transactions = _transactions.map((t) {
      String? cat;
      if (t.upiRef != null) cat = byRef[t.upiRef];
      if (cat == null && t.ts != null) {
        final day =
            '${t.ts!.year}${t.ts!.month.toString().padLeft(2, '0')}${t.ts!.day.toString().padLeft(2, '0')}';
        cat = byFallback[
            '${t.direction}|${t.amountPaise}|${SmsParser.cleanForDedup(t.counterparty)}|$day'];
      }
      if (cat == null || !_categories.any((c) => c.id == cat)) return t;
      restored++;
      return t.copyWith(categoryId: cat, categorySource: 'user');
    }).toList();
    await _saveAll();
    return restored;
  }

  Future<Category> createCategory(String name, {int colorValue = 0xFF4CAF50}) async {
    final cat = Category(
      id: 'cat_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      colorValue: colorValue,
      createdAt: DateTime.now(),
    );
    _categories.add(cat);
    await _saveAll();
    return cat;
  }

  Future<void> renameCategory(String id, String name) async {
    final idx = _categories.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    _categories[idx] = _categories[idx].copyWith(name: name.trim());
    await _saveAll();
  }

  Future<void> archiveCategory(String id) async {
    final idx = _categories.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    _categories[idx] = _categories[idx].copyWith(archived: true);
    await _saveAll();
  }

  Future<void> updateCategory(String id, String name, int colorValue) async {
    final idx = _categories.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    _categories[idx] = _categories[idx].copyWith(name: name.trim(), colorValue: colorValue);
    await _saveAll();
  }

  /// Deletes a category and returns its transactions to "Needs category".
  Future<void> deleteCategory(String id) async {
    _categories.removeWhere((c) => c.id == id);
    _transactions = _transactions.map((t) {
      if (t.categoryId != id) return t;
      return t.copyWith(categoryId: null, categorySource: 'none');
    }).toList();
    _memory.removeWhere((_, m) => m.categoryId == id);
    await _saveAll();
  }

  /// Assigns a category and trains offline memory (merchant + amount bucket).
  Future<void> assignCategory(String txnId, String categoryId) async {
    final idx = _transactions.indexWhere((t) => t.id == txnId);
    if (idx < 0) return;
    final txn = _transactions[idx];
    _transactions[idx] = txn.copyWith(
      categoryId: categoryId,
      categorySource: 'user',
      suggestedCategoryId: null,
      suggestionReason: null,
    );
    final norm = SuggestionEngine.normalizeMerchant(txn.counterparty);
    if (norm.isNotEmpty && norm != 'unknown') {
      _memory[norm] = MerchantMemory(
        alias: norm,
        categoryId: categoryId,
        hitCount: (_memory[norm]?.hitCount ?? 0) + 1,
        lastSeenTs: DateTime.now(),
      );
    }
    final amtKey = SuggestionEngine.amountKey(txn.direction, txn.amountPaise);
    _memory[amtKey] = MerchantMemory(
      alias: amtKey,
      categoryId: categoryId,
      hitCount: (_memory[amtKey]?.hitCount ?? 0) + 1,
      lastSeenTs: DateTime.now(),
    );
    _refreshRecurringFlags();
    await _saveAll();
  }

  Future<void> clearAll() async {
    _transactions = [];
    _memory = {};
    _settings = const AppSettings();
    await _saveAll();
  }

  String exportJson() => const JsonEncoder.withIndent('  ').convert({
        'exportedAt': DateTime.now().toIso8601String(),
        'categories': _categories.map((c) => c.toJson()).toList(),
        'transactions': _transactions.map((t) => t.toJson()).toList(),
      });

  String exportCsv() {
    final buf = StringBuffer();
    buf.writeln('date,direction,amount_paise,counterparty,account_last4,bank,upi_ref,category');
    final catNames = {for (final c in _categories) c.id: c.name};
    for (final t in _transactions) {
      final cells = [
        t.ts?.toIso8601String() ?? '',
        t.direction,
        t.amountPaise.toString(),
        t.counterparty,
        t.accountLast4 ?? '',
        t.bankCode ?? '',
        t.upiRef ?? '',
        t.categoryId == null ? '' : (catNames[t.categoryId] ?? t.categoryId!),
      ];
      buf.writeln(cells.map(_csvEscape).join(','));
    }
    return buf.toString();
  }

  static String _csvEscape(String s) {
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  void _refreshRecurringFlags() {
    final groups = <String, List<Transaction>>{};
    for (final t in _transactions) {
      if (t.status != 'SUCCESS') continue;
      final norm = SuggestionEngine.normalizeMerchant(t.counterparty);
      final key = '$norm|${t.direction}|${(t.amountPaise / 100).round()}';
      groups.putIfAbsent(key, () => []).add(t);
    }
    final recurringIds = <String>{};
    for (final g in groups.values) {
      if (g.length < 3) continue;
      final times = g.map((t) => t.ts ?? t.createdAt).toList()..sort();
      final gaps = <double>[];
      for (var i = 1; i < times.length; i++) {
        gaps.add(times[i].difference(times[i - 1]).inDays.abs().toDouble());
      }
      final mean = gaps.reduce((a, b) => a + b) / gaps.length;
      if (mean <= 0) continue;
      final variance =
          gaps.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / gaps.length;
      if (variance <= 0) continue;
      final cv = _sqrtApprox(variance) / mean;
      if (cv < 0.25) {
        for (final t in g) {
          recurringIds.add(t.id);
        }
      }
    }
    _transactions = _transactions
        .map((t) => recurringIds.contains(t.id) ? t.copyWith(isRecurring: true) : t)
        .toList();
  }

  static double _sqrtApprox(double x) {
    var g = x / 2 + 1;
    for (var i = 0; i < 25; i++) {
      g = (g + x / g) / 2;
    }
    return g;
  }

  static List<dynamic> _readList(File file) {
    if (!file.existsSync()) return [];
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is List ? decoded : [];
    } catch (_) {
      return [];
    }
  }

  static Map<String, dynamic> _readMap(File file) {
    if (!file.existsSync()) return {};
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map
          ? decoded.map((k, v) => MapEntry(k.toString(), v))
          : {};
    } catch (_) {
      return {};
    }
  }

  static Future<void> _writeJson(File file, Object data) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data));
    if (file.existsSync()) await file.delete();
    await tmp.rename(file.path);
  }
}
