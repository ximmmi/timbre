import 'dart:typed_data';

/// Protocol framing version used by Edifier BLE speakers.
enum EdifierProtocolVersion {
  /// Legacy V1 framing: `[0xAA/0xBB][len=payload+1][cmd][payload...][crc16Hi][crc16Lo]`.
  v1,

  /// Standard V2 framing (N300 / M60 & nearly all modern speakers):
  /// `[0xAA/0xBB][appCode][cmd][lenHi][lenLo][payload...][crc8]`.
  v2,
}

/// Decoded or encoded Edifier BLE protocol frame.
class EdifierFrame {
  const EdifierFrame({
    required this.header,
    required this.appCode,
    required this.command,
    required this.payload,
    required this.rawBytes,
    this.version = EdifierProtocolVersion.v2,
    this.isShortAck = false,
  });

  final int header;
  final int appCode;
  final int command;

  /// Plaintext (already decrypted) payload bytes.
  final Uint8List payload;

  /// Raw wire bytes as transmitted or received (including header, length, CRC).
  final Uint8List rawBytes;

  final EdifierProtocolVersion version;

  /// True for firmware 5-byte short ACKs (`BB EC|ED <cmd> <status> <crc8>`,
  /// e.g. live N300-26版 `1.0.0` `0x67` VolumeSet) where the 2-byte length field is omitted.
  final bool isShortAck;

  bool get isResponse =>
      header == EdifierFrameCodec.rxHeader ||
      header == EdifierFrameCodec.rxHeaderOld;

  String get hexString => EdifierFrameCodec.toHex(rawBytes);

  @override
  String toString() =>
      'EdifierFrame(hdr=0x${header.toRadixString(16)}, '
      'app=0x${appCode.toRadixString(16)}, '
      'cmd=0x${command.toRadixString(16)}, '
      'len=${payload.length}${isShortAck ? ', shortAck' : ''})';
}

/// Byte-level encoder, checksum, XOR encryption, and MTU chunking for Edifier BLE frames.
class EdifierFrameCodec {
  const EdifierFrameCodec._();

  static const int txHeader = 0xAA;
  static const int rxHeader = 0xBB;
  static const int rxHeaderOld = 0xCC;

  static const int appCodeStandard = 0xEC;
  static const int appCodeExtended = 0xED;
  static const int appCodeCase = 0x06;

  static const int encryptionNone = 0;
  static const int encryptionXorA5 = 16;
  static const int xorMask = 0xA5;

  static const int v1CrcSeed = 0x2019;

  /// Computes V2 arithmetic 8-bit checksum (`sum(bytes[0..end-1]) & 0xFF`).
  static int computeV2Checksum(List<int> bytes, [int? end]) {
    final limit = end ?? bytes.length;
    var sum = 0;
    for (var i = 0; i < limit; i++) {
      sum = (sum + (bytes[i] & 0xFF)) & 0xFF;
    }
    return sum;
  }

  /// Computes V1 arithmetic 16-bit checksum (`(0x2019 + sum(bytes[0..end-1])) & 0xFFFF`).
  static int computeV1Checksum(List<int> bytes, [int? end]) {
    final limit = end ?? bytes.length;
    var sum = v1CrcSeed;
    for (var i = 0; i < limit; i++) {
      sum = (sum + (bytes[i] & 0xFF)) & 0xFFFF;
    }
    return sum;
  }

  /// Applies payload transformation (currently XOR `0xA5` for `encryptionMethod == 16`,
  /// e.g. S3000MKII; identity for `0`). Symmetric for encrypt & decrypt.
  static Uint8List transformPayload(
    List<int> payload, {
    int encryptionMethod = encryptionNone,
  }) {
    if (payload.isEmpty) return Uint8List(0);
    if (encryptionMethod == encryptionXorA5) {
      final out = Uint8List(payload.length);
      for (var i = 0; i < payload.length; i++) {
        out[i] = (payload[i] ^ xorMask) & 0xFF;
      }
      return out;
    }
    return Uint8List.fromList(payload);
  }

  /// Encodes a host-to-speaker TX frame.
  static EdifierFrame encodeTx({
    required int command,
    List<int> payload = const <int>[],
    int appCode = appCodeStandard,
    EdifierProtocolVersion version = EdifierProtocolVersion.v2,
    int encryptionMethod = encryptionNone,
  }) {
    final plaintext = Uint8List.fromList(payload);
    final wirePayload = transformPayload(
      plaintext,
      encryptionMethod: encryptionMethod,
    );

    if (version == EdifierProtocolVersion.v1) {
      final lenByte = (wirePayload.length + 1) & 0xFF;
      final out = Uint8List(5 + wirePayload.length);
      out[0] = txHeader;
      out[1] = lenByte;
      out[2] = command & 0xFF;
      out.setRange(3, 3 + wirePayload.length, wirePayload);
      final crc16 = computeV1Checksum(out, 3 + wirePayload.length);
      out[3 + wirePayload.length] = (crc16 >> 8) & 0xFF;
      out[4 + wirePayload.length] = crc16 & 0xFF;
      return EdifierFrame(
        header: txHeader,
        appCode: 0,
        command: command & 0xFF,
        payload: plaintext,
        rawBytes: out,
        version: EdifierProtocolVersion.v1,
      );
    }

    final payloadLen = wirePayload.length;
    final out = Uint8List(6 + payloadLen);
    out[0] = txHeader;
    out[1] = appCode & 0xFF;
    out[2] = command & 0xFF;
    out[3] = (payloadLen >> 8) & 0xFF;
    out[4] = payloadLen & 0xFF;
    out.setRange(5, 5 + payloadLen, wirePayload);
    out[5 + payloadLen] = computeV2Checksum(out, 5 + payloadLen);

    return EdifierFrame(
      header: txHeader,
      appCode: appCode & 0xFF,
      command: command & 0xFF,
      payload: plaintext,
      rawBytes: out,
      version: EdifierProtocolVersion.v2,
    );
  }

  /// Splits an encoded TX frame into ATT-MTU-safe write chunks (`mtu - 3`, minimum 20).
  static List<Uint8List> chunkForMtu(Uint8List frame, {int mtu = 23}) {
    final maxChunkSize = (mtu - 3).clamp(20, 512);
    if (frame.length <= maxChunkSize) {
      return <Uint8List>[frame];
    }
    final chunks = <Uint8List>[];
    for (var offset = 0; offset < frame.length; offset += maxChunkSize) {
      final end = (offset + maxChunkSize).clamp(0, frame.length);
      chunks.add(Uint8List.sublistView(frame, offset, end));
    }
    return chunks;
  }

  /// Formats bytes as uppercase space-separated hex (e.g. `AA EC D8 00 00 6E`).
  static String toHex(List<int> bytes) {
    if (bytes.isEmpty) return '';
    final buffer = StringBuffer();
    for (var i = 0; i < bytes.length; i++) {
      if (i > 0) buffer.write(' ');
      buffer.write((bytes[i] & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    return buffer.toString();
  }

  /// Parses space- or separator-delimited hex into bytes (used by tests & diagnostics).
  static Uint8List fromHex(String hex) {
    final cleaned = hex.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (cleaned.length.isOdd) {
      throw FormatException('Odd-length hex string: $hex');
    }
    final out = Uint8List(cleaned.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}

/// Stateful stream reassembler for fragmented or coalesced Edifier BLE RX notifications.
///
/// Handles:
/// - Standard V2 RX frames (`[0xBB/0xCC][appCode][cmd][lenHi][lenLo][payload...][crc8]`)
/// - Legacy V1 RX frames (`[0xBB/0xCC][len][cmd][payload...][crc16Hi][crc16Lo]`)
/// - **Live-verified N300-26版 `0x67` VolumeSet 5-byte short ACK quirk** (`BB EC 67 01 0F`)
/// - Fragmented multi-chunk BLE notifications & concatenated multi-frame notifications
/// - Noise/garbage leading byte resynchronization
/// - Stale partial-frame buffer timeout guard (default 400 ms) so malformed firmware
///   packets can never permanently wedge the RX parser.
class EdifierFrameReassembler {
  EdifierFrameReassembler({
    this.version = EdifierProtocolVersion.v2,
    this.encryptionMethod = EdifierFrameCodec.encryptionNone,
    this.staleBufferTimeout = const Duration(milliseconds: 400),
    this.maxPayloadLength = 1024,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  EdifierProtocolVersion version;
  int encryptionMethod;
  final Duration staleBufferTimeout;
  final int maxPayloadLength;
  final DateTime Function() _clock;

  final List<int> _buffer = <int>[];
  DateTime? _lastChunkAt;

  /// Number of buffered unparsed bytes currently awaiting completion.
  int get bufferedByteCount => _buffer.length;

  /// Discards any buffered partial frame bytes.
  void reset() {
    _buffer.clear();
    _lastChunkAt = null;
  }

  /// Feeds one raw BLE notification chunk and returns all complete valid frames parsed.
  List<EdifierFrame> addChunk(List<int> chunk) {
    if (chunk.isEmpty) return const <EdifierFrame>[];

    final now = _clock();
    if (_buffer.isNotEmpty &&
        _lastChunkAt != null &&
        now.difference(_lastChunkAt!) > staleBufferTimeout) {
      // Clear stale incomplete partial frame so a malformed/truncated packet
      // can never wedge subsequent valid notifications.
      _buffer.clear();
    }
    _lastChunkAt = now;

    // Fast path: live-verified N300-26版 5-byte short ACK (`BB EC|ED <cmd> <00|01> <crc8>`)
    // arriving as a standalone 5-byte BLE notification on a clean frame boundary.
    if (_buffer.isEmpty &&
        chunk.length == 5 &&
        version == EdifierProtocolVersion.v2) {
      final shortAck = _tryParseShortAck(chunk, isStandalone5ByteChunk: true);
      if (shortAck != null) {
        return <EdifierFrame>[shortAck];
      }
    }

    for (final b in chunk) {
      _buffer.add(b & 0xFF);
    }

    final frames = <EdifierFrame>[];
    while (_buffer.isNotEmpty) {
      // Resync to valid RX header byte (0xBB or 0xCC).
      final startIdx = _findNextHeaderIndex();
      if (startIdx < 0) {
        _buffer.clear();
        break;
      }
      if (startIdx > 0) {
        _buffer.removeRange(0, startIdx);
      }

      if (version == EdifierProtocolVersion.v1) {
        final parsed = _tryDrainV1Frame();
        if (parsed == _DrainResult.incomplete) break;
        if (parsed.frame != null) frames.add(parsed.frame!);
      } else {
        final parsed = _tryDrainV2Frame();
        if (parsed == _DrainResult.incomplete) break;
        if (parsed.frame != null) frames.add(parsed.frame!);
      }
    }

    if (_buffer.isEmpty) {
      _lastChunkAt = null;
    }
    return frames;
  }

  int _findNextHeaderIndex() {
    for (var i = 0; i < _buffer.length; i++) {
      final b = _buffer[i];
      if (b == EdifierFrameCodec.rxHeader || b == EdifierFrameCodec.rxHeaderOld) {
        return i;
      }
    }
    return -1;
  }

  EdifierFrame? _tryParseShortAck(
    List<int> bytes, {
    required bool isStandalone5ByteChunk,
  }) {
    if (bytes.length < 5) return null;
    final header = bytes[0] & 0xFF;
    final appCode = bytes[1] & 0xFF;
    final cmd = bytes[2] & 0xFF;
    final statusByte = bytes[3] & 0xFF;
    final crc = bytes[4] & 0xFF;

    if (header != EdifierFrameCodec.rxHeader) return null;
    if (appCode != EdifierFrameCodec.appCodeStandard &&
        appCode != EdifierFrameCodec.appCodeExtended) {
      return null;
    }

    // Valid short-ACK status byte is 0x00 (fail) or 0x01 (success).
    if (statusByte != 0x00 && statusByte != 0x01) return null;

    // For a buffered stream with >5 bytes, require status==0x01 (which in standard
    // V2 would claim payloadLen >= 256) AND next byte to be a valid frame header
    // (0xBB/0xCC) so we never misparse a normal V2 frame whose lenHi==0x00.
    if (!isStandalone5ByteChunk) {
      if (statusByte == 0x00) return null;
      if (bytes.length > 5) {
        final next = bytes[5] & 0xFF;
        if (next != EdifierFrameCodec.rxHeader &&
            next != EdifierFrameCodec.rxHeaderOld) {
          return null;
        }
      }
    }

    final expectedCrc = (header + appCode + cmd + statusByte) & 0xFF;
    if (expectedCrc != crc) return null;

    final raw = Uint8List.fromList(bytes.sublist(0, 5));
    final payload = EdifierFrameCodec.transformPayload(
      <int>[statusByte],
      encryptionMethod: encryptionMethod,
    );
    return EdifierFrame(
      header: header,
      appCode: appCode,
      command: cmd,
      payload: payload,
      rawBytes: raw,
      version: EdifierProtocolVersion.v2,
      isShortAck: true,
    );
  }

  _DrainResult _tryDrainV2Frame() {
    if (_buffer.length < 5) {
      return _DrainResult.incomplete;
    }

    // Check 5-byte short ACK inside buffered stream (handles concatenated frames too).
    final shortAck = _tryParseShortAck(
      _buffer,
      isStandalone5ByteChunk: _buffer.length == 5,
    );
    if (shortAck != null) {
      _buffer.removeRange(0, 5);
      return _DrainResult.parsed(shortAck);
    }

    if (_buffer.length < 6) {
      return _DrainResult.incomplete;
    }

    final header = _buffer[0];
    final appCode = _buffer[1];
    final cmd = _buffer[2];

    // Guard against bogus non-Edifier appCode bytes during resync.
    if (appCode != EdifierFrameCodec.appCodeStandard &&
        appCode != EdifierFrameCodec.appCodeExtended &&
        appCode != EdifierFrameCodec.appCodeCase) {
      _buffer.removeAt(0);
      return _DrainResult.dropped;
    }

    final payloadLen = (_buffer[3] << 8) | _buffer[4];
    if (payloadLen > maxPayloadLength) {
      // Unreasonable length -> corrupt header byte, advance and resync.
      _buffer.removeAt(0);
      return _DrainResult.dropped;
    }

    final totalLen = 6 + payloadLen;
    if (_buffer.length < totalLen) {
      return _DrainResult.incomplete;
    }

    final expectedCrc = EdifierFrameCodec.computeV2Checksum(_buffer, totalLen - 1);
    final actualCrc = _buffer[totalLen - 1];
    if (expectedCrc != actualCrc) {
      // Checksum mismatch -> discard leading header byte and resync.
      _buffer.removeAt(0);
      return _DrainResult.dropped;
    }

    final raw = Uint8List.fromList(_buffer.sublist(0, totalLen));
    final encryptedPayload = raw.sublist(5, 5 + payloadLen);
    final payload = EdifierFrameCodec.transformPayload(
      encryptedPayload,
      encryptionMethod: encryptionMethod,
    );
    _buffer.removeRange(0, totalLen);

    return _DrainResult.parsed(
      EdifierFrame(
        header: header,
        appCode: appCode,
        command: cmd,
        payload: payload,
        rawBytes: raw,
        version: EdifierProtocolVersion.v2,
      ),
    );
  }

  _DrainResult _tryDrainV1Frame() {
    if (_buffer.length < 5) {
      return _DrainResult.incomplete;
    }

    final header = _buffer[0];
    final lenField = _buffer[1]; // payload.length + 1 (includes cmd byte)
    if (lenField < 1) {
      _buffer.removeAt(0);
      return _DrainResult.dropped;
    }

    final payloadLen = lenField - 1;
    final totalLen = 2 + lenField + 2; // [hdr][len][cmd][payload...][crc16Hi][crc16Lo]
    if (_buffer.length < totalLen) {
      return _DrainResult.incomplete;
    }

    final expectedCrc = EdifierFrameCodec.computeV1Checksum(_buffer, totalLen - 2);
    final actualCrc = (_buffer[totalLen - 2] << 8) | _buffer[totalLen - 1];
    if (expectedCrc != actualCrc) {
      _buffer.removeAt(0);
      return _DrainResult.dropped;
    }

    final raw = Uint8List.fromList(_buffer.sublist(0, totalLen));
    final cmd = raw[2];
    final encryptedPayload = raw.sublist(3, 3 + payloadLen);
    final payload = EdifierFrameCodec.transformPayload(
      encryptedPayload,
      encryptionMethod: encryptionMethod,
    );
    _buffer.removeRange(0, totalLen);

    return _DrainResult.parsed(
      EdifierFrame(
        header: header,
        appCode: 0,
        command: cmd,
        payload: payload,
        rawBytes: raw,
        version: EdifierProtocolVersion.v1,
      ),
    );
  }
}

class _DrainResult {
  const _DrainResult._(this.frame, this.isIncomplete);

  static const _DrainResult incomplete = _DrainResult._(null, true);
  static const _DrainResult dropped = _DrainResult._(null, false);

  factory _DrainResult.parsed(EdifierFrame frame) => _DrainResult._(frame, false);

  final EdifierFrame? frame;
  final bool isIncomplete;
}
