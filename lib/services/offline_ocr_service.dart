import 'dart:typed_data';
import '../models/app_models.dart';
import 'native_bridge_service.dart';
import 'tai_transliterator.dart';

/// Bộ máy OCR chữ Thái Sơn La QĐ 1428/2013 chạy 100% NGOẠI TUYẾN trực tiếp trên điện thoại.
/// Không cần Internet, không cần API Key.
/// Sử dụng mô hình đặc trưng trích xuất trực tiếp từ 70 ký tự gốc trong tài liệu QĐ 1428/2013
/// kết hợp bộ máy phiên âm & từ điển Tai Dam Sơn La ngoại tuyến.
class OfflineOcrService {
  OfflineOcrService._();

  static Future<OcrResult> scanImage({
    required Uint8List imageBytes,
    required AppSettings settings,
    String sourceLabel = 'OCR Ngoại tuyến (QĐ 1428)',
  }) async {
    final raw = await NativeBridgeService.runOfflineOcr(imageBytes);
    final recognizedTai = (raw['taiScript'] ?? '').toString().trim();
    final glyphCount = (raw['glyphCount'] is num) ? (raw['glyphCount'] as num).toInt() : 0;
    final lineCount = (raw['lineCount'] is num) ? (raw['lineCount'] as num).toInt() : 0;
    final confidence = (raw['confidence'] is num) ? (raw['confidence'] as num).toInt() : 0;

    if (recognizedTai.isEmpty) {
      throw Exception(
        'Chưa phát hiện được nét chữ Thái rõ ràng trong vùng ảnh đã chọn. '
        'Hãy cắt sát vào dòng chữ Thái, giữ giấy phẳng và đủ sáng rồi thử Quét lại.',
      );
    }

    final displayTai = settings.ancientNoToneMode
        ? TaiTransliterator.stripToneMarks(recognizedTai)
        : recognizedTai;

    // Phiên âm & dịch 100% ngoại tuyến bằng bộ máy quy tắc QĐ 1428 + từ điển Tai Dam Sơn La
    final offline = TaiTransliterator.translateOffline(displayTai);

    final breakdown = offline.breakdown
        .map((s) => WordGloss(
              tai: s.tai,
              transliteration: s.roman,
              vietnamese: s.vietGloss.isNotEmpty ? s.vietGloss : '(chưa có trong từ điển offline)',
              note: '${s.series}${s.toneDesc.isNotEmpty ? ' • ${s.toneDesc}' : ''}',
            ))
        .toList();

    final note = 'Nhận diện ngoại tuyến trực tiếp từ mẫu chữ QĐ 1428: '
        '$glyphCount ký tự ($lineCount dòng), độ khớp TB $confidence%. '
        'Bạn có thể bấm "Sửa & Gõ" nếu muốn chỉnh lại chữ viết tay.';

    return OcrResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      taiScript: displayTai,
      transliteration: offline.transliteration,
      ruleTransliteration: offline.transliteration,
      vietnameseTranslation: offline.vietnamese,
      breakdown: breakdown,
      notes: note,
      sourceLabel: '$sourceLabel • Ngoại tuyến',
    );
  }
}
