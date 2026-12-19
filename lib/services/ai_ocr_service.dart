import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/app_models.dart';
import 'tai_transliterator.dart';

class AiOcrService {
  AiOcrService._();

  static const String _sonLaSystemPrompt = '''
Bạn là chuyên gia hàng đầu về ngôn ngữ và chữ Thái cổ truyền tỉnh Sơn La (phê chuẩn theo Quyết định số 1428/QĐ-UBND ngày 09/7/2013 của UBND tỉnh Sơn La) và bộ chữ cổ truyền dân tộc Thái tỉnh Sơn La.

QUY TẮC BẮT BUỘC KHI ĐỌC CHỮ THÁI SƠN LA (BỘ CHỮ THÁI CỔ TRUYỀN SƠN LA chữ Thái Sơn La):
1. 24 cặp phụ âm (Tổ thấp / Tổ cao):
   - bo/bŏ: ꪚ/ꪛ (b) | co/cŏ: ꪀ/ꪁ (c,k,q) | do/dŏ: ꪤ/ꪥ (d) | đo/đŏ: ꪒ/ꪓ (đ)
   - ho/hŏ: ꪬ/ꪭ (h) | lo/lŏ: ꪨ/ꪩ (l) | mo/mŏ: ꪢ/ꪣ (m) | no/nŏ: ꪘ/ꪙ (n)
   - po/pŏ: ꪜ/ꪝ (p) | ngo/ngŏ: ꪈ/ꪉ (ng) | xo/xŏ: ꪎ/ꪏ (x,s) | to/tŏ: ꪔ/ꪕ (t)
   - tho/thŏ: ꪖ/ꪗ (th) | vo/vŏ: ꪪ/ꪫ (v) | pho/phŏ: ꪠ/ꪡ (ph,f) | cho/chŏ: ꪊ/ꪋ (ch)
   - nho/nhŏ: ꪐ/ꪑ (nh) | kho/khŏ: ꪂ/ꪃ (kh) | o/ŏ: ꪮ/ꪯ (o) | khho: ꪄ/ꪅ
   - Tro: ꪌ/ꪍ | phho: ꪞ/ꪟ | Go: ꪆ/ꪇ | Ro: ꪦ/ꪧ
2. 19 Nguyên âm (May):
   - ꪱ (a), ꪺ (ua/uô), ꪮ (o giữa 3 ký tự), ꪹ (ưa/ươ), ꪵ (e), ꪼ (ay), ꪹ...ꪸ (ê), ꪹ...ꪷ (ơ), ꪶ (ô), ꪻ (aư), ꪲ (i/y), ꪸ (ia/iê), ꪾ (ăm), ꪳ (ư), ꪷ (o trên), ꪴ (u dưới), ꪽ (ăn), ꪹ...ꪱ (au), ꪰ (ă trước ꪉ/ꪒ/ꪀ).
3. 8 Thanh điệu:
   - Tổ thấp: không dấu = huyền; mai xiêng nưng (꪿) = sắc; mai xiêng song (꫁) = hỏi; âm tắc cuối ꪀ/ꪚ/ꪒ = đọc như dấu sắc bỏ âm cuối (vd: Mák → Má).
   - Tổ cao: không dấu = âm cao không dấu; mai xiêng nưng (꪿) = kéo dài giữa không dấu & huyền (ˉ); mai xiêng song (꫁) = nặng; âm tắc cuối ꪀ/ꪚ/ꪒ = bán nặng.
4. 5 Ký tự đặc biệt: ꫛ (côn = người), ꫜ (nưng = một), ꫝ (nhắc lại từ trước), ꫞ (mở đầu thơ/hát), ꫟ (kết thúc thơ/hát).

NHIỆM VỤ:
Hãy nhận diện chính xác toàn bộ chữ Thái trong ảnh, xuất đúng mã Bộ chữ Thái Sơn La, phiên âm theo tỉnh Sơn La và dịch trực tiếp sang tiếng Việt tự nhiên theo tiếng Thái Đen Sơn La (Sơn La).
Nếu văn bản cổ không có dấu thanh điệu, hãy dựa vào ngữ cảnh tiếng Thái Đen Sơn La để xác định phiên âm và nghĩa chính xác nhất, đồng thời ghi chú ngắn ở trường "notes".

CHỈ TRẢ VỀ JSON HỢP LỆ (không kèm markdown thừa) theo cấu trúc:
{
  "tai_script": "văn bản chữ Thái Bộ chữ Thái Sơn La trích xuất được",
  "transliteration": "phiên âm theo cách đọc tiếng Việt",
  "vietnamese_translation": "bản dịch tiếng Việt mượt mà theo tiếng Thái Đen Sơn La (Sơn La)",
  "breakdown": [
    {"tai": "từ chữ Thái", "transliteration": "phiên âm", "vietnamese": "nghĩa tiếng Việt", "note": "ghi chú ngắn nếu có"}
  ],
  "notes": "ghi chú thêm về ngữ cảnh hoặc thanh điệu cổ nếu có"
}
''';


  static Future<String> _runWithKeyRotation({
    required AppSettings settings,
    required Future<String> Function(String apiKey) runner,
  }) async {
    final keys = settings.apiKeysList;
    if (keys.isEmpty) {
      throw Exception(
        'Chưa nhập API Key AI. Vui lòng vào tab "Font & IME" để nhập Gemini API Key (có thể nhập nhiều key, mỗi dòng 1 key để tự xoay vòng).',
      );
    }
    Object? lastErr;
    for (int i = 0; i < keys.length; i++) {
      try {
        return await runner(keys[i]);
      } catch (e) {
        lastErr = e;
        final msg = e.toString().toLowerCase();
        final retryable = msg.contains('429') ||
            msg.contains('quota') ||
            msg.contains('rate') ||
            msg.contains('resource_exhausted') ||
            msg.contains('401') ||
            msg.contains('403');
        if (!retryable || i == keys.length - 1) rethrow;
      }
    }
    throw Exception(lastErr?.toString() ?? 'Tất cả API Key đều gặp lỗi.');
  }

  /// Kiểm tra phiên bản mới từ GitHub Releases (trả về map {latest, url, hasUpdate})
  static Future<Map<String, dynamic>> checkGithubUpdate({
    required String repo,
    required String currentVersion,
  }) async {
    final cleaned = repo.trim().replaceAll(RegExp(r'^https?://github\.com/'), '').replaceAll(RegExp(r'/+$'), '');
    if (!cleaned.contains('/')) {
      throw Exception('Vui lòng nhập tên repo GitHub dạng "ten-tai-khoan/ten-repo".');
    }
    final res = await http.get(
      Uri.parse('https://api.github.com/repos/$cleaned/releases/latest'),
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Không kiểm tra được GitHub Releases (HTTP ${res.statusCode}).');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = (data['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^v'), '');
    String apkUrl = (data['html_url'] ?? '').toString();
    if (data['assets'] is List) {
      for (final a in data['assets'] as List) {
        if (a is Map && (a['name'] ?? '').toString().endsWith('.apk')) {
          apkUrl = (a['browser_download_url'] ?? apkUrl).toString();
          break;
        }
      }
    }
    final hasUpdate = tag.isNotEmpty && tag != currentVersion;
    return {'latest': tag, 'url': apkUrl, 'hasUpdate': hasUpdate};
  }

  /// Quét ảnh chụp / ảnh thư viện bằng AI Vision (Gemini / OpenAI / Custom)
  static Future<OcrResult> scanImage({
    required Uint8List imageBytes,
    required String mimeType,
    required AppSettings settings,
    required String sourceLabel,
  }) async {
    final b64 = base64Encode(imageBytes);
    final rawJsonText = await _runWithKeyRotation(
      settings: settings,
      runner: (key) => settings.apiProvider == 'gemini'
          ? _callGeminiVision(
              apiKey: key,
              model: settings.modelName.trim().isEmpty ? 'gemini-2.5-flash' : settings.modelName.trim(),
              base64Image: b64,
              mimeType: mimeType,
            )
          : _callOpenAiCompatibleVision(
              baseUrl: settings.apiProvider == 'openai'
                  ? 'https://api.openai.com/v1'
                  : settings.customBaseUrl.trim(),
              apiKey: key,
              model: settings.modelName.trim().isEmpty ? 'gpt-4o-mini' : settings.modelName.trim(),
              base64Image: b64,
              mimeType: mimeType,
            ),
    );

    return _parseOcrJson(rawJsonText, sourceLabel);
  }

  /// Dịch văn bản chữ Thái / phiên âm bằng AI ngữ cảnh chữ Thái Sơn La
  static Future<OcrResult> translateTextWithAi({
    required String inputText,
    required AppSettings settings,
  }) async {
    if ((settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first).isEmpty) {
      throw Exception('Chưa nhập API Key AI trong tab "Font & Cài đặt".');
    }
    final userPrompt =
        'Hãy phân tích, chuẩn hóa chữ Thái Sơn La (Bộ chữ Thái Sơn La), phiên âm và dịch sang tiếng Việt theo tiếng Thái Đen Sơn La (Sơn La) cho đoạn sau:\n\n$inputText';

    final rawJsonText = settings.apiProvider == 'gemini'
        ? await _callGeminiText(
            apiKey: (settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first),
            model: settings.modelName.trim().isEmpty ? 'gemini-2.5-flash' : settings.modelName.trim(),
            prompt: userPrompt,
          )
        : await _callOpenAiCompatibleText(
            baseUrl: settings.apiProvider == 'openai'
                ? 'https://api.openai.com/v1'
                : settings.customBaseUrl.trim(),
            apiKey: (settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first),
            model: settings.modelName.trim().isEmpty ? 'gpt-4o-mini' : settings.modelName.trim(),
            prompt: userPrompt,
          );

    return _parseOcrJson(rawJsonText, 'Dịch AI Thái Sơn La');
  }


  /// Dịch ngược từ Tiếng Việt sang tiếng Thái Đen Sơn La (Sơn La) và chữ Thái cổ truyền chữ Thái Sơn La
  static Future<OcrResult> translateVietnameseToTaiWithAi({
    required String vietText,
    required AppSettings settings,
  }) async {
    if ((settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first).isEmpty) {
      throw Exception('Chưa nhập API Key AI trong tab "Font & IME".');
    }
    final userPrompt =
        'Hãy dịch câu tiếng Việt sau sang tiếng Thái Đen Sơn La (Sơn La) tự nhiên, viết chuẩn bằng Bộ chữ Thái cổ truyền tỉnh Sơn La (theo bộ chữ chữ Thái Sơn La Sơn La), kèm phiên âm chuẩn Sơn La và phân tích từng từ:\n\n$vietText';

    final rawJsonText = settings.apiProvider == 'gemini'
        ? await _callGeminiText(
            apiKey: (settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first),
            model: settings.modelName.trim().isEmpty ? 'gemini-2.5-flash' : settings.modelName.trim(),
            prompt: userPrompt,
          )
        : await _callOpenAiCompatibleText(
            baseUrl: settings.apiProvider == 'openai'
                ? 'https://api.openai.com/v1'
                : settings.customBaseUrl.trim(),
            apiKey: (settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first),
            model: settings.modelName.trim().isEmpty ? 'gpt-4o-mini' : settings.modelName.trim(),
            prompt: userPrompt,
          );

    return _parseOcrJson(rawJsonText, 'Dịch ngược Việt → Thái AI');
  }

  /// Kiểm tra kết nối API Key
  static Future<String> testConnection(AppSettings settings) async {
    if ((settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first).isEmpty) {
      throw Exception('Vui lòng nhập API Key trước khi kiểm tra.');
    }
    if (settings.apiProvider == 'gemini') {
      final model = settings.modelName.trim().isEmpty ? 'gemini-2.5-flash' : settings.modelName.trim();
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${Uri.encodeComponent((settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first))}',
      );
      final res = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': 'Trả lời đúng 2 từ: Kết nối OK'}
              ]
            }
          ]
        }),
      ).timeout(const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return 'Kết nối Gemini ($model) thành công!';
      }
      throw Exception('Lỗi Gemini (${res.statusCode}): ${_extractError(res.body)}');
    } else {
      final base = (settings.apiProvider == 'openai'
              ? 'https://api.openai.com/v1'
              : settings.customBaseUrl.trim())
          .replaceAll(RegExp(r'/+$'), '');
      final model = settings.modelName.trim().isEmpty ? 'gpt-4o-mini' : settings.modelName.trim();
      final res = await http.post(
        Uri.parse('$base/chat/completions'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${(settings.apiKeysList.isEmpty ? '' : settings.apiKeysList.first)}',
        },
        body: jsonEncode({
          'model': model,
          'messages': [
            {'role': 'user', 'content': 'Reply OK'}
          ],
          'max_tokens': 16,
        }),
      ).timeout(const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return 'Kết nối API ($model) thành công!';
      }
      throw Exception('Lỗi API (${res.statusCode}): ${_extractError(res.body)}');
    }
  }

  static Future<String> _callGeminiVision({
    required String apiKey,
    required String model,
    required String base64Image,
    required String mimeType,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${Uri.encodeComponent(apiKey)}',
    );
    final res = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'system_instruction': {
          'parts': [
            {'text': _sonLaSystemPrompt}
          ]
        },
        'contents': [
          {
            'parts': [
              {
                'text':
                    'Đọc toàn bộ chữ Thái Sơn La trong ảnh này, phiên âm và dịch sang tiếng Việt theo tiếng Thái Đen Sơn La (Sơn La). Trả về JSON.'
              },
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': base64Image,
                }
              }
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.15,
          'responseMimeType': 'application/json',
        },
      }),
    ).timeout(const Duration(seconds: 60));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Lỗi Gemini OCR (${res.statusCode}): ${_extractError(res.body)}');
    }
    final data = jsonDecode(res.body);
    final text = data['candidates']?[0]?['content']?['parts']?[0]?['text'];
    if (text == null || text.toString().trim().isEmpty) {
      throw Exception('AI không trả về nội dung nhận diện.');
    }
    return text.toString();
  }

  /// Chép lời & dịch trực tiếp từ tệp âm thanh (.mp3, .m4a, .wav, .ogg...) bằng Gemini Multimodal
  static Future<Map<String, dynamic>> transcribeAudio({
    required Uint8List audioBytes,
    required String mimeType,
    required AppSettings settings,
    required bool isVietToTai,
  }) async {
    final b64 = base64Encode(audioBytes);
    final prompt = isVietToTai
        ? 'Hãy nghe kỹ đoạn âm thanh này (tiếng Việt hoặc xen tiếng Thái). '
            'Chép chính xác toàn bộ lời nói thành văn bản tiếng Việt trong trường "transcript", '
            'đồng thời dịch sang chữ Thái Sơn La chuẩn (tai_script), phiên âm (transliteration) và nghĩa tiếng Việt (vietnamese_translation). '
            'CHỈ TRẢ VỀ JSON HỢP LỆ: {"transcript": "...", "tai_script": "...", "transliteration": "...", "vietnamese_translation": "...", "notes": "..."}'
        : 'Hãy nghe kỹ đoạn âm thanh này (giọng nói tiếng Thái Sơn La hoặc tiếng Việt). '
            'Chép chính xác lời nói thành chữ Thái Sơn La trong trường "tai_script", phiên âm tiếng Thái sang chữ quốc ngữ trong "transliteration" và "transcript", '
            'cùng bản dịch tiếng Việt tự nhiên trong "vietnamese_translation". '
            'CHỈ TRẢ VỀ JSON HỢP LỆ: {"transcript": "...", "tai_script": "...", "transliteration": "...", "vietnamese_translation": "...", "notes": "..."}';

    final rawJson = await _runWithKeyRotation(
      settings: settings,
      runner: (key) => _callGeminiAudio(
        apiKey: key,
        model: settings.modelName.trim().isEmpty ? 'gemini-2.5-flash' : settings.modelName.trim(),
        base64Audio: b64,
        mimeType: mimeType,
        prompt: prompt,
      ),
    );
    String clean = rawJson.trim();
    if (clean.startsWith('```')) {
      clean = clean.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      clean = clean.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final sIdx = clean.indexOf('{');
    final eIdx = clean.lastIndexOf('}');
    if (sIdx >= 0 && eIdx > sIdx) {
      clean = clean.substring(sIdx, eIdx + 1);
    }
    final decoded = jsonDecode(clean);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    throw Exception('Không phân tích được kết quả chép lời âm thanh.');
  }

  static Future<String> _callGeminiAudio({
    required String apiKey,
    required String model,
    required String base64Audio,
    required String mimeType,
    required String prompt,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${Uri.encodeComponent(apiKey)}',
    );
    final res = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'system_instruction': {
          'parts': [
            {'text': _sonLaSystemPrompt}
          ]
        },
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': base64Audio,
                }
              }
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.15,
          'responseMimeType': 'application/json',
        },
      }),
    ).timeout(const Duration(seconds: 75));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Lỗi Gemini Audio (${res.statusCode}): ${_extractError(res.body)}');
    }
    final data = jsonDecode(res.body);
    final text = data['candidates']?[0]?['content']?['parts']?[0]?['text'];
    if (text == null || text.toString().trim().isEmpty) {
      throw Exception('AI không nghe thấy lời nói rõ ràng trong tệp âm thanh.');
    }
    return text.toString();
  }

  static Future<String> _callGeminiText({
    required String apiKey,
    required String model,
    required String prompt,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${Uri.encodeComponent(apiKey)}',
    );
    final res = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'system_instruction': {
          'parts': [
            {'text': _sonLaSystemPrompt}
          ]
        },
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.2,
          'responseMimeType': 'application/json',
        },
      }),
    ).timeout(const Duration(seconds: 45));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Lỗi Gemini (${res.statusCode}): ${_extractError(res.body)}');
    }
    final data = jsonDecode(res.body);
    final text = data['candidates']?[0]?['content']?['parts']?[0]?['text'];
    if (text == null || text.toString().trim().isEmpty) {
      throw Exception('AI không trả về kết quả dịch.');
    }
    return text.toString();
  }

  static Future<String> _callOpenAiCompatibleVision({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String base64Image,
    required String mimeType,
  }) async {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final res = await http.post(
      Uri.parse('$base/chat/completions'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
      },
      body: jsonEncode({
        'model': model,
        'temperature': 0.15,
        'messages': [
          {'role': 'system', 'content': _sonLaSystemPrompt},
          {
            'role': 'user',
            'content': [
              {
                'type': 'text',
                'text':
                    'Đọc toàn bộ chữ Thái Sơn La trong ảnh này, phiên âm và dịch sang tiếng Việt theo tiếng Thái Đen Sơn La (Sơn La). Chỉ trả về JSON.'
              },
              {
                'type': 'image_url',
                'image_url': {'url': 'data:$mimeType;base64,$base64Image'}
              }
            ]
          }
        ],
      }),
    ).timeout(const Duration(seconds: 60));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Lỗi Vision API (${res.statusCode}): ${_extractError(res.body)}');
    }
    final data = jsonDecode(res.body);
    final content = data['choices']?[0]?['message']?['content'];
    if (content == null || content.toString().trim().isEmpty) {
      throw Exception('API không trả về kết quả.');
    }
    return content.toString();
  }

  static Future<String> _callOpenAiCompatibleText({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String prompt,
  }) async {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final res = await http.post(
      Uri.parse('$base/chat/completions'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
      },
      body: jsonEncode({
        'model': model,
        'temperature': 0.2,
        'messages': [
          {'role': 'system', 'content': _sonLaSystemPrompt},
          {'role': 'user', 'content': prompt},
        ],
      }),
    ).timeout(const Duration(seconds: 45));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Lỗi API (${res.statusCode}): ${_extractError(res.body)}');
    }
    final data = jsonDecode(res.body);
    final content = data['choices']?[0]?['message']?['content'];
    if (content == null || content.toString().trim().isEmpty) {
      throw Exception('API không trả về kết quả.');
    }
    return content.toString();
  }

  static OcrResult _parseOcrJson(String rawText, String sourceLabel) {
    String cleaned = rawText.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      cleaned = cleaned.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final startIdx = cleaned.indexOf('{');
    final endIdx = cleaned.lastIndexOf('}');
    if (startIdx >= 0 && endIdx > startIdx) {
      cleaned = cleaned.substring(startIdx, endIdx + 1);
    }

    Map<String, dynamic> map;
    try {
      map = Map<String, dynamic>.from(jsonDecode(cleaned) as Map);
    } catch (_) {
      map = {
        'tai_script': '',
        'transliteration': '',
        'vietnamese_translation': rawText.trim(),
        'breakdown': const [],
        'notes': 'Phản hồi không đúng JSON chuẩn, hiển thị nguyên văn.',
      };
    }

    final taiScript = (map['tai_script'] ?? '').toString().trim();
    final aiTranslit = (map['transliteration'] ?? '').toString().trim();
    final ruleTranslit = taiScript.isNotEmpty ? TaiTransliterator.taiToRoman(taiScript) : '';
    final viet = (map['vietnamese_translation'] ?? '').toString().trim();
    final notes = (map['notes'] ?? '').toString().trim();

    final breakdown = <WordGloss>[];
    if (map['breakdown'] is List) {
      for (final item in map['breakdown'] as List) {
        if (item is Map) {
          breakdown.add(WordGloss(
            tai: (item['tai'] ?? '').toString(),
            transliteration: (item['transliteration'] ?? '').toString(),
            vietnamese: (item['vietnamese'] ?? '').toString(),
            note: (item['note'] ?? '').toString(),
          ));
        }
      }
    }

    return OcrResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      taiScript: taiScript,
      transliteration: aiTranslit.isNotEmpty ? aiTranslit : ruleTranslit,
      ruleTransliteration: ruleTranslit,
      vietnameseTranslation: viet,
      breakdown: breakdown,
      notes: notes,
      sourceLabel: sourceLabel,
    );
  }

  static String _extractError(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        return (decoded['error']['message'] ?? body).toString();
      }
    } catch (_) {}
    return body.length > 220 ? '${body.substring(0, 220)}...' : body;
  }
}
