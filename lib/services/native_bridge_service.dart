import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Cầu nối gọi trực tiếp Android native (MainActivity.kt):
/// - Bộ máy OCR chữ Thái Sơn La 100% ngoại tuyến (OfflineTaiOcrEngine.kt, không cần API Key)
/// - Xuất & chia sẻ file Font (.ttf) chữ Thái Sơn La QĐ 1428 ra điện thoại
/// - Xuất & chia sẻ file văn bản song ngữ (.txt) sang Zalo / Ghi chú / Drive
/// - Mở cài đặt Bàn phím hệ thống Android (IME) và bộ chọn bàn phím
class NativeBridgeService {
  static const MethodChannel _channel = MethodChannel('com.dnt.thaisonla/native');

  /// Chạy bộ máy OCR nhận dạng chữ Thái Sơn La QĐ 1428 trực tiếp trên điện thoại (100% ngoại tuyến)
  static Future<Map<String, dynamic>> runOfflineOcr(Uint8List imageBytes) async {
    try {
      final res = await _channel.invokeMethod<dynamic>('runOfflineOcr', {
        'imageBytes': imageBytes,
      });
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      throw Exception('Không nhận được kết quả từ bộ máy OCR ngoại tuyến');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Lỗi bộ máy OCR ngoại tuyến');
    }
  }

  static Future<String> saveFontToDownloads(String assetPath, String fileName) async {
    try {
      final res = await _channel.invokeMethod<String>('saveFontToDownloads', {
        'assetPath': assetPath,
        'fileName': fileName,
      });
      return res ?? 'Đã lưu $fileName vào thư mục Download';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể xuất file font');
    }
  }

  static Future<void> shareFontFile(String assetPath, String fileName) async {
    try {
      await _channel.invokeMethod('shareFontFile', {
        'assetPath': assetPath,
        'fileName': fileName,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể chia sẻ file font');
    }
  }

  static Future<void> shareTextDocument(String content, String fileName) async {
    try {
      await _channel.invokeMethod('shareTextDocument', {
        'content': content,
        'fileName': fileName,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể xuất tệp văn bản');
    }
  }

  static Future<void> openKeyboardSettings() async {
    try {
      await _channel.invokeMethod('openKeyboardSettings');
    } catch (_) {}
  }

  static Future<void> showKeyboardPicker() async {
    try {
      await _channel.invokeMethod('showKeyboardPicker');
    } catch (_) {}
  }

  static Future<bool> isTaiKeyboardEnabled() async {
    try {
      final enabled = await _channel.invokeMethod<bool>('isTaiKeyboardEnabled');
      return enabled == true;
    } catch (_) {
      return false;
    }
  }
}
