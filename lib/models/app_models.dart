import 'dart:convert';

class AppSettings {
  final String apiProvider; // 'gemini', 'openai', 'custom'
  final String apiKey; // Tùy chọn nâng cao (không bắt buộc — mặc định quét & đọc 100% ngoại tuyến)
  final String modelName;
  final String customBaseUrl;
  final String taiFontFamily; // 'TaiSonLaQD1428' (trích xuất trực tiếp từ tài liệu chữ Thái Sơn La)
  final double taiFontSize;
  final double ttsSpeed; // 0.34 (chậm), 0.45 (vừa), 0.56 (nhanh)
  final bool ancientNoToneMode; // true: xuất chữ Thái cổ không dấu thanh
  final String githubRepo; // VD: 'username/Chu-Thai-Son-La-DNT'
  final bool useOnlineAiOcr; // false (mặc định): OCR 100% ngoại tuyến không cần API Key
  final bool autoUseOfflineFallback;

  const AppSettings({
    this.apiProvider = 'gemini',
    this.apiKey = '',
    this.modelName = 'gemini-2.5-flash',
    this.customBaseUrl = 'https://api.openai.com/v1',
    this.taiFontFamily = 'TaiSonLaQD1428',
    this.taiFontSize = 24.0,
    this.ttsSpeed = 0.45,
    this.ancientNoToneMode = false,
    this.githubRepo = '',
    this.useOnlineAiOcr = false,
    this.autoUseOfflineFallback = true,
  });

  /// Tách danh sách API Key dự phòng (mỗi dòng 1 key hoặc cách nhau dấu phẩy/chấm phẩy)
  List<String> get apiKeysList => apiKey
      .split(RegExp(r'[\n,;]+'))
      .map((k) => k.trim())
      .where((k) => k.isNotEmpty)
      .toList();

  AppSettings copyWith({
    String? apiProvider,
    String? apiKey,
    String? modelName,
    String? customBaseUrl,
    String? taiFontFamily,
    double? taiFontSize,
    double? ttsSpeed,
    bool? ancientNoToneMode,
    String? githubRepo,
    bool? useOnlineAiOcr,
    bool? autoUseOfflineFallback,
  }) {
    return AppSettings(
      apiProvider: apiProvider ?? this.apiProvider,
      apiKey: apiKey ?? this.apiKey,
      modelName: modelName ?? this.modelName,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      taiFontFamily: taiFontFamily ?? this.taiFontFamily,
      taiFontSize: taiFontSize ?? this.taiFontSize,
      ttsSpeed: ttsSpeed ?? this.ttsSpeed,
      ancientNoToneMode: ancientNoToneMode ?? this.ancientNoToneMode,
      githubRepo: githubRepo ?? this.githubRepo,
      useOnlineAiOcr: useOnlineAiOcr ?? this.useOnlineAiOcr,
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
        'ttsSpeed': ttsSpeed,
        'ancientNoToneMode': ancientNoToneMode,
        'githubRepo': githubRepo,
        'useOnlineAiOcr': useOnlineAiOcr,
        'autoUseOfflineFallback': autoUseOfflineFallback,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    // Luôn dùng bộ font TaiSonLaQD1428 trích xuất trực tiếp từ tài liệu chữ Thái Sơn La
    final rawFont = (json['taiFontFamily'] ?? 'TaiSonLaQD1428').toString();
    final safeFont = (rawFont == 'TaiSonLaQD1428') ? rawFont : 'TaiSonLaQD1428';
    return AppSettings(
      apiProvider: (json['apiProvider'] ?? 'gemini').toString(),
      apiKey: (json['apiKey'] ?? '').toString(),
      modelName: (json['modelName'] ?? 'gemini-2.5-flash').toString(),
      customBaseUrl: (json['customBaseUrl'] ?? 'https://api.openai.com/v1').toString(),
      taiFontFamily: safeFont,
      taiFontSize: (json['taiFontSize'] is num) ? (json['taiFontSize'] as num).toDouble() : 24.0,
      ttsSpeed: (json['ttsSpeed'] is num) ? (json['ttsSpeed'] as num).toDouble() : 0.45,
      ancientNoToneMode: json['ancientNoToneMode'] == true,
      githubRepo: (json['githubRepo'] ?? '').toString(),
      useOnlineAiOcr: json['useOnlineAiOcr'] == true,
      autoUseOfflineFallback: json['autoUseOfflineFallback'] != false,
    );
  }
}

class CustomDictItem {
  final String id;
  final String tai;
  final String roman;
  final String viet;
  final String category;

  const CustomDictItem({
    required this.id,
    required this.tai,
    required this.roman,
    required this.viet,
    this.category = 'Từ địa phương tự thêm',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'tai': tai,
        'roman': roman,
        'viet': viet,
        'category': category,
      };

  factory CustomDictItem.fromJson(Map<String, dynamic> json) => CustomDictItem(
        id: (json['id'] ?? '').toString(),
        tai: (json['tai'] ?? '').toString(),
        roman: (json['roman'] ?? '').toString(),
        viet: (json['viet'] ?? '').toString(),
        category: (json['category'] ?? 'Từ địa phương tự thêm').toString(),
      );

  static String encodeList(List<CustomDictItem> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<CustomDictItem> decodeList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => CustomDictItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return [];
  }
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

class OcrLineBox {
  final int index;
  final double x0;
  final double y0;
  final double x1;
  final double y1;
  final String text;
  final bool isViet;
  final int confidence;
  final bool verified;
  final bool included;

  const OcrLineBox({
    required this.index,
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    required this.text,
    this.isViet = false,
    this.confidence = 85,
    this.verified = false,
    this.included = true,
  });

  OcrLineBox copyWith({
    int? index,
    double? x0,
    double? y0,
    double? x1,
    double? y1,
    String? text,
    bool? isViet,
    int? confidence,
    bool? verified,
    bool? included,
  }) =>
      OcrLineBox(
        index: index ?? this.index,
        x0: x0 ?? this.x0,
        y0: y0 ?? this.y0,
        x1: x1 ?? this.x1,
        y1: y1 ?? this.y1,
        text: text ?? this.text,
        isViet: isViet ?? this.isViet,
        confidence: confidence ?? this.confidence,
        verified: verified ?? this.verified,
        included: included ?? this.included,
      );

  Map<String, dynamic> toJson() => {
        'index': index,
        'x0': x0,
        'y0': y0,
        'x1': x1,
        'y1': y1,
        'text': text,
        'isViet': isViet,
        'confidence': confidence,
        'verified': verified,
        'included': included,
      };

  factory OcrLineBox.fromJson(Map<String, dynamic> json) => OcrLineBox(
        index: (json['index'] is num) ? (json['index'] as num).toInt() : 0,
        x0: (json['x0'] is num) ? (json['x0'] as num).toDouble() : 0.0,
        y0: (json['y0'] is num) ? (json['y0'] as num).toDouble() : 0.0,
        x1: (json['x1'] is num) ? (json['x1'] as num).toDouble() : 1.0,
        y1: (json['y1'] is num) ? (json['y1'] as num).toDouble() : 1.0,
        text: (json['text'] ?? '').toString(),
        isViet: json['isViet'] == true,
        confidence: (json['confidence'] is num) ? (json['confidence'] as num).toInt() : 85,
        verified: json['verified'] == true,
        included: json['included'] != false,
      );
}

class OcrResult {
  final String id;
  final DateTime createdAt;
  final String taiScript;
  final String transliteration;
  final String ruleTransliteration;
  final String vietnameseTranslation;
  final String vietnameseDetected;
  final String bilingualScript;
  final List<WordGloss> breakdown;
  final List<OcrLineBox> lineBoxes;
  final String notes;
  final String sourceLabel;

  const OcrResult({
    required this.id,
    required this.createdAt,
    required this.taiScript,
    required this.transliteration,
    required this.ruleTransliteration,
    required this.vietnameseTranslation,
    this.vietnameseDetected = '',
    this.bilingualScript = '',
    required this.breakdown,
    this.lineBoxes = const [],
    this.notes = '',
    this.sourceLabel = 'OCR Ngoại tuyến',
  });

  OcrResult appendPage(OcrResult nextPage) {
    return OcrResult(
      id: id,
      createdAt: DateTime.now(),
      taiScript: '$taiScript\n${nextPage.taiScript}'.trim(),
      transliteration: '$transliteration\n${nextPage.transliteration}'.trim(),
      ruleTransliteration: '$ruleTransliteration\n${nextPage.ruleTransliteration}'.trim(),
      vietnameseTranslation: '$vietnameseTranslation\n${nextPage.vietnameseTranslation}'.trim(),
      vietnameseDetected: [vietnameseDetected, nextPage.vietnameseDetected].where((s) => s.trim().isNotEmpty).join('\n'),
      bilingualScript: [bilingualScript.isNotEmpty ? bilingualScript : taiScript, nextPage.bilingualScript.isNotEmpty ? nextPage.bilingualScript : nextPage.taiScript].where((s) => s.trim().isNotEmpty).join('\n'),
      breakdown: [...breakdown, ...nextPage.breakdown],
      notes: [notes, nextPage.notes].where((s) => s.trim().isNotEmpty).join(' | '),
      sourceLabel: 'Tài liệu nhiều trang',
    );
  }

  String toBilingualTxt() {
    final sb = StringBuffer()
      ..writeln('=== CHỮ THÁI SƠN LA - DNT ===')
      ..writeln()
      ..writeln('[1. CHỮ THÁI SƠN LA]')
      ..writeln(taiScript)
      ..writeln()
      ..writeln('[2. PHIÊN ÂM CÁCH ĐỌC TIẾNG VIỆT]')
      ..writeln(transliteration)
      ..writeln()
      ..writeln('[3. BẢN DỊCH TIẾNG VIỆT (SƠN LA)]')
      ..writeln(vietnameseTranslation);
    if (breakdown.isNotEmpty) {
      sb.writeln();
      sb.writeln('[4. PHÂN TÍCH TỪNG TỪ]');
      for (final w in breakdown) {
        sb.writeln('- ${w.tai} (${w.transliteration}): ${w.vietnamese}');
      }
    }
    return sb.toString();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'taiScript': taiScript,
        'transliteration': transliteration,
        'ruleTransliteration': ruleTransliteration,
        'vietnameseTranslation': vietnameseTranslation,
        'vietnameseDetected': vietnameseDetected,
        'bilingualScript': bilingualScript,
        'breakdown': breakdown.map((e) => e.toJson()).toList(),
        'lineBoxes': lineBoxes.map((e) => e.toJson()).toList(),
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
        vietnameseDetected: (json['vietnameseDetected'] ?? '').toString(),
        bilingualScript: (json['bilingualScript'] ?? '').toString(),
        breakdown: (json['breakdown'] is List)
            ? (json['breakdown'] as List)
                .whereType<Map>()
                .map((m) => WordGloss.fromJson(Map<String, dynamic>.from(m)))
                .toList()
            : const [],
        lineBoxes: (json['lineBoxes'] is List)
            ? (json['lineBoxes'] as List)
                .whereType<Map>()
                .map((m) => OcrLineBox.fromJson(Map<String, dynamic>.from(m)))
                .toList()
            : const [],
        notes: (json['notes'] ?? '').toString(),
        sourceLabel: (json['sourceLabel'] ?? 'OCR Ngoại tuyến').toString(),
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
