import 'package:flutter/foundation.dart';

/// Acoustic EQ preset modes supported across Edifier desktop speakers.
enum EqPresetId {
  music('music'),
  monitor('monitor'),
  movie('movie'),
  game('game'),
  vocal('vocal'),
  dynamicMode('dynamic'),
  classic('classic'),
  custom('custom');

  const EqPresetId(this.code);

  final String code;

  static EqPresetId fromCode(String? code) {
    if (code == null) return EqPresetId.music;
    final normalized = code.trim().toLowerCase();
    for (final preset in EqPresetId.values) {
      if (preset.code == normalized || preset.name.toLowerCase() == normalized) {
        return preset;
      }
    }
    return EqPresetId.music;
  }
}

/// A single band in a graphic or parametric custom equalizer.
@immutable
class EqBand {
  const EqBand({
    required this.index,
    required this.frequencyHz,
    required this.gainDb,
    this.qFactor = 1.0,
    this.minGainDb = -6.0,
    this.maxGainDb = 6.0,
  });

  final int index;
  final double frequencyHz;
  final double gainDb;
  final double qFactor;
  final double minGainDb;
  final double maxGainDb;

  String get frequencyLabel {
    if (frequencyHz >= 1000) {
      final khz = frequencyHz / 1000.0;
      if (khz == khz.roundToDouble()) {
        return '${khz.round()}k';
      }
      return '${khz.toStringAsFixed(1)}k';
    }
    return '${frequencyHz.round()}';
  }

  EqBand copyWith({
    int? index,
    double? frequencyHz,
    double? gainDb,
    double? qFactor,
    double? minGainDb,
    double? maxGainDb,
  }) {
    final nextMin = minGainDb ?? this.minGainDb;
    final nextMax = maxGainDb ?? this.maxGainDb;
    final clampedGain = (gainDb ?? this.gainDb).clamp(nextMin, nextMax);
    return EqBand(
      index: index ?? this.index,
      frequencyHz: frequencyHz ?? this.frequencyHz,
      gainDb: clampedGain,
      qFactor: qFactor ?? this.qFactor,
      minGainDb: nextMin,
      maxGainDb: nextMax,
    );
  }

  Map<String, dynamic> toJson() => {
        'index': index,
        'frequencyHz': frequencyHz,
        'gainDb': gainDb,
        'qFactor': qFactor,
        'minGainDb': minGainDb,
        'maxGainDb': maxGainDb,
      };

  factory EqBand.fromJson(Map<String, dynamic> json) {
    return EqBand(
      index: (json['index'] as num?)?.toInt() ?? 0,
      frequencyHz: (json['frequencyHz'] as num?)?.toDouble() ?? 1000.0,
      gainDb: (json['gainDb'] as num?)?.toDouble() ?? 0.0,
      qFactor: (json['qFactor'] as num?)?.toDouble() ?? 1.0,
      minGainDb: (json['minGainDb'] as num?)?.toDouble() ?? -6.0,
      maxGainDb: (json['maxGainDb'] as num?)?.toDouble() ?? 6.0,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is EqBand &&
            other.index == index &&
            other.frequencyHz == frequencyHz &&
            other.gainDb == gainDb &&
            other.qFactor == qFactor &&
            other.minGainDb == minGainDb &&
            other.maxGainDb == maxGainDb;
  }

  @override
  int get hashCode =>
      Object.hash(index, frequencyHz, gainDb, qFactor, minGainDb, maxGainDb);
}

/// Complete multi-band custom EQ curve.
@immutable
class CustomEqProfile {
  const CustomEqProfile({
    this.name = 'Custom',
    required this.bands,
    this.isParametric = false,
  });

  final String name;
  final List<EqBand> bands;
  final bool isParametric;

  factory CustomEqProfile.flat({
    int bandCount = 6,
    double minGainDb = -6.0,
    double maxGainDb = 6.0,
    bool isParametric = false,
    List<double>? frequencies,
  }) {
    final freqs = frequencies ?? _defaultFrequencies(bandCount);
    return CustomEqProfile(
      bands: List<EqBand>.generate(
        freqs.length,
        (i) => EqBand(
          index: i,
          frequencyHz: freqs[i],
          gainDb: 0.0,
          qFactor: 1.0,
          minGainDb: minGainDb,
          maxGainDb: maxGainDb,
        ),
        growable: false,
      ),
      isParametric: isParametric,
    );
  }

  static List<double> _defaultFrequencies(int count) {
    return switch (count) {
      3 => const [100, 1000, 8000],
      4 => const [80, 400, 2000, 8000],
      5 => const [60, 230, 910, 3600, 14000],
      6 => const [60, 200, 600, 1800, 5000, 12000],
      8 => const [60, 150, 400, 1000, 2400, 6000, 10000, 15000],
      10 => const [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000],
      _ => const [60, 200, 600, 1800, 5000, 12000],
    };
  }

  bool get isFlat => bands.every((b) => b.gainDb.abs() < 0.05);

  CustomEqProfile resetFlat() {
    return copyWith(
      bands: bands.map((b) => b.copyWith(gainDb: 0.0)).toList(growable: false),
    );
  }

  CustomEqProfile updateBand(int index, {double? gainDb, double? qFactor, double? frequencyHz}) {
    final next = bands
        .map(
          (b) => b.index == index
              ? b.copyWith(
                  gainDb: gainDb,
                  qFactor: qFactor,
                  frequencyHz: frequencyHz,
                )
              : b,
        )
        .toList(growable: false);
    return copyWith(bands: next);
  }

  CustomEqProfile copyWith({
    String? name,
    List<EqBand>? bands,
    bool? isParametric,
  }) {
    return CustomEqProfile(
      name: name ?? this.name,
      bands: bands ?? this.bands,
      isParametric: isParametric ?? this.isParametric,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'isParametric': isParametric,
        'bands': bands.map((b) => b.toJson()).toList(growable: false),
      };

  factory CustomEqProfile.fromJson(Map<String, dynamic> json) {
    final rawBands = (json['bands'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(EqBand.fromJson)
        .toList(growable: false);
    return CustomEqProfile(
      name: json['name'] as String? ?? 'Custom',
      isParametric: json['isParametric'] as bool? ?? false,
      bands: rawBands.isEmpty ? CustomEqProfile.flat().bands : rawBands,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is CustomEqProfile &&
            other.name == name &&
            other.isParametric == isParametric &&
            listEquals(other.bands, bands);
  }

  @override
  int get hashCode => Object.hash(name, isParametric, Object.hashAll(bands));
}
