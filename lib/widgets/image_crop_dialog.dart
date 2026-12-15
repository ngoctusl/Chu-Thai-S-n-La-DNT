import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Hộp thoại cắt vùng chữ Thái (Crop) & xoay 90° thuần Flutter (không cần thư viện native phụ thuộc)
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
  // Khung cắt tương đối [0..1] trên ảnh sau khi xoay
  Rect _cropNorm = const Rect.fromLTWH(0.05, 0.08, 0.90, 0.84);
  bool _processing = false;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    final codec = await ui.instantiateImageCodec(widget.imageBytes);
    final frame = await codec.getNextFrame();
    if (mounted) {
      setState(() => _decodedImage = frame.image);
    }
  }

  Future<void> _applyCropAndReturn() async {
    if (_decodedImage == null) {
      Navigator.of(context).pop(widget.imageBytes);
      return;
    }
    setState(() => _processing = true);
    try {
      final src = _decodedImage!;
      final rotatedW = (_quarterTurns % 2 == 0) ? src.width : src.height;
      final rotatedH = (_quarterTurns % 2 == 0) ? src.height : src.width;

      // Bước 1: Vẽ ảnh đã xoay lên canvas tạm
      final rotRecorder = ui.PictureRecorder();
      final rotCanvas = Canvas(rotRecorder);
      rotCanvas.translate(rotatedW / 2.0, rotatedH / 2.0);
      rotCanvas.rotate(_quarterTurns * math.pi / 2.0);
      rotCanvas.drawImage(src, Offset(-src.width / 2.0, -src.height / 2.0), Paint());
      final rotatedImage = await rotRecorder.endRecording().toImage(rotatedW, rotatedH);

      // Bước 2: Cắt đúng vùng _cropNorm
      final sx = (_cropNorm.left * rotatedW).clamp(0.0, rotatedW - 1.0);
      final sy = (_cropNorm.top * rotatedH).clamp(0.0, rotatedH - 1.0);
      final sw = (_cropNorm.width * rotatedW).clamp(24.0, rotatedW - sx);
      final sh = (_cropNorm.height * rotatedH).clamp(24.0, rotatedH - sy);

      final outW = sw.round().clamp(1, 2000);
      final outH = sh.round().clamp(1, 2000);

      final cropRecorder = ui.PictureRecorder();
      final cropCanvas = Canvas(cropRecorder);
      cropCanvas.drawImageRect(
        rotatedImage,
        Rect.fromLTWH(sx, sy, sw, sh),
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final croppedImg = await cropRecorder.endRecording().toImage(outW, outH);
      final byteData = await croppedImg.toByteData(format: ui.ImageByteFormat.png);
      final outBytes = byteData?.buffer.asUint8List() ?? widget.imageBytes;

      if (mounted) Navigator.of(context).pop(outBytes);
    } catch (_) {
      if (mounted) Navigator.of(context).pop(widget.imageBytes);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  void _updateEdge(String handle, Offset delta, Size boxSize) {
    final dx = delta.dx / boxSize.width;
    final dy = delta.dy / boxSize.height;
    double l = _cropNorm.left;
    double t = _cropNorm.top;
    double r = _cropNorm.right;
    double b = _cropNorm.bottom;
    const minSize = 0.12;

    switch (handle) {
      case 'tl':
        l = (l + dx).clamp(0.0, r - minSize);
        t = (t + dy).clamp(0.0, b - minSize);
      case 'tr':
        r = (r + dx).clamp(l + minSize, 1.0);
        t = (t + dy).clamp(0.0, b - minSize);
      case 'bl':
        l = (l + dx).clamp(0.0, r - minSize);
        b = (b + dy).clamp(t + minSize, 1.0);
      case 'br':
        r = (r + dx).clamp(l + minSize, 1.0);
        b = (b + dy).clamp(t + minSize, 1.0);
      case 'move':
        final w = r - l;
        final h = b - t;
        l = (l + dx).clamp(0.0, 1.0 - w);
        t = (t + dy).clamp(0.0, 1.0 - h);
        r = l + w;
        b = t + h;
    }
    setState(() => _cropNorm = Rect.fromLTRB(l, t, r, b));
  }

  @override
  Widget build(BuildContext context) {
    final img = _decodedImage;
    return Dialog.fullscreen(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: AppTheme.primaryIndigo,
          title: const Text('Cắt vùng chữ Thái & Xoay ảnh', style: TextStyle(fontSize: 15.5)),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _processing ? null : () => Navigator.of(context).pop(null),
          ),
          actions: [
            TextButton.icon(
              onPressed: _processing ? null : _applyCropAndReturn,
              icon: const Icon(Icons.check, color: Color(0xFFFFE08A)),
              label: const Text('Quét ngay', style: TextStyle(color: Color(0xFFFFE08A), fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        body: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                'Kéo 4 góc vàng để đóng khung đúng đoạn chữ Thái cần đọc (tăng độ chính xác OCR)',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 12),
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
                          double dispW = constraints.maxWidth - 20;
                          double dispH = dispW / aspect;
                          if (dispH > constraints.maxHeight - 20) {
                            dispH = constraints.maxHeight - 20;
                            dispW = dispH * aspect;
                          }
                          final boxSize = Size(dispW, dispH);
                          final cropPx = Rect.fromLTRB(
                            _cropNorm.left * dispW,
                            _cropNorm.top * dispH,
                            _cropNorm.right * dispW,
                            _cropNorm.bottom * dispH,
                          );

                          return SizedBox(
                            width: dispW,
                            height: dispH,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: RotatedBox(
                                    quarterTurns: _quarterTurns,
                                    child: Image.memory(widget.imageBytes, fit: BoxFit.fill),
                                  ),
                                ),
                                // Vùng khung cắt có thể kéo di chuyển
                                Positioned.fromRect(
                                  rect: cropPx,
                                  child: GestureDetector(
                                    onPanUpdate: (d) => _updateEdge('move', d.delta, boxSize),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        border: Border.all(color: AppTheme.accentGold, width: 2.4),
                                        color: AppTheme.accentGold.withValues(alpha: 0.08),
                                      ),
                                    ),
                                  ),
                                ),
                                // 4 nút góc kéo cắt
                                _cornerHandle(cropPx.topLeft, 'tl', boxSize),
                                _cornerHandle(cropPx.topRight, 'tr', boxSize),
                                _cornerHandle(cropPx.bottomLeft, 'bl', boxSize),
                                _cornerHandle(cropPx.bottomRight, 'br', boxSize),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ),
            Container(
              color: const Color(0xFF141A22),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _processing
                        ? null
                        : () => setState(() {
                              _quarterTurns = (_quarterTurns + 1) % 4;
                              _cropNorm = const Rect.fromLTWH(0.05, 0.08, 0.90, 0.84);
                            }),
                    icon: const Icon(Icons.rotate_right, color: Colors.white),
                    label: const Text('Xoay 90°', style: TextStyle(color: Colors.white)),
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white38)),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _processing
                        ? null
                        : () => setState(() => _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0)),
                    icon: const Icon(Icons.fit_screen, color: Colors.white),
                    label: const Text('Toàn ảnh', style: TextStyle(color: Colors.white)),
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white38)),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: _processing ? null : _applyCropAndReturn,
                    icon: _processing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.document_scanner_rounded),
                    label: const Text('Xác nhận & Quét'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cornerHandle(Offset center, String id, Size boxSize) {
    return Positioned(
      left: center.dx - 15,
      top: center.dy - 15,
      child: GestureDetector(
        onPanUpdate: (d) => _updateEdge(id, d.delta, boxSize),
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: AppTheme.accentGold,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      ),
    );
  }
}
