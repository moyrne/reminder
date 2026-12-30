import 'package:flutter/services.dart';

/// 读取本地提醒诊断日志与原生快照状态（纯本机读取，不涉及任何网络或敏感权限）。
class DiagnosticLogService {
  DiagnosticLogService({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel('com.moyrn.reminder/native_scheduler');

  final MethodChannel _channel;

  Future<List<Map<String, Object?>>> getLogs() async {
    final raw = await _channel.invokeListMethod<Object>('getDiagnosticLogs');
    if (raw == null) return const <Map<String, Object?>>[];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .toList(growable: false);
  }

  Future<Map<String, Object?>> getState() async {
    final raw = await _channel.invokeMethod<Object>('getDiagnosticState');
    if (raw is! Map) return <String, Object?>{};
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }

  Future<void> clearLogs() async {
    await _channel.invokeMethod<bool>('clearDiagnosticLogs');
  }
}
