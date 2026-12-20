import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../models/app_models.dart';
import '../services/ai_ocr_service.dart';
import '../services/native_bridge_service.dart';
import '../services/offline_ocr_service.dart';
import '../widgets/image_crop_dialog.dart';
import '../widgets/tai_image_card_exporter.dart';
import '../services/tai_speech_service.dart';
import '../services/tai_transliterator.dart';
import '../theme/app_theme.dart';

class ScanScreen extends StatefulWidget {
  final AppSettings settings;
  final List<OcrResult> history;
  final ValueChanged<OcrResult> onNewResult;
  final VoidCallback onOpenSettings;
  final ValueChanged<String> onSendToTranslator;
  final ValueChanged<AppSettings>? onSettingsChanged;

  const ScanScreen({
    super.key,
    required this.settings,
    required this.history,
    required this.onNewResult,
    required this.onOpenSettings,
    required this.onSendToTranslator,
    this.onSettingsChanged,
  });

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final ImagePicker _picker = ImagePicker();
  Uint8List? _selectedImageBytes;
  String _selectedMime = 'image/png';
  bool _isScanning = false;
  bool _includeVietnameseInBox = true;
  String? _errorMsg;
  OcrResult? _currentResult;
  bool _onnxLoaded = false;
  String _onnxSource = 'none';
  int _sampleCount = 0;
  bool _isInlineEditing = false;
  final TextEditingController _inlineEditCtrl = TextEditingController();
  int? _selectedLineIndex;
  bool _showLineByLineMode = true;
  final TextEditingController _lineEditCtrl = TextEditingController();
  double? _imageAspectRatio;
  ui.Image? _decodedUiImage;
  bool _savingLineSample = false;

  @override
  void initState() {
    super.initState();
    _refreshOcrStatus();
  }

  @override
  void dispose() {
    _decodedUiImage?.dispose();
    _decodedUiImage = null;
    _inlineEditCtrl.dispose();
    _lineEditCtrl.dispose();
    super.dispose();
  }

  Future<void> _computeImageAspect(Uint8List bytes) async {
    try {
      final decoded = await decodeImageFromList(bytes);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      if (decoded.height > 0) {
        final prev = _decodedUiImage;
        setState(() {
          _imageAspectRatio = decoded.width / decoded.height;
          _decodedUiImage = decoded;
        });
        prev?.dispose();
      } else {
        decoded.dispose();
      }
    } catch (_) {}
  }

  void _selectLineForReview(OcrLineBox box) {
    setState(() {
      _selectedLineIndex = box.index;
      _lineEditCtrl.text = box.text;
    });
  }

  OcrResult _rebuildResultFromBoxes(OcrResult res, List<OcrLineBox> updatedBoxes) {
    final taiLines = <String>[];
    final vietLines = <String>[];
    final biLines = <String>[];
    for (final b in updatedBoxes) {
      if (!b.included) continue;
      final t = b.text.trim();
      if (t.isEmpty) continue;
      biLines.add(t);
      if (b.isViet && !t.runes.any(_isTaiCodePoint)) {
        vietLines.add(t);
      } else {
        taiLines.add(t);
      }
    }
    final newTai = taiLines.join('\n');
    final newViet = vietLines.join('\n');
    final newBi = biLines.join('\n');
    final srcForTrans = newTai.isNotEmpty ? newTai : newBi;
    final offline = srcForTrans.isNotEmpty
        ? TaiTransliterator.translateOffline(srcForTrans)
        : null;
    final newBreakdown = offline == null
        ? const <WordGloss>[]
        : offline.breakdown
            .map((s) => WordGloss(
                  tai: s.tai,
                  transliteration: s.roman,
                  vietnamese: s.vietGloss.isNotEmpty ? s.vietGloss : '(chưa có trong từ điển — bấm Tra Google)',
                  note: '${s.series}${s.toneDesc.isNotEmpty ? ' • ${s.toneDesc}' : ''}',
                ))
            .toList();

    return OcrResult(
      id: res.id,
      createdAt: res.createdAt,
      taiScript: newTai,
      transliteration: offline?.transliteration ?? '',
      ruleTransliteration: offline?.transliteration ?? '',
      vietnameseTranslation: offline?.vietnamese ?? '',
      vietnameseDetected: newViet,
      bilingualScript: newBi,
      breakdown: newBreakdown,
      lineBoxes: updatedBoxes,
      notes: res.notes,
      sourceLabel: res.sourceLabel,
    );
  }

  void _toggleLineIncluded(OcrResult res, OcrLineBox box) {
    final updatedBoxes = res.lineBoxes
        .map((b) => b.index == box.index ? b.copyWith(included: !b.included) : b)
        .toList();
    setState(() {
      _currentResult = _rebuildResultFromBoxes(res, updatedBoxes);
    });
  }

  void _setAllLinesIncluded(OcrResult res, bool includeAll) {
    final updatedBoxes = res.lineBoxes
        .map((b) => b.copyWith(included: includeAll))
        .toList();
    setState(() {
      _currentResult = _rebuildResultFromBoxes(res, updatedBoxes);
    });
  }

  void _adjustTaiFontSize(double delta) {
    final next = (widget.settings.taiFontSize + delta).clamp(16.0, 42.0).toDouble();
    if (next == widget.settings.taiFontSize) return;
    widget.onSettingsChanged?.call(widget.settings.copyWith(taiFontSize: next));
  }

  Future<void> _approveSelectedLine(OcrResult res, OcrLineBox box) async {
    final edited = _lineEditCtrl.text.trim();
    if (edited.isEmpty) return;

    final updatedBoxes = res.lineBoxes
        .map((b) => b.index == box.index
            ? b.copyWith(text: edited, verified: true, included: true)
            : b)
        .toList();

    final updated = _rebuildResultFromBoxes(res, updatedBoxes);

    setState(() {
      _currentResult = updated;
      _savingLineSample = true;
    });

    int? newCnt;
    final imgBytes = _selectedImageBytes;
    if (imgBytes != null && !box.isViet && edited.runes.any(_isTaiCodePoint)) {
      try {
        newCnt = await NativeBridgeService.saveLineCropTrainingSample(
          imageBytes: imgBytes,
          x0: box.x0,
          y0: box.y0,
          x1: box.x1,
          y1: box.y1,
          label: edited,
        );
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _savingLineSample = false;
      if (newCnt != null) _sampleCount = newCnt;
      // Tự chuyển sang dòng tiếp theo chưa duyệt nếu có
      final nextUnverified = updatedBoxes.where((b) => b.index > box.index && !b.verified).toList();
      if (nextUnverified.isNotEmpty) {
        _selectedLineIndex = nextUnverified.first.index;
        _lineEditCtrl.text = nextUnverified.first.text;
      } else {
        _selectedLineIndex = null;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          newCnt != null
              ? 'Đã duyệt dòng #${box.index + 1} & lưu mẫu tự học (#$newCnt)!'
              : 'Đã cập nhật & duyệt dòng #${box.index + 1}!',
        ),
        backgroundColor: const Color(0xFF0E7C66),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  static bool _isTaiCodePoint(int cp) => cp >= 0xAA80 && cp <= 0xAADF;

  TextSpan _buildBilingualSpan(String text, {double? taiFontSize}) {
    final baseTaiSize = taiFontSize ?? widget.settings.taiFontSize;
    final vietSize = (baseTaiSize * 0.72).clamp(14.0, 20.0);
    final spans = <TextSpan>[];
    if (text.isEmpty) {
      return TextSpan(
        text: '(Không trích xuất được chữ Thái)',
        style: TextStyle(fontSize: vietSize, color: AppTheme.textMuted),
      );
    }
    final buf = StringBuffer();
    bool? curIsTai;
    void flush() {
      if (buf.isEmpty || curIsTai == null) return;
      final isTai = curIsTai!;
      spans.add(TextSpan(
        text: buf.toString(),
        style: isTai
            ? TextStyle(
                fontFamily: widget.settings.taiFontFamily,
                fontSize: baseTaiSize,
                height: 1.55,
                color: AppTheme.textDark,
              )
            : TextStyle(
                fontFamily: null,
                fontSize: vietSize,
                fontWeight: FontWeight.w500,
                height: 1.45,
                color: AppTheme.textDark,
              ),
      ));
      buf.clear();
    }

    for (final cp in text.runes) {
      final isTai = _isTaiCodePoint(cp);
      // Keep spaces/newlines attached to current run to preserve natural spacing
      if (cp == 0x20 || cp == 0x0A || cp == 0x09) {
        if (curIsTai == null) curIsTai = false;
        buf.writeCharCode(cp);
      } else {
        if (curIsTai != null && curIsTai != isTai) {
          flush();
        }
        curIsTai = isTai;
        buf.writeCharCode(cp);
      }
    }
    flush();
    return TextSpan(children: spans);
  }

  void _applyInlineEdit(OcrResult res) {
    final edited = _inlineEditCtrl.text.trim();
    if (edited.isEmpty) {
      setState(() => _isInlineEditing = false);
      return;
    }
    final lines = edited.split('\n');
    final taiLines = <String>[];
    final vietLines = <String>[];
    for (final ln in lines) {
      final t = ln.trim();
      if (t.isEmpty) continue;
      final hasTai = t.runes.any(_isTaiCodePoint);
      if (hasTai) {
        taiLines.add(t);
      } else {
        vietLines.add(t);
      }
    }
    final newTai = taiLines.join('\n');
    final newViet = vietLines.join('\n');
    final offline = TaiTransliterator.translateOffline(newTai.isNotEmpty ? newTai : edited);
    final newBreakdown = offline.breakdown
        .map((s) => WordGloss(
              tai: s.tai,
              transliteration: s.roman,
              vietnamese: s.vietGloss.isNotEmpty ? s.vietGloss : '(chưa có trong từ điển — bấm Tra Google)',
              note: '${s.series}${s.toneDesc.isNotEmpty ? ' • ${s.toneDesc}' : ''}',
            ))
        .toList();
    final updated = OcrResult(
      id: res.id,
      createdAt: res.createdAt,
      taiScript: newTai,
      transliteration: offline.transliteration,
      ruleTransliteration: offline.transliteration,
      vietnameseTranslation: offline.vietnamese,
      vietnameseDetected: newViet,
      bilingualScript: edited,
      breakdown: newBreakdown,
      notes: res.notes.contains('(đã chỉnh sửa)') ? res.notes : '${res.notes} (đã chỉnh sửa)',
      sourceLabel: res.sourceLabel,
    );
    setState(() {
      _currentResult = updated;
      _isInlineEditing = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã cập nhật nội dung, phiên âm & nghĩa tiếng Việt tại chỗ!'),
        backgroundColor: Color(0xFF0E7C66),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _refreshOcrStatus() async {
    final st = await NativeBridgeService.getOcrEngineStatus();
    if (!mounted) return;
    setState(() {
      _onnxLoaded = st['onnxLoaded'] == true;
      _onnxSource = (st['source'] ?? 'none').toString();
      _sampleCount = (st['sampleCount'] is num) ? (st['sampleCount'] as num).toInt() : 0;
    });
  }

  Future<void> _saveTrainingSampleDialog(OcrResult res) async {
    final bytes = _selectedImageBytes;
    if (bytes == null) return;
    final ctrl = TextEditingController(text: res.taiScript);
    final confirmed = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lưu mẫu luyện OCR viết tay', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Sửa lại chữ Thái cho thật chuẩn khớp với ảnh vừa quét, sau đó lưu để nạp vào Google Colab huấn luyện:',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                maxLines: 4,
                style: TextStyle(fontFamily: widget.settings.taiFontFamily, fontSize: 20, height: 1.5),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Nhãn chữ Thái chuẩn',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Lưu mẫu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (confirmed == null || confirmed.isEmpty || !mounted) return;
    try {
      final cnt = await NativeBridgeService.saveOcrTrainingSample(bytes, confirmed);
      if (!mounted) return;
      setState(() => _sampleCount = cnt);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã lưu mẫu #$cnt! Vào Cài đặt → Mẫu AI OCR đã học để xem, xuất hoặc xóa mẫu.'),
          backgroundColor: const Color(0xFF0E7C66),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi lưu mẫu: $e'), backgroundColor: Colors.red.shade700),
      );
    }
  }

  Future<void> _exportTrainingSamples() async {
    try {
      final res = await NativeBridgeService.exportOcrTrainingSamplesZip();
      if (!mounted) return;
      final cnt = res['count'] ?? _sampleCount;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã đóng gói $cnt mẫu thành TaiSonLa_OCR_Samples.zip!'),
          backgroundColor: const Color(0xFF0E7C66),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi xuất mẫu: $e'), backgroundColor: Colors.red.shade700),
      );
    }
  }

  Future<void> _openLiveCamera({bool appendPage = false}) async {
    setState(() {
      _errorMsg = null;
    });
    try {
      final capturedPath = await NativeBridgeService.openLiveCameraOcr();
      if (capturedPath == null || !mounted) return;
      final file = File(capturedPath);
      if (!await file.exists()) return;
      final rawBytes = await file.readAsBytes();
      if (!mounted) return;

      final cropped = await ImageCropRotateDialog.show(context, rawBytes);
      if (cropped == null || !mounted) return;

      setState(() {
        _selectedImageBytes = cropped;
        _selectedMime = 'image/png';
        _selectedLineIndex = null;
        _imageAspectRatio = null;
      });
      _computeImageAspect(cropped);

      await _runOcr(
        cropped,
        'image/png',
        'Camera trực tiếp',
        appendPage: appendPage,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = 'Không thể mở camera trực tiếp: $e';
      });
    }
  }

  Future<void> _pickAndScan(ImageSource source, {bool appendPage = false}) async {
    setState(() {
      _errorMsg = null;
    });
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 92,
      );
      if (picked == null) return;

      final rawBytes = await picked.readAsBytes();
      if (!mounted) return;

      // Mở hộp thoại cắt sát vùng chữ Thái & xoay 90 độ trước khi quét
      final cropped = await ImageCropRotateDialog.show(context, rawBytes);
      if (cropped == null || !mounted) return;

      setState(() {
        _selectedImageBytes = cropped;
        _selectedMime = 'image/png';
        _selectedLineIndex = null;
        _imageAspectRatio = null;
      });
      _computeImageAspect(cropped);

      await _runOcr(
        cropped,
        'image/png',
        source == ImageSource.camera ? 'Camera điện thoại' : 'Ảnh thư viện',
        appendPage: appendPage,
      );
    } catch (e) {
      setState(() {
        _errorMsg = 'Không thể mở ảnh/camera: $e';
      });
    }
  }

  Future<void> _runOcr(Uint8List bytes, String mime, String sourceLabel, {bool appendPage = false}) async {
    setState(() {
      _isScanning = true;
      _errorMsg = null;
    });
    try {
      final useAi = widget.settings.useOnlineAiOcr && widget.settings.apiKeysList.isNotEmpty;
      final OcrResult res;
      if (useAi) {
        res = await AiOcrService.scanImage(
          imageBytes: bytes,
          mimeType: mime,
          settings: widget.settings,
          sourceLabel: sourceLabel,
        );
      } else {
        // Mặc định: Quét OCR 100% ngoại tuyến ngay trên điện thoại (KHÔNG cần API Key, KHÔNG cần Internet)
        res = await OfflineOcrService.scanImage(
          imageBytes: bytes,
          settings: widget.settings,
          sourceLabel: sourceLabel,
        );
      }
      final finalRes = (appendPage && _currentResult != null)
          ? _currentResult!.appendPage(res)
          : res;
      setState(() {
        _currentResult = finalRes;
        _isInlineEditing = false;
        _selectedLineIndex = null;
      });
      widget.onNewResult(finalRes);
    } catch (e) {
      setState(() {
        _errorMsg = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã sao chép $label'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final useAi = widget.settings.useOnlineAiOcr && widget.settings.apiKeysList.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Banner chế độ quét & đọc ngoại tuyến
        Card(
          color: AppTheme.softIndigo,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.document_scanner_rounded, color: AppTheme.primaryIndigo),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Quét & Đọc chữ Thái Sơn La',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: AppTheme.primaryIndigo,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Nhận diện ngoại tuyến chữ Thái Sơn La cùng chữ số (0–9), tự phân biệt văn bản tiếng Việt nếu có trong ảnh, phiên âm sang cách đọc tiếng Việt, đánh vần, đọc phát âm và tra nghĩa.',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textDark),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: useAi ? const Color(0xFFEAF2FF) : const Color(0xFFE6F6EC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: useAi ? const Color(0xFF90B8F8) : const Color(0xFF8BD3A8),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        useAi ? Icons.auto_awesome_rounded : Icons.offline_bolt_rounded,
                        size: 18,
                        color: useAi ? AppTheme.primaryIndigo : const Color(0xFF136F3A),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          useAi
                              ? 'Đang bật chế độ tăng cường AI trực tuyến (tùy chọn)'
                              : 'Chế độ Ngoại tuyến 100% • Không cần Internet & API Key',
                          style: TextStyle(
                            fontSize: 12,
                            color: useAi ? AppTheme.primaryIndigo : const Color(0xFF134E2E),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Thanh trạng thái lõi OCR (ONNX CTC) + Xuất mẫu viết tay
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: _onnxLoaded ? const Color(0xFF0E7C66).withValues(alpha: 0.08) : Colors.amber.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _onnxLoaded ? const Color(0xFF0E7C66).withValues(alpha: 0.35) : Colors.amber.shade700.withValues(alpha: 0.35),
            ),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _onnxLoaded ? Icons.auto_awesome_rounded : Icons.memory_rounded,
                    size: 16,
                    color: _onnxLoaded ? const Color(0xFF0E7C66) : Colors.amber.shade900,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _onnxLoaded
                        ? 'Lõi AI ONNX CTC (${_onnxSource == "imported" ? "đã nạp" : "sẵn"})'
                        : 'Lõi cổ điển chữ Thái Sơn La',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _onnxLoaded ? const Color(0xFF0E7C66) : Colors.amber.shade900,
                    ),
                  ),
                ],
              ),

            ],
          ),
        ),

        // 2 nút chụp camera & chọn ảnh thư viện
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isScanning ? null : () => _openLiveCamera(),
                icon: const Icon(Icons.camera_alt_rounded),
                label: const Text('Chụp Camera'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isScanning ? null : () => _pickAndScan(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_rounded),
                label: const Text('Chọn ảnh chụp'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primaryIndigo,
                  side: const BorderSide(color: AppTheme.primaryIndigo, width: 1.4),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),

        if (_selectedImageBytes != null) ...[
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 330),
                    child: AspectRatio(
                      aspectRatio: _imageAspectRatio ?? 1.33,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(
                            _selectedImageBytes!,
                            fit: BoxFit.fill,
                          ),
                          if (_currentResult != null && _currentResult!.lineBoxes.isNotEmpty)
                            LayoutBuilder(
                              builder: (ctx, constraints) {
                                final w = constraints.maxWidth;
                                final h = constraints.maxHeight;
                                return Stack(
                                  children: _currentResult!.lineBoxes.map((box) {
                                    final isSel = _selectedLineIndex == box.index;
                                    final isExcluded = !box.included;
                                    final borderColor = isExcluded
                                        ? (isSel ? const Color(0xFFDC2626) : const Color(0xFF9CA3AF))
                                        : (isSel
                                            ? const Color(0xFFF59E0B)
                                            : (box.verified
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFF2563EB)));
                                    final fillColor = isExcluded
                                        ? const Color(0x66E5E7EB)
                                        : (isSel
                                            ? const Color(0x33F59E0B)
                                            : (box.verified
                                                ? const Color(0x2210B981)
                                                : const Color(0x182563EB)));
                                    final left = (box.x0 * w).clamp(0.0, w);
                                    final top = (box.y0 * h).clamp(0.0, h);
                                    final bw = ((box.x1 - box.x0) * w).clamp(16.0, w - left);
                                    final bh = ((box.y1 - box.y0) * h).clamp(14.0, h - top);
                                    return Positioned(
                                      left: left,
                                      top: top,
                                      width: bw,
                                      height: bh,
                                      child: GestureDetector(
                                        onTap: () => _selectLineForReview(box),
                                        onLongPress: () => _toggleLineIncluded(_currentResult!, box),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: fillColor,
                                            border: Border.all(
                                              color: borderColor,
                                              width: isSel ? 2.0 : 1.3,
                                            ),
                                            borderRadius: BorderRadius.circular(3),
                                          ),
                                          alignment: Alignment.topLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
                                            decoration: BoxDecoration(
                                              color: isExcluded ? const Color(0xFFDC2626) : borderColor,
                                              borderRadius: const BorderRadius.only(
                                                bottomRight: Radius.circular(3),
                                              ),
                                            ),
                                            child: Text(
                                              isExcluded ? '✕${box.index + 1}' : '${box.index + 1}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          (_currentResult != null && _currentResult!.lineBoxes.isNotEmpty)
                              ? 'Chạm khung để đối chiếu • Nhấn giữ để bỏ/chọn dịch'
                              : 'Ảnh đang quét',
                          style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _isScanning
                            ? null
                            : () async {
                                final cur = _selectedImageBytes;
                                if (cur == null) return;
                                final rotated = await NativeBridgeService.rotateImageBytes(cur, quarterTurns: 1);
                                if (!mounted) return;
                                setState(() {
                                  _selectedImageBytes = rotated;
                                  _selectedLineIndex = null;
                                  _imageAspectRatio = null;
                                });
                                _computeImageAspect(rotated);
                                await _runOcr(rotated, 'image/png', 'Xoay 90° & Quét lại');
                              },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.rotate_right_rounded, size: 17),
                        label: const Text('Xoay 90°', style: TextStyle(fontSize: 12)),
                      ),
                      const SizedBox(width: 4),
                      TextButton.icon(
                        onPressed: _isScanning
                            ? null
                            : () => _runOcr(_selectedImageBytes!, _selectedMime, 'Quét lại ảnh'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Quét lại', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
                if (_currentResult != null && _selectedLineIndex != null)
                  Builder(
                    builder: (_) {
                      final matches = _currentResult!.lineBoxes
                          .where((b) => b.index == _selectedLineIndex)
                          .toList();
                      if (matches.isEmpty) return const SizedBox.shrink();
                      final selBox = matches.first;
                      return Container(
                        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFF59E0B), width: 1.3),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: !selBox.included
                                        ? const Color(0xFFDC2626)
                                        : (selBox.verified
                                            ? const Color(0xFF10B981)
                                            : const Color(0xFFF59E0B)),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Dòng #${selBox.index + 1} • ${!selBox.included ? "Đang bỏ qua" : (selBox.verified ? "Đã duyệt" : "Đang đối chiếu")}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => _toggleLineIncluded(_currentResult!, selBox),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: selBox.included ? Colors.white : const Color(0xFF0E7C66),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: selBox.included ? const Color(0xFFDC2626) : const Color(0xFF0E7C66),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          selBox.included ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                          size: 13,
                                          color: selBox.included ? const Color(0xFFDC2626) : Colors.white,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          selBox.included ? 'Bỏ dòng này' : 'Dịch lại dòng này',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: selBox.included ? const Color(0xFFDC2626) : Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () => setState(() => _selectedLineIndex = null),
                                ),
                              ],
                            ),
                            if (_decodedUiImage != null) ...[
                              const SizedBox(height: 8),
                              _LineCropZoomBox(
                                image: _decodedUiImage!,
                                box: selBox,
                              ),
                            ],
                            const SizedBox(height: 8),
                            TextField(
                              controller: _lineEditCtrl,
                              maxLines: 2,
                              minLines: 1,
                              style: selBox.isViet
                                  ? const TextStyle(fontSize: 15, color: AppTheme.textDark)
                                  : TextStyle(
                                      fontFamily: widget.settings.taiFontFamily,
                                      fontSize: widget.settings.taiFontSize,
                                      height: 1.45,
                                      color: AppTheme.textDark,
                                    ),
                              decoration: const InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: Colors.white,
                                border: OutlineInputBorder(),
                                hintText: 'Sửa lại nội dung dòng này cho khớp ảnh gốc...',
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  selBox.isViet ? 'Dòng tiếng Việt' : 'Tự cắt dòng lưu mẫu học',
                                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                ),
                                const Spacer(),
                                FilledButton.icon(
                                  onPressed: _savingLineSample
                                      ? null
                                      : () => _approveSelectedLine(_currentResult!, selBox),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF0E7C66),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  ),
                                  icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                                  label: Text(
                                    selBox.isViet ? 'Duyệt dòng' : 'Duyệt & Tự học',
                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],

        if (_isScanning) ...[
          const SizedBox(height: 16),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text(
                    'Đang tách dòng, nhận dạng từng chữ Thái Sơn La & dịch ngoại tuyến...',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ],

        if (_errorMsg != null) ...[
          const SizedBox(height: 12),
          Card(
            color: const Color(0xFFFFEFEF),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: Colors.redAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMsg!,
                      style: const TextStyle(color: Color(0xFF8B1E1E), fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],

        if (_currentResult != null) ...[
          const SizedBox(height: 12),
          _buildResultCard(_currentResult!),
        ],

        if (widget.history.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text(
            'Lịch sử quét gần đây',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
          ),
          const SizedBox(height: 8),
          ...widget.history.take(8).map((item) {
            final timeStr = DateFormat('HH:mm dd/MM').format(item.createdAt);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => setState(() { _currentResult = item; _isInlineEditing = false; }),
                title: Text.rich(
                  _buildBilingualSpan(
                    item.taiScript.isNotEmpty ? item.taiScript : item.transliteration,
                    taiFontSize: 20,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${item.transliteration}\n→ ${item.vietnameseTranslation}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(
                  timeStr,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildResultCard(OcrResult res) {
    final offlineRule = res.taiScript.isNotEmpty
        ? TaiTransliterator.taiToRoman(res.taiScript)
        : '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.softIndigo,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      res.sourceLabel,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                if (res.taiScript.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => TaiImageCardExporter.copyImageDirectly(
                      context,
                      taiText: res.taiScript,
                      fontFamily: widget.settings.taiFontFamily,
                      readingText: res.transliteration,
                      meaningText: res.vietnameseTranslation,
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.image_outlined, size: 17, color: AppTheme.primaryIndigo),
                    label: const Text(
                      'Copy ảnh',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                    ),
                  ),
                if (res.taiScript.isNotEmpty)
                  IconButton(
                    tooltip: 'Xuất ảnh PNG chữ Thái gửi Zalo',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => TaiImageCardExporter.show(
                      context,
                      taiText: res.taiScript,
                      fontFamily: widget.settings.taiFontFamily,
                      readingText: res.transliteration,
                      meaningText: res.vietnameseTranslation,
                    ),
                    icon: const Icon(Icons.image_rounded, size: 19, color: AppTheme.primaryIndigo),
                  ),
                if (_selectedImageBytes != null && res.taiScript.isNotEmpty)
                  IconButton(
                    tooltip: 'Lưu mẫu luyện OCR viết tay',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _saveTrainingSampleDialog(res),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 19, color: Color(0xFF0E7C66)),
                  ),
                TextButton.icon(
                  onPressed: () => widget.onSendToTranslator(
                    res.taiScript.isNotEmpty ? res.taiScript : res.transliteration,
                  ),
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: const Text('Sửa & Gõ'),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // 1. Chữ Thái Sơn La (tùy chọn tích gộp cùng Tiếng Việt nhận diện trong ảnh vào chung 1 ô)
            Builder(
              builder: (_) {
                final hasVietInImg = res.vietnameseDetected.isNotEmpty;
                final mergedText = res.bilingualScript.isNotEmpty
                    ? res.bilingualScript
                    : (hasVietInImg
                        ? '${res.taiScript}${res.taiScript.isNotEmpty ? '\n' : ''}${res.vietnameseDetected}'
                        : res.taiScript);
                final box1Text = (_includeVietnameseInBox && hasVietInImg) ? mergedText : res.taiScript;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _includeVietnameseInBox && hasVietInImg
                                ? '1. Chữ Thái cổ Sơn La & Tiếng Việt'
                                : '1. Chữ Thái cổ Sơn La',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(() => _includeVietnameseInBox = !_includeVietnameseInBox),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: Checkbox(
                                    value: _includeVietnameseInBox,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    onChanged: (v) => setState(() => _includeVietnameseInBox = v ?? true),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Text(
                                  'Kèm Tiếng Việt',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textDark),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: _isInlineEditing ? 'Hủy sửa' : 'Sửa trực tiếp tại đây',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            setState(() {
                              if (_isInlineEditing) {
                                _isInlineEditing = false;
                              } else {
                                _inlineEditCtrl.text = box1Text;
                                _isInlineEditing = true;
                              }
                            });
                          },
                          icon: Icon(
                            _isInlineEditing ? Icons.close_rounded : Icons.edit_rounded,
                            size: 18,
                            color: _isInlineEditing ? Colors.redAccent : AppTheme.primaryIndigo,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Sao chép',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _copy(box1Text, 'nội dung nhận diện'),
                          icon: const Icon(Icons.copy_rounded, size: 18, color: AppTheme.textMuted),
                        ),
                      ],
                    ),
                    if (widget.onSettingsChanged != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.format_size_rounded, size: 15, color: AppTheme.textMuted),
                            const SizedBox(width: 4),
                            Text(
                              'Cỡ chữ Thái: ${widget.settings.taiFontSize.round()}pt',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textMuted),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: widget.settings.taiFontSize > 16 ? () => _adjustTaiFontSize(-2) : null,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.grey.shade300),
                                ),
                                child: const Text('A−', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: widget.settings.taiFontSize < 42 ? () => _adjustTaiFontSize(2) : null,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.grey.shade300),
                                ),
                                child: const Text('A+', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _isInlineEditing ? Colors.white : const Color(0xFFFAF8F3),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _isInlineEditing ? AppTheme.primaryIndigo : Colors.grey.shade200,
                          width: _isInlineEditing ? 1.4 : 1.0,
                        ),
                      ),
                      child: _isInlineEditing
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _inlineEditCtrl,
                                  maxLines: null,
                                  minLines: 4,
                                  style: TextStyle(
                                    fontFamily: widget.settings.taiFontFamily,
                                    fontSize: widget.settings.taiFontSize,
                                    height: 1.5,
                                    color: AppTheme.textDark,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    hintText: 'Chỉnh sửa trực tiếp chữ Thái, dấu câu, tiếng Việt...',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton(
                                      onPressed: () => setState(() => _isInlineEditing = false),
                                      child: const Text('Hủy'),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton.icon(
                                      onPressed: () => _applyInlineEdit(res),
                                      icon: const Icon(Icons.check_rounded, size: 17),
                                      label: const Text('Lưu & Dịch lại'),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : (res.lineBoxes.isNotEmpty && _showLineByLineMode)
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        ChoiceChip(
                                          label: const Text('Theo dòng', style: TextStyle(fontSize: 11.5)),
                                          selected: _showLineByLineMode,
                                          visualDensity: VisualDensity.compact,
                                          onSelected: (_) => setState(() => _showLineByLineMode = true),
                                        ),
                                        const SizedBox(width: 6),
                                        ChoiceChip(
                                          label: const Text('Toàn văn', style: TextStyle(fontSize: 11.5)),
                                          selected: !_showLineByLineMode,
                                          visualDensity: VisualDensity.compact,
                                          onSelected: (_) => setState(() => _showLineByLineMode = false),
                                        ),
                                        const Spacer(),
                                        Builder(
                                          builder: (_) {
                                            final incCnt = res.lineBoxes.where((b) => b.included).length;
                                            final allInc = incCnt == res.lineBoxes.length;
                                            return Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'Dịch $incCnt/${res.lineBoxes.length}',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: Color(0xFF0E7C66),
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                InkWell(
                                                  borderRadius: BorderRadius.circular(6),
                                                  onTap: () => _setAllLinesIncluded(res, !allInc),
                                                  child: Padding(
                                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                                    child: Text(
                                                      allInc ? 'Bỏ hết' : 'Chọn hết',
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: AppTheme.primaryIndigo,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    ...res.lineBoxes
                                        .where((b) => _includeVietnameseInBox || !b.isViet)
                                        .map((b) {
                                      final isSel = _selectedLineIndex == b.index;
                                      final isExcluded = !b.included;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => _selectLineForReview(b),
                                        child: Container(
                                          margin: const EdgeInsets.only(bottom: 6),
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: isExcluded
                                                ? Colors.grey.shade100
                                                : (isSel
                                                    ? const Color(0xFFFFFBEB)
                                                    : (b.verified ? const Color(0xFFECFDF5) : Colors.white)),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: isExcluded
                                                  ? Colors.grey.shade300
                                                  : (isSel
                                                      ? const Color(0xFFF59E0B)
                                                      : (b.verified
                                                          ? const Color(0xFF10B981)
                                                          : Colors.grey.shade200)),
                                            ),
                                          ),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              SizedBox(
                                                width: 24,
                                                height: 24,
                                                child: Checkbox(
                                                  value: b.included,
                                                  visualDensity: VisualDensity.compact,
                                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                  activeColor: const Color(0xFF0E7C66),
                                                  onChanged: (_) => _toggleLineIncluded(res, b),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Container(
                                                margin: const EdgeInsets.only(top: 3, right: 7),
                                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                decoration: BoxDecoration(
                                                  color: isExcluded
                                                      ? Colors.grey.shade500
                                                      : (b.verified
                                                          ? const Color(0xFF10B981)
                                                          : const Color(0xFF2563EB)),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '#${b.index + 1}',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                child: Opacity(
                                                  opacity: isExcluded ? 0.42 : 1.0,
                                                  child: Text.rich(
                                                    _buildBilingualSpan(b.text),
                                                  ),
                                                ),
                                              ),
                                              if (isExcluded)
                                                Container(
                                                  margin: const EdgeInsets.only(top: 2),
                                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFFEE2E2),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: const Text(
                                                    'Bỏ qua',
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: Color(0xFFDC2626),
                                                    ),
                                                  ),
                                                )
                                              else
                                                Icon(
                                                  b.verified ? Icons.verified_rounded : Icons.edit_outlined,
                                                  size: 16,
                                                  color: b.verified ? const Color(0xFF10B981) : AppTheme.textMuted,
                                                ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (res.lineBoxes.isNotEmpty) ...[
                                      Row(
                                        children: [
                                          ChoiceChip(
                                            label: const Text('Theo dòng', style: TextStyle(fontSize: 11.5)),
                                            selected: _showLineByLineMode,
                                            visualDensity: VisualDensity.compact,
                                            onSelected: (_) => setState(() => _showLineByLineMode = true),
                                          ),
                                          const SizedBox(width: 6),
                                          ChoiceChip(
                                            label: const Text('Toàn văn', style: TextStyle(fontSize: 11.5)),
                                            selected: !_showLineByLineMode,
                                            visualDensity: VisualDensity.compact,
                                            onSelected: (_) => setState(() => _showLineByLineMode = false),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                    ],
                                    SelectableText.rich(
                                      _buildBilingualSpan(box1Text),
                                    ),
                                  ],
                                ),
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 12),

            // 2. Phiên âm chữ Thái Sơn La
            _sectionHeader('2. Phiên âm cách đọc tiếng Việt', () => _copy(res.transliteration, 'phiên âm')),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.softIndigo,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    res.transliteration,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryIndigo,
                    ),
                  ),
                  if (offlineRule.isNotEmpty && offlineRule.toLowerCase() != res.transliteration.toLowerCase()) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Đối chiếu bộ máy quy tắc chữ Thái: $offlineRule',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.volume_up_rounded, size: 17, color: AppTheme.primaryIndigo),
                  label: const Text('Đọc chữ Thái', style: TextStyle(fontSize: 12)),
                  onPressed: () => TaiSpeechService.speakTaiReading(res.transliteration),
                ),
                ActionChip(
                  avatar: const Icon(Icons.slow_motion_video_rounded, size: 17, color: AppTheme.primaryIndigo),
                  label: const Text('Đọc chậm', style: TextStyle(fontSize: 12)),
                  onPressed: () => TaiSpeechService.speakTaiReading(res.transliteration, slow: true),
                ),
                ActionChip(
                  avatar: const Icon(Icons.campaign_rounded, size: 17, color: Color(0xFF134E2E)),
                  label: const Text('Đọc tiếng Việt', style: TextStyle(fontSize: 12)),
                  onPressed: () => TaiSpeechService.speakVietnamese(res.vietnameseTranslation),
                ),
                ActionChip(
                  avatar: const Icon(Icons.travel_explore_rounded, size: 17, color: Color(0xFF1A73E8)),
                  label: const Text('Tra Google theo cách đọc', style: TextStyle(fontSize: 12)),
                  onPressed: () => NativeBridgeService.searchGoogleReading(res.transliteration),
                ),
                ActionChip(
                  avatar: const Icon(Icons.add_a_photo_outlined, size: 16, color: AppTheme.primaryIndigo),
                  label: const Text('Nối trang tiếp', style: TextStyle(fontSize: 12)),
                  onPressed: _isScanning ? null : () => _pickAndScan(ImageSource.camera, appendPage: true),
                ),
                ActionChip(
                  avatar: const Icon(Icons.share_rounded, size: 16, color: AppTheme.accentGold),
                  label: const Text('Xuất .txt song ngữ', style: TextStyle(fontSize: 12)),
                  onPressed: () async {
                    try {
                      final fname = 'ThaiSonLa_${DateTime.now().millisecondsSinceEpoch}.txt';
                      await NativeBridgeService.shareTextDocument(res.toBilingualTxt(), fname);
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Lỗi xuất tệp: $e')),
                        );
                      }
                    }
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.description_outlined, size: 16, color: Color(0xFF1E40AF)),
                  label: const Text('Xuất Word (.docx)', style: TextStyle(fontSize: 12)),
                  onPressed: () async {
                    try {
                      final fname = 'ThaiSonLa_${DateTime.now().millisecondsSinceEpoch}.docx';
                      await NativeBridgeService.shareDocxDocument(
                        title: 'Chữ Thái Sơn La - DNT',
                        taiScript: res.bilingualScript.isNotEmpty ? res.bilingualScript : res.taiScript,
                        transliteration: res.transliteration,
                        vietnamese: res.vietnameseTranslation,
                        fileName: fname,
                      );
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Lỗi xuất Word (.docx): $e')),
                        );
                      }
                    }
                  },
                ),
              ],
            ),

            const SizedBox(height: 10),

            // 3. Bản dịch trực tiếp tiếng Việt (Sơn La)
            _sectionHeader('3. Dịch tiếng Việt (Sơn La)', () => _copy(res.vietnameseTranslation, 'bản dịch tiếng Việt')),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEDF7F1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBFE3CE)),
              ),
              child: SelectableText(
                res.vietnameseTranslation,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF134E2E),
                ),
              ),
            ),

            if (res.notes.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Ghi chú: ${res.notes}',
                style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppTheme.textMuted),
              ),
            ],

            if (res.breakdown.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text(
                'Phân tích từng từ / cụm từ',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
              ),
              const SizedBox(height: 6),
              ...res.breakdown.map((w) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 82,
                          child: Text(
                            w.tai,
                            style: TextStyle(
                              fontFamily: widget.settings.taiFontFamily,
                              fontSize: 20,
                              color: AppTheme.primaryIndigo,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                w.transliteration,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                              Text(
                                w.vietnamese,
                                style: const TextStyle(fontSize: 12.5, color: AppTheme.textDark),
                              ),
                              if (w.note.isNotEmpty)
                                Text(
                                  w.note,
                                  style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, VoidCallback onCopy) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
          ),
        ),
        IconButton(
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded, size: 18),
          tooltip: 'Sao chép',
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}


class _LineCropZoomBox extends StatefulWidget {
  final ui.Image image;
  final OcrLineBox box;

  const _LineCropZoomBox({
    required this.image,
    required this.box,
  });

  @override
  State<_LineCropZoomBox> createState() => _LineCropZoomBoxState();
}

class _LineCropZoomBoxState extends State<_LineCropZoomBox> {
  final TransformationController _transformCtrl = TransformationController();

  @override
  void didUpdateWidget(covariant _LineCropZoomBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.box.index != widget.box.index || oldWidget.image != widget.image) {
      _transformCtrl.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _openFullZoomDialog() {
    final fullCtrl = TransformationController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ảnh gốc Dòng #${widget.box.index + 1} (Zoom tay 2 ngón)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white70, size: 20),
                    tooltip: 'Đặt lại zoom',
                    onPressed: () => fullCtrl.value = Matrix4.identity(),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 280,
              width: double.infinity,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
                child: Container(
                  color: Colors.white,
                  child: InteractiveViewer(
                    transformationController: fullCtrl,
                    minScale: 1.0,
                    maxScale: 8.0,
                    boundaryMargin: const EdgeInsets.all(100),
                    child: CustomPaint(
                      painter: _LineCropPainter(image: widget.image, box: widget.box),
                      size: const Size(double.infinity, 280),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ).then((_) => fullCtrl.dispose());
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.65), width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: const BoxDecoration(
              color: Color(0xFFFEF3C7),
              borderRadius: BorderRadius.vertical(top: Radius.circular(7)),
            ),
            child: Row(
              children: [
                const Icon(Icons.zoom_in_rounded, size: 14, color: Color(0xFFB45309)),
                const SizedBox(width: 4),
                const Expanded(
                  child: Text(
                    'Ảnh gốc dòng này • Kéo & phóng to 2 ngón',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF92400E),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                InkWell(
                  onTap: () => _transformCtrl.value = Matrix4.identity(),
                  borderRadius: BorderRadius.circular(4),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Icon(Icons.refresh_rounded, size: 15, color: Color(0xFF92400E)),
                  ),
                ),
                InkWell(
                  onTap: _openFullZoomDialog,
                  borderRadius: BorderRadius.circular(4),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Icon(Icons.fullscreen_rounded, size: 16, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 118,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(7)),
              child: InteractiveViewer(
                transformationController: _transformCtrl,
                minScale: 1.0,
                maxScale: 6.0,
                panEnabled: true,
                scaleEnabled: true,
                boundaryMargin: const EdgeInsets.all(80),
                child: CustomPaint(
                  painter: _LineCropPainter(image: widget.image, box: widget.box),
                  size: const Size(double.infinity, 118),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LineCropPainter extends CustomPainter {
  final ui.Image image;
  final OcrLineBox box;

  const _LineCropPainter({
    required this.image,
    required this.box,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    if (iw <= 0 || ih <= 0 || size.width <= 0 || size.height <= 0) return;

    final rawW = (box.x1 - box.x0).clamp(0.05, 1.0);
    final rawH = (box.y1 - box.y0).clamp(0.02, 1.0);
    final padX = (rawW * 0.03).clamp(0.008, 0.025);
    final padY = (rawH * 0.06).clamp(0.002, 0.008);

    final sx0 = ((box.x0 - padX) * iw).clamp(0.0, iw - 1);
    final sy0 = ((box.y0 - padY) * ih).clamp(0.0, ih - 1);
    final sx1 = ((box.x1 + padX) * iw).clamp(sx0 + 1, iw);
    final sy1 = ((box.y1 + padY) * ih).clamp(sy0 + 1, ih);

    final srcRect = Rect.fromLTRB(sx0, sy0, sx1, sy1);
    final srcAspect = srcRect.width / srcRect.height;
    final dstAspect = size.width / size.height;

    late Rect dstRect;
    if (srcAspect > dstAspect) {
      final h = size.width / srcAspect;
      final top = (size.height - h) / 2.0;
      dstRect = Rect.fromLTWH(0, top, size.width, h);
    } else {
      final w = size.height * srcAspect;
      final left = (size.width - w) / 2.0;
      dstRect = Rect.fromLTWH(left, 0, w, size.height);
    }

    final paint = Paint()..filterQuality = FilterQuality.high;
    canvas.drawImageRect(image, srcRect, dstRect, paint);
  }

  @override
  bool shouldRepaint(covariant _LineCropPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.box.index != box.index ||
        oldDelegate.box.x0 != box.x0 ||
        oldDelegate.box.y0 != box.y0 ||
        oldDelegate.box.x1 != box.x1 ||
        oldDelegate.box.y1 != box.y1;
  }
}
