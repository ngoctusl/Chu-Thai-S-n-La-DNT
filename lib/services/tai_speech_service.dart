import 'package:flutter_tts/flutter_tts.dart';

/// Dịch vụ phát âm / đọc chữ Thái Sơn La và đánh vần theo quy tắc chữ Thái
/// Có lớp chuẩn hóa ngữ âm tiếng Thái Đen Sơn La giúp giọng TTS tiếng Việt đọc tự nhiên hơn.
class TaiSpeechService {
  TaiSpeechService._();

  static final FlutterTts _tts = FlutterTts();
  static bool _initialized = false;
  static double _defaultRate = 0.45;

  static void setDefaultRate(double rate) {
    _defaultRate = rate.clamp(0.28, 0.65);
  }

  static Future<void> _ensureInit() async {
    if (_initialized) return;
    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.setSpeechRate(_defaultRate);
      _initialized = true;
    } catch (_) {}
  }

  /// Chuẩn hóa phiên âm tiếng Thái Sơn La sang dạng dễ phát âm chuẩn nhất cho TTS tiếng Việt
  static String normalizeForSonLaTts(String romanText) {
    var s = romanText.trim();
    if (s.isEmpty) return '';

    // Chuyển dấu ŏ (tổ cao trong bảng chữ Thái Sơn La) sang o và bỏ ký hiệu kéo dài ˉ để TTS đọc tự nhiên
    s = s.replaceAll('ŏ', 'o').replaceAll('Ŏ', 'O').replaceAll('ˉ', '');

    // Quy tắc âm tắc Tổ thấp: chỉ bỏ đuôi -k (chữ co tổ thấp ꪀ) khi đi với dấu sắc không Mai xiêng (vd: Mák bốp → Má bốp);
    // giữ nguyên đuôi -t, -p và -c (khi có Mai xiêng hoặc Tổ cao)
    s = s.replaceAllMapped(
      RegExp(r'([áắấéếíóốớúứý])k\b', caseSensitive: false),
      (m) => m.group(1)!,
    );

    // Chuyển đuôi âm tắc -k còn lại (Tổ cao bán nặng) sang -c cho TTS tiếng Việt đọc đúng âm cuối
    s = s.replaceAllMapped(RegExp(r'([aăâeêioôơuưyáàảãạắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữự])k\b', caseSensitive: false), (m) => '${m.group(1)}c');

    // Chuẩn hóa phụ âm cổ khho -> kh, phho -> ph
    s = s.replaceAll(RegExp(r'\bkhho', caseSensitive: false), 'kho');
    s = s.replaceAll(RegExp(r'\bphho', caseSensitive: false), 'pho');

    // Nguyên âm kép đặc trưng "aư" -> "a ư" đọc liền mạch
    s = s.replaceAll('aư', 'au');

    // Dấu nối trong đánh vần chữ Thái Sơn La
    s = s.replaceAll(' • ', '. ').replaceAll(' - ', ', ').replaceAll(' lò ', ', là ');
    return s;
  }

  /// Đọc trơn phiên âm chữ Thái Sơn La
  static Future<void> speakTaiReading(String romanText, {bool slow = false}) async {
    final normalized = normalizeForSonLaTts(romanText);
    if (normalized.isEmpty) return;
    await _ensureInit();
    await _tts.stop();
    await _tts.setSpeechRate(slow ? (_defaultRate * 0.78).clamp(0.26, 0.42) : _defaultRate);
    await _tts.speak(normalized);
  }

  /// Đọc đánh vần từng chữ theo quy tắc Trang 5 chữ Thái Sơn La
  static Future<void> speakSpelling(String spellingText) async {
    final normalized = normalizeForSonLaTts(spellingText);
    if (normalized.isEmpty) return;
    await _ensureInit();
    await _tts.stop();
    await _tts.setSpeechRate((_defaultRate * 0.88).clamp(0.30, 0.46));
    await _tts.speak(normalized);
  }

  /// Đọc bản dịch tiếng Việt
  static Future<void> speakVietnamese(String vietText) async {
    final cleaned = vietText.trim();
    if (cleaned.isEmpty) return;
    await _ensureInit();
    await _tts.stop();
    await _tts.setSpeechRate((_defaultRate + 0.05).clamp(0.35, 0.62));
    await _tts.speak(cleaned);
  }

  static Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
