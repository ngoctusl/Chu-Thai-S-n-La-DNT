import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/tai_sonla_dictionary.dart';
import '../models/app_models.dart';
import '../services/native_bridge_service.dart';
import '../services/tai_speech_service.dart';
import '../services/tai_transliterator.dart';
import '../theme/app_theme.dart';

class _VoiceTurn {
  final String id;
  final bool isVietSpeaker; // true: Nói Tiếng Việt -> Thái | false: Nói Tiếng Thái -> Việt
  final String rawHeard;
  final String taiScript;
  final String taiRoman;
  final String vietText;
  final DateTime time;

  const _VoiceTurn({
    required this.id,
    required this.isVietSpeaker,
    required this.rawHeard,
    required this.taiScript,
    required this.taiRoman,
    required this.vietText,
    required this.time,
  });
}

/// Màn hình Hội thoại 2 chiều (Việt ⇄ Thái Sơn La QĐ 1428)
/// - Chiều Việt -> Thái: Nghe tiếng Việt (Android SpeechRecognizer) -> dịch sang chữ Thái QĐ 1428 -> tự đọc to cách đọc tiếng Thái
/// - Chiều Thái -> Việt: Nghe âm tiếng Thái -> so khớp ngữ âm mờ trên 13.247 mục từ -> trả về chữ Thái + nghĩa Việt -> tự đọc to tiếng Việt
class VoiceDialogScreen extends StatefulWidget {
  final AppSettings settings;
  final ValueChanged<String>? onSendToTranslator;

  const VoiceDialogScreen({
    super.key,
    required this.settings,
    this.onSendToTranslator,
  });

  @override
  State<VoiceDialogScreen> createState() => _VoiceDialogScreenState();
}

class _VoiceDialogScreenState extends State<VoiceDialogScreen> {
  final List<_VoiceTurn> _turns = [];
  final ScrollController _scrollCtrl = ScrollController();

  bool _isListening = false;
  bool _listeningViet = true;
  bool _autoSpeak = true;
  String? _statusMsg;

  static const List<String> _quickVietSamples = [
    'Xin chào',
    'Đi đâu đấy',
    'Ăn cơm rồi',
    'Hoa ban đẹp',
    'Uống nước',
    'Cảm ơn',
  ];

  @override
  void dispose() {
    if (_isListening) {
      NativeBridgeService.stopVoiceRecognition();
    }
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _startListen({required bool isVietSpeaker}) async {
    if (_isListening) {
      await NativeBridgeService.stopVoiceRecognition();
      if (mounted) setState(() => _isListening = false);
      return;
    }

    await TaiSpeechService.stop();
    setState(() {
      _isListening = true;
      _listeningViet = isVietSpeaker;
      _statusMsg = isVietSpeaker
          ? 'Đang nghe Tiếng Việt... Hãy nói rõ ràng'
          : 'Đang nghe Tiếng Thái... Hãy nói chậm, rõ từng tiếng';
    });

    final res = await NativeBridgeService.startVoiceRecognition(locale: 'vi-VN');
    if (!mounted) return;

    setState(() {
      _isListening = false;
      _statusMsg = null;
    });

    final status = (res['status'] ?? '').toString();
    if (status == 'cancelled') return;
    if (status != 'ok') {
      final err = (res['message'] ?? 'Không nghe rõ giọng nói, vui lòng thử lại').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), duration: const Duration(seconds: 3)),
      );
      return;
    }

    final text = (res['text'] ?? '').toString().trim();
    final rawCands = res['candidates'];
    final candidates = <String>[];
    if (rawCands is List) {
      for (final c in rawCands) {
        final s = c.toString().trim();
        if (s.isNotEmpty) candidates.add(s);
      }
    }
    if (candidates.isEmpty && text.isNotEmpty) {
      candidates.add(text);
    }
    if (candidates.isEmpty) return;

    if (isVietSpeaker) {
      await _processVietnameseSpeech(text);
    } else {
      await _processTaiSpeech(candidates);
    }
  }

  Future<void> _processVietnameseSpeech(String vietText) async {
    final res = TaiTransliterator.translateVietnameseToTaiOffline(vietText);
    final turn = _VoiceTurn(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      isVietSpeaker: true,
      rawHeard: vietText,
      taiScript: res.taiScript,
      taiRoman: res.transliteration,
      vietText: vietText,
      time: DateTime.now(),
    );
    setState(() => _turns.add(turn));
    _scrollToBottom();

    if (_autoSpeak && turn.taiRoman.isNotEmpty) {
      await TaiSpeechService.speakTaiReading(turn.taiRoman, slow: true);
    }
  }

  Future<void> _processTaiSpeech(List<String> candidates) async {
    final matched = TaiSonLaDictionary.matchSpokenTaiPhrase(candidates);
    final heard = candidates.first;
    final taiRoman = (matched['roman'] ?? heard).toString();
    final taiScript = (matched['tai'] ?? '').toString().isNotEmpty
        ? matched['tai']!
        : TaiTransliterator.romanToTai(taiRoman);
    final viet = (matched['viet'] ?? '').toString().isNotEmpty
        ? matched['viet']!
        : TaiTransliterator.translateOffline(taiRoman).vietnamese;

    final turn = _VoiceTurn(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      isVietSpeaker: false,
      rawHeard: heard,
      taiScript: taiScript,
      taiRoman: taiRoman,
      vietText: viet.isEmpty ? 'Chưa khớp nghĩa rõ ràng — bấm "Sửa âm" để chỉnh' : viet,
      time: DateTime.now(),
    );
    setState(() => _turns.add(turn));
    _scrollToBottom();

    if (_autoSpeak && viet.isNotEmpty) {
      await TaiSpeechService.speakVietnamese(viet);
    }
  }

  Future<void> _editHeardTurn(int index) async {
    final t = _turns[index];
    final ctrl = TextEditingController(text: t.isVietSpeaker ? t.vietText : t.taiRoman);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          t.isVietSpeaker ? 'Sửa câu Tiếng Việt' : 'Sửa âm Tiếng Thái nghe được',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: t.isVietSpeaker ? 'Nhập câu tiếng Việt...' : 'VD: kin khảu, bản mương, áp nặm...',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Dịch lại'),
          ),
        ],
      ),
    );
    if (updated == null || updated.isEmpty || !mounted) return;

    if (t.isVietSpeaker) {
      final res = TaiTransliterator.translateVietnameseToTaiOffline(updated);
      setState(() {
        _turns[index] = _VoiceTurn(
          id: t.id,
          isVietSpeaker: true,
          rawHeard: updated,
          taiScript: res.taiScript,
          taiRoman: res.transliteration,
          vietText: updated,
          time: t.time,
        );
      });
      if (_autoSpeak && res.transliteration.isNotEmpty) {
        await TaiSpeechService.speakTaiReading(res.transliteration, slow: true);
      }
    } else {
      final matched = TaiSonLaDictionary.matchSpokenTaiPhrase([updated]);
      final taiRoman = (matched['roman'] ?? updated).toString();
      final taiScript = (matched['tai'] ?? '').toString().isNotEmpty
          ? matched['tai']!
          : TaiTransliterator.romanToTai(taiRoman);
      final viet = (matched['viet'] ?? '').toString().isNotEmpty
          ? matched['viet']!
          : TaiTransliterator.translateOffline(taiRoman).vietnamese;
      setState(() {
        _turns[index] = _VoiceTurn(
          id: t.id,
          isVietSpeaker: false,
          rawHeard: updated,
          taiScript: taiScript,
          taiRoman: taiRoman,
          vietText: viet.isEmpty ? 'Chưa khớp nghĩa rõ ràng' : viet,
          time: t.time,
        );
      });
      if (_autoSpeak && viet.isNotEmpty) {
        await TaiSpeechService.speakVietnamese(viet);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Thoại 2 chiều (Việt ⇄ Thái)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text('Hội thoại trực tiếp • Kho 13.247 mục từ', style: TextStyle(fontSize: 11, color: Color(0xFFD8E4F0))),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _autoSpeak ? 'Đang bật tự động đọc to' : 'Đang tắt tự động đọc to',
            icon: Icon(_autoSpeak ? Icons.volume_up_rounded : Icons.volume_off_rounded),
            onPressed: () => setState(() => _autoSpeak = !_autoSpeak),
          ),
          if (_turns.isNotEmpty)
            IconButton(
              tooltip: 'Xóa hội thoại',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => setState(() => _turns.clear()),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_statusMsg != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: _listeningViet ? const Color(0xFFE3F2FD) : const Color(0xFFFFF3E0),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: _listeningViet ? AppTheme.primaryIndigo : const Color(0xFFE65100),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _statusMsg!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _listeningViet ? AppTheme.primaryIndigo : const Color(0xFFBF360C),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await NativeBridgeService.stopVoiceRecognition();
                      if (mounted) setState(() { _isListening = false; _statusMsg = null; });
                    },
                    child: const Text('Dừng'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _turns.isEmpty ? _buildEmptyGuide() : _buildConversationList(),
          ),
          _buildBottomMicDock(),
        ],
      ),
    );
  }

  Widget _buildEmptyGuide() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFFF4F7FB),
          child: const Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hướng dẫn hội thoại 2 chiều',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                ),
                SizedBox(height: 8),
                Text(
                  '• Bấm nút "Nói Tiếng Việt" bên trái để nói câu tiếng Việt → ứng dụng tự dịch sang Chữ Thái Sơn La (QĐ 1428) và đọc to cách đọc tiếng Thái.\n'
                  '• Bấm nút "Nói Tiếng Thái" bên phải để nói từ/cụm tiếng Thái rõ từng tiếng → ứng dụng so khớp ngữ âm trên 13.247 mục từ và đọc to nghĩa tiếng Việt.\n'
                  '• Bạn có thể bấm biểu tượng bút (Sửa) trên từng tin nhắn nếu máy nghe nhầm 1–2 âm.',
                  style: TextStyle(fontSize: 13, height: 1.45, color: Color(0xFF2D3748)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Thử nhanh mẫu câu giao tiếp:',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _quickVietSamples
              .map(
                (s) => ActionChip(
                  avatar: const Icon(Icons.record_voice_over_rounded, size: 16, color: AppTheme.primaryIndigo),
                  label: Text(s, style: const TextStyle(fontSize: 13)),
                  onPressed: () => _processVietnameseSpeech(s),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _buildConversationList() {
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      itemCount: _turns.length,
      itemBuilder: (context, index) {
        final t = _turns[index];
        final isViet = t.isVietSpeaker;
        return Align(
          alignment: isViet ? Alignment.centerLeft : Alignment.centerRight,
          child: Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.88),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isViet ? const Color(0xFFEFF6FF) : const Color(0xFFFFF8EB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isViet ? const Color(0xFFBFDBFE) : const Color(0xFFFDE68A),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isViet ? Icons.translate_rounded : Icons.spatial_audio_off_rounded,
                      size: 15,
                      color: isViet ? AppTheme.primaryIndigo : const Color(0xFFB45309),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isViet ? 'Tiếng Việt → Chữ Thái' : 'Tiếng Thái → Tiếng Việt',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isViet ? AppTheme.primaryIndigo : const Color(0xFFB45309),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => _editHeardTurn(index),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 14, color: AppTheme.textMuted),
                            SizedBox(width: 3),
                            Text('Sửa', style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (isViet) ...[
                  Text(t.vietText, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  if (t.taiScript.isNotEmpty)
                    Text(
                      t.taiScript,
                      style: TextStyle(
                        fontFamily: widget.settings.taiFontFamily,
                        fontSize: 24,
                        color: AppTheme.primaryIndigo,
                        height: 1.35,
                      ),
                    ),
                  Text(
                    'Cách đọc: ${t.taiRoman}',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFF1E3A5F)),
                  ),
                ] else ...[
                  Text(
                    'Âm nghe được: "${t.rawHeard}"',
                    style: const TextStyle(fontSize: 12, color: AppTheme.textMuted, fontStyle: FontStyle.italic),
                  ),
                  const SizedBox(height: 4),
                  if (t.taiScript.isNotEmpty)
                    Text(
                      t.taiScript,
                      style: TextStyle(
                        fontFamily: widget.settings.taiFontFamily,
                        fontSize: 24,
                        color: const Color(0xFF92400E),
                        height: 1.35,
                      ),
                    ),
                  Text(
                    'Tiếng Thái: ${t.taiRoman}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF78350F)),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Nghĩa Việt: ${t.vietText}',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF134E2E)),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        if (isViet) {
                          TaiSpeechService.speakTaiReading(t.taiRoman, slow: true);
                        } else {
                          TaiSpeechService.speakVietnamese(t.vietText);
                        }
                      },
                      icon: const Icon(Icons.volume_up_rounded, size: 16),
                      label: Text(isViet ? 'Đọc tiếng Thái' : 'Đọc tiếng Việt', style: const TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        final copyStr = '${t.taiScript}\n(${t.taiRoman})\n${t.vietText}';
                        Clipboard.setData(ClipboardData(text: copyStr));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã sao chép hội thoại'), duration: Duration(seconds: 2)),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('Chép', style: TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomMicDock() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _startListen(isVietSpeaker: true),
                icon: Icon(
                  _isListening && _listeningViet ? Icons.stop_circle_rounded : Icons.mic_rounded,
                  size: 22,
                ),
                label: Text(
                  _isListening && _listeningViet ? 'Đang nghe Việt...' : 'Nói Tiếng Việt',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isListening && _listeningViet ? Colors.red.shade600 : AppTheme.primaryIndigo,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _startListen(isVietSpeaker: false),
                icon: Icon(
                  _isListening && !_listeningViet ? Icons.stop_circle_rounded : Icons.mic_rounded,
                  size: 22,
                ),
                label: Text(
                  _isListening && !_listeningViet ? 'Đang nghe Thái...' : 'Nói Tiếng Thái',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isListening && !_listeningViet ? Colors.red.shade600 : const Color(0xFFB45309),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
