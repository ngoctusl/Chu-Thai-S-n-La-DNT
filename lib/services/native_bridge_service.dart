import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Cầu nối gọi trực tiếp Android native (MainActivity.kt):
/// - Bộ máy OCR chữ Thái Sơn La 100% ngoại tuyến (OfflineTaiOcrEngine.kt, không cần API Key)
/// - Tự động nhận diện hãng máy & hỗ trợ cài font hệ thống (.mtz Xiaomi/HyperOS, zFont 3, Magisk .zip)
/// - Xuất & chia sẻ file Font (.ttf), ảnh chữ Thái (.png), văn bản song ngữ (.txt)
/// - Mở cài đặt Bàn phím hệ thống Android (IME) và bộ chọn bàn phím
class NativeBridgeService {
  static const MethodChannel _channel = MethodChannel('com.dnt.thaisonla/native');

  /// Chạy bộ máy OCR nhận dạng chữ Thái Sơn La trực tiếp trên điện thoại (100% ngoại tuyến)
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

  /// Tự động tìm vùng chứa chữ trong ảnh (trả về 8 tọa độ chuẩn hóa 4 góc TL, TR, BR, BL)
  static Future<List<double>> detectTextQuad(
    Uint8List imageBytes, {
    int quarterTurns = 0,
    String mode = 'text',
  }) async {
    try {
      final res = await _channel.invokeMethod<dynamic>('detectTextQuad', {
        'imageBytes': imageBytes,
        'quarterTurns': quarterTurns,
        'mode': mode,
      });
      if (res is List && res.length == 8) {
        return res.map((e) => (e as num).toDouble()).toList();
      }
    } catch (_) {}
    return const [0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92];
  }

  /// Duỗi phẳng 4 góc phối cảnh (co góc) và làm sạch nền ô ly trước khi quét OCR
  static Future<Uint8List> warpAndEnhanceDocument(
    Uint8List imageBytes,
    List<double> corners, {
    int quarterTurns = 0,
    bool enhance = true,
  }) async {
    try {
      final res = await _channel.invokeMethod<Uint8List>('warpAndEnhanceDocument', {
        'imageBytes': imageBytes,
        'corners': corners,
        'quarterTurns': quarterTurns,
        'enhance': enhance,
      });
      if (res != null && res.isNotEmpty) return res;
    } catch (_) {}
    return imageBytes;
  }

  /// Chọn file âm thanh từ máy (.mp3, .m4a, .wav, .ogg, .aac...) để chép lời & dịch
  static Future<Map<String, dynamic>> pickAudioFile() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('pickAudioFile');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      return {'ok': false, 'message': 'Không thể chọn tệp âm thanh: $e'};
    }
    return const {'ok': false, 'cancelled': true};
  }

  /// Bắt đầu ghi âm Micro trực tiếp (dự phòng khi máy không có Dịch vụ giọng nói Google)
  static Future<Map<String, dynamic>> startAudioRecording() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('startAudioRecording');
      if (res is Map) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'message': 'Lỗi ghi âm: $e'};
    }
    return const {'ok': false, 'message': 'Không khởi động được ghi âm'};
  }

  /// Dừng ghi âm Micro trực tiếp và trả về bytes âm thanh (.m4a)
  static Future<Map<String, dynamic>> stopAudioRecording() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('stopAudioRecording');
      if (res is Map) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'message': 'Lỗi dừng ghi âm: $e'};
    }
    return const {'ok': false, 'message': 'Không dừng được ghi âm'};
  }

  /// Mở Camera dịch trực tiếp Chữ Thái Sơn La (AR overlay + nút Tạm dừng & Chụp vào app)
  static Future<String?> openLiveCameraOcr() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('openLiveCameraOcr');
      if (res is Map && res['ok'] == true && res['path'] is String) {
        final p = (res['path'] as String).trim();
        if (p.isNotEmpty) return p;
      }
    } catch (_) {}
    return null;
  }

  /// Xoay nhanh ảnh đang quét theo góc 90° (quarterTurns = 1: xoay phải 90°)
  static Future<Uint8List> rotateImageBytes(Uint8List imageBytes, {int quarterTurns = 1}) async {
    try {
      final res = await _channel.invokeMethod<Uint8List>('rotateImageBytes', {
        'imageBytes': imageBytes,
        'quarterTurns': quarterTurns,
      });
      if (res != null && res.isNotEmpty) return res;
    } catch (_) {}
    return imageBytes;
  }

  /// Lấy thông tin hãng máy và trạng thái cài đặt Chủ đề / zFont 3
  static Future<Map<String, dynamic>> getDeviceBrandInfo() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('getDeviceBrandInfo');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } catch (_) {}
    return {
      'manufacturer': '',
      'brand': '',
      'model': '',
      'sdkInt': 0,
      'hasZFont': false,
      'hasXiaomiThemes': false,
    };
  }

  /// Tự động đóng gói gói chủ đề .mtz (Xiaomi / Redmi / POCO - MIUI & HyperOS)
  static Future<String> exportXiaomiMtz({bool openAfter = true}) async {
    try {
      final res = await _channel.invokeMethod<String>('exportXiaomiMtz', {
        'openAfter': openAfter,
      });
      return res ?? 'Đã tạo gói font .mtz trong Download/ThaiSonLa_Fonts';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể tạo gói font .mtz');
    }
  }

  /// Tự động tạo Module Magisk / KernelSU (.zip) cho máy đã Root
  static Future<String> exportMagiskModule({bool shareAfter = false}) async {
    try {
      final res = await _channel.invokeMethod<String>('exportMagiskModule', {
        'shareAfter': shareAfter,
      });
      return res ?? 'Đã tạo Module Magisk (.zip) trong Download/ThaiSonLa_Fonts';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể tạo Module Magisk');
    }
  }

  /// Gửi thẳng tệp .ttf sang zFont 3 (nếu đã cài) hoặc mở bộ chọn chia sẻ hệ thống
  static Future<String> openFontInZFontOrShare(String assetPath, String fileName) async {
    try {
      final res = await _channel.invokeMethod<String>('openInZFontOrShare', {
        'assetPath': assetPath,
        'fileName': fileName,
      });
      return res ?? 'Đã mở tệp font';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể mở tệp font');
    }
  }

  /// Kiểm tra trực tiếp xem font hệ thống Android hiện tại có hiển thị được chữ Thái Sơn La không
  static Future<Map<String, dynamic>> checkSystemFontStatus() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('checkSystemFontStatus');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } catch (_) {}
    return const {
      'active': false,
      'matchedGlyphs': 0,
      'totalGlyphs': 8,
      'guardEnabled': false,
      'backupExists': false,
    };
  }

  /// Bật/tắt chế độ duy trì & tự kiểm tra font định kỳ (sau khi khởi động lại hoặc mỗi 6 giờ)
  static Future<bool> setFontGuardEnabled(bool enabled) async {
    try {
      final res = await _channel.invokeMethod<bool>('setFontGuardEnabled', {'enabled': enabled});
      return res ?? enabled;
    } catch (_) {
      return false;
    }
  }

  /// Tạo gói Sao lưu HyperOS / MIUI (.bak) giống zFont 3 (không cần cài zFont 3)
  static Future<Map<String, dynamic>> exportHyperOsBackupPackage() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('exportHyperOsBackupPackage');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      throw Exception('Không tạo được gói Sao lưu HyperOS/MIUI');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không tạo được gói Sao lưu HyperOS/MIUI');
    }
  }

  /// Mở thẳng mục Sao lưu & Khôi phục cục bộ trên Xiaomi / HyperOS
  static Future<void> openMiuiBackupSettings() async {
    try {
      await _channel.invokeMethod('openMiuiBackupSettings');
    } catch (_) {}
  }

  /// Mở thẳng ứng dụng Chủ đề (Themes) của Xiaomi / HyperOS
  static Future<void> openThemesApp() async {
    try {
      await _channel.invokeMethod('openThemesApp');
    } catch (_) {}
  }

  /// Kiểm tra 2 quyền tự động cài Font HyperOS/MIUI (Ghi thẳng MIUI/backup + Trợ lý tự động bấm)
  static Future<Map<String, bool>> getAutoInstallPermissions() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('getAutoInstallPermissions');
      if (res is Map) {
        return {
          'allFiles': res['allFiles'] == true,
          'accessibility': res['accessibility'] == true,
        };
      }
    } catch (_) {}
    return const {'allFiles': false, 'accessibility': false};
  }

  /// Mở màn hình cấp quyền "Truy cập tất cả tệp" để ghi thẳng vào MIUI/backup/AllBackup/
  static Future<void> openAllFilesPermissionSettings() async {
    try {
      await _channel.invokeMethod('openAllFilesPermissionSettings');
    } catch (_) {}
  }

  /// Mở màn hình Cài đặt Hỗ trợ tiếp cận (Accessibility) để bật Trợ lý tự động cài Font
  static Future<void> openAccessibilitySettings() async {
    try {
      await _channel.invokeMethod('openAccessibilitySettings');
    } catch (_) {}
  }

  /// Tự động trọn gói 1 chạm: ghi thẳng gói .bak vào MIUI/backup, bật Watchdog và khởi chạy Trợ lý tự bấm
  static Future<Map<String, dynamic>> startAutoHyperOsFontInstall() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('startAutoHyperOsFontInstall');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      throw Exception('Không thể khởi chạy tự động cài Font');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể khởi chạy tự động cài Font');
    }
  }

  /// Dừng phiên trợ lý tự động cài Font nếu đang chạy
  static Future<void> stopAutoHyperOsFontInstall() async {
    try {
      await _channel.invokeMethod('stopAutoHyperOsFontInstall');
    } catch (_) {}
  }

  /// Mở cài đặt Ngôn ngữ & Khu vực (dùng cho OPPO / Realme / OnePlus chọn vùng Myanmar)
  static Future<void> openRegionSettings() async {
    try {
      await _channel.invokeMethod('openRegionSettings');
    } catch (_) {}
  }

  /// Mở màn hình cài đặt Phông chữ / Hiển thị của điện thoại
  static Future<void> openSystemFontSettings() async {
    try {
      await _channel.invokeMethod('openSystemFontSettings');
    } catch (_) {}
  }

  /// Chia sẻ ảnh PNG chữ Thái sang Zalo / Messenger / Facebook
  static Future<void> shareImageBytes(
    Uint8List imageBytes,
    String fileName, {
    String caption = '',
  }) async {
    try {
      await _channel.invokeMethod('shareImageBytes', {
        'imageBytes': imageBytes,
        'fileName': fileName,
        'caption': caption,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể chia sẻ ảnh chữ Thái');
    }
  }

  /// Lưu ảnh PNG chữ Thái vào Thư viện ảnh (Pictures/ChuThaiSonLa)
  /// Sao chép trực tiếp ảnh PNG chữ Thái vào bộ nhớ tạm Android (dán thẳng vào Zalo/Messenger)
  static Future<String> copyImageToClipboard(Uint8List imageBytes, String fileName) async {
    try {
      final res = await _channel.invokeMethod<String>('copyImageToClipboard', {
        'imageBytes': imageBytes,
        'fileName': fileName,
      });
      return res ?? 'Đã sao chép ảnh chữ Thái vào bộ nhớ tạm!';
    } catch (e) {
      throw Exception('Không thể sao chép ảnh: $e');
    }
  }

  static Future<String> saveImageToGallery(Uint8List imageBytes, String fileName) async {
    try {
      final res = await _channel.invokeMethod<String>('saveImageToGallery', {
        'imageBytes': imageBytes,
        'fileName': fileName,
      });
      return res ?? 'Đã lưu ảnh vào Thư viện ảnh';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể lưu ảnh vào Thư viện');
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

  /// Xuất & chia sẻ tệp Word (.docx) song ngữ ngoại tuyến trực tiếp từ Android native
  static Future<void> shareDocxDocument({
    required String title,
    required String taiScript,
    required String transliteration,
    required String vietnamese,
    required String fileName,
  }) async {
    try {
      await _channel.invokeMethod('shareDocxDocument', {
        'title': title,
        'taiScript': taiScript,
        'transliteration': transliteration,
        'vietnamese': vietnamese,
        'fileName': fileName,
      });
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể xuất tệp Word (.docx)');
    }
  }

  static Future<void> openUrl(String url) async {
    if (url.trim().isEmpty) return;
    try {
      await _channel.invokeMethod('openUrl', {'url': url.trim()});
    } catch (_) {}
  }

  /// Mở Google tìm nghĩa theo cách đọc tiếng Thái Sơn La (không cần API Key)
  static Future<void> searchGoogleReading(String reading) async {
    final clean = reading.trim();
    if (clean.isEmpty) return;
    final query = Uri.encodeComponent('"$clean" tiếng thái sơn la nghĩa là gì');
    final url = 'https://www.google.com/search?q=$query';
    await openUrl(url);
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

  /// Bật micro nhận diện giọng nói Android gốc (SpeechRecognizer vi-VN) phục vụ Thoại 2 chiều
  static Future<Map<String, dynamic>> startVoiceRecognition({String locale = 'vi-VN'}) async {
    try {
      final res = await _channel.invokeMethod<dynamic>('startVoiceRecognition', {
        'locale': locale,
      });
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return {'status': 'error', 'message': 'Không nhận được dữ liệu giọng nói'};
    } on PlatformException catch (e) {
      return {'status': 'error', 'message': e.message ?? 'Lỗi nhận diện giọng nói'};
    } catch (e) {
      return {'status': 'error', 'message': 'Thiết bị chưa hỗ trợ nhận diện giọng nói'};
    }
  }

  /// Dừng phiên nghe giọng nói đang chạy
  static Future<void> stopVoiceRecognition() async {
    try {
      await _channel.invokeMethod('stopVoiceRecognition');
    } catch (_) {}
  }

  /// Trạng thái lõi OCR (ONNX CTC đã nạp hay đang dùng lõi cổ điển + số mẫu luyện đã lưu)
  static Future<Map<String, dynamic>> getOcrEngineStatus() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('getOcrEngineStatus');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } catch (_) {}
    return {'onnxLoaded': false, 'source': 'none', 'sampleCount': 0};
  }

  /// Lưu 1 cặp mẫu (ảnh đã cắt + nhãn chữ Thái chuẩn) để fine-tune model viết tay trên Colab
  static Future<int> saveOcrTrainingSample(Uint8List imageBytes, String label) async {
    try {
      final res = await _channel.invokeMethod<dynamic>('saveOcrTrainingSample', {
        'imageBytes': imageBytes,
        'label': label,
      });
      if (res is Map && res['count'] is num) {
        return (res['count'] as num).toInt();
      }
      return 0;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể lưu mẫu luyện OCR');
    }
  }

  /// Tự động cắt đúng khung 1 dòng (x0,y0,x1,y1) đã được người dùng đối chiếu & duyệt để tự học
  static Future<int> saveLineCropTrainingSample({
    required Uint8List imageBytes,
    required double x0,
    required double y0,
    required double x1,
    required double y1,
    required String label,
  }) async {
    try {
      final res = await _channel.invokeMethod<dynamic>('saveLineCropTrainingSample', {
        'imageBytes': imageBytes,
        'x0': x0,
        'y0': y0,
        'x1': x1,
        'y1': y1,
        'label': label,
      });
      if (res is Map && res['count'] is num) {
        return (res['count'] as num).toInt();
      }
      return 0;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể lưu mẫu tự học dòng chữ');
    }
  }

  /// Đóng gói toàn bộ mẫu đã lưu thành TaiSonLa_OCR_Samples.zip và mở chia sẻ
  static Future<Map<String, dynamic>> exportOcrTrainingSamplesZip() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('exportOcrTrainingSamplesZip');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      throw Exception('Không thể xuất file mẫu');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể xuất bộ mẫu luyện OCR');
    }
  }

  /// Liệt kê toàn bộ mẫu OCR đã lưu/đã nhập trên máy (mới nhất trước)
  static Future<List<Map<String, dynamic>>> listOcrTrainingSamples() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('listOcrTrainingSamples');
      if (res is List) {
        return res
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Mở bộ chọn file Android để nhập thêm bộ mẫu OCR (.zip) đã xuất trước đó
  static Future<Map<String, dynamic>> importOcrTrainingSamplesZip() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('importOcrTrainingSamplesZip');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return {'ok': false, 'message': 'Không nhận được phản hồi'};
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể nhập bộ mẫu OCR');
    }
  }

  /// Xóa 1 mẫu OCR đã học theo thư mục id
  static Future<int> deleteOcrTrainingSample(String id) async {
    try {
      final res = await _channel.invokeMethod<dynamic>('deleteOcrTrainingSample', {'id': id});
      if (res is Map && res['count'] is num) {
        return (res['count'] as num).toInt();
      }
    } catch (_) {}
    return 0;
  }

  /// Tự động quét và xóa các mẫu OCR bị trùng ảnh (giữ bản mới nhất)
  static Future<Map<String, dynamic>> deduplicateOcrTrainingSamples() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('deduplicateOcrTrainingSamples');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } catch (_) {}
    return {'ok': false, 'removed': 0, 'count': 0};
  }

  /// Xóa toàn bộ mẫu OCR đã học trên máy
  static Future<int> clearOcrTrainingSamples() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('clearOcrTrainingSamples');
      if (res is Map && res['count'] is num) {
        return (res['count'] as num).toInt();
      }
    } catch (_) {}
    return 0;
  }

  /// Mở bộ chọn file Android để nạp TaiSonLa_ONNX_Model.zip (hoặc tai_ocr_ctc.onnx) từ Colab
  static Future<Map<String, dynamic>> importOnnxOcrModel() async {
    try {
      final res = await _channel.invokeMethod<dynamic>('importOnnxOcrModel');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return {'ok': false, 'message': 'Không nhận được phản hồi'};
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể nạp model ONNX');
    }
  }

  static void Function(int percent, int received, int total)? _apkProgressListener;

  /// Đăng ký lắng nghe tiến độ tải file APK cập nhật từ Android native
  static void setApkDownloadProgressListener(
    void Function(int percent, int received, int total)? listener,
  ) {
    _apkProgressListener = listener;
    if (listener == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onApkDownloadProgress' && call.arguments is Map) {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final pct = (args['percent'] is num) ? (args['percent'] as num).toInt() : 0;
        final rec = (args['received'] is num) ? (args['received'] as num).toInt() : 0;
        final tot = (args['total'] is num) ? (args['total'] as num).toInt() : 0;
        _apkProgressListener?.call(pct, rec, tot);
      }
    });
  }

  /// Tải trực tiếp file APK cập nhật và mở trình cài đặt Android (không hiện đường dẫn)
  /// Hiển thị thông báo hệ thống để người dùng chạm vào là cài đặt bản cập nhật ngay
  static Future<bool> showUpdateReadyNotification({
    required String fileName,
    String version = '',
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('showUpdateReadyNotification', {
        'fileName': fileName,
        'version': version,
        'expectedSize': expectedSize,
        'expectedSha256': expectedSha256,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<String> downloadAndInstallApk({
    required String url,
    required String fileName,
    String version = '',
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      final res = await _channel.invokeMethod<String>('downloadAndInstallApk', {
        'url': url,
        'fileName': fileName,
        'version': version,
        'expectedSize': expectedSize,
        'expectedSha256': expectedSha256,
      });
      return res ?? 'Đã mở trình cài đặt bản cập nhật';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể tải hoặc cài đặt bản cập nhật');
    }
  }

  /// Kiểm tra gói APK đã được tải sẵn và toàn vẹn trong bộ nhớ ứng dụng hay chưa
  static Future<bool> hasDownloadedApk({
    required String fileName,
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('hasDownloadedApk', {
        'fileName': fileName,
        'expectedSize': expectedSize,
        'expectedSha256': expectedSha256,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Tải sẵn file APK cập nhật ở chế độ nền (không mở trình cài đặt ngay)
  static Future<String> downloadApkOnly({
    required String url,
    required String fileName,
    String version = '',
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      final res = await _channel.invokeMethod<String>('downloadApkOnly', {
        'url': url,
        'fileName': fileName,
        'version': version,
        'expectedSize': expectedSize,
        'expectedSha256': expectedSha256,
      });
      return res ?? fileName;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể tải sẵn gói cập nhật');
    }
  }

  /// Mở trình cài đặt Android cho gói APK đã tải sẵn (có xác thực toàn vẹn trước khi mở)
  static Future<String> installDownloadedApk({
    required String fileName,
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      final res = await _channel.invokeMethod<String>('installDownloadedApk', {
        'fileName': fileName,
        'expectedSize': expectedSize,
        'expectedSha256': expectedSha256,
      });
      return res ?? 'Đã mở trình cài đặt bản cập nhật';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Không thể mở trình cài đặt');
    }
  }
}
