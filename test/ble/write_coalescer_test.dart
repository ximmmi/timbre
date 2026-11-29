import 'dart:async';

import 'package:timbre/ble/write_coalescer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WriteCoalescer', () {
    test('dispatches first value immediately and coalesces burst to final value', () async {
      final sent = <int>[];
      final coalescer = WriteCoalescer<int>(
        minInterval: const Duration(milliseconds: 40),
        onSend: (v) async {
          sent.add(v);
        },
      );

      final futures = <Future<void>>[];
      for (var i = 1; i <= 10; i++) {
        futures.add(coalescer.add(i));
      }
      await Future.wait(futures);

      expect(sent.first, 1);
      expect(sent.last, 10);
      expect(sent.length, lessThan(10));
      coalescer.dispose();
    });

    test('cancel drops pending queued writes without sending them', () async {
      final sent = <int>[];
      final firstGate = Completer<void>();
      final coalescer = WriteCoalescer<int>(
        minInterval: const Duration(milliseconds: 50),
        onSend: (v) async {
          sent.add(v);
          if (v == 1) {
            await firstGate.future;
          }
        },
      );

      final f1 = coalescer.add(1);
      final f2 = coalescer.add(2);
      final f3 = coalescer.add(3);
      coalescer.cancel();
      firstGate.complete();

      await Future.wait([f1, f2, f3]);
      expect(sent, [1]);
      coalescer.dispose();
    });
  });
}
