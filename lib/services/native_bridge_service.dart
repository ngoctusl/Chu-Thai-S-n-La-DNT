import 'package:flutter/services.dart';

/// Cầu nối gọi trực tiếp Android native (MainActivity.kt):
/// - Xuất & chia sẻ file Font (.ttf) chữ Thái Sơn La ra điện thoại
/// - Mở cài đặt Bàn phím hệ thống Android (IME) và bộ chọn bàn phím
class NativeBridgeService {
  static const MethodChannel _channel = MethodChannel('com.dnt.thaisonla/native');

  /// Lưu file Font .ttf vào thư mục Download/ThaiSonLa_Fonts và trả về đường dẫn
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

  /// Chia sẻ file Font .ttf sang ứng dụng khác (zFont 3, Themes, Zalo, WPS...)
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

  /// Mở màn hình Cài đặt Bàn phím ảo trên Android để bật "Bàn phím Chữ Thái Sơn La - DNT"
  static Future<void> openKeyboardSettings() async {
    try {
      await _channel.invokeMethod('openKeyboardSettings');
    } catch (_) {}
  }

  /// Mở hộp thoại chọn Bàn phím Android (InputMethodPicker)
  static Future<void> showKeyboardPicker() async {
    try {
      await _channel.invokeMethod('showKeyboardPicker');
    } catch (_) {}
  }

  /// Kiểm tra xem Bàn phím Chữ Thái Sơn La - DNT đã được bật trong hệ thống chưa
  static Future<bool> isTaiKeyboardEnabled() async {
    try {
      final enabled = await _channel.invokeMethod<bool>('isTaiKeyboardEnabled');
      return enabled == true;
    } catch (_) {
      return false;
    }
  }
}
