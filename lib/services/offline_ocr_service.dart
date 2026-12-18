import 'dart:typed_data';
import '../data/tai_sonla_dictionary.dart';
import '../models/app_models.dart';
import 'native_bridge_service.dart';
import 'tai_transliterator.dart';

/// Bộ máy OCR chữ Thái Sơn La QĐ 1428/2013 chạy 100% NGOẠI TUYẾN trực tiếp trên điện thoại.
/// Không cần Internet, không cần API Key.
/// - Nhận diện 70 ký tự gốc trích xuất từ tài liệu QĐ 1428/2013
/// - Nhận diện chữ số (0–9) trong văn bản
/// - Tự phân biệt & tách riêng chữ tiếng Việt nếu có trong ảnh để không làm nhiễu phiên âm chữ Thái
class OfflineOcrService {
  OfflineOcrService._();

  static Future<OcrResult> scanImage({
    required Uint8List imageBytes,
    required AppSettings settings,
    String sourceLabel = 'OCR Ngoại tuyến (QĐ 1428)',
  }) async {
    await TaiSonLaDictionary.ensureLoaded();
    final raw = await NativeBridgeService.runOfflineOcr(imageBytes);
    final engineMode = (raw['engineMode'] ?? 'classic_qd1428').toString();
    final rawTai = (raw['taiScript'] ?? '').toString().trim();
    // Khi chạy lõi AI ONNX CTC, Kotlin đã tách từ & hiệu chỉnh chính tả QĐ 1428 chuẩn xác — không chạy lại Viterbi Dart tránh xé âm tiết
    final recognizedTai = engineMode == 'onnx_ctc'
        ? rawTai
        : TaiSonLaDictionary.refineHandwrittenSpacing(rawTai);
    final vietDetected = (raw['vietnameseDetected'] ?? '').toString().trim();
    final bilingualRawOrig = (raw['bilingualScript'] ?? '').toString().trim();
    final bilingualRaw = bilingualRawOrig.isNotEmpty
        ? (engineMode == 'onnx_ctc'
            ? bilingualRawOrig
            : TaiSonLaDictionary.refineHandwrittenSpacing(bilingualRawOrig))
        : '';
    final numbersDetected = (raw['numbersDetected'] ?? '').toString().trim();
    final glyphCount = (raw['glyphCount'] is num) ? (raw['glyphCount'] as num).toInt() : 0;
    final lineCount = (raw['lineCount'] is num) ? (raw['lineCount'] as num).toInt() : 0;
    final confidence = (raw['confidence'] is num) ? (raw['confidence'] as num).toInt() : 0;

    if (recognizedTai.isEmpty && vietDetected.isEmpty) {
      throw Exception(
        'Chưa phát hiện được nét chữ Thái hoặc số rõ ràng trong vùng ảnh đã chọn. '
        'Hãy cắt sát vào dòng chữ, giữ giấy phẳng và đủ sáng rồi thử Quét lại.',
      );
    }

    final displayTai = settings.ancientNoToneMode
        ? TaiTransliterator.stripToneMarks(recognizedTai)
        : recognizedTai;

    // Phiên âm & tra nghĩa theo cách đọc tiếng Việt (100% ngoại tuyến)
    final offline = TaiTransliterator.translateOffline(displayTai);

    final breakdown = offline.breakdown
        .map((s) => WordGloss(
              tai: s.tai,
              transliteration: s.roman,
              vietnamese: s.vietGloss.isNotEmpty ? s.vietGloss : '(chưa có trong từ điển — bấm Tra Google)',
              note: '${s.series}${s.toneDesc.isNotEmpty ? ' • ${s.toneDesc}' : ''}',
            ))
        .toList();

    final engineDesc = engineMode == 'onnx_ctc'
        ? 'AI ONNX CTC + Từ điển'
        : 'Ngoại tuyến QĐ 1428';
    final noteParts = <String>[
      'Nhận diện $engineDesc: $glyphCount ký tự ($lineCount dòng), độ khớp TB $confidence%.',
    ];
    if (numbersDetected.isNotEmpty) {
      noteParts.add('Số nhận diện được: $numbersDetected.');
    }
    if (vietDetected.isNotEmpty) {
      noteParts.add('Chữ tiếng Việt phát hiện riêng trong ảnh (đã tách khỏi phần chữ Thái): "$vietDetected".');
    }

    return OcrResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      taiScript: displayTai,
      transliteration: offline.transliteration,
      ruleTransliteration: offline.transliteration,
      vietnameseTranslation: offline.vietnamese,
      vietnameseDetected: vietDetected,
      bilingualScript: bilingualRaw.isNotEmpty ? bilingualRaw : displayTai,
      breakdown: breakdown,
      notes: noteParts.join(' '),
      sourceLabel: '$sourceLabel • Ngoại tuyến',
    );
  }
}
