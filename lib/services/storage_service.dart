import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_models.dart';

class StorageService {
  static const String _kSettingsKey = 'thai_sonla_settings_v1';
  static const String _kHistoryKey = 'thai_sonla_history_v1';
  static const String _kCustomDictKey = 'thai_sonla_custom_dict_v1';
  static const String _kFavoriteDictKey = 'thai_sonla_favorite_dict_v1';
  static const String _kDictOverridesKey = 'thai_sonla_dict_overrides_v1';

  static Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kSettingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      return AppSettings.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return const AppSettings();
    }
  }

  static Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSettingsKey, jsonEncode(settings.toJson()));
  }

  static Future<List<OcrResult>> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kHistoryKey);
    if (raw == null || raw.isEmpty) return [];
    return OcrResult.decodeList(raw);
  }

  static Future<void> saveHistory(List<OcrResult> items) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = items.length > 50 ? items.sublist(0, 50) : items;
    await prefs.setString(_kHistoryKey, OcrResult.encodeList(capped));
  }

  static Future<List<CustomDictItem>> loadCustomDict() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kCustomDictKey);
    if (raw == null || raw.isEmpty) return [];
    return CustomDictItem.decodeList(raw);
  }

  static Future<void> saveCustomDict(List<CustomDictItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCustomDictKey, CustomDictItem.encodeList(items));
  }

  static Future<Set<String>> loadFavoriteKeys() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_kFavoriteDictKey);
    if (list == null) return <String>{};
    return list.toSet();
  }

  static Future<void> saveFavoriteKeys(Set<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kFavoriteDictKey, keys.toList());
  }

  static Future<Map<String, Map<String, String>>> loadDictOverrides() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kDictOverridesKey);
    if (raw == null || raw.isEmpty) return <String, Map<String, String>>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final out = <String, Map<String, String>>{};
        decoded.forEach((k, v) {
          if (v is Map) {
            out[k.toString()] = v.map((ik, iv) => MapEntry(ik.toString(), iv.toString()));
          }
        });
        return out;
      }
    } catch (_) {}
    return <String, Map<String, String>>{};
  }

  static Future<void> saveDictOverrides(Map<String, Map<String, String>> overrides) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDictOverridesKey, jsonEncode(overrides));
  }
}
