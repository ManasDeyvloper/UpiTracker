import 'package:flutter/services.dart';

import 'models.dart';

/// Thin Dart wrapper around the Java MethodChannel "upi_expense/sms".
class SmsBridge {
  static const MethodChannel _channel = MethodChannel('upi_expense/sms');

  static Future<bool> hasPermission() async {
    final res = await _channel.invokeMethod<bool>('hasPermission');
    return res ?? false;
  }

  static Future<bool> requestPermission() async {
    final res = await _channel.invokeMethod<bool>('requestPermission');
    return res ?? false;
  }

  static Future<String?> getFilesDir() =>
      _channel.invokeMethod<String>('getFilesDir');

  static Future<int> getFirstInstallTime() async {
    final res = await _channel.invokeMethod<int>('getFirstInstallTime');
    return res ?? 0;
  }

  static Future<BackfillResult> fullRescan(int since) async {
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'fullRescan',
      {'since': since},
    );
    if (res == null) return const BackfillResult([], 0);
    final raw = (res['messages'] as List<dynamic>?) ?? [];
    final messages = raw
        .whereType<Map<dynamic, dynamic>>()
        .map(RawSms.fromJson)
        .toList();
    final maxDate = (res['maxDate'] as num?)?.toInt() ?? 0;
    return BackfillResult(messages, maxDate);
  }

  static Future<BackfillResult> drainAndBackfill(int lastSyncTs) async {
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'drainAndBackfill',
      {'lastSyncTs': lastSyncTs},
    );
    if (res == null) return const BackfillResult([], 0);
    final raw = (res['messages'] as List<dynamic>?) ?? [];
    final messages = raw
        .whereType<Map<dynamic, dynamic>>()
        .map(RawSms.fromJson)
        .toList();
    final maxDate = (res['maxDate'] as num?)?.toInt() ?? 0;
    return BackfillResult(messages, maxDate);
  }

  static Future<void> shareText(String text) async {
    await _channel.invokeMethod<bool>('shareText', {'text': text});
  }
}

class BackfillResult {
  final List<RawSms> messages;
  final int maxDate;

  const BackfillResult(this.messages, this.maxDate);
}
