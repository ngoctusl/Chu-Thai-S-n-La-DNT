import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/native_bridge_service.dart';
import '../theme/app_theme.dart';

/// Hộp thoại tự động tìm vùng chữ / trang giấy kiểu CamScanner:
/// - Tự động khoanh vùng chữ (hoặc 4 góc trang giấy), bỏ nền bàn & lề thừa
/// - Kéo 4 góc tự do + 4 điểm giữa cạnh + kính lúp phóng to 2.5x có tâm ngắm
/// - Duỗi thẳng phối cảnh + tự động xóa ô ly vở & tăng nét chữ hoàn toàn tự động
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
  // 4 góc chuẩn hóa [0..1]: TL, TR, BR, BL
  List<Offset> _corners = const [
    Offset(0.06, 0.08),
    Offset(0.94, 0.08),
    Offset(0.94, 0.92),
    Offset(0.06, 0.92),
  ];
  bool _detecting = false;
  bool _processing = false;
  String _activeMode = 'text'; // 'text' | 'page' | 'full'
  int? _draggingCorner; // 0..3 khi đang kéo góc -> hiện kính lúp 2.5x kiểu CamScanner
  String _statusHint = 'Đang tự động khoanh vùng chữ...';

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
    await _autoDetectQuad('text');
  }

  Future<void> _autoDetectQuad(String mode) async {
    if (_detecting) return;
    setState(() {
      _detecting = true;
      _activeMode = mode;
      _statusHint = mode == 'page'
          ? 'Đang tự động tìm 4 góc trang giấy...'
          : 'Đang tự động tìm & bám sát vùng có chữ...';
    });
    try {
      final pts = await NativeBridgeService.detectTextQuad(
        widget.imageBytes,
        quarterTurns: _quarterTurns,
        mode: mode,
      );
      if (mounted && pts.length == 8) {
        setState(() {
          _corners = [
            Offset(pts[0].clamp(0.0, 1.0), pts[1].clamp(0.0, 1.0)),
            Offset(pts[2].clamp(0.0, 1.0), pts[3].clamp(0.0, 1.0)),
            Offset(pts[4].clamp(0.0, 1.0), pts[5].clamp(0.0, 1.0)),
            Offset(pts[6].clamp(0.0, 1.0), pts[7].clamp(0.0, 1.0)),
          ];
          _statusHint = mode == 'page'
              ? 'Đã tự bắt 4 góc trang giấy — giữ góc vàng để hiện kính lúp chỉnh nét'
              : 'Đã tự bám sát vùng chữ — kéo góc/cạnh nếu cần chỉnh thêm rồi bấm Quét ngay';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusHint = 'Kéo 4 góc vàng sát quanh dòng chữ rồi bấm Quét ngay';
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
      // Luôn tự động duỗi phối cảnh + tự xóa ô ly vở + tăng nét chữ tối ưu
      final warped = await NativeBridgeService.warpAndEnhanceDocument(
        widget.imageBytes,
        flatCorners,
        quarterTurns: _quarterTurns,
        enhance: true,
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

  void _dragEdge(int edgeIdx, Offset delta, Size boxSize) {
    final dx = delta.dx / boxSize.width;
    final dy = delta.dy / boxSize.height;
    final a = edgeIdx;
    final b = (edgeIdx + 1) % 4;
    final next = List<Offset>.from(_corners);
    next[a] = Offset(
      (next[a].dx + dx).clamp(0.0, 1.0),
      (next[a].dy + dy).clamp(0.0, 1.0),
    );
    next[b] = Offset(
      (next[b].dx + dx).clamp(0.0, 1.0),
      (next[b].dy + dy).clamp(0.0, 1.0),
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
          title: const Text('Căn vùng chữ thông minh', style: TextStyle(fontSize: 15.5)),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _processing ? null : () => Navigator.of(context).pop(null),
          ),
          actions: [
            TextButton.icon(
              onPressed: _processing ? null : _applyWarpAndReturn,
              icon: const Icon(Icons.check, color: Color(0xFFFFE08A)),
              label: const Text(
                'Quét ngay',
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
                          double dispW = constraints.maxWidth - 28;
                          double dispH = dispW / aspect;
                          if (dispH > constraints.maxHeight - 24) {
                            dispH = constraints.maxHeight - 24;
                            dispW = dispH * aspect;
                          }
                          final boxSize = Size(dispW, dispH);
                          final ptsPx = _corners
                              .map((p) => Offset(p.dx * dispW, p.dy * dispH))
                              .toList();

                          // Kính lúp phóng to 2.5x đặt ở góc đối diện ngón tay đang kéo
                          final dragIdx = _draggingCorner;
                          final showLoupeRight = dragIdx != null && _corners[dragIdx].dx < 0.5;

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
                                // 4 điểm giữa cạnh (kéo cả cạnh giống CamScanner)
                                for (int e = 0; e < 4; e++)
                                  _edgeHandle(ptsPx[e], ptsPx[(e + 1) % 4], e, boxSize),
                                // 4 góc co phối cảnh tự do
                                for (int i = 0; i < 4; i++)
                                  _cornerHandle(ptsPx[i], i, boxSize),
                                // Kính lúp phóng to 2.5x khi kéo góc
                                if (dragIdx != null)
                                  Positioned(
                                    top: 8,
                                    left: showLoupeRight ? null : 8,
                                    right: showLoupeRight ? 8 : null,
                                    child: IgnorePointer(
                                      child: Container(
                                        width: 112,
                                        height: 112,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(color: AppTheme.accentGold, width: 2.5),
                                          boxShadow: const [
                                            BoxShadow(color: Colors.black87, blurRadius: 10),
                                          ],
                                        ),
                                        child: ClipOval(
                                          child: CustomPaint(
                                            painter: _MagnifierLoupePainter(
                                              image: img,
                                              quarterTurns: _quarterTurns,
                                              normFocus: _corners[dragIdx],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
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
                      _modeBtn('Vùng chữ', Icons.auto_fix_high_rounded, 'text', () => _autoDetectQuad('text')),
                      const SizedBox(width: 6),
                      _modeBtn('Trang giấy', Icons.crop_free_rounded, 'page', () => _autoDetectQuad('page')),
                      const SizedBox(width: 6),
                      _modeBtn('Toàn ảnh', Icons.fit_screen_rounded, 'full', () {
                        setState(() {
                          _activeMode = 'full';
                          _corners = const [
                            Offset(0.0, 0.0),
                            Offset(1.0, 0.0),
                            Offset(1.0, 1.0),
                            Offset(0.0, 1.0),
                          ];
                          _statusHint = 'Đang chọn toàn bộ ảnh';
                        });
                      }),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: (_processing || _detecting)
                            ? null
                            : () async {
                                setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
                                await _autoDetectQuad(_activeMode == 'page' ? 'page' : 'text');
                              },
                        icon: const Icon(Icons.rotate_right, color: Colors.white, size: 17),
                        label: const Text('Xoay 90°', style: TextStyle(color: Colors.white, fontSize: 12)),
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
                        label: const Text('Duỗi góc & Quét', style: TextStyle(fontSize: 13)),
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

  Widget _modeBtn(String label, IconData icon, String modeKey, VoidCallback onTap) {
    final selected = _activeMode == modeKey;
    return Expanded(
      child: OutlinedButton.icon(
        onPressed: (_processing || _detecting) ? null : onTap,
        icon: Icon(
          icon,
          size: 15,
          color: selected ? const Color(0xFFFFE08A) : Colors.white70,
        ),
        label: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? const Color(0xFFFFE08A) : Colors.white70,
          ),
        ),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          backgroundColor: selected ? AppTheme.primaryIndigo.withAlpha(140) : Colors.transparent,
          side: BorderSide(
            color: selected ? const Color(0xFFFFE08A) : Colors.white24,
            width: selected ? 1.4 : 1.0,
          ),
        ),
      ),
    );
  }

  Widget _cornerHandle(Offset center, int index, Size boxSize) {
    final isDragging = _draggingCorner == index;
    return Positioned(
      left: center.dx - 22,
      top: center.dy - 22,
      child: GestureDetector(
        onPanStart: (_) => setState(() => _draggingCorner = index),
        onPanUpdate: (d) => _dragCorner(index, d.delta, boxSize),
        onPanEnd: (_) => setState(() => _draggingCorner = null),
        onPanCancel: () => setState(() => _draggingCorner = null),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          color: Colors.transparent,
          child: Container(
            width: isDragging ? 26 : 22,
            height: isDragging ? 26 : 22,
            decoration: BoxDecoration(
              color: isDragging ? const Color(0xFF00E676) : AppTheme.accentGold,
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

  Widget _edgeHandle(Offset a, Offset b, int edgeIdx, Size boxSize) {
    final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
    final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
    return Positioned(
      left: mid.dx - 16,
      top: mid.dy - 16,
      child: GestureDetector(
        onPanUpdate: (d) => _dragEdge(edgeIdx, d.delta, boxSize),
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          color: Colors.transparent,
          child: Transform.rotate(
            angle: angle,
            child: Container(
              width: 22,
              height: 7,
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(235),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: AppTheme.accentGold, width: 1.4),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 3),
                ],
              ),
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

    final mask = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addPath(poly, Offset.zero)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(mask, Paint()..color = Colors.black.withAlpha(140));

    // Lưới 3x3 nhẹ bên trong tứ giác giúp căn thẳng dòng chữ như CamScanner
    final gridPaint = Paint()
      ..color = Colors.white.withAlpha(65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    for (final t in const [1 / 3, 2 / 3]) {
      final top = Offset.lerp(pts[0], pts[1], t)!;
      final bot = Offset.lerp(pts[3], pts[2], t)!;
      final left = Offset.lerp(pts[0], pts[3], t)!;
      final right = Offset.lerp(pts[1], pts[2], t)!;
      canvas.drawLine(top, bot, gridPaint);
      canvas.drawLine(left, right, gridPaint);
    }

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

class _MagnifierLoupePainter extends CustomPainter {
  final ui.Image image;
  final int quarterTurns;
  final Offset normFocus;

  _MagnifierLoupePainter({
    required this.image,
    required this.quarterTurns,
    required this.normFocus,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    final q = ((quarterTurns % 4) + 4) % 4;

    // Quy đổi tọa độ chuẩn hóa (sau xoay) về tọa độ pixel trên ảnh gốc
    double srcNormX, srcNormY;
    switch (q) {
      case 1:
        srcNormX = normFocus.dy;
        srcNormY = 1.0 - normFocus.dx;
        break;
      case 2:
        srcNormX = 1.0 - normFocus.dx;
        srcNormY = 1.0 - normFocus.dy;
        break;
      case 3:
        srcNormX = 1.0 - normFocus.dy;
        srcNormY = normFocus.dx;
        break;
      default:
        srcNormX = normFocus.dx;
        srcNormY = normFocus.dy;
    }

    final patchHalf = math.min(iw, ih) * 0.08;
    final cx = srcNormX * iw;
    final cy = srcNormY * ih;
    final srcRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: patchHalf * 2,
      height: patchHalf * 2,
    );

    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.5);
    canvas.rotate(q * math.pi * 0.5);
    canvas.translate(-size.width * 0.5, -size.height * 0.5);
    canvas.drawImageRect(
      image,
      srcRect,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    // Tâm ngắm chữ thập vàng chính xác từng pixel
    final crossPaint = Paint()
      ..color = AppTheme.accentGold
      ..strokeWidth = 1.5;
    final mx = size.width * 0.5;
    final my = size.height * 0.5;
    canvas.drawLine(Offset(mx - 14, my), Offset(mx + 14, my), crossPaint);
    canvas.drawLine(Offset(mx, my - 14), Offset(mx, my + 14), crossPaint);
    canvas.drawCircle(
      Offset(mx, my),
      3.5,
      Paint()
        ..color = const Color(0xFF00E676)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _MagnifierLoupePainter oldDelegate) => true;
}
