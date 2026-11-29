import 'package:flutter/foundation.dart';

/// Diagnostic log category for BLE connection & packet activity.
enum BleLogLevel {
  info,
  tx,
  rx,
  heartbeat,
  warn,
  error,
}

/// Timestamped BLE connection or packet event entry shown in Diagnostics.
@immutable
class BleLogEntry {
  const BleLogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
    this.hexPayload,
    this.rssi,
  });

  final DateTime timestamp;
  final BleLogLevel level;
  final String message;
  final String? hexPayload;
  final int? rssi;

  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    final s = timestamp.second.toString().padLeft(2, '0');
    final ms = timestamp.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }

  String get levelTag => switch (level) {
        BleLogLevel.info => 'INFO',
        BleLogLevel.tx => 'TX',
        BleLogLevel.rx => 'RX',
        BleLogLevel.heartbeat => 'PING',
        BleLogLevel.warn => 'WARN',
        BleLogLevel.error => 'ERR',
      };
}
