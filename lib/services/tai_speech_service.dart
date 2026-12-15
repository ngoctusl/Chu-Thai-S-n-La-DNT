import 'package:flutter_tts/flutter_tts.dart';

/// Dịch vụ phát âm / đọc chữ Thái Sơn La và đánh vần theo quy tắc QĐ 1428/2013
class TaiSpeechService {
  TaiSpeechService._();

  static final FlutterTts _tts = FlutterTts();
  static bool _initialized = false;

  static Future<void> _ensureInit() async {
    if (_initialized) return;
    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.setSpeechRate(0.45);
      _initialized = true;
    } catch (_) {}
  }

  /// Đọc trơn phiên âm chữ Thái Sơn La (tốc độ chậm hơn một chút để rõ từng âm tiết)
  static Future<void> speakTaiReading(String romanText, {bool slow = false}) async {
    final cleaned = romanText.trim();
    if (cleaned.isEmpty) return;
    await _ensureInit();
    await _tts.stop();
    await _tts.setSpeechRate(slow ? 0.34 : 0.44);
    await _tts.speak(cleaned);
  }

  /// Đọc đánh vần từng chữ theo quy tắc Trang 5 QĐ 1428/2013 (nguyên âm -> cuối -> đầu -> lò ...)
  static Future<void> speakSpelling(String spellingText) async {
    final cleaned = spellingText.trim();
    if (cleaned.isEmpty) return;
    await _ensureInit();
    await _tts.stop();
    await _tts.setSpeechRate(0.40);
    await _tts.speak(cleaned.replaceAll('-', ', ').replaceAll('=', ', là '));
  }

  /// Đọc bản dịch tiếng Việt
  static Future<void> speakVietnamese(String vietText) async {
    final cleaned = vietText.trim();
    if (cleaned.isEmpty) return;
    await _ensureInit();
    await _tts.stop();
    await _tts.setSpeechRate(0.50);
    await _tts.speak(cleaned);
  }

  static Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
