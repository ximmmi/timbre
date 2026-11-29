import 'package:timbre/ble/protocol/edifier_commands.dart';
import 'package:timbre/ble/protocol/edifier_frame.dart';
import 'package:timbre/core/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EdifierCommands live-verified N300-26版 payload decoding', () {
    test('decodes live 0xD8 24-byte capability bitmap accurately', () {
      final payload = EdifierFrameCodec.fromHex(
        '00 00 01 05 01 01 01 00 00 00 01 01 0A 13 01 00 00 20 00 03 04 30 01 00',
      );
      final caps = EdifierCommands.parseCapabilities(payload);

      expect(caps.supportsBattery, isFalse);
      expect(caps.supportsBtNameQuery, isTrue);
      expect(caps.supportsBtNameSet, isTrue);
      expect(caps.supportsFirmwareQuery, isTrue);
      expect(caps.supportsDisconnectA2dp, isTrue);
      expect(caps.supportsNoAudioAutoOff, isFalse);
      expect(caps.eqGroupIndex, 19);
      expect(caps.supportsFactoryReset, isTrue);
      expect(caps.supportsInputSource, isTrue);
      expect(caps.supportsVolume, isTrue);
      expect(caps.supportsHiRes, isTrue);
      expect(caps.supportsLineHiRes, isFalse);
      expect(caps.supportsSmartLight, isTrue);
      expect(caps.supportsPromptTone, isTrue);
      expect(caps.supportsPromptToneVolume, isFalse);
      expect(caps.supportsHdAudioCodec, isTrue);

      // Verify b[23] bit4 (0x10) static lineHiRes flag (APK AudioLogoView)
      final b23LineHiRes = List<int>.filled(24, 0)..[23] = 0x10;
      expect(EdifierCommands.parseCapabilities(b23LineHiRes).supportsLineHiRes, isTrue);

      // Verify b[17] bitmask: bit2 (0x04) is in-ear detection (NOT prompt tone volume),
      // bit4 (0x10) is prompt tone volume (APK D8Bean$B17Bean).
      final b17InEarOnly = List<int>.filled(24, 0)..[17] = 0x04;
      expect(EdifierCommands.parseCapabilities(b17InEarOnly).supportsPromptToneVolume, isFalse);
      final b17PromptVol = List<int>.filled(24, 0)..[17] = 0x10;
      expect(EdifierCommands.parseCapabilities(b17PromptVol).supportsPromptToneVolume, isTrue);
    });

    test('decodes firmware version, Classic MAC, and BT name', () {
      expect(
        EdifierCommands.parseFirmwareVersion([0x01, 0x00, 0x00]),
        '1.0.0',
      );
      expect(
        EdifierCommands.parseClassicMac([0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02]),
        'AA:BB:CC:DD:EE:02',
      );
      expect(
        EdifierCommands.parseBtName(
          EdifierFrameCodec.fromHex('45 44 49 46 49 45 52 20 4E 33 30 30'),
        ),
        'EDIFIER N300',
      );
    });

    test('decodes volume [maxVolume, currentVolume] and encodes 0x67 set', () {
      final vol = EdifierCommands.parseVolume([0x10, 0x0F]);
      expect(vol, isNotNull);
      expect(vol!.maxVolume, 16);
      expect(vol.currentVolume, 15);

      final tx = EdifierCommands.setVolume(15, maxVolume: 16);
      expect(tx.hexString, 'AA EC 67 00 01 0F 0D');
    });

    test('decodes and encodes multi-model input source groups', () {
      // Live N300 Group 0x0F: 1=BT, 2=USB, 3=AUX
      final n300 = EdifierCommands.parseInputSource([0x0F, 0x02]);
      expect(n300, isNotNull);
      expect(n300!.groupIndex, 0x0F);
      expect(n300.source, SpeakerInputSource.usb);
      expect(n300.supportedSources, [
        SpeakerInputSource.bluetooth,
        SpeakerInputSource.usb,
        SpeakerInputSource.aux,
      ]);

      expect(
        EdifierCommands.setInputSource(
          groupIndex: 0x0F,
          source: SpeakerInputSource.bluetooth,
        ).hexString,
        'AA EC 62 00 02 0F 01 0A',
      );

      // S3000MKII Group 0x01: 5=Optical
      final s3000 = EdifierCommands.parseInputSource([0x01, 0x05]);
      expect(s3000!.source, SpeakerInputSource.optical);

      // S880 MKII Group 0x10: 6=Coaxial
      final s880 = EdifierCommands.parseInputSource([0x10, 0x06]);
      expect(s880!.source, SpeakerInputSource.coaxial);
    });

    test('decodes and encodes EQ presets across groups', () {
      final eq = EdifierCommands.parseEqPreset([0x01], eqGroupIndex: 19);
      expect(eq!.preset, EqPresetId.monitor);
      expect(eq.supportedPresets, [
        EqPresetId.music,
        EqPresetId.monitor,
        EqPresetId.game,
        EqPresetId.movie,
        EqPresetId.custom,
      ]);

      expect(
        EdifierCommands.setEqPreset(
          eqGroupIndex: 19,
          preset: EqPresetId.custom,
        ).hexString,
        'AA EC C4 00 01 04 5F',
      );
    });

    test('decodes live N300 Group 2 Custom EQ and encodes 0x44 band update', () {
      final payload = EdifierFrameCodec.fromHex(
        '02 06 00 00 3E 06 01 00 FA 06 02 03 E8 06 03 0F A0 06 04 1F 40 06 05 3E 80 06',
      );
      final parsed = EdifierCommands.parseCustomEq(payload);
      expect(parsed, isNotNull);
      expect(parsed!.groupIndex, 2);
      expect(parsed.bytesPerBand, 4);
      expect(parsed.minGainDb, -3.0);
      expect(parsed.maxGainDb, 3.0);
      expect(parsed.stepDb, 0.5);
      expect(parsed.profile.isParametric, isFalse);
      expect(
        parsed.profile.bands.map((b) => b.frequencyHz),
        [62, 250, 1000, 4000, 8000, 16000],
      );
      expect(parsed.profile.bands.every((b) => b.gainDb == 0.0), isTrue);

      // Band 0 (62 Hz) -> +1.5 dB => rawGain 9 (0x09)
      final tx = EdifierCommands.setCustomEqBand(
        band: parsed.profile.bands.first.copyWith(gainDb: 1.5),
        groupIndex: parsed.groupIndex,
        minGainDb: parsed.minGainDb,
        maxGainDb: parsed.maxGainDb,
        stepDb: parsed.stepDb,
      );
      expect(tx.hexString, 'AA EC 44 00 04 00 00 3E 09 25');
    });

    test('decodes and encodes 6-byte parametric Custom EQ groups', () {
      // Group 3 (parametric 6B/band, -6..+6 dB step 0.5): 1 band @ 1000Hz, +2.0dB (raw=16=0x10), Q=1.4 (14=0x0E)
      final payload = [0x03, 0x01, 0x00, 0x00, 0x03, 0xE8, 0x10, 0x0E];
      final parsed = EdifierCommands.parseCustomEq(payload);
      expect(parsed, isNotNull);
      expect(parsed!.profile.isParametric, isTrue);
      expect(parsed.profile.bands.length, 1);
      expect(parsed.profile.bands.first.frequencyHz, 1000);
      expect(parsed.profile.bands.first.gainDb, 2.0);
      expect(parsed.profile.bands.first.qFactor, closeTo(1.4, 0.001));

      final tx = EdifierCommands.setCustomEqBand(
        band: parsed.profile.bands.first,
        groupIndex: 3,
        minGainDb: -6.0,
        maxGainDb: 6.0,
        stepDb: 0.5,
      );
      expect(tx.payload, [0x00, 0x00, 0x03, 0xE8, 0x10, 0x0E]);
    });

    test('decodes live N300 smart light, prompt tone, LDAC, sleep timer, and channel', () {
      final light = EdifierCommands.parseSmartLight([0x03, 0x01, 0x01]);
      expect(light!.groupIndex, 3);
      expect(light.isMotionSensor, isTrue);
      expect(light.enabled, isNull);
      expect(light.timeoutSeconds, 10);
      expect(light.motionDurationIndex, 1);
      expect(light.motionDistanceIndex, 1);

      final pt = EdifierCommands.parsePromptTone([0x02, 0x01]);
      expect(pt!.groupIndex, 2);
      expect(pt.enabled, isTrue);
      expect(
        EdifierCommands.setPromptTone(groupIndex: 2, enabled: false).payload,
        [0x02, 0x01, 0x00],
      );

      final ldac = EdifierCommands.parseHdAudioCodec([0x0F, 0x02]);
      expect(ldac!.label, 'LDAC 96kHz');

      expect(EdifierCommands.parseSleepTimerMinutes([0x00, 0x1E]), 30);
      expect(EdifierCommands.setSleepTimerMinutes(0).command, EdifierCmd.sleepTimerCancel);
      expect(EdifierCommands.setSleepTimerMinutes(45).payload, [0x00, 0x2D]);

      final ch = EdifierCommands.parseAudioChannel([0x01, 0x01]);
      expect(ch!.groupIndex, 1);
      expect(ch.channelIndex, 1);
    });

    test('encodes and decodes live-verified 0x68 Audio Decoding / Hi-Res status codes', () {
      // Exact live N300 TX frame
      final tx = EdifierCommands.queryAudioDecoding();
      expect(tx.hexString, 'AA EC 68 00 00 FE');

      // Live N300 USB reply: BB EC 68 00 01 05 15 -> code 0x05 (Wired Hi-Res ACTIVE)
      final reassembler = EdifierFrameReassembler();
      final frames = reassembler.addChunk(EdifierFrameCodec.fromHex('BB EC 68 00 01 05 15'));
      expect(frames, hasLength(1));
      final usbActive = EdifierCommands.parseAudioDecoding(frames.single.payload);
      expect(usbActive, isNotNull);
      expect(usbActive!.code, 0x05);
      expect(usbActive.isWiredHiResActive, isTrue);
      expect(usbActive.isWirelessHiResActive, isFalse);
      expect(usbActive.isAnyHiResActive, isTrue);

      // 0x00 -> all OFF (gray)
      final off = EdifierCommands.parseAudioDecoding([0x00])!;
      expect(off.isWiredHiResActive, isFalse);
      expect(off.isWirelessHiResActive, isFalse);
      expect(off.isAnyHiResActive, isFalse);

      // 0x04 -> Wireless Hi-Res (LDAC/LHDC) ACTIVE
      final btLdac = EdifierCommands.parseAudioDecoding([0x04])!;
      expect(btLdac.isWirelessHiResActive, isTrue);
      expect(btLdac.isWiredHiResActive, isFalse);

      // 0x0D -> Dual Wireless + Wired Hi-Res ACTIVE
      final dual = EdifierCommands.parseAudioDecoding([0x0D])!;
      expect(dual.isWirelessHiResActive, isTrue);
      expect(dual.isWiredHiResActive, isTrue);

      // Combo wireless codes: 0x09, 0x0A, 0x0C, 0x0E
      for (final code in const [0x09, 0x0A, 0x0C, 0x0E]) {
        final resp = EdifierCommands.parseAudioDecoding([code])!;
        expect(resp.isWirelessHiResActive, isTrue, reason: 'code 0x${code.toRadixString(16)}');
        expect(resp.isWiredHiResActive, isFalse, reason: 'code 0x${code.toRadixString(16)}');
      }

      // Non-Hi-Res codecs (Snapdragon 0x01, 192K 0x06, HWA 0x0B) & unknown 0xFF
      for (final code in const [0x01, 0x06, 0x0B, 0xFF]) {
        final resp = EdifierCommands.parseAudioDecoding([code])!;
        expect(resp.isAnyHiResActive, isFalse, reason: 'code 0x${code.toRadixString(16)}');
      }
      expect(EdifierCommands.parseAudioDecoding(const []), isNull);
    });
  });
}
