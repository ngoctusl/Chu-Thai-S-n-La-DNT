import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/native_bridge_service.dart';
import '../theme/app_theme.dart';

/// Hộp thoại tự động tìm vùng chữ Thái, kéo 4 góc tự do (co góc / duỗi phẳng phối cảnh)
/// và làm sạch nền vở ô ly trước khi quét OCR.
class ImageCropRotateDialog extends StatefulWidget {
  final Uint8List imageBytes;

  const ImageCropRotateDialog({super.key, required this.imageBytes});

  static Future<Uint8List?> show(BuildContext context, Uint8List bytes) {
    return showDialog<Uint8List?>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ImageCropRotateDialog(imageBytes: bytes),
    );
  }

  @override
  State<ImageCropRotateDialog> createState() => _ImageCropRotateDialogState();
}

class _ImageCropRotateDialogState extends State<ImageCropRotateDialog> {
  ui.Image? _decodedImage;
  int _quarterTurns = 0;
  // 4 góc chuẩn hóa [0..1]: TL, TR, BR, BL (có thể kéo tự do như CamScanner)
  List<Offset> _corners = const [
    Offset(0.06, 0.08),
    Offset(0.94, 0.08),
    Offset(0.94, 0.92),
    Offset(0.06, 0.92),
  ];
  bool _detecting = false;
  bool _processing = false;
  bool _enhanceGrid = true;
  String _statusHint = 'Đang tự động tìm vùng có chữ...';

  @override
  void initState() {
    super.initState();
    _decodeAndAutoDetect();
  }

  Future<void> _decodeAndAutoDetect() async {
    final codec = await ui.instantiateImageCodec(widget.imageBytes);
    final frame = await codec.getNextFrame();
    if (!mounted) return;
    setState(() => _decodedImage = frame.image);
    await _autoDetectTextRegion();
  }

  Future<void> _autoDetectTextRegion() async {
    if (_detecting) return;
    setState(() {
      _detecting = true;
      _statusHint = 'Đang tự động khoanh vùng có chữ...';
    });
    try {
      final pts = await NativeBridgeService.detectTextQuad(
        widget.imageBytes,
        quarterTurns: _quarterTurns,
      );
      if (mounted && pts.length == 8) {
        setState(() {
          _corners = [
            Offset(pts[0].clamp(0.0, 1.0), pts[1].clamp(0.0, 1.0)),
            Offset(pts[2].clamp(0.0, 1.0), pts[3].clamp(0.0, 1.0)),
            Offset(pts[4].clamp(0.0, 1.0), pts[5].clamp(0.0, 1.0)),
            Offset(pts[6].clamp(0.0, 1.0), pts[7].clamp(0.0, 1.0)),
          ];
          _statusHint = 'Đã tự khoanh vùng chữ — kéo 4 góc vàng để duỗi thẳng trang giấy';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusHint = 'Kéo 4 góc vàng sát quanh dòng chữ rồi bấm Duỗi góc & Quét';
        });
      }
    } finally {
      if (mounted) setState(() => _detecting = false);
    }
  }

  Future<void> _applyWarpAndReturn() async {
    if (_processing) return;
    setState(() => _processing = true);
    try {
      final flatCorners = <double>[
        _corners[0].dx,
        _corners[0].dy,
        _corners[1].dx,
        _corners[1].dy,
        _corners[2].dx,
        _corners[2].dy,
        _corners[3].dx,
        _corners[3].dy,
      ];
      final warped = await NativeBridgeService.warpAndEnhanceDocument(
        widget.imageBytes,
        flatCorners,
        quarterTurns: _quarterTurns,
        enhance: _enhanceGrid,
      );
      if (mounted) Navigator.of(context).pop(warped);
    } catch (_) {
      if (mounted) Navigator.of(context).pop(widget.imageBytes);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  void _dragCorner(int index, Offset delta, Size boxSize) {
    final dx = delta.dx / boxSize.width;
    final dy = delta.dy / boxSize.height;
    final next = List<Offset>.from(_corners);
    next[index] = Offset(
      (next[index].dx + dx).clamp(0.0, 1.0),
      (next[index].dy + dy).clamp(0.0, 1.0),
    );
    setState(() => _corners = next);
  }

  @override
  Widget build(BuildContext context) {
    final img = _decodedImage;
    return Dialog.fullscreen(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: AppTheme.primaryIndigo,
          title: const Text('Tự tìm vùng chữ & Co góc', style: TextStyle(fontSize: 15.5)),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _processing ? null : () => Navigator.of(context).pop(null),
          ),
          actions: [
            TextButton.icon(
              onPressed: _processing ? null : _applyWarpAndReturn,
              icon: const Icon(Icons.check, color: Color(0xFFFFE08A)),
              label: const Text(
                'Duỗi & Quét',
                style: TextStyle(color: Color(0xFFFFE08A), fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_detecting)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accentGold),
                      ),
                    ),
                  Flexible(
                    child: Text(
                      _statusHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: img == null
                    ? const CircularProgressIndicator(color: Colors.white)
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final rotW = (_quarterTurns % 2 == 0) ? img.width.toDouble() : img.height.toDouble();
                          final rotH = (_quarterTurns % 2 == 0) ? img.height.toDouble() : img.width.toDouble();
                          final aspect = rotW / rotH;
                          double dispW = constraints.maxWidth - 24;
                          double dispH = dispW / aspect;
                          if (dispH > constraints.maxHeight - 24) {
                            dispH = constraints.maxHeight - 24;
                            dispW = dispH * aspect;
                          }
                          final boxSize = Size(dispW, dispH);
                          final ptsPx = _corners
                              .map((p) => Offset(p.dx * dispW, p.dy * dispH))
                              .toList();

                          return SizedBox(
                            width: dispW,
                            height: dispH,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned.fill(
                                  child: RotatedBox(
                                    quarterTurns: _quarterTurns,
                                    child: Image.memory(widget.imageBytes, fit: BoxFit.fill),
                                  ),
                                ),
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _QuadOverlayPainter(ptsPx),
                                    ),
                                  ),
                                ),
                                for (int i = 0; i < 4; i++)
                                  _cornerHandle(ptsPx[i], i, boxSize),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ),
            Container(
              color: const Color(0xFF141A22),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      FilterChip(
                        selected: _enhanceGrid,
                        onSelected: (v) => setState(() => _enhanceGrid = v),
                        label: const Text(
                          'Tăng nét chữ & lọc ô ly',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: (_processing || _detecting) ? null : _autoDetectTextRegion,
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 16, color: Color(0xFFFFE08A)),
                        label: const Text('Tự tìm chữ', style: TextStyle(color: Color(0xFFFFE08A), fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _processing
                            ? null
                            : () async {
                                setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
                                await _autoDetectTextRegion();
                              },
                        icon: const Icon(Icons.rotate_right, color: Colors.white, size: 17),
                        label: const Text('Xoay 90°', style: TextStyle(color: Colors.white, fontSize: 12)),
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white38)),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: _processing
                            ? null
                            : () => setState(() {
                                  _corners = const [
                                    Offset(0.0, 0.0),
                                    Offset(1.0, 0.0),
                                    Offset(1.0, 1.0),
                                    Offset(0.0, 1.0),
                                  ];
                                }),
                        icon: const Icon(Icons.fit_screen, color: Colors.white, size: 17),
                        label: const Text('Toàn ảnh', style: TextStyle(color: Colors.white, fontSize: 12)),
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white38)),
                      ),
                      const Spacer(),
                      ElevatedButton.icon(
                        onPressed: _processing ? null : _applyWarpAndReturn,
                        icon: _processing
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.document_scanner_rounded, size: 18),
                        label: const Text('Duỗi góc & Quét', style: TextStyle(fontSize: 12.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cornerHandle(Offset center, int index, Size boxSize) {
    return Positioned(
      left: center.dx - 20,
      top: center.dy - 20,
      child: GestureDetector(
        onPanUpdate: (d) => _dragCorner(index, d.delta, boxSize),
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          color: Colors.transparent,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: AppTheme.accentGold,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: const [
                BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 1)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuadOverlayPainter extends CustomPainter {
  final List<Offset> pts;

  _QuadOverlayPainter(this.pts);

  @override
  void paint(Canvas canvas, Size size) {
    if (pts.length != 4) return;
    final poly = Path()
      ..moveTo(pts[0].dx, pts[0].dy)
      ..lineTo(pts[1].dx, pts[1].dy)
      ..lineTo(pts[2].dx, pts[2].dy)
      ..lineTo(pts[3].dx, pts[3].dy)
      ..close();

    // Lớp phủ tối bên ngoài tứ giác
    final mask = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addPath(poly, Offset.zero)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(mask, Paint()..color = Colors.black.withAlpha(135));

    // Viền vàng tứ giác co góc
    canvas.drawPath(
      poly,
      Paint()
        ..color = AppTheme.accentGold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant _QuadOverlayPainter oldDelegate) => true;
}
