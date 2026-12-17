import 'dart:typed_data';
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

  const ScanScreen({
    super.key,
    required this.settings,
    required this.history,
    required this.onNewResult,
    required this.onOpenSettings,
    required this.onSendToTranslator,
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

  @override
  void initState() {
    super.initState();
    _refreshOcrStatus();
  }

  @override
  void dispose() {
    _inlineEditCtrl.dispose();
    super.dispose();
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
              note: '\${s.series}\${s.toneDesc.isNotEmpty ? ' • \${s.toneDesc}' : ''}',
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
      notes: '\${res.notes.contains("(đã chỉnh sửa)") ? res.notes : "\${res.notes} (đã chỉnh sửa)"}',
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

  Future<void> _importOnnxModel() async {
    try {
      final res = await NativeBridgeService.importOnnxOcrModel();
      if (!mounted) return;
      await _refreshOcrStatus();
      if (!mounted) return;
      final ok = res['ok'] == true;
      final msg = (res['message'] ?? (ok ? 'Đã nạp model AI ONNX CTC!' : 'Đã hủy chọn model')).toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: ok ? const Color(0xFF0E7C66) : Colors.orange.shade800,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi nạp model: $e'), backgroundColor: Colors.red.shade700),
      );
    }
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
                  labelText: 'Nhãn chữ Thái chuẩn (QĐ 1428)',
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
          content: Text('Đã lưu mẫu #$cnt! Khi đủ 150–300 mẫu bấm "Xuất mẫu" để nạp Colab.'),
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
      });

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
                        'Quét & Đọc chữ Thái Sơn La (QĐ 1428/2013)',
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
                  'Nhận diện ngoại tuyến chữ Thái QĐ 1428/2013 cùng chữ số (0–9), tự phân biệt văn bản tiếng Việt nếu có trong ảnh, phiên âm sang cách đọc tiếng Việt, đánh vần, đọc phát âm và tra nghĩa.',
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

        // Thanh trạng thái lõi OCR (ONNX CTC vs Cổ điển) + Nạp model + Xuất mẫu viết tay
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
                        : 'Lõi cổ điển QĐ 1428',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _onnxLoaded ? const Color(0xFF0E7C66) : Colors.amber.shade900,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: _importOnnxModel,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.upload_file_rounded, size: 15),
                    label: const Text('Nạp model (.zip)', style: TextStyle(fontSize: 11.5)),
                  ),
                  if (_sampleCount > 0) ...[
                    const SizedBox(width: 6),
                    FilledButton.tonalIcon(
                      onPressed: _exportTrainingSamples,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.archive_outlined, size: 15),
                      label: Text('Xuất mẫu ($_sampleCount)', style: const TextStyle(fontSize: 11.5)),
                    ),
                  ],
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
                onPressed: _isScanning ? null : () => _pickAndScan(ImageSource.camera),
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
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: Image.memory(
                    _selectedImageBytes!,
                    width: double.infinity,
                    fit: BoxFit.contain,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      const Text(
                        'Ảnh đang quét',
                        style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _isScanning
                            ? null
                            : () => _runOcr(_selectedImageBytes!, _selectedMime, 'Quét lại ảnh'),
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Quét lại'),
                      ),
                    ],
                  ),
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
                    'Đang tách dòng, nhận dạng từng chữ Thái QĐ 1428 & dịch ngoại tuyến...',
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
                                : '1. Chữ Thái cổ Sơn La (QĐ 1428/2013)',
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
                          : SelectableText.rich(
                              _buildBilingualSpan(box1Text),
                            ),
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 12),

            // 2. Phiên âm QĐ 1428/2013
            _sectionHeader('2. Phiên âm cách đọc tiếng Việt (QĐ 1428/2013)', () => _copy(res.transliteration, 'phiên âm')),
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
                      'Đối chiếu bộ máy quy tắc QĐ 1428: $offlineRule',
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
              ],
            ),

            const SizedBox(height: 10),

            // 3. Bản dịch trực tiếp tiếng Việt (Sơn La - QĐ 1428)
            _sectionHeader('3. Dịch tiếng Việt (Sơn La - QĐ 1428)', () => _copy(res.vietnameseTranslation, 'bản dịch tiếng Việt')),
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
