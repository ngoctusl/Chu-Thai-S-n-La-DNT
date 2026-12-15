import 'dart:convert';

class AppSettings {
  final String apiProvider; // 'gemini', 'openai', 'custom'
  final String apiKey;
  final String modelName;
  final String customBaseUrl;
  final String taiFontFamily; // 'TaiHeritagePro' | 'NotoSansTaiViet'
  final double taiFontSize;
  final bool autoUseOfflineFallback;

  const AppSettings({
    this.apiProvider = 'gemini',
    this.apiKey = '',
    this.modelName = 'gemini-2.5-flash',
    this.customBaseUrl = 'https://api.openai.com/v1',
    this.taiFontFamily = 'TaiHeritagePro',
    this.taiFontSize = 24.0,
    this.autoUseOfflineFallback = true,
  });

  AppSettings copyWith({
    String? apiProvider,
    String? apiKey,
    String? modelName,
    String? customBaseUrl,
    String? taiFontFamily,
    double? taiFontSize,
    bool? autoUseOfflineFallback,
  }) {
    return AppSettings(
      apiProvider: apiProvider ?? this.apiProvider,
      apiKey: apiKey ?? this.apiKey,
      modelName: modelName ?? this.modelName,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      taiFontFamily: taiFontFamily ?? this.taiFontFamily,
      taiFontSize: taiFontSize ?? this.taiFontSize,
      autoUseOfflineFallback: autoUseOfflineFallback ?? this.autoUseOfflineFallback,
    );
  }

  Map<String, dynamic> toJson() => {
        'apiProvider': apiProvider,
        'apiKey': apiKey,
        'modelName': modelName,
        'customBaseUrl': customBaseUrl,
        'taiFontFamily': taiFontFamily,
        'taiFontSize': taiFontSize,
        'autoUseOfflineFallback': autoUseOfflineFallback,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        apiProvider: (json['apiProvider'] ?? 'gemini').toString(),
        apiKey: (json['apiKey'] ?? '').toString(),
        modelName: (json['modelName'] ?? 'gemini-2.5-flash').toString(),
        customBaseUrl: (json['customBaseUrl'] ?? 'https://api.openai.com/v1').toString(),
        taiFontFamily: (json['taiFontFamily'] ?? 'TaiHeritagePro').toString(),
        taiFontSize: (json['taiFontSize'] is num) ? (json['taiFontSize'] as num).toDouble() : 24.0,
        autoUseOfflineFallback: json['autoUseOfflineFallback'] != false,
      );
}

class WordGloss {
  final String tai;
  final String transliteration;
  final String vietnamese;
  final String note;

  const WordGloss({
    required this.tai,
    required this.transliteration,
    required this.vietnamese,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'tai': tai,
        'transliteration': transliteration,
        'vietnamese': vietnamese,
        'note': note,
      };

  factory WordGloss.fromJson(Map<String, dynamic> json) => WordGloss(
        tai: (json['tai'] ?? '').toString(),
        transliteration: (json['transliteration'] ?? '').toString(),
        vietnamese: (json['vietnamese'] ?? '').toString(),
        note: (json['note'] ?? '').toString(),
      );
}

class OcrResult {
  final String id;
  final DateTime createdAt;
  final String taiScript;
  final String transliteration;
  final String ruleTransliteration;
  final String vietnameseTranslation;
  final List<WordGloss> breakdown;
  final String notes;
  final String sourceLabel; // 'Camera AI', 'Ảnh thư viện', 'Nhập tay'

  const OcrResult({
    required this.id,
    required this.createdAt,
    required this.taiScript,
    required this.transliteration,
    required this.ruleTransliteration,
    required this.vietnameseTranslation,
    required this.breakdown,
    this.notes = '',
    this.sourceLabel = 'Camera AI',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'taiScript': taiScript,
        'transliteration': transliteration,
        'ruleTransliteration': ruleTransliteration,
        'vietnameseTranslation': vietnameseTranslation,
        'breakdown': breakdown.map((e) => e.toJson()).toList(),
        'notes': notes,
        'sourceLabel': sourceLabel,
      };

  factory OcrResult.fromJson(Map<String, dynamic> json) => OcrResult(
        id: (json['id'] ?? '').toString(),
        createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now(),
        taiScript: (json['taiScript'] ?? '').toString(),
        transliteration: (json['transliteration'] ?? '').toString(),
        ruleTransliteration: (json['ruleTransliteration'] ?? '').toString(),
        vietnameseTranslation: (json['vietnameseTranslation'] ?? '').toString(),
        breakdown: (json['breakdown'] is List)
            ? (json['breakdown'] as List)
                .whereType<Map>()
                .map((m) => WordGloss.fromJson(Map<String, dynamic>.from(m)))
                .toList()
            : const [],
        notes: (json['notes'] ?? '').toString(),
        sourceLabel: (json['sourceLabel'] ?? 'Camera AI').toString(),
      );

  static String encodeList(List<OcrResult> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<OcrResult> decodeList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => OcrResult.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return [];
  }
}
