import 'package:flutter/foundation.dart';

class Category {
  final String id;
  final String name;
  final int colorValue;
  final DateTime createdAt;
  final bool archived;

  const Category({
    required this.id,
    required this.name,
    required this.colorValue,
    required this.createdAt,
    this.archived = false,
  });

  factory Category.fromJson(Map<String, dynamic> json) => Category(
        id: json['id'] as String,
        name: json['name'] as String,
        colorValue: (json['colorValue'] as num).toInt(),
        createdAt: DateTime.fromMillisecondsSinceEpoch((json['createdAt'] as num).toInt()),
        archived: json['archived'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'colorValue': colorValue,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'archived': archived,
      };

  Category copyWith({String? name, int? colorValue, bool? archived}) => Category(
        id: id,
        name: name ?? this.name,
        colorValue: colorValue ?? this.colorValue,
        createdAt: createdAt,
        archived: archived ?? this.archived,
      );
}

class Transaction {
  final String id;
  final String dedupKey;
  final DateTime? ts;
  final String tsPrecision;
  final int amountPaise;
  final String direction; // DEBIT | CREDIT
  final String status; // SUCCESS | FAILED | PENDING
  final String txnType; // UPI | AUTOPAY | REFUND | CASHBACK | UNKNOWN
  final String counterparty;
  final String counterpartyRaw;
  final String? accountLast4;
  final String? bankCode;
  final String senderId;
  final String? upiRef;
  final String? categoryId;
  final String? suggestedCategoryId;
  final String? suggestionReason;
  final String categorySource; // user | suggestion | rule
  final int parseConf;
  final bool isRecurring;
  final int sourceCount;
  final DateTime createdAt;

  const Transaction({
    required this.id,
    required this.dedupKey,
    required this.ts,
    required this.tsPrecision,
    required this.amountPaise,
    required this.direction,
    required this.status,
    required this.txnType,
    required this.counterparty,
    required this.counterpartyRaw,
    this.accountLast4,
    this.bankCode,
    required this.senderId,
    this.upiRef,
    this.categoryId,
    this.suggestedCategoryId,
    this.suggestionReason,
    this.categorySource = 'none',
    required this.parseConf,
    this.isRecurring = false,
    this.sourceCount = 1,
    required this.createdAt,
  });

  bool get isDebit => direction == 'DEBIT';

  factory Transaction.fromJson(Map<String, dynamic> json) => Transaction(
        id: json['id'] as String,
        dedupKey: json['dedupKey'] as String,
        ts: json['ts'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch((json['ts'] as num).toInt()),
        tsPrecision: json['tsPrecision'] as String? ?? 'minute',
        amountPaise: (json['amountPaise'] as num).toInt(),
        direction: json['direction'] as String,
        status: json['status'] as String? ?? 'SUCCESS',
        txnType: json['txnType'] as String? ?? 'UNKNOWN',
        counterparty: json['counterparty'] as String? ?? 'Unknown',
        counterpartyRaw: json['counterpartyRaw'] as String? ?? '',
        accountLast4: json['accountLast4'] as String?,
        bankCode: json['bankCode'] as String?,
        senderId: json['senderId'] as String? ?? '',
        upiRef: json['upiRef'] as String?,
        categoryId: json['categoryId'] as String?,
        suggestedCategoryId: json['suggestedCategoryId'] as String?,
        suggestionReason: json['suggestionReason'] as String?,
        categorySource: json['categorySource'] as String? ?? 'none',
        parseConf: (json['parseConf'] as num?)?.toInt() ?? 5,
        isRecurring: json['isRecurring'] as bool? ?? false,
        sourceCount: (json['sourceCount'] as num?)?.toInt() ?? 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch((json['createdAt'] as num).toInt()),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'dedupKey': dedupKey,
        'ts': ts?.millisecondsSinceEpoch,
        'tsPrecision': tsPrecision,
        'amountPaise': amountPaise,
        'direction': direction,
        'status': status,
        'txnType': txnType,
        'counterparty': counterparty,
        'counterpartyRaw': counterpartyRaw,
        'accountLast4': accountLast4,
        'bankCode': bankCode,
        'senderId': senderId,
        'upiRef': upiRef,
        'categoryId': categoryId,
        'suggestedCategoryId': suggestedCategoryId,
        'suggestionReason': suggestionReason,
        'categorySource': categorySource,
        'parseConf': parseConf,
        'isRecurring': isRecurring,
        'sourceCount': sourceCount,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  Transaction copyWith({
    String? categoryId,
    String? suggestedCategoryId,
    String? suggestionReason,
    String? categorySource,
    bool? isRecurring,
    String? counterparty,
    String? counterpartyRaw,
    String? accountLast4,
    String? bankCode,
    String? upiRef,
    DateTime? ts,
    String? tsPrecision,
    int? sourceCount,
  }) =>
      Transaction(
        id: id,
        dedupKey: dedupKey,
        ts: ts ?? this.ts,
        tsPrecision: tsPrecision ?? this.tsPrecision,
        amountPaise: amountPaise,
        direction: direction,
        status: status,
        txnType: txnType,
        counterparty: counterparty ?? this.counterparty,
        counterpartyRaw: counterpartyRaw ?? this.counterpartyRaw,
        accountLast4: accountLast4 ?? this.accountLast4,
        bankCode: bankCode ?? this.bankCode,
        senderId: senderId,
        upiRef: upiRef ?? this.upiRef,
        categoryId: categoryId ?? this.categoryId,
        suggestedCategoryId: suggestedCategoryId ?? this.suggestedCategoryId,
        suggestionReason: suggestionReason ?? this.suggestionReason,
        categorySource: categorySource ?? this.categorySource,
        parseConf: parseConf,
        isRecurring: isRecurring ?? this.isRecurring,
        sourceCount: sourceCount ?? this.sourceCount,
        createdAt: createdAt,
      );
}

class MerchantMemory {
  final String alias;
  final String categoryId;
  final int hitCount;
  final DateTime lastSeenTs;
  final bool userConfirmed;

  const MerchantMemory({
    required this.alias,
    required this.categoryId,
    required this.hitCount,
    required this.lastSeenTs,
    this.userConfirmed = true,
  });

  factory MerchantMemory.fromJson(Map<String, dynamic> json) => MerchantMemory(
        alias: json['alias'] as String,
        categoryId: json['categoryId'] as String,
        hitCount: (json['hitCount'] as num?)?.toInt() ?? 1,
        lastSeenTs: DateTime.fromMillisecondsSinceEpoch((json['lastSeenTs'] as num).toInt()),
        userConfirmed: json['userConfirmed'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'alias': alias,
        'categoryId': categoryId,
        'hitCount': hitCount,
        'lastSeenTs': lastSeenTs.millisecondsSinceEpoch,
        'userConfirmed': userConfirmed,
      };
}

class RawSms {
  final String sender;
  final String body;
  final int date;

  const RawSms({required this.sender, required this.body, required this.date});

  factory RawSms.fromJson(Map<dynamic, dynamic> json) => RawSms(
        sender: json['sender'] as String? ?? '',
        body: json['body'] as String? ?? '',
        date: (json['date'] as num?)?.toInt() ?? 0,
      );
}

class AppSettings {
  final int lastSyncTs;
  final int schemaVersion;
  final int parserVersion;
  final int themeSeed;
  final String themeMode; // system | light | dark
  final String sortBy; // latest | oldest | amount_desc | amount_asc
  final String accountFilter; // '' = all, else "BANK|last4"
  final String directionFilter; // all | DEBIT | CREDIT
  final int minSmsDate; // SMS at or after this epoch-ms are eligible (app install time)
  final int rebuildVersion;

  const AppSettings({
    this.lastSyncTs = 0,
    this.schemaVersion = 1,
    this.parserVersion = 1,
    this.themeSeed = 0xFF2E7D32,
    this.themeMode = 'system',
    this.sortBy = 'latest',
    this.accountFilter = '',
    this.directionFilter = 'all',
    this.minSmsDate = 0,
    this.rebuildVersion = 0,
  });

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        lastSyncTs: (json['lastSyncTs'] as num?)?.toInt() ?? 0,
        schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
        parserVersion: (json['parserVersion'] as num?)?.toInt() ?? 1,
        themeSeed: (json['themeSeed'] as num?)?.toInt() ?? 0xFF2E7D32,
        themeMode: json['themeMode'] as String? ?? 'system',
        sortBy: json['sortBy'] as String? ?? 'latest',
        accountFilter: json['accountFilter'] as String? ?? '',
        directionFilter: json['directionFilter'] as String? ?? 'all',
        minSmsDate: (json['minSmsDate'] as num?)?.toInt() ?? 0,
        rebuildVersion: (json['rebuildVersion'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'lastSyncTs': lastSyncTs,
        'schemaVersion': schemaVersion,
        'parserVersion': parserVersion,
        'themeSeed': themeSeed,
        'themeMode': themeMode,
        'sortBy': sortBy,
        'accountFilter': accountFilter,
        'directionFilter': directionFilter,
        'minSmsDate': minSmsDate,
        'rebuildVersion': rebuildVersion,
      };

  AppSettings copyWith({
    int? themeSeed,
    String? themeMode,
    int? lastSyncTs,
    String? sortBy,
    String? accountFilter,
    String? directionFilter,
    int? minSmsDate,
    int? rebuildVersion,
  }) =>
      AppSettings(
        lastSyncTs: lastSyncTs ?? this.lastSyncTs,
        schemaVersion: schemaVersion,
        parserVersion: parserVersion,
        themeSeed: themeSeed ?? this.themeSeed,
        themeMode: themeMode ?? this.themeMode,
        sortBy: sortBy ?? this.sortBy,
        accountFilter: accountFilter ?? this.accountFilter,
        directionFilter: directionFilter ?? this.directionFilter,
        minSmsDate: minSmsDate ?? this.minSmsDate,
        rebuildVersion: rebuildVersion ?? this.rebuildVersion,
      );
}

@immutable
class Suggestion {
  final String categoryId;
  final double confidence;
  final String reason;

  const Suggestion({
    required this.categoryId,
    required this.confidence,
    required this.reason,
  });
}
