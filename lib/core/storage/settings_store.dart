import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';
import '../models/scene_preset.dart';

/// Persists [AppSettings] and user-defined [ScenePreset] collections locally.
class SettingsStore {
  SettingsStore({this._prefs});

  static const String _settingsKey = 'timbre_settings_v1';
  static const String _scenesKey = 'timbre_scenes_v1';

  SharedPreferences? _prefs;

  Future<SharedPreferences?> _ensurePrefs() async {
    if (_prefs != null) return _prefs;
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
    return _prefs;
  }

  Future<AppSettings> loadSettings() async {
    final prefs = await _ensurePrefs();
    final raw = prefs?.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppSettings.fromJson(decoded);
      }
    } catch (_) {}
    return const AppSettings();
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await _ensurePrefs();
    if (prefs == null) return;
    try {
      await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  Future<List<ScenePreset>> loadScenes() async {
    final prefs = await _ensurePrefs();
    final raw = prefs?.getString(_scenesKey);
    if (raw == null || raw.isEmpty) {
      return ScenePreset.defaults();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<dynamic>) {
        final parsed = decoded
            .whereType<Map<String, dynamic>>()
            .map(ScenePreset.fromJson)
            .where((s) => s.id.isNotEmpty)
            .toList(growable: false);
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (_) {}
    return ScenePreset.defaults();
  }

  Future<void> saveScenes(List<ScenePreset> scenes) async {
    final prefs = await _ensurePrefs();
    if (prefs == null) return;
    try {
      final encoded = jsonEncode(scenes.map((s) => s.toJson()).toList(growable: false));
      await prefs.setString(_scenesKey, encoded);
    } catch (_) {}
  }
}
