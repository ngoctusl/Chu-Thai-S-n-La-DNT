import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../models/app_models.dart';
import '../services/ai_ocr_service.dart';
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
  String _selectedMime = 'image/jpeg';
  bool _isScanning = false;
  String? _errorMsg;
  OcrResult? _currentResult;

  Future<void> _pickAndScan(ImageSource source) async {
    setState(() {
      _errorMsg = null;
    });
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 88,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      final lower = picked.name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');

      setState(() {
        _selectedImageBytes = bytes;
        _selectedMime = mime;
      });

      await _runOcr(
        bytes,
        mime,
        source == ImageSource.camera ? 'Camera điện thoại' : 'Ảnh thư viện',
      );
    } catch (e) {
      setState(() {
        _errorMsg = 'Không thể mở ảnh/camera: $e';
      });
    }
  }

  Future<void> _runOcr(Uint8List bytes, String mime, String sourceLabel) async {
    setState(() {
      _isScanning = true;
      _errorMsg = null;
    });
    try {
      final res = await AiOcrService.scanImage(
        imageBytes: bytes,
        mimeType: mime,
        settings: widget.settings,
        sourceLabel: sourceLabel,
      );
      setState(() {
        _currentResult = res;
      });
      widget.onNewResult(res);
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
    final hasKey = widget.settings.apiKey.trim().isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Banner hướng dẫn nhanh
        Card(
          color: AppTheme.softIndigo,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.document_scanner_rounded, color: AppTheme.primaryIndigo),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Quét chữ Thái cổ truyền Sơn La (QĐ 1428/2013)',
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
                  'Chụp ảnh sách cổ, văn bản in hoặc chữ viết tay tiếng Thái Sơn La để nhận diện chữ Thái, phiên âm chuẩn và dịch trực tiếp sang tiếng Việt (Tai Dam).',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textDark),
                ),
                if (!hasKey) ...[
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: widget.onOpenSettings,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4DC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.accentGold),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.key_rounded, size: 18, color: Color(0xFF9A6700)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Chưa cấu hình API Key AI để quét ảnh. Chạm vào đây để nhập Gemini API Key miễn phí.',
                              style: TextStyle(fontSize: 12, color: Color(0xFF6B4700), fontWeight: FontWeight.w600),
                            ),
                          ),
                          Icon(Icons.chevron_right, color: Color(0xFF9A6700)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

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
                    'Đang nhận diện chữ Thái Sơn La & dịch tiếng Việt (Tai Dam)...',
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
                  const Icon(Icons.error_outline, color: Colors.redAccent),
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
                onTap: () => setState(() => _currentResult = item),
                title: Text(
                  item.taiScript.isNotEmpty ? item.taiScript : item.transliteration,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: item.taiScript.isNotEmpty ? widget.settings.taiFontFamily : null,
                    fontSize: item.taiScript.isNotEmpty ? 20 : 14,
                  ),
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
    final spellingGuide = res.taiScript.isNotEmpty
        ? TaiTransliterator.spellOutText(res.taiScript)
        : '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.softIndigo,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    res.sourceLabel,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                  ),
                ),
                const Spacer(),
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

            // 1. Chữ Thái Unicode Sơn La
            _sectionHeader('1. Chữ Thái cổ Sơn La (Unicode Tai Viet)', () => _copy(res.taiScript, 'chữ Thái')),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF8F3),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: SelectableText(
                res.taiScript.isEmpty ? '(Không trích xuất được chữ Thái)' : res.taiScript,
                style: TextStyle(
                  fontFamily: widget.settings.taiFontFamily,
                  fontSize: widget.settings.taiFontSize,
                  height: 1.5,
                  color: AppTheme.textDark,
                ),
              ),
            ),

            const SizedBox(height: 12),

            // 2. Phiên âm QĐ 1428/2013
            _sectionHeader('2. Phiên âm chuẩn QĐ 1428/2013 Sơn La', () => _copy(res.transliteration, 'phiên âm')),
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

            const SizedBox(height: 12),

            if (spellingGuide.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E8),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFEBD08A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Đánh vần theo tài liệu QĐ 1428 (Trang 5)',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF7A4F00)),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Nghe đánh vần',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => TaiSpeechService.speakSpelling(spellingGuide),
                          icon: const Icon(Icons.record_voice_over_rounded, size: 19, color: Color(0xFF7A4F00)),
                        ),
                      ],
                    ),
                    SelectableText(
                      spellingGuide,
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF5A3B00)),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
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
              ],
            ),

            const SizedBox(height: 10),

            // 3. Bản dịch trực tiếp tiếng Việt (Tai Dam Sơn La)
            _sectionHeader('3. Dịch tiếng Việt (Tai Dam Sơn La)', () => _copy(res.vietnameseTranslation, 'bản dịch tiếng Việt')),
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
