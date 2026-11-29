import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/speaker_model.dart';

/// Loads and indexes multi-model Edifier speaker specifications from the bundled APK catalog JSON.
class CatalogRepository {
  CatalogRepository({
    this.assetPath = defaultAssetPath,
    AssetBundle? assetBundle,
  }) : _bundle = assetBundle ?? rootBundle;

  static const String defaultAssetPath = 'assets/catalog/speakers_catalog.json';

  static const List<String> _featuredDemoOrder = <String>[
    'n300',
    'n500',
    'mr3bt',
    'mr5bt',
    's880_mkii',
    'm330_ii',
  ];

  final String assetPath;
  final AssetBundle _bundle;

  List<SpeakerModelSpec> _models = const <SpeakerModelSpec>[];
  final Map<String, SpeakerModelSpec> _byId = <String, SpeakerModelSpec>{};
  final Map<String, SpeakerModelSpec> _byAlias = <String, SpeakerModelSpec>{};
  bool _loaded = false;

  bool get isLoaded => _loaded;
  List<SpeakerModelSpec> get allModels => _models;

  /// Curated flagship studio lineup shown in Offline Demo Mode (avoiding 63-item sidebar clutter).
  List<SpeakerModelSpec> get featuredDemoModels {
    final curated = <SpeakerModelSpec>[];
    for (final slug in _featuredDemoOrder) {
      final m = byId(slug);
      if (m != null && !curated.any((e) => e.id == m.id)) {
        curated.add(m);
      }
    }
    if (curated.isNotEmpty) return List<SpeakerModelSpec>.unmodifiable(curated);
    return List<SpeakerModelSpec>.unmodifiable(_models.take(6));
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = await _bundle.loadString(assetPath);
      loadFromJsonString(raw);
    } catch (_) {
      _setModels(_fallbackSeedModels());
    }
    _loaded = true;
  }

  /// Parses `{ "speakers": [...] }`, `{ "models": [...] }`, or a raw JSON list.
  void loadFromJsonString(String jsonString) {
    final decoded = jsonDecode(jsonString);
    List<dynamic> list;
    if (decoded is List<dynamic>) {
      list = decoded;
    } else if (decoded is Map<String, dynamic>) {
      list = (decoded['speakers'] ?? decoded['models'] ?? decoded['products'] ?? const <dynamic>[])
          as List<dynamic>;
    } else {
      list = const <dynamic>[];
    }

    final usedIds = <String>{};
    final parsed = <SpeakerModelSpec>[];
    for (final item in list) {
      if (item is Map<String, dynamic>) {
        final spec = SpeakerModelSpec.fromJson(item, usedIds: usedIds);
        if (spec.id.isNotEmpty) {
          parsed.add(spec);
        }
      }
    }

    _setModels(parsed.isEmpty ? _fallbackSeedModels() : parsed);
    _loaded = true;
  }

  void _setModels(List<SpeakerModelSpec> models) {
    _models = List<SpeakerModelSpec>.unmodifiable(models);
    _byId.clear();
    _byAlias.clear();
    for (final m in models) {
      _byId[m.id.toLowerCase()] = m;
      _byAlias.putIfAbsent(m.shortName.toLowerCase(), () => m);
      for (final alias in m.aliases) {
        final clean = alias.trim().toLowerCase();
        if (clean.isNotEmpty) {
          _byAlias.putIfAbsent(clean, () => m);
        }
      }
    }
  }

  /// Looks up a speaker model by canonical slug (`n300`, `mr3bt`), short name, or alias (`m60`, `mr3`).
  SpeakerModelSpec? byId(String? id) {
    if (id == null || id.isEmpty) return null;
    final key = id.trim().toLowerCase();
    return _byId[key] ?? _byAlias[key];
  }

  SpeakerModelSpec? byProductId(int productId) {
    for (final model in _models) {
      if (model.productIds.contains(productId)) {
        return model;
      }
    }
    return null;
  }

  /// Matches a BLE advertisement against known Edifier speakers by service UUID, product ID, or name.
  SpeakerModelSpec? matchAdvertisement({
    String? advertisedName,
    List<String> serviceUuids = const <String>[],
    Map<int, List<int>> manufacturerData = const <int, List<int>>{},
  }) {
    // 1. Exact advertised 16-bit / 128-bit service UUID match (highest confidence, e.g. 0x9503 -> N300)
    for (final uuid in serviceUuids) {
      for (final model in _models) {
        if (model.matchesServiceUuid(uuid)) {
          return model;
        }
      }
    }

    // 2. Fallback keyword / alias match against advertised BLE name
    if (advertisedName != null && advertisedName.trim().isNotEmpty) {
      final upper = advertisedName.toUpperCase();
      for (final model in _models) {
        for (final kw in model.nameKeywords) {
          if (kw.length >= 2 && upper.contains(kw.toUpperCase())) {
            return model;
          }
        }
        if (model.shortName.length >= 2 && upper.contains(model.shortName.toUpperCase())) {
          return model;
        }
      }
    }

    // 3. Generic Edifier SIG company ID (0x07E0) fallback if advertisedName is "EDIFIER BLE" without service UUID yet
    if (manufacturerData.containsKey(SpeakerModelSpec.edifierCompanyId) &&
        _models.isNotEmpty) {
      return byId('n300') ?? _models.first;
    }

    return null;
  }

  /// Parses the 6-byte Classic BT MAC embedded inside Edifier's 0x07E0 manufacturer payload.
  static String? parseClassicBtMac(Map<int, List<int>> manufacturerData) {
    final payload = manufacturerData[SpeakerModelSpec.edifierCompanyId];
    if (payload == null || payload.length < 6) return null;
    return payload
        .take(6)
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');
  }

  static List<SpeakerModelSpec> _fallbackSeedModels() {
    return const [
      SpeakerModelSpec(
        id: 'n300',
        nameZh: '漫步者 N300',
        nameEn: 'Edifier N300',
        shortName: 'N300',
        series: 'N Series',
        seriesZh: 'N 系列',
        taglineZh: 'Hi-Res 桌面有源监听音箱 · 66W',
        taglineEn: 'Hi-Res Desktop Active Monitor · 66W',
        advertisedServiceUuids: ['9503', '00009503-0000-1000-8000-00805f9b34fb'],
        gattServiceUuid: '48099503-1a48-11e9-ab14-d663bd873d93',
        nameKeywords: ['N300', 'M60', 'EDIFIER N300'],
        aliases: ['M60', 'EDIFIER M60'],
        productIds: [607],
        colorVariants: [
          SpeakerColorVariant(
            id: 'silk_white',
            nameZh: '丝绸白',
            nameEn: 'Silk White',
            hexColor: '#F3F1EC',
            imageUrl:
                'https://edifier-provider-oss.edifier.com/product_images/20240415/c15fd121725757c05b8f4d124b5a925c.png',
          ),
          SpeakerColorVariant(
            id: 'satin_black',
            nameZh: '缎面黑',
            nameEn: 'Satin Black',
            hexColor: '#232325',
            imageUrl:
                'https://edifier-provider-oss.edifier.com/product_images/20240415/c15fd121725757c05b8f4d124b5a925c.png',
          ),
          SpeakerColorVariant(
            id: 'autumn_wood',
            nameZh: '知秋木',
            nameEn: 'Autumn Wood',
            hexColor: '#B68F66',
            imageUrl:
                'https://edifier-provider-oss.edifier.com/product_images/20240415/c15fd121725757c05b8f4d124b5a925c.png',
          ),
        ],
        capabilities: SpeakerCapabilities(
          maxVolume: 16,
          supportsPromptTone: true,
          supportsMotionSensorLight: true,
          supportsTouchLight: false,
          supportsAutoStandby: false,
          supportsSleepTimer: false,
          supportsDisconnectBluetoothAudio: true,
          supportsEnterBluetoothPairing: false,
          supportsLdac: true,
          supportsHiResBadge: true,
          supportsLineHiResStatic: false,
          hiResDynamicByC68: true,
          supportsFactoryReset: true,
        ),
        liveHardwareVerified: true,
      ),
    ];
  }
}
