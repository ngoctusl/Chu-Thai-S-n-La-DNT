import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/native_bridge_service.dart';
import '../theme/app_theme.dart';

/// Hộp thoại tự động tìm vùng chữ / trang giấy kiểu CamScanner (v1.0.45):
/// - Tự động chuẩn hóa EXIF, tách nền bàn, gom đa đoạn chữ (không cắt mất dòng cách xa)
/// - Kéo 4 góc tự do + 4 điểm giữa cạnh + kéo trực tiếp bên trong để di chuyển cả khung
/// - Chống lộn/chéo góc tự động + kính lúp phóng to 2.5x cho cả kéo góc lẫn kéo cạnh
/// - Nới rộng / thu gọn nhanh ±3%, bật/tắt làm sáng phẳng nền giấy không mất nét mảnh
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
    Offset(0.05, 0.06),
    Offset(0.95, 0.06),
    Offset(0.95, 0.94),
    Offset(0.05, 0.94),
  ];
  bool _detecting = false;
  bool _processing = false;
  bool _enhancePaper = true;
  String _activeMode = 'text'; // 'text' | 'page' | 'full'
  int? _draggingCorner; // 0..3 khi kéo góc
  int? _draggingEdge; // 0..3 khi kéo điểm giữa cạnh
  String _statusHint = 'Đang tự động tách nền & khoanh vùng chữ...';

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
          : 'Đang tự động tách nền & bám sát toàn bộ vùng chữ...';
    });
    try {
      final pts = await NativeBridgeService.detectTextQuad(
        widget.imageBytes,
        quarterTurns: _quarterTurns,
        mode: mode,
      );
      if (mounted && pts.length == 8) {
        final next = [
          Offset(pts[0].clamp(0.0, 1.0), pts[1].clamp(0.0, 1.0)),
          Offset(pts[2].clamp(0.0, 1.0), pts[3].clamp(0.0, 1.0)),
          Offset(pts[4].clamp(0.0, 1.0), pts[5].clamp(0.0, 1.0)),
          Offset(pts[6].clamp(0.0, 1.0), pts[7].clamp(0.0, 1.0)),
        ];
        setState(() {
          if (_isValidConvexQuad(next)) {
            _corners = next;
          }
          _statusHint = mode == 'page'
              ? 'Đã tự bắt 4 góc trang giấy — kéo góc/cạnh hoặc kéo giữa khung để căn thêm'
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

  /// Kiểm tra tứ giác lồi hợp lệ, không bị chéo góc hoặc quá nhỏ
  bool _isValidConvexQuad(List<Offset> pts) {
    if (pts.length != 4) return false;
    int sign = 0;
    double area2 = 0;
    for (int i = 0; i < 4; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % 4];
      final c = pts[(i + 2) % 4];
      final cross = (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
      if (cross.abs() < 1e-4) return false;
      final s = cross > 0 ? 1 : -1;
      if (sign == 0) {
        sign = s;
      } else if (sign != s) {
        return false;
      }
      area2 += (a.dx * b.dy - b.dx * a.dy);
    }
    return area2.abs() * 0.5 >= 0.004;
  }

  /// Kiểm tra điểm chạm (chuẩn hóa) có nằm bên trong tứ giác hiện tại không
  bool _isPointInsideQuad(Offset p) {
    int sign = 0;
    for (int i = 0; i < 4; i++) {
      final a = _corners[i];
      final b = _corners[(i + 1) % 4];
      final cross = (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
      if (cross.abs() < 1e-6) continue;
      final s = cross > 0 ? 1 : -1;
      if (sign == 0) {
        sign = s;
      } else if (sign != s) {
        return false;
      }
    }
    return sign != 0;
  }

  void _nudgePadding(double delta) {
    final cx = (_corners[0].dx + _corners[1].dx + _corners[2].dx + _corners[3].dx) * 0.25;
    final cy = (_corners[0].dy + _corners[1].dy + _corners[2].dy + _corners[3].dy) * 0.25;
    final scale = 1.0 + delta;
    final next = _corners
        .map(
          (p) => Offset(
            (cx + (p.dx - cx) * scale).clamp(0.0, 1.0),
            (cy + (p.dy - cy) * scale).clamp(0.0, 1.0),
          ),
        )
        .toList();
    if (_isValidConvexQuad(next)) {
      setState(() => _corners = next);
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
        enhance: _enhancePaper,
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
    if (_isValidConvexQuad(next)) {
      setState(() => _corners = next);
    }
  }

  void _dragEdge(int edgeIdx, Offset delta, Size boxSize) {
    // Khóa hướng kéo theo trục vuông góc với cạnh (trái/phải chỉ trượt ngang, trên/dưới chỉ trượt dọc) để KHÔNG làm méo hình
    final bool isHorizontalEdge = edgeIdx == 0 || edgeIdx == 2;
    final dx = isHorizontalEdge ? 0.0 : (delta.dx / boxSize.width);
    final dy = isHorizontalEdge ? (delta.dy / boxSize.height) : 0.0;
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
    if (_isValidConvexQuad(next)) {
      setState(() => _corners = next);
    }
  }

  void _dragWholeQuad(Offset delta, Size boxSize) {
    double dx = delta.dx / boxSize.width;
    double dy = delta.dy / boxSize.height;
    double minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
    for (final p in _corners) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    dx = dx.clamp(-minX, 1.0 - maxX);
    dy = dy.clamp(-minY, 1.0 - maxY);
    if (dx.abs() < 1e-5 && dy.abs() < 1e-5) return;
    setState(() {
      _corners = _corners.map((p) => Offset(p.dx + dx, p.dy + dy)).toList();
    });
  }

  Offset? _currentLoupeFocus() {
    if (_draggingCorner != null) {
      return _corners[_draggingCorner!];
    }
    if (_draggingEdge != null) {
      final a = _corners[_draggingEdge!];
      final b = _corners[(_draggingEdge! + 1) % 4];
      return Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
    }
    return null;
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

                          // Kính lúp phóng to 2.5x cho cả kéo góc lẫn kéo cạnh
                          final loupeFocus = _currentLoupeFocus();
                          final showLoupeRight = loupeFocus != null && loupeFocus.dx < 0.5;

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
                                // Cho phép kéo trực tiếp bên trong vùng khung để dịch chuyển toàn bộ khung cắt
                                Positioned.fill(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    onPanUpdate: (d) {
                                      final normPos = Offset(
                                        (d.localPosition.dx / dispW).clamp(0.0, 1.0),
                                        (d.localPosition.dy / dispH).clamp(0.0, 1.0),
                                      );
                                      if (_isPointInsideQuad(normPos)) {
                                        _dragWholeQuad(d.delta, boxSize);
                                      }
                                    },
                                    child: CustomPaint(
                                      painter: _QuadOverlayPainter(ptsPx),
                                    ),
                                  ),
                                ),
                                // 4 điểm giữa cạnh (kéo cả cạnh + hiện kính lúp)
                                for (int e = 0; e < 4; e++)
                                  _edgeHandle(ptsPx[e], ptsPx[(e + 1) % 4], e, boxSize),
                                // 4 góc co phối cảnh tự do
                                for (int i = 0; i < 4; i++)
                                  _cornerHandle(ptsPx[i], i, boxSize),
                                // Kính lúp phóng to 2.5x khi kéo góc hoặc cạnh
                                if (loupeFocus != null)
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
                                              normFocus: loupeFocus,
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
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _miniActionBtn(
                        icon: Icons.unfold_less_rounded,
                        label: 'Thu gọn',
                        onTap: (_processing || _detecting) ? null : () => _nudgePadding(-0.04),
                      ),
                      const SizedBox(width: 6),
                      _miniActionBtn(
                        icon: Icons.unfold_more_rounded,
                        label: 'Nới lề',
                        onTap: (_processing || _detecting) ? null : () => _nudgePadding(0.04),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: InkWell(
                          onTap: _processing ? null : () => setState(() => _enhancePaper = !_enhancePaper),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: _enhancePaper
                                  ? const Color(0xFF1E3A2F)
                                  : Colors.white.withAlpha(14),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _enhancePaper ? const Color(0xFF4ADE80) : Colors.white24,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _enhancePaper ? Icons.auto_awesome : Icons.image_outlined,
                                  size: 14,
                                  color: _enhancePaper ? const Color(0xFF4ADE80) : Colors.white70,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    _enhancePaper ? 'Làm sáng giấy: Bật' : 'Giữ ảnh gốc',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: _enhancePaper ? const Color(0xFF4ADE80) : Colors.white70,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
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

  Widget _miniActionBtn({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: Colors.white70),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(fontSize: 11, color: Colors.white70)),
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
        onPanStart: (_) => setState(() {
          _draggingCorner = index;
          _draggingEdge = null;
        }),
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
    final isDragging = _draggingEdge == edgeIdx;
    return Positioned(
      left: mid.dx - 18,
      top: mid.dy - 18,
      child: GestureDetector(
        onPanStart: (_) => setState(() {
          _draggingEdge = edgeIdx;
          _draggingCorner = null;
        }),
        onPanUpdate: (d) => _dragEdge(edgeIdx, d.delta, boxSize),
        onPanEnd: (_) => setState(() => _draggingEdge = null),
        onPanCancel: () => setState(() => _draggingEdge = null),
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          color: Colors.transparent,
          child: Transform.rotate(
            angle: angle,
            child: Container(
              width: isDragging ? 26 : 22,
              height: isDragging ? 9 : 7,
              decoration: BoxDecoration(
                color: isDragging ? const Color(0xFF00E676) : Colors.white.withAlpha(235),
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
