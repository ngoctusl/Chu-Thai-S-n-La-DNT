import 'dart:typed_data';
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
  final FocusNode _inputFocusNode = FocusNode();

  bool _isVietToTai = false; // false: Chữ Thái → Tiếng Việt | true: Tiếng Việt → Chữ Thái
  bool _ancientNoTone = false;
  bool _phoneticNameMode = false; // true: Viết tên riêng (phiên âm trực tiếp, không dịch nghĩa)
  bool _useTaiKeyboardMode = true; // true: dùng bàn phím chữ Thái nội bộ khi gõ ở chiều Thái → Việt
  bool _showTaiKeyboard = false; // CHỈ hiện lên khi người dùng chạm vào ô gõ chữ Thái
  bool _isTranslatingAi = false;
  bool _isListeningVoice = false;
  bool _isRecordingFallback = false;
  bool _isProcessingAudio = false;
  String? _audioStatusLabel;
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
    {'label': 'Tên riêng trong ""', 'val': 'Chào "Lò Văn Xo"'},
    {'label': 'cảm ơn', 'val': 'cảm ơn'},
  ];

  static const List<Map<String, String>> _nameSamples = [
    {'label': 'Lò Văn Xo', 'val': 'Lò Văn Xo'},
    {'label': 'Dương Ngọc Tú', 'val': 'Dương Ngọc Tú'},
    {'label': 'Mường Bám', 'val': 'Mường Bám'},
    {'label': 'Sơn La', 'val': 'Sơn La'},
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
      _showTaiKeyboard = false;
      _controller.text = widget.initialText!;
      _aiResult = null;
      _aiError = null;
    }
  }

  Future<void> _listenVoiceInput() async {
    if (_isProcessingAudio) return;

    // Nếu đang ghi âm micro dự phòng -> bấm lần 2 để dừng & chép lời
    if (_isRecordingFallback) {
      setState(() {
        _isRecordingFallback = false;
        _isListeningVoice = false;
        _audioStatusLabel = 'Đang xử lý đoạn ghi âm...';
      });
      final recRes = await NativeBridgeService.stopAudioRecording();
      if (!mounted) return;
      if (recRes['ok'] == true && recRes['bytes'] is Uint8List) {
        await _processAudioBytes(
          bytes: recRes['bytes'] as Uint8List,
          mime: (recRes['mime'] ?? 'audio/mp4').toString(),
          fileName: (recRes['name'] ?? 'ghi_am_micro.m4a').toString(),
        );
      } else {
        setState(() => _audioStatusLabel = null);
        final msg = (recRes['message'] ?? 'Không thu được giọng nói').toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
        );
      }
      return;
    }

    if (_isListeningVoice) {
      await NativeBridgeService.stopVoiceRecognition();
      if (mounted) {
        setState(() {
          _isListeningVoice = false;
          _audioStatusLabel = null;
        });
      }
      return;
    }

    await TaiSpeechService.stop();
    setState(() {
      _isListeningVoice = true;
      _showTaiKeyboard = false;
      _audioStatusLabel = _isVietToTai ? 'Đang nghe Tiếng Việt...' : 'Đang nghe Tiếng Thái...';
    });

    final res = await NativeBridgeService.startVoiceRecognition(locale: 'vi-VN');
    if (!mounted) return;
    setState(() {
      _isListeningVoice = false;
      _audioStatusLabel = null;
    });

    final status = (res['status'] ?? '').toString();
    if (status == 'cancelled') return;

    // Nếu máy không có Dịch vụ giọng nói Google (ví dụ máy nội địa) -> tự động chuyển sang ghi âm Micro trực tiếp nếu có API Key
    if (status == 'no_speech_service' || (status != 'ok' && widget.settings.apiKeysList.isNotEmpty && (res['message'] ?? '').toString().contains('mã'))) {
      if (widget.settings.apiKeysList.isNotEmpty) {
        final recStart = await NativeBridgeService.startAudioRecording();
        if (!mounted) return;
        if (recStart['ok'] == true) {
          setState(() {
            _isRecordingFallback = true;
            _isListeningVoice = true;
            _audioStatusLabel = 'Đang ghi âm trực tiếp... Bấm nút Đỏ để dừng & dịch';
          });
          return;
        }
      }
    }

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

  Future<void> _pickAndTranscribeAudio() async {
    if (_isProcessingAudio) return;
    await TaiSpeechService.stop();
    final picked = await NativeBridgeService.pickAudioFile();
    if (!mounted) return;
    if (picked['cancelled'] == true) return;
    if (picked['ok'] != true || picked['bytes'] is! Uint8List) {
      final msg = (picked['message'] ?? 'Không đọc được tệp âm thanh').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
      return;
    }
    await _processAudioBytes(
      bytes: picked['bytes'] as Uint8List,
      mime: (picked['mime'] ?? 'audio/mp4').toString(),
      fileName: (picked['name'] ?? 'audio.m4a').toString(),
    );
  }

  Future<void> _processAudioBytes({
    required Uint8List bytes,
    required String mime,
    required String fileName,
  }) async {
    if (widget.settings.apiKeysList.isEmpty) {
      setState(() => _audioStatusLabel = null);
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cần Gemini API Key để chép lời âm thanh', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: Text(
            'Đã chọn tệp "$fileName". Để tự động nghe & chuyển tệp âm thanh (.mp3, .m4a, .wav...) thành văn bản và dịch Chữ Thái Sơn La, vui lòng nhập Gemini API Key miễn phí trong Cài đặt.',
            style: const TextStyle(fontSize: 13.5),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onOpenSettings();
              },
              child: const Text('Mở Cài đặt'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() {
      _isProcessingAudio = true;
      _audioStatusLabel = 'Đang nghe & chép lời "$fileName"...';
      _aiError = null;
    });

    try {
      final data = await AiOcrService.transcribeAudio(
        audioBytes: bytes,
        mimeType: mime,
        settings: widget.settings,
        isVietToTai: _isVietToTai,
      );
      if (!mounted) return;
      final transcript = (data['transcript'] ?? '').toString().trim();
      final taiScript = (data['tai_script'] ?? '').toString().trim();
      final translit = (data['transliteration'] ?? '').toString().trim();
      final viet = (data['vietnamese_translation'] ?? '').toString().trim();
      final notes = (data['notes'] ?? '').toString().trim();

      if (_isVietToTai) {
        _controller.text = transcript.isNotEmpty ? transcript : viet;
      } else {
        if (taiScript.isNotEmpty) {
          _controller.text = taiScript;
        } else if (transcript.isNotEmpty) {
          _controller.text = TaiTransliterator.romanToTai(transcript);
        }
      }

      if (taiScript.isNotEmpty || viet.isNotEmpty) {
        final fallback = TaiTransliterator.translateOffline(
          taiScript.isNotEmpty ? taiScript : _controller.text,
        );
        _aiResult = OcrResult(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          createdAt: DateTime.now(),
          taiScript: taiScript.isNotEmpty ? taiScript : fallback.taiScript,
          transliteration: translit.isNotEmpty ? translit : fallback.transliteration,
          ruleTransliteration: fallback.transliteration,
          vietnameseTranslation: viet.isNotEmpty ? viet : fallback.vietnamese,
          breakdown: fallback.breakdown
              .map((s) => WordGloss(
                    tai: s.tai,
                    transliteration: s.roman,
                    vietnamese: s.vietGloss,
                    note: s.series,
                  ))
              .toList(),
          notes: notes.isNotEmpty ? notes : 'Chép lời từ tệp âm thanh "$fileName"',
          sourceLabel: 'Âm thanh: $fileName',
        );
      }

      setState(() {
        _isProcessingAudio = false;
        _audioStatusLabel = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã chép lời & dịch xong tệp "$fileName"!'),
          backgroundColor: const Color(0xFF0E7C66),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessingAudio = false;
        _audioStatusLabel = null;
        _aiError = e.toString().replaceFirst('Exception: ', '');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi xử lý âm thanh: ${_aiError ?? e}'),
          backgroundColor: Colors.red.shade700,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  void dispose() {
    if (_isRecordingFallback) {
      NativeBridgeService.stopAudioRecording();
    } else if (_isListeningVoice) {
      NativeBridgeService.stopVoiceRecognition();
    }
    _inputFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _swapDirection(OfflineTranslationResult currentResult) {
    FocusScope.of(context).unfocus();
    final nextVietToTai = !_isVietToTai;
    String carryText = '';
    if (_controller.text.trim().isNotEmpty) {
      if (nextVietToTai) {
        // Đang Thái -> Việt, đổi sang Việt -> Thái: mang nghĩa tiếng Việt sang nếu có
        final v = currentResult.vietnamese.trim();
        if (v.isNotEmpty && !v.startsWith('(')) carryText = v;
      } else {
        // Đang Việt -> Thái, đổi sang Thái -> Việt: mang chữ Thái kết quả sang
        if (currentResult.taiScript.trim().isNotEmpty) {
          carryText = currentResult.taiScript.trim();
        }
      }
    }
    setState(() {
      _isVietToTai = nextVietToTai;
      _showTaiKeyboard = false;
      _controller.text = carryText;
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
    FocusScope.of(context).unfocus();
    setState(() {
      _showTaiKeyboard = false;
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

  /// Lấy chuỗi phiên âm chữ Thái chuẩn để đọc TTS (ở chiều Việt → Thái luôn đọc tiếng Thái, không đọc chữ Việt)
  String _taiReadingForSpeech(OfflineTranslationResult result) {
    if (result.taiScript.trim().isNotEmpty) {
      final fromTai = TaiTransliterator.translateOffline(result.taiScript).transliteration.trim();
      if (fromTai.isNotEmpty) return fromTai;
    }
    return result.transliteration;
  }

  @override
  Widget build(BuildContext context) {
    final OfflineTranslationResult result = _isVietToTai
        ? TaiTransliterator.translateVietnameseToTaiOffline(
            _controller.text,
            phoneticNameMode: _phoneticNameMode,
          )
        : TaiTransliterator.translateOffline(_controller.text);

    final samples = _isVietToTai
        ? (_phoneticNameMode ? _nameSamples : _vietSamples)
        : _taiSamples;

    final taiToDisplay = _ancientNoTone
        ? TaiTransliterator.stripToneMarks(result.taiScript)
        : result.taiScript;
    final taiSpeechText = _taiReadingForSpeech(result);

    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              FocusScope.of(context).unfocus();
              if (_showTaiKeyboard) {
                setState(() => _showTaiKeyboard = false);
              }
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
              children: [
                // 1. Thanh dịch 2 chiều thống nhất (Thái ⇄ Việt)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.primaryIndigo.withValues(alpha: 0.16)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _isVietToTai ? 'Tiếng Việt' : 'Chữ Thái',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryIndigo,
                          ),
                        ),
                      ),
                      Material(
                        color: AppTheme.softIndigo,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Đảo chiều dịch',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _swapDirection(result),
                          icon: const Icon(Icons.swap_horiz_rounded, color: AppTheme.primaryIndigo, size: 22),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _isVietToTai ? 'Chữ Thái' : 'Tiếng Việt',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF134E2E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 2. Chế độ nhập nhanh theo chiều đang chọn
                if (_isVietToTai) ...[
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          avatar: const Icon(Icons.translate_rounded, size: 16),
                          label: const Text('Dịch nghĩa', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          selected: !_phoneticNameMode,
                          onSelected: (_) => setState(() => _phoneticNameMode = false),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          avatar: const Icon(Icons.badge_outlined, size: 16),
                          label: const Text('Viết tên riêng', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          selected: _phoneticNameMode,
                          onSelected: (_) => setState(() => _phoneticNameMode = true),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ] else ...[
                  Row(
                    children: [
                      ChoiceChip(
                        avatar: const Icon(Icons.keyboard_alt_outlined, size: 15),
                        label: const Text('Phím chữ Thái', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        selected: _useTaiKeyboardMode,
                        onSelected: (_) {
                          FocusScope.of(context).unfocus();
                          setState(() {
                            _useTaiKeyboardMode = true;
                            _showTaiKeyboard = true;
                          });
                        },
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: const Icon(Icons.abc_rounded, size: 16),
                        label: const Text('Gõ phiên âm', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        selected: !_useTaiKeyboardMode,
                        onSelected: (_) {
                          setState(() {
                            _useTaiKeyboardMode = false;
                            _showTaiKeyboard = false;
                          });
                          _inputFocusNode.requestFocus();
                        },
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],

                // 3. Khung nhập văn bản gọn gàng
                Card(
                  margin: EdgeInsets.zero,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: AppTheme.primaryIndigo.withValues(alpha: 0.22)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _controller,
                          focusNode: _inputFocusNode,
                          readOnly: !_isVietToTai && _useTaiKeyboardMode,
                          showCursor: true,
                          maxLines: 4,
                          minLines: 2,
                          onTap: () {
                            if (!_isVietToTai && _useTaiKeyboardMode && !_showTaiKeyboard) {
                              setState(() => _showTaiKeyboard = true);
                            }
                          },
                          onChanged: (_) => setState(() {
                            _aiResult = null;
                            _aiError = null;
                          }),
                          style: _isVietToTai
                              ? const TextStyle(fontSize: 16, height: 1.45)
                              : TextStyle(
                                  fontFamily: _useTaiKeyboardMode ? widget.settings.taiFontFamily : null,
                                  fontSize: _useTaiKeyboardMode ? widget.settings.taiFontSize : 16,
                                  height: 1.45,
                                ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            hintText: _isVietToTai
                                ? (_phoneticNameMode
                                    ? 'Nhập tên người, địa danh (VD: Lò Văn Xo, Mường Bám) — chuyển thẳng sang chữ Thái...'
                                    : 'Nhập tiếng Việt để dịch sang Chữ Thái...\nĐặt trong "..." hoặc \'...\' để giữ nguyên tên riêng')
                                : (_useTaiKeyboardMode
                                    ? 'Chạm vào đây để mở bàn phím chữ Thái Sơn La...'
                                    : 'Nhập phiên âm tiếng Thái (VD: ban muong, pat pa)...'),
                            hintStyle: const TextStyle(fontFamily: null, fontSize: 13.5, color: AppTheme.textMuted),
                          ),
                        ),
                        if (_audioStatusLabel != null)
                          Container(
                            margin: const EdgeInsets.only(top: 4, bottom: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: (_isListeningVoice || _isRecordingFallback)
                                  ? Colors.red.withValues(alpha: 0.08)
                                  : AppTheme.softIndigo,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                if (_isProcessingAudio)
                                  const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                else
                                  Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 16,
                                    color: (_isListeningVoice || _isRecordingFallback)
                                        ? Colors.red.shade700
                                        : AppTheme.primaryIndigo,
                                  ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _audioStatusLabel!,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: (_isListeningVoice || _isRecordingFallback)
                                          ? Colors.red.shade800
                                          : AppTheme.primaryIndigo,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const Divider(height: 8),
                        Row(
                          children: [
                            IconButton(
                              tooltip: _isListeningVoice
                                  ? 'Dừng nghe'
                                  : (_isVietToTai ? 'Nói Tiếng Việt' : 'Nói Tiếng Thái'),
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                _isListeningVoice ? Icons.stop_circle_rounded : Icons.mic_rounded,
                                color: _isListeningVoice ? Colors.red : AppTheme.primaryIndigo,
                                size: 21,
                              ),
                              onPressed: _isProcessingAudio ? null : _listenVoiceInput,
                            ),
                            IconButton(
                              tooltip: 'Đưa file âm thanh lên (.mp3, .m4a, .wav...)',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.audio_file_rounded,
                                color: _isProcessingAudio ? AppTheme.textMuted : AppTheme.primaryIndigo,
                                size: 20,
                              ),
                              onPressed: _isProcessingAudio ? null : _pickAndTranscribeAudio,
                            ),
                            if (!_isVietToTai && _useTaiKeyboardMode)
                              IconButton(
                                tooltip: _showTaiKeyboard ? 'Ẩn bàn phím chữ Thái' : 'Mở bàn phím chữ Thái',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  _showTaiKeyboard ? Icons.keyboard_hide_rounded : Icons.keyboard_rounded,
                                  color: AppTheme.primaryIndigo,
                                  size: 20,
                                ),
                                onPressed: () => setState(() => _showTaiKeyboard = !_showTaiKeyboard),
                              ),
                            if (_controller.text.isNotEmpty)
                              IconButton(
                                tooltip: 'Xóa nội dung',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.clear_rounded, size: 19, color: AppTheme.textMuted),
                                onPressed: () {
                                  _controller.clear();
                                  setState(() {
                                    _aiResult = null;
                                    _aiError = null;
                                  });
                                },
                              ),
                            const Spacer(),
                            if (_isVietToTai && !_phoneticNameMode)
                              const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Text(
                                  '"" / \'\' = tên riêng',
                                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted, fontStyle: FontStyle.italic),
                                ),
                              ),
                            ElevatedButton.icon(
                              onPressed: (_controller.text.trim().isEmpty || _isTranslatingAi)
                                  ? null
                                  : _translateWithAi,
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: _isTranslatingAi
                                  ? const SizedBox(
                                      width: 13,
                                      height: 13,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.auto_awesome, size: 14),
                              label: Text(
                                _isVietToTai ? 'Dịch AI' : 'Dịch AI',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // 4. Dải ví dụ nhanh
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Text('Thử nhanh: ', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                      ...samples.map((s) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(s['label']!, style: const TextStyle(fontSize: 12)),
                              onPressed: () {
                                _controller.text = s['val']!;
                                setState(() {
                                  _showTaiKeyboard = false;
                                  _aiResult = null;
                                  _aiError = null;
                                });
                              },
                            ),
                          )),
                    ],
                  ),
                ),

                // 5. Thẻ kết quả dịch
                if (result.taiScript.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _isVietToTai
                                      ? (_phoneticNameMode ? 'Chữ Thái Sơn La • Tên riêng' : 'Chữ Thái Sơn La')
                                      : 'Chữ Thái Sơn La',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Đọc chữ Thái',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => TaiSpeechService.speakTaiReading(taiSpeechText, slow: true),
                                icon: const Icon(Icons.volume_up_rounded, color: AppTheme.primaryIndigo, size: 21),
                              ),
                              IconButton(
                                tooltip: 'Sao chép chữ Thái',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _copy(taiToDisplay, 'chữ Thái'),
                                icon: const Icon(Icons.copy_rounded, color: AppTheme.primaryIndigo, size: 18),
                              ),
                              TextButton.icon(
                                onPressed: () => TaiImageCardExporter.copyImageDirectly(
                                  context,
                                  taiText: taiToDisplay,
                                  fontFamily: widget.settings.taiFontFamily,
                                  readingText: result.transliteration,
                                  meaningText: result.vietnamese,
                                ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.image_outlined, size: 17, color: AppTheme.primaryIndigo),
                                label: const Text(
                                  'Ảnh',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                                ),
                              ),
                            ],
                          ),
                          FilterChip(
                            label: Text(
                              _ancientNoTone ? 'Chữ cổ (không dấu thanh)' : 'Chữ Thái Sơn La (có dấu thanh)',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: _ancientNoTone,
                            onSelected: (v) => setState(() => _ancientNoTone = v),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            taiToDisplay,
                            style: TextStyle(
                              fontFamily: widget.settings.taiFontFamily,
                              fontSize: widget.settings.taiFontSize + 4,
                              height: 1.45,
                              color: AppTheme.primaryIndigo,
                            ),
                          ),
                          const Divider(height: 18),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Phiên âm đọc tiếng Thái',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => TaiSpeechService.speakTaiReading(taiSpeechText),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                label: const Text('Đọc chữ Thái', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          SelectableText(
                            result.transliteration,
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: AppTheme.textDark),
                          ),

                          if (!_isVietToTai) ...[
                            const Divider(height: 18),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Nghĩa Tiếng Việt (Từ điển ngoại tuyến)',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1B6E3D)),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => NativeBridgeService.searchGoogleReading(result.transliteration),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.travel_explore_rounded, size: 16, color: Color(0xFF1A73E8)),
                                  label: const Text('Tra Google', style: TextStyle(fontSize: 12, color: Color(0xFF1A73E8))),
                                ),
                                IconButton(
                                  tooltip: 'Đọc nghĩa Tiếng Việt',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => TaiSpeechService.speakVietnamese(result.vietnamese),
                                  icon: const Icon(Icons.volume_up_outlined, color: Color(0xFF1B6E3D), size: 19),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            SelectableText(
                              result.vietnamese,
                              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Color(0xFF134E2E)),
                            ),
                          ],

                          if (result.breakdown.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            const Text(
                              'Chạm vào từng chữ để nghe • Nhấn giữ để xem giải phẫu âm tiết',
                              style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: result.breakdown.map((s) {
                                final chipSpeech = s.tai.trim().isNotEmpty
                                    ? TaiTransliterator.translateOffline(s.tai).transliteration.trim()
                                    : s.roman;
                                return InkWell(
                                  onTap: () => TaiSpeechService.speakTaiReading(
                                    chipSpeech.isNotEmpty ? chipSpeech : s.roman,
                                    slow: true,
                                  ),
                                  onLongPress: () => _showSyllableAnatomySheet(s),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: AppTheme.softIndigo,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _ancientNoTone ? TaiTransliterator.stripToneMarks(s.tai) : s.tai,
                                          style: TextStyle(
                                            fontFamily: widget.settings.taiFontFamily,
                                            fontSize: 19,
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
                    margin: EdgeInsets.zero,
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
                                tooltip: 'Đọc chữ Thái AI',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  final aiTaiRead = _aiResult!.taiScript.trim().isNotEmpty
                                      ? TaiTransliterator.translateOffline(_aiResult!.taiScript).transliteration.trim()
                                      : _aiResult!.transliteration;
                                  TaiSpeechService.speakTaiReading(
                                    aiTaiRead.isNotEmpty ? aiTaiRead : _aiResult!.transliteration,
                                  );
                                },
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
                            'Phiên âm tiếng Thái: ${_aiResult!.transliteration}',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF134E2E)),
                          ),
                          if (!_isVietToTai && _aiResult!.vietnameseTranslation.isNotEmpty) ...[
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
                    margin: EdgeInsets.zero,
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
        ),

        // Bàn phím chữ Thái CHỈ hiện khi đang chạm gõ ở chiều Chữ Thái → Tiếng Việt
        if (!_isVietToTai && _useTaiKeyboardMode && _showTaiKeyboard) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.softIndigo,
              border: Border(top: BorderSide(color: AppTheme.primaryIndigo.withValues(alpha: 0.18))),
            ),
            child: Row(
              children: [
                const Icon(Icons.keyboard_alt_outlined, size: 15, color: AppTheme.primaryIndigo),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Bàn phím Chữ Thái Sơn La',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _showTaiKeyboard = false),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.keyboard_hide_rounded, size: 16, color: AppTheme.primaryIndigo),
                  label: const Text('Ẩn phím', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo)),
                ),
              ],
            ),
          ),
          TaiInAppKeyboard(
            fontFamily: widget.settings.taiFontFamily,
            onInsertText: _insertText,
            onBackspace: _backspace,
            onSpace: () => _insertText(' '),
            onNewLine: () => _insertText('\n'),
          ),
        ],
      ],
    );
  }

  void _showSyllableAnatomySheet(SyllableAnalysis s) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text(
                  'Giải phẫu âm tiết chữ Thái Sơn La',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: AppTheme.softIndigo,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                s.tai,
                style: TextStyle(
                  fontFamily: widget.settings.taiFontFamily,
                  fontSize: 44,
                  height: 1.4,
                  color: AppTheme.primaryIndigo,
                ),
              ),
            ),
            const SizedBox(height: 12),
            _anatomyRow('Phiên âm cách đọc', s.roman),
            _anatomyRow('Nhóm phụ âm / Tổ', s.series.isNotEmpty ? s.series : '—'),
            _anatomyRow('Thanh điệu (May xiêng)', s.toneDesc.isNotEmpty ? s.toneDesc : 'Thanh ngang'),
            if (s.spelling.isNotEmpty) _anatomyRow('Cách đánh vần', s.spelling),
            if (s.vietGloss.isNotEmpty) _anatomyRow('Nghĩa tiếng Việt', s.vietGloss),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => TaiSpeechService.speakTaiReading(s.roman, slow: true),
              icon: const Icon(Icons.volume_up_rounded, size: 18),
              label: const Text('Nghe đọc chậm âm tiết này'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _anatomyRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: const TextStyle(fontSize: 12.5, color: AppTheme.textMuted)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textDark)),
          ),
        ],
      ),
    );
  }
}
