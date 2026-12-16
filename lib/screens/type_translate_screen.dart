import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/tai_sonla_dictionary.dart';
import '../models/app_models.dart';
import '../services/ai_ocr_service.dart';
import '../services/native_bridge_service.dart';
import '../services/tai_speech_service.dart';
import '../services/tai_transliterator.dart';
import '../theme/app_theme.dart';
import '../widgets/tai_image_card_exporter.dart';
import '../widgets/tai_inapp_keyboard.dart';

class TypeTranslateScreen extends StatefulWidget {
  final AppSettings settings;
  final String? initialText;

  const TypeTranslateScreen({
    super.key,
    required this.settings,
    this.initialText,
  });

  @override
  State<TypeTranslateScreen> createState() => _TypeTranslateScreenState();
}

class _TypeTranslateScreenState extends State<TypeTranslateScreen> {
  final TextEditingController _controller = TextEditingController();
  bool _isVietToTai = false; // false: Thái -> Việt | true: Việt -> Thái (dịch ngược)
  bool _ancientNoTone = false;
  bool _phoneticNameMode = false; // true: Chữ Thái cổ (không dấu thanh)
  bool _showTaiKeyboard = true;
  bool _isTranslatingAi = false;
  bool _isListeningVoice = false;
  OcrResult? _aiResult;
  String? _aiError;

  static const List<Map<String, String>> _taiSamples = [
    {'label': 'mương hau', 'val': '\uAAB9\uAAA3\uAA89 \uAAB9\uAAAC\uAAB1'},
    {'label': 'óc nóc', 'val': '\uAAAE\uAAAE\uAA80 \uAA99\uAAAE\uAA80'},
    {'label': 'pắt pa', 'val': '\uAA9C\uAAB0\uAA92 \uAA9C\uAAB1'},
    {'label': 'chữ Thái', 'val': '\uAAB6\uAA94 \uAABC\uAA95'},
    {'label': 'bóc ban', 'val': '\uAA9A\uAAAE\uAA80 \uAA9A\uAAB1\uAA99'},
  ];

  static const List<Map<String, String>> _vietSamples = [
    {'label': 'hoa ban', 'val': 'hoa ban'},
    {'label': 'bản mường', 'val': 'bản mường'},
    {'label': 'bắt cá', 'val': 'bắt cá'},
    {'label': 'ăn cơm rồi', 'val': 'ăn cơm rồi'},
    {'label': 'cảm ơn', 'val': 'cảm ơn'},
    {'label': 'người Thái Sơn La', 'val': 'người Thái Sơn La'},
  ];

  @override
  void initState() {
    super.initState();
    _ancientNoTone = widget.settings.ancientNoToneMode;
    if (widget.initialText != null && widget.initialText!.isNotEmpty) {
      _controller.text = widget.initialText!;
    }
  }

  @override
  void didUpdateWidget(covariant TypeTranslateScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialText != null &&
        widget.initialText != oldWidget.initialText &&
        widget.initialText!.isNotEmpty) {
      _isVietToTai = false;
      _controller.text = widget.initialText!;
      _aiResult = null;
      _aiError = null;
    }
  }

  Future<void> _listenVoiceInput() async {
    if (_isListeningVoice) {
      await NativeBridgeService.stopVoiceRecognition();
      if (mounted) setState(() => _isListeningVoice = false);
      return;
    }
    await TaiSpeechService.stop();
    setState(() => _isListeningVoice = true);
    final res = await NativeBridgeService.startVoiceRecognition(locale: 'vi-VN');
    if (!mounted) return;
    setState(() => _isListeningVoice = false);

    final status = (res['status'] ?? '').toString();
    if (status == 'cancelled') return;
    if (status != 'ok') {
      final err = (res['message'] ?? 'Không nghe rõ giọng nói').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), duration: const Duration(seconds: 3)),
      );
      return;
    }
    final text = (res['text'] ?? '').toString().trim();
    if (text.isEmpty) return;

    if (_isVietToTai) {
      _controller.text = text;
    } else {
      final rawCands = res['candidates'];
      final cands = <String>[];
      if (rawCands is List) {
        for (final c in rawCands) {
          final s = c.toString().trim();
          if (s.isNotEmpty) cands.add(s);
        }
      }
      if (cands.isEmpty) cands.add(text);
      final matched = TaiSonLaDictionary.matchSpokenTaiPhrase(cands);
      final tai = (matched['tai'] ?? '').trim();
      _controller.text = tai.isNotEmpty ? tai : TaiTransliterator.romanToTai(text);
    }
    setState(() {
      _aiResult = null;
      _aiError = null;
    });
  }

  @override
  void dispose() {
    if (_isListeningVoice) {
      NativeBridgeService.stopVoiceRecognition();
    }
    _controller.dispose();
    super.dispose();
  }

  void _switchMode(bool vietToTai) {
    setState(() {
      _isVietToTai = vietToTai;
      _showTaiKeyboard = !vietToTai;
      _controller.clear();
      _aiResult = null;
      _aiError = null;
    });
  }

  void _insertText(String value) {
    final text = _controller.text;
    final sel = _controller.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final updated = text.replaceRange(start, end, value);
    _controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + value.length),
    );
    setState(() {
      _aiResult = null;
      _aiError = null;
    });
  }

  void _backspace() {
    final text = _controller.text;
    if (text.isEmpty) return;
    final sel = _controller.selection;
    final end = sel.isValid ? sel.end : text.length;
    if (end <= 0) return;
    final runes = text.substring(0, end).runes.toList();
    if (runes.isEmpty) return;
    runes.removeLast();
    final prefix = String.fromCharCodes(runes);
    final suffix = text.substring(end);
    _controller.value = TextEditingValue(
      text: prefix + suffix,
      selection: TextSelection.collapsed(offset: prefix.length),
    );
    setState(() {
      _aiResult = null;
      _aiError = null;
    });
  }

  Future<void> _translateWithAi() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _isTranslatingAi = true;
      _aiError = null;
    });
    try {
      final res = _isVietToTai
          ? await AiOcrService.translateVietnameseToTaiWithAi(
              vietText: raw,
              settings: widget.settings,
            )
          : await AiOcrService.translateTextWithAi(
              inputText: raw,
              settings: widget.settings,
            );
      setState(() => _aiResult = res);
    } catch (e) {
      setState(() {
        _aiError = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _isTranslatingAi = false);
    }
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã sao chép $label'), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final OfflineTranslationResult result = _isVietToTai
        ? TaiTransliterator.translateVietnameseToTaiOffline(_controller.text, phoneticNameMode: _phoneticNameMode)
        : TaiTransliterator.translateOffline(_controller.text);
    final samples = _isVietToTai ? _vietSamples : _taiSamples;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // Chuyển chiều dịch: Thái -> Việt | Việt -> Thái (Dịch ngược)
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(
                    value: false,
                    icon: Icon(Icons.keyboard_alt_outlined, size: 17),
                    label: Text('Thái → Việt', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    icon: Icon(Icons.swap_horiz_rounded, size: 17),
                    label: Text('Việt → Thái (Dịch ngược)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ],
                selected: {_isVietToTai},
                onSelectionChanged: (s) => _switchMode(s.first),
              ),
              const SizedBox(height: 10),

              // Ví dụ nhanh theo chiều đang chọn
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Text('Thử nhanh: ', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                    ...samples.map((s) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            label: Text(s['label']!, style: const TextStyle(fontSize: 12)),
                            onPressed: () {
                              _controller.text = s['val']!;
                              setState(() {
                                _aiResult = null;
                                _aiError = null;
                              });
                            },
                          ),
                        )),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Ô nhập văn bản
              TextField(
                controller: _controller,
                readOnly: !_isVietToTai && _showTaiKeyboard,
                showCursor: true,
                maxLines: 3,
                minLines: 2,
                onChanged: (_) => setState(() {
                  _aiResult = null;
                  _aiError = null;
                }),
                style: _isVietToTai
                    ? const TextStyle(fontSize: 16, height: 1.4)
                    : TextStyle(
                        fontFamily: widget.settings.taiFontFamily,
                        fontSize: widget.settings.taiFontSize,
                        height: 1.4,
                      ),
                decoration: InputDecoration(
                  hintText: _isVietToTai
                      ? 'Nhập tiếng Việt để dịch sang Chữ Thái Sơn La (VD: hoa ban, bắt cá, bản mường)...'
                      : (_showTaiKeyboard
                          ? 'Chạm các phím chữ Thái Sơn La bên dưới...'
                          : 'Nhập phiên âm (VD: ban muong, pat pa, khop cho)...'),
                  hintStyle: const TextStyle(fontFamily: null, fontSize: 13.5, color: AppTheme.textMuted),
                  suffixIcon: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: _isListeningVoice
                            ? 'Dừng nghe'
                            : (_isVietToTai ? 'Nói Tiếng Việt để dịch' : 'Nói Tiếng Thái để nhập'),
                        icon: Icon(
                          _isListeningVoice ? Icons.stop_circle_rounded : Icons.mic_rounded,
                          color: _isListeningVoice ? Colors.red : AppTheme.primaryIndigo,
                          size: 20,
                        ),
                        onPressed: _listenVoiceInput,
                      ),
                      if (_controller.text.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.clear, size: 19),
                          onPressed: () {
                            _controller.clear();
                            setState(() {
                              _aiResult = null;
                              _aiError = null;
                            });
                          },
                        ),
                      if (!_isVietToTai)
                        IconButton(
                          icon: Icon(
                            _showTaiKeyboard ? Icons.keyboard_hide_rounded : Icons.keyboard_rounded,
                            color: AppTheme.primaryIndigo,
                          ),
                          tooltip: _showTaiKeyboard ? 'Chuyển sang bàn phím thường' : 'Mở bàn phím chữ Thái',
                          onPressed: () => setState(() => _showTaiKeyboard = !_showTaiKeyboard),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Hàng nút thao tác: Copy chữ Thái + Xuất ảnh PNG + Dịch AI
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: result.taiScript.isEmpty
                          ? null
                          : () => _copy(_ancientNoTone ? TaiTransliterator.stripToneMarks(result.taiScript) : result.taiScript, 'chữ Thái'),
                      icon: const Icon(Icons.copy, size: 15),
                      label: const Text('Copy', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: result.taiScript.isEmpty
                          ? null
                          : () => TaiImageCardExporter.show(
                                context,
                                taiText: _ancientNoTone ? TaiTransliterator.stripToneMarks(result.taiScript) : result.taiScript,
                                fontFamily: widget.settings.taiFontFamily,
                                readingText: result.transliteration,
                                meaningText: result.vietnamese,
                              ),
                      icon: const Icon(Icons.image_rounded, size: 15),
                      label: const Text('Ảnh PNG', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_controller.text.trim().isEmpty || _isTranslatingAi)
                          ? null
                          : _translateWithAi,
                      icon: _isTranslatingAi
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.auto_awesome, size: 15),
                      label: Text(
                        _isVietToTai ? 'AI → Thái' : 'AI → Việt',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ],
              ),

              if (result.taiScript.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _isVietToTai
                                    ? 'Chữ Thái Sơn La (Dịch ngược Offline)'
                                    : 'Chữ Thái Sơn La',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => TaiImageCardExporter.copyImageDirectly(
                                context,
                                taiText: _ancientNoTone
                                    ? TaiTransliterator.stripToneMarks(result.taiScript)
                                    : result.taiScript,
                                fontFamily: widget.settings.taiFontFamily,
                                readingText: result.transliteration,
                                meaningText: result.vietnamese,
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.image_outlined, size: 17, color: AppTheme.primaryIndigo),
                              label: const Text(
                                'Copy ảnh',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Đọc chữ Thái (chậm)',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => TaiSpeechService.speakTaiReading(result.transliteration, slow: true),
                              icon: const Icon(Icons.volume_up_rounded, color: AppTheme.primaryIndigo, size: 20),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            FilterChip(
                              label: Text(
                                _ancientNoTone ? 'Chữ cổ (không dấu thanh)' : 'Chữ QĐ 1428 (có dấu thanh)',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              selected: _ancientNoTone,
                              onSelected: (v) => setState(() => _ancientNoTone = v),
                              visualDensity: VisualDensity.compact,
                            ),
                            if (_isVietToTai)
                              FilterChip(
                                label: const Text(
                                  'Viết tên / Phiên âm',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                                selected: _phoneticNameMode,
                                onSelected: (v) => setState(() => _phoneticNameMode = v),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          _ancientNoTone ? TaiTransliterator.stripToneMarks(result.taiScript) : result.taiScript,
                          style: TextStyle(
                            fontFamily: widget.settings.taiFontFamily,
                            fontSize: widget.settings.taiFontSize + 2,
                            color: AppTheme.primaryIndigo,
                          ),
                        ),
                        const Divider(height: 16),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Cách đọc tiếng Việt (QĐ 1428/2013)',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => TaiSpeechService.speakTaiReading(result.transliteration),
                              icon: const Icon(Icons.play_arrow_rounded, size: 17),
                              label: const Text('Đọc trơn', style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                        SelectableText(
                          result.transliteration,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textDark),
                        ),
                        if (!_isVietToTai) ...[
                          const Divider(height: 16),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Tra nghĩa theo cách đọc (Từ điển ngoại tuyến)',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1B6E3D)),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => NativeBridgeService.searchGoogleReading(result.transliteration),
                                icon: const Icon(Icons.travel_explore_rounded, size: 16, color: Color(0xFF1A73E8)),
                                label: const Text('Tra Google', style: TextStyle(fontSize: 12, color: Color(0xFF1A73E8))),
                              ),
                              IconButton(
                                tooltip: 'Đọc tiếng Việt',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => TaiSpeechService.speakVietnamese(result.vietnamese),
                                icon: const Icon(Icons.volume_up_outlined, color: Color(0xFF1B6E3D), size: 19),
                              ),
                            ],
                          ),
                          SelectableText(
                            result.vietnamese,
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Color(0xFF134E2E)),
                          ),
                        ],
                        if (result.breakdown.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: result.breakdown.map((s) {
                              return InkWell(
                                onTap: () => TaiSpeechService.speakTaiReading(s.roman, slow: true),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: AppTheme.softIndigo,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        s.tai,
                                        style: TextStyle(
                                          fontFamily: widget.settings.taiFontFamily,
                                          fontSize: 18,
                                          color: AppTheme.primaryIndigo,
                                        ),
                                      ),
                                      Text(
                                        s.roman,
                                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                                      ),
                                      if (s.vietGloss.isNotEmpty)
                                        Text(
                                          s.vietGloss.split(',').first,
                                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF1B6E3D)),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],

              if (_aiResult != null) ...[
                const SizedBox(height: 10),
                Card(
                  color: const Color(0xFFEDF7F1),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _aiResult!.sourceLabel,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF134E2E)),
                              ),
                            ),
                            if (_aiResult!.taiScript.isNotEmpty)
                              IconButton(
                                tooltip: 'Sao chép chữ Thái AI',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _copy(_aiResult!.taiScript, 'chữ Thái AI'),
                                icon: const Icon(Icons.copy, size: 17, color: Color(0xFF134E2E)),
                              ),
                            IconButton(
                              tooltip: 'Đọc phiên âm AI',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => TaiSpeechService.speakTaiReading(_aiResult!.transliteration),
                              icon: const Icon(Icons.volume_up_rounded, size: 19, color: Color(0xFF134E2E)),
                            ),
                          ],
                        ),
                        if (_aiResult!.taiScript.isNotEmpty) ...[
                          SelectableText(
                            _aiResult!.taiScript,
                            style: TextStyle(
                              fontFamily: widget.settings.taiFontFamily,
                              fontSize: widget.settings.taiFontSize,
                              color: AppTheme.primaryIndigo,
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        SelectableText(
                          'Phiên âm: ${_aiResult!.transliteration}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF134E2E)),
                        ),
                        if (_aiResult!.vietnameseTranslation.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            'Tiếng Việt: ${_aiResult!.vietnameseTranslation}',
                            style: const TextStyle(fontSize: 13.5, color: Color(0xFF134E2E)),
                          ),
                        ],
                        if (_aiResult!.notes.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Ghi chú: ${_aiResult!.notes}',
                            style: const TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: AppTheme.textMuted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],

              if (_aiError != null) ...[
                const SizedBox(height: 10),
                Card(
                  color: const Color(0xFFFFEFEF),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_aiError!, style: const TextStyle(fontSize: 12.5, color: Color(0xFF8B1E1E))),
                  ),
                ),
              ],
            ],
          ),
        ),

        if (!_isVietToTai && _showTaiKeyboard)
          TaiInAppKeyboard(
            fontFamily: widget.settings.taiFontFamily,
            onInsertText: _insertText,
            onBackspace: _backspace,
            onSpace: () => _insertText(' '),
            onNewLine: () => _insertText('\n'),
          ),
      ],
    );
  }
}
