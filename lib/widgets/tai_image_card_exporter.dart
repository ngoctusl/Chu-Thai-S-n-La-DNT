import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../services/native_bridge_service.dart';
import '../theme/app_theme.dart';

/// Hộp thoại xem trước & xuất/copy trực tiếp ảnh PNG chữ Thái Sơn La QĐ 1428 sắc nét
/// để dán hoặc gửi sang Zalo, Messenger, Facebook ngay cả khi máy người nhận chưa cài font.
class TaiImageCardExporter {
  static Future<void> show(
    BuildContext context, {
    required String taiText,
    required String fontFamily,
    String readingText = '',
    String meaningText = '',
  }) async {
    if (taiText.trim().isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TaiImageExportSheet(
        taiText: taiText.trim(),
        fontFamily: fontFamily,
        readingText: readingText.trim(),
        meaningText: meaningText.trim(),
      ),
    );
  }

  /// Tạo nhanh ảnh PNG chữ Thái Sơn La bằng Canvas độ phân giải cao (không cần mở hộp thoại)
  /// và sao chép thẳng vào bộ nhớ tạm Android để dán 1 chạm vào Zalo, Messenger, Facebook.
  static Future<void> copyImageDirectly(
    BuildContext context, {
    required String taiText,
    String fontFamily = 'TaiSonLaQD1428',
    String readingText = '',
    String meaningText = '',
    bool includeReading = true,
  }) async {
    final cleanTai = taiText.trim();
    if (cleanTai.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final bytes = await renderCardPngBytes(
        taiText: cleanTai,
        fontFamily: fontFamily,
        readingText: includeReading ? readingText.trim() : '',
        meaningText: includeReading ? meaningText.trim() : '',
      );
      final ts = DateTime.now().millisecondsSinceEpoch;
      final msg = await NativeBridgeService.copyImageToClipboard(
        bytes,
        'ChuThaiSonLa_$ts.png',
      );
      messenger?.showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
      );
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  /// Vẽ thẻ chữ Thái Sơn La độ phân giải cao (1080px, nền giấy cổ sắc nét) thành PNG bytes.
  static Future<Uint8List> renderCardPngBytes({
    required String taiText,
    String fontFamily = 'TaiSonLaQD1428',
    String readingText = '',
    String meaningText = '',
    bool parchmentStyle = true,
  }) async {
    const double cardW = 1080.0;
    const double padX = 64.0;
    const double padTop = 64.0;
    const double padBottom = 46.0;
    const double maxTextW = cardW - padX * 2;

    // Tự co cỡ chữ hợp lý cho cả từ đơn lẫn đoạn dài nhiều dòng
    final double taiFontSize = taiText.length <= 24
        ? 92.0
        : (taiText.length <= 80 ? 74.0 : 58.0);

    final taiPainter = TextPainter(
      text: TextSpan(
        text: taiText,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: taiFontSize,
          height: 1.48,
          color: AppTheme.primaryIndigo,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxTextW);

    TextPainter? readingPainter;
    if (readingText.isNotEmpty) {
      readingPainter = TextPainter(
        text: TextSpan(
          text: readingText,
          style: const TextStyle(
            fontSize: 40.0,
            fontWeight: FontWeight.w700,
            height: 1.35,
            color: AppTheme.textDark,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxTextW);
    }

    final validMeaning = meaningText.isNotEmpty &&
        !meaningText.startsWith('Chưa có trong từ điển') &&
        meaningText.toLowerCase() != readingText.toLowerCase();
    TextPainter? meaningPainter;
    if (validMeaning) {
      meaningPainter = TextPainter(
        text: TextSpan(
          text: meaningText,
          style: const TextStyle(
            fontSize: 34.0,
            fontStyle: FontStyle.italic,
            height: 1.35,
            color: Color(0xFF1B6E3D),
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxTextW);
    }

    final footerPainter = TextPainter(
      text: TextSpan(
        text: 'Chữ Thái Sơn La (QĐ 1428/2013) • DNT',
        style: TextStyle(
          fontSize: 25.0,
          color: AppTheme.textMuted.withAlpha(195),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxTextW);

    double totalH = padTop + taiPainter.height;
    if (readingPainter != null || meaningPainter != null) {
      totalH += 30.0 + 4.0 + 26.0; // khoảng cách + thanh kẻ + khoảng cách
      if (readingPainter != null) totalH += readingPainter.height;
      if (meaningPainter != null) {
        totalH += (readingPainter != null ? 12.0 : 0.0) + meaningPainter.height;
      }
    }
    totalH += 36.0 + footerPainter.height + padBottom;
    final int outW = cardW.round();
    final int outH = totalH.ceil().clamp(260, 4800);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()));

    final bgColor = parchmentStyle ? const Color(0xFFFAF5E8) : Colors.white;
    final borderColor = parchmentStyle ? const Color(0xFFD9BC7A) : Colors.grey.shade300;

    // Nền ngoài trắng nhẹ + thẻ bo góc sắc nét
    canvas.drawRect(
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      Paint()..color = bgColor,
    );
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(10, 10, outW - 20.0, outH - 20.0),
      const Radius.circular(32),
    );
    canvas.drawRRect(rrect, Paint()..color = bgColor);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5,
    );

    double y = padTop;
    taiPainter.paint(canvas, Offset((outW - taiPainter.width) * 0.5, y));
    y += taiPainter.height;

    if (readingPainter != null || meaningPainter != null) {
      y += 30.0;
      canvas.drawRect(
        Rect.fromCenter(center: Offset(outW * 0.5, y + 2.0), width: 140.0, height: 4.0),
        Paint()..color = borderColor,
      );
      y += 30.0;
      if (readingPainter != null) {
        readingPainter.paint(canvas, Offset((outW - readingPainter.width) * 0.5, y));
        y += readingPainter.height;
      }
      if (meaningPainter != null) {
        if (readingPainter != null) y += 12.0;
        meaningPainter.paint(canvas, Offset((outW - meaningPainter.width) * 0.5, y));
        y += meaningPainter.height;
      }
    }

    y += 36.0;
    footerPainter.paint(canvas, Offset((outW - footerPainter.width) * 0.5, y));

    final picture = recorder.endRecording();
    final ui.Image img = await picture.toImage(outW, outH);
    final ByteData? byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (byteData == null) {
      throw Exception('Không tạo được ảnh PNG chữ Thái');
    }
    return byteData.buffer.asUint8List();
  }
}

class _TaiImageExportSheet extends StatefulWidget {
  final String taiText;
  final String fontFamily;
  final String readingText;
  final String meaningText;

  const _TaiImageExportSheet({
    required this.taiText,
    required this.fontFamily,
    required this.readingText,
    required this.meaningText,
  });

  @override
  State<_TaiImageExportSheet> createState() => _TaiImageExportSheetState();
}

class _TaiImageExportSheetState extends State<_TaiImageExportSheet> {
  final GlobalKey _captureKey = GlobalKey();
  bool _includeReading = true;
  bool _parchmentStyle = true;
  bool _busy = false;

  Future<Uint8List?> _capturePng() async {
    final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
    final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  Future<void> _handleAction(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Future.delayed(const Duration(milliseconds: 60));
      final bytes = await _capturePng();
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Không chụp được ảnh chữ Thái');
      }
      final ts = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'ChuThaiSonLa_$ts.png';
      if (action == 'share') {
        await NativeBridgeService.shareImageBytes(
          bytes,
          fileName,
          caption: _includeReading && widget.readingText.isNotEmpty
              ? widget.readingText
              : 'Chữ Thái Sơn La (QĐ 1428/2013)',
        );
      } else if (action == 'copy') {
        final msg = await NativeBridgeService.copyImageToClipboard(bytes, fileName);
        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
          );
        }
      } else {
        final msg = await NativeBridgeService.saveImageToGallery(bytes, fileName);
        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = _parchmentStyle ? const Color(0xFFFAF5E8) : Colors.white;
    final borderColor = _parchmentStyle ? const Color(0xFFD9BC7A) : Colors.grey.shade300;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).viewInsets.bottom + 18),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Row(
              children: [
                Icon(Icons.image_rounded, color: AppTheme.primaryIndigo),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Xuất & Copy ảnh chữ Thái Sơn La (PNG)',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Copy dán thẳng hoặc gửi qua Zalo, Messenger, Facebook — máy người nhận xem đúng nét QĐ 1428 dù chưa cài font.',
              style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 12),

            // Vùng render ảnh PNG sắc nét (3x pixelRatio)
            RepaintBoundary(
              key: _captureKey,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      widget.taiText,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: widget.fontFamily,
                        fontSize: 30,
                        height: 1.45,
                        color: AppTheme.primaryIndigo,
                      ),
                    ),
                    if (_includeReading && widget.readingText.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: 48,
                        height: 1.5,
                        color: borderColor,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.readingText,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textDark,
                        ),
                      ),
                      if (widget.meaningText.isNotEmpty &&
                          !widget.meaningText.startsWith('Chưa có trong từ điển')) ...[
                        const SizedBox(height: 4),
                        Text(
                          widget.meaningText,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            fontStyle: FontStyle.italic,
                            color: Color(0xFF1B6E3D),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Chữ Thái Sơn La (QĐ 1428/2013) • DNT',
                      style: TextStyle(
                        fontSize: 10,
                        color: AppTheme.textMuted.withAlpha(190),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            Wrap(
              spacing: 8,
              children: [
                if (widget.readingText.isNotEmpty)
                  FilterChip(
                    label: const Text('Kèm cách đọc tiếng Việt', style: TextStyle(fontSize: 12)),
                    selected: _includeReading,
                    onSelected: (v) => setState(() => _includeReading = v),
                  ),
                FilterChip(
                  label: Text(_parchmentStyle ? 'Nền giấy cổ' : 'Nền trắng', style: const TextStyle(fontSize: 12)),
                  selected: _parchmentStyle,
                  onSelected: (v) => setState(() => _parchmentStyle = v),
                ),
              ],
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _handleAction('copy'),
                    icon: const Icon(Icons.content_copy_rounded, size: 16),
                    label: const Text('Copy ảnh', style: TextStyle(fontSize: 12.5)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primaryIndigo,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _handleAction('save'),
                    icon: const Icon(Icons.save_alt_rounded, size: 16),
                    label: const Text('Lưu ảnh', style: TextStyle(fontSize: 12.5)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _busy ? null : () => _handleAction('share'),
                    icon: _busy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.share_rounded, size: 16),
                    label: const Text('Gửi Zalo', style: TextStyle(fontSize: 12.5)),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
