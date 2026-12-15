import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../services/native_bridge_service.dart';
import '../theme/app_theme.dart';

/// Hộp thoại xem trước & xuất chữ Thái Sơn La QĐ 1428 ra ảnh PNG sắc nét
/// để gửi sang Zalo, Messenger, Facebook ngay cả khi máy người nhận chưa cài font.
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

  Future<void> _handleAction({required bool share}) async {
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
      if (share) {
        await NativeBridgeService.shareImageBytes(
          bytes,
          fileName,
          caption: _includeReading && widget.readingText.isNotEmpty
              ? widget.readingText
              : 'Chữ Thái Sơn La (QĐ 1428/2013)',
        );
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
                    'Xuất ảnh chữ Thái Sơn La (PNG)',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Gửi qua Zalo, Messenger, Facebook — người nhận đọc được nguyên nét chữ QĐ 1428 dù chưa cài font.',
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
                        color: AppTheme.textMuted.withOpacity(0.75),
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
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _handleAction(share: false),
                    icon: const Icon(Icons.save_alt_rounded, size: 18),
                    label: const Text('Lưu Thư viện'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _busy ? null : () => _handleAction(share: true),
                    icon: _busy
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Gửi Zalo / App khác'),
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
