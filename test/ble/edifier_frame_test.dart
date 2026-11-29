import 'dart:typed_data';

import 'package:timbre/ble/protocol/edifier_frame.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EdifierFrameCodec V2 & V1 encoding', () {
    test('encodes live-verified N300 V2 TX frames byte-for-byte', () {
      expect(
        EdifierFrameCodec.encodeTx(command: 0xD8).hexString,
        'AA EC D8 00 00 6E',
      );
      expect(
        EdifierFrameCodec.encodeTx(command: 0xC6).hexString,
        'AA EC C6 00 00 5C',
      );
      expect(
        EdifierFrameCodec.encodeTx(command: 0x66).hexString,
        'AA EC 66 00 00 FC',
      );
      expect(
        EdifierFrameCodec.encodeTx(command: 0x67, payload: [0x0F]).hexString,
        'AA EC 67 00 01 0F 0D',
      );
      expect(
        EdifierFrameCodec.encodeTx(command: 0x62, payload: [0x0F, 0x02]).hexString,
        'AA EC 62 00 02 0F 02 0B',
      );
      expect(
        EdifierFrameCodec.encodeTx(command: 0xC4, payload: [0x01]).hexString,
        'AA EC C4 00 01 01 5C',
      );
      expect(
        EdifierFrameCodec.encodeTx(
          command: 0x44,
          payload: [0x00, 0x00, 0x3E, 0x09],
        ).hexString,
        'AA EC 44 00 04 00 00 3E 09 25',
      );
      // Extended appCode 0xED
      expect(
        EdifierFrameCodec.encodeTx(
          command: 0x13,
          appCode: EdifierFrameCodec.appCodeExtended,
        ).hexString,
        'AA ED 13 00 00 AA',
      );
    });

    test('applies XOR 0xA5 encryption on payload only when encryptionMethod == 16', () {
      final frame = EdifierFrameCodec.encodeTx(
        command: 0x67,
        payload: [0x0F],
        encryptionMethod: EdifierFrameCodec.encryptionXorA5,
      );
      // 0x0F ^ 0xA5 = 0xAA; crc8 = (0xAA + 0xEC + 0x67 + 0x00 + 0x01 + 0xAA) & 0xFF = 0xA8
      expect(frame.hexString, 'AA EC 67 00 01 AA A8');
      expect(frame.payload, Uint8List.fromList([0x0F]));

      // Round-trip RX decryption
      final rxRaw = Uint8List.fromList([0xBB, 0xEC, 0x66, 0x00, 0x02, 0x10 ^ 0xA5, 0x0F ^ 0xA5, 0x00]);
      rxRaw[rxRaw.length - 1] = EdifierFrameCodec.computeV2Checksum(rxRaw, rxRaw.length - 1);

      final reassembler = EdifierFrameReassembler(
        encryptionMethod: EdifierFrameCodec.encryptionXorA5,
      );
      final parsed = reassembler.addChunk(rxRaw);
      expect(parsed.length, 1);
      expect(parsed.first.payload, Uint8List.fromList([0x10, 0x0F]));
    });

    test('encodes and decodes legacy V1 frames with 0x2019 CRC16 seed', () {
      final tx = EdifierFrameCodec.encodeTx(
        command: 0x66,
        payload: [0x01],
        version: EdifierProtocolVersion.v1,
      );
      // [0xAA, len=2, 0x66, 0x01, crcHi, crcLo]
      // crc16 = 0x2019 + 0xAA + 0x02 + 0x66 + 0x01 = 0x212C
      expect(tx.hexString, 'AA 02 66 01 21 2C');

      // RX V1 frame: [0xBB, len=3, 0x66, 0x10, 0x0E, crcHi, crcLo]
      final rx = <int>[0xBB, 0x03, 0x66, 0x10, 0x0E];
      final crc = EdifierFrameCodec.computeV1Checksum(rx);
      rx.addAll([(crc >> 8) & 0xFF, crc & 0xFF]);

      final reassembler = EdifierFrameReassembler(version: EdifierProtocolVersion.v1);
      final parsed = reassembler.addChunk(rx);
      expect(parsed.length, 1);
      expect(parsed.first.command, 0x66);
      expect(parsed.first.payload, Uint8List.fromList([0x10, 0x0E]));
    });

    test('chunks outbound frames according to negotiated ATT MTU', () {
      final raw = Uint8List.fromList(List<int>.generate(45, (i) => i));
      final chunks23 = EdifierFrameCodec.chunkForMtu(raw, mtu: 23);
      expect(chunks23.map((c) => c.length), [20, 20, 5]);

      final chunks200 = EdifierFrameCodec.chunkForMtu(raw, mtu: 200);
      expect(chunks200.length, 1);
      expect(chunks200.first.length, 45);
    });
  });

  group('EdifierFrameReassembler edge cases & N300 firmware quirks', () {
    test('parses live N300 5-byte 0x67 short ACK without stalling subsequent frames', () {
      final reassembler = EdifierFrameReassembler();

      // Exact live N300 short ACK: BB EC 67 01 0F
      final shortAckBytes = EdifierFrameCodec.fromHex('BB EC 67 01 0F');
      final f1 = reassembler.addChunk(shortAckBytes);
      expect(f1.length, 1);
      expect(f1.first.command, 0x67);
      expect(f1.first.isShortAck, isTrue);
      expect(f1.first.payload, Uint8List.fromList([0x01]));
      expect(reassembler.bufferedByteCount, 0);

      // Immediately followed by standard 0x66 response
      final volBytes = EdifierFrameCodec.fromHex('BB EC 66 00 02 10 0F 2E');
      final f2 = reassembler.addChunk(volBytes);
      expect(f2.length, 1);
      expect(f2.first.command, 0x66);
      expect(f2.first.isShortAck, isFalse);
      expect(f2.first.payload, Uint8List.fromList([0x10, 0x0F]));
    });

    test('parses 5-byte 0x67 short ACK concatenated with another V2 frame in one chunk', () {
      final reassembler = EdifierFrameReassembler();
      final combined = EdifierFrameCodec.fromHex(
        'BB EC 67 01 0F BB EC 66 00 02 10 0F 2E',
      );
      final frames = reassembler.addChunk(combined);
      expect(frames.length, 2);
      expect(frames[0].command, 0x67);
      expect(frames[0].isShortAck, isTrue);
      expect(frames[1].command, 0x66);
      expect(frames[1].payload, Uint8List.fromList([0x10, 0x0F]));
    });

    test('parses generalized 5-byte short ACKs for other write commands (0x85, 0x87, 0x62)', () {
      final reassembler = EdifierFrameReassembler();

      // Standalone 5-byte short ACK for 0x85 SmartLightSet: [BB, EC, 85, 01, crc8]
      const crc85 = (0xBB + 0xEC + 0x85 + 0x01) & 0xFF;
      final f85 = reassembler.addChunk([0xBB, 0xEC, 0x85, 0x01, crc85]);
      expect(f85.length, 1);
      expect(f85.first.command, 0x85);
      expect(f85.first.isShortAck, isTrue);
      expect(f85.first.payload, Uint8List.fromList([0x01]));

      // Concatenated 5-byte 0x87 short ACK + standard 0x86 response
      const crc87 = (0xBB + 0xEC + 0x87 + 0x01) & 0xFF;
      final combined = <int>[
        0xBB,
        0xEC,
        0x87,
        0x01,
        crc87,
        ...EdifierFrameCodec.fromHex('BB EC 86 00 02 02 01 32'),
      ];
      final frames = reassembler.addChunk(combined);
      expect(frames.length, 2);
      expect(frames[0].command, 0x87);
      expect(frames[0].isShortAck, isTrue);
      expect(frames[1].command, 0x86);
      expect(frames[1].payload, Uint8List.fromList([0x02, 0x01]));
    });

    test('still parses standard 7-byte V2 0x67 ACK intact or split 5B + 2B', () {
      final reassembler = EdifierFrameReassembler();
      final stdAck = EdifierFrameCodec.fromHex('BB EC 67 00 01 01 10');

      final part1 = reassembler.addChunk(stdAck.sublist(0, 5));
      expect(part1, isEmpty);
      final part2 = reassembler.addChunk(stdAck.sublist(5));
      expect(part2.length, 1);
      expect(part2.first.command, 0x67);
      expect(part2.first.isShortAck, isFalse);
      expect(part2.first.payload, Uint8List.fromList([0x01]));
    });

    test('reassembles fragmented 32-byte 0x43 Custom EQ response across 20B + 12B chunks', () {
      final reassembler = EdifierFrameReassembler();
      final full = EdifierFrameCodec.fromHex(
        'BB EC 43 00 1A 02 06 00 00 3E 06 01 00 FA 06 02 03 E8 06 03 0F A0 06 04 1F 40 06 05 3E 80 06 2E',
      );

      expect(reassembler.addChunk(full.sublist(0, 20)), isEmpty);
      expect(reassembler.bufferedByteCount, 20);

      final frames = reassembler.addChunk(full.sublist(20));
      expect(frames.length, 1);
      expect(frames.first.command, 0x43);
      expect(frames.first.payload.length, 26);
      expect(reassembler.bufferedByteCount, 0);
    });

    test('resyncs past leading garbage and bad-CRC bytes', () {
      final reassembler = EdifierFrameReassembler();
      final noisy = EdifierFrameCodec.fromHex(
        '00 FF BB 99 12 BB EC D5 00 01 00 7D',
      );
      final frames = reassembler.addChunk(noisy);
      expect(frames.length, 1);
      expect(frames.first.command, 0xD5);
      expect(frames.first.payload, Uint8List.fromList([0x00]));
    });

    test('resets stale partial buffer after timeout guard so stream cannot wedge', () {
      var now = DateTime(2026, 11, 29, 12, 0, 0);
      final reassembler = EdifierFrameReassembler(
        staleBufferTimeout: const Duration(milliseconds: 400),
        clock: () => now,
      );

      // Truncated bogus partial frame claiming 50 bytes
      expect(
        reassembler.addChunk(EdifierFrameCodec.fromHex('BB EC D8 00 32 01 02')),
        isEmpty,
      );
      expect(reassembler.bufferedByteCount, 7);

      // Advance clock past 400ms stale guard and send a fresh valid frame
      now = now.add(const Duration(milliseconds: 500));
      final frames = reassembler.addChunk(
        EdifierFrameCodec.fromHex('BB EC C6 00 03 01 00 00 71'),
      );
      expect(frames.length, 1);
      expect(frames.first.command, 0xC6);
      expect(frames.first.payload, Uint8List.fromList([0x01, 0x00, 0x00]));
    });
  });
}
