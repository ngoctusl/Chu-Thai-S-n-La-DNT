import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_models.dart';
import '../services/tai_calendar.dart';
import '../services/tai_font_converter.dart';
import '../services/tai_speech_service.dart';
import '../services/tai_transliterator.dart';
import '../theme/app_theme.dart';

/// Hub tiện ích v2.0.00 gồm 3 phân hệ:
/// 1. Giáo trình 67 bài (Q1 28 bài + Q2 39 bài, Flashcard & Trắc nghiệm)
/// 2. Lịch Thái Sơn La cổ truyền (Dương <-> Âm <-> Lịch Thái 60 ngày, 12 giờ)
/// 3. Chuyển đổi Font chữ Thái cũ ("Thai VietNam chuan") <-> Unicode chữ Thái Sơn La
class ToolsV2Screen extends StatelessWidget {
  final AppSettings settings;
  final ValueChanged<String>? onSendToTranslator;

  const ToolsV2Screen({
    super.key,
    required this.settings,
    this.onSendToTranslator,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Học tập & Tiện ích Thái Sơn La')),
      body: DefaultTabController(
        length: 3,
        child: Column(
          children: [
            Container(
              color: Colors.white,
              child: const TabBar(
                labelColor: AppTheme.primaryIndigo,
                indicatorColor: AppTheme.primaryIndigo,
                tabs: [
                  Tab(text: '67 Bài học'),
                  Tab(text: 'Lịch Thái'),
                  Tab(text: 'Đổi Font cũ'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  CurriculumTabView(settings: settings, onSendToTranslator: onSendToTranslator),
                  TaiCalendarTabView(settings: settings),
                  FontConverterTabView(settings: settings, onSendToTranslator: onSendToTranslator),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 1. GIÁO TRÌNH 67 BÀI (Q1 28 BÀI + Q2 39 BÀI) + FLASHCARD & TRẮC NGHIỆM
// =============================================================================
class CurriculumTabView extends StatefulWidget {
  final AppSettings settings;
  final ValueChanged<String>? onSendToTranslator;

  const CurriculumTabView({
    super.key,
    required this.settings,
    this.onSendToTranslator,
  });

  @override
  State<CurriculumTabView> createState() => _CurriculumTabViewState();
}

class _CurriculumTabViewState extends State<CurriculumTabView> {
  List<Map<String, dynamic>> _lessons = [];
  bool _loading = true;
  int _bookFilter = 0; // 0 = Tất cả, 1 = Q1, 2 = Q2
  Set<String> _doneIds = <String>{};
  Map<String, int> _bestScores = <String, int>{};
  static const String _kDoneKey = 'tai_v2_done_lessons';
  static const String _kScoreKey = 'tai_v2_best_scores';

  @override
  void initState() {
    super.initState();
    _loadCurriculum();
  }

  Future<void> _loadProgress() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final done = prefs.getStringList(_kDoneKey) ?? const [];
      final rawScores = prefs.getString(_kScoreKey);
      final scores = <String, int>{};
      if (rawScores != null && rawScores.isNotEmpty) {
        final m = jsonDecode(rawScores) as Map<String, dynamic>;
        m.forEach((k, v) {
          if (v is num) scores[k] = v.toInt();
        });
      }
      if (mounted) {
        setState(() {
          _doneIds = done.toSet();
          _bestScores = scores;
        });
      }
    } catch (_) {}
  }

  Future<void> _markLessonDone(String id, {int? quizScore}) async {
    final nextDone = Set<String>.from(_doneIds)..add(id);
    final nextScores = Map<String, int>.from(_bestScores);
    if (quizScore != null && quizScore > (nextScores[id] ?? -1)) {
      nextScores[id] = quizScore;
    }
    setState(() {
      _doneIds = nextDone;
      _bestScores = nextScores;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kDoneKey, nextDone.toList());
      await prefs.setString(_kScoreKey, jsonEncode(nextScores));
    } catch (_) {}
  }

  Future<void> _loadCurriculum() async {
    _loadProgress();
    try {
      final raw = await rootBundle.loadString('assets/data/thai_curriculum.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final list = (decoded['lessons'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (mounted) {
        setState(() {
          _lessons = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _filtered {
    if (_bookFilter == 0) return _lessons;
    return _lessons.where((l) => l['book'] == _bookFilter).toList();
  }

  void _openLessonDetail(Map<String, dynamic> lesson) {
    final vocab = (lesson['vocab'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final dialogue = (lesson['dialogue'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.94,
          minChildSize: 0.45,
          builder: (_, ctrl) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Quyển ${lesson['book']} • Bài ${lesson['num']} (${lesson['topic']})',
                    style: const TextStyle(fontSize: 12, color: AppTheme.textMuted, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (lesson['title'] ?? '').toString(),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppTheme.textDark),
                  ),
                  if ((lesson['tai_title'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      lesson['tai_title'].toString(),
                      style: TextStyle(
                        fontFamily: widget.settings.taiFontFamily,
                        fontSize: 20,
                        color: AppTheme.primaryIndigo,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    (lesson['focus'] ?? '').toString(),
                    style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
                  ),
                  if (vocab.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              _openFlashcardDialog(lesson, vocab);
                            },
                            icon: const Icon(Icons.style_outlined, size: 18),
                            label: const Text('Flashcard'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: vocab.length >= 2
                                ? () {
                                    Navigator.of(ctx).pop();
                                    _openQuizDialog(lesson, vocab);
                                  }
                                : null,
                            icon: const Icon(Icons.quiz_outlined, size: 18),
                            label: const Text('Trắc nghiệm'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (dialogue.isNotEmpty) ...[
                    const Text(
                      'Hội thoại mẫu (Quyển 2)',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: double.maxFinite,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.blueGrey.shade100),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: dialogue.take(4).map((line) {
                          final spk = (line['spk_r'] ?? '').toString();
                          final lt = (line['t'] ?? '').toString();
                          final lr = (line['r'] ?? '').toString();
                          return InkWell(
                            onTap: () => TaiSpeechService.speakTaiReading(lr),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$spk: $lt',
                                    style: TextStyle(
                                      fontFamily: widget.settings.taiFontFamily,
                                      fontSize: 17,
                                      color: AppTheme.primaryIndigo,
                                    ),
                                  ),
                                  Text(
                                    lr,
                                    style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text(
                    'Từ vựng trọng tâm (${vocab.length} mục)',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: vocab.isEmpty
                        ? const Center(child: Text('Bài ôn tập tổng hợp theo các chủ đề đã học.'))
                        : ListView.separated(
                            controller: ctrl,
                            itemCount: vocab.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final item = vocab[i];
                              final tai = (item['t'] ?? '').toString();
                              final rom = (item['r'] ?? '').toString();
                              final vi = (item['v'] ?? '').toString();
                              return ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                title: Row(
                                  children: [
                                    Text(
                                      tai,
                                      style: TextStyle(
                                        fontFamily: widget.settings.taiFontFamily,
                                        fontSize: 22,
                                        color: AppTheme.primaryIndigo,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        rom,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          color: AppTheme.textDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: Text(vi, style: const TextStyle(fontSize: 13)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Đánh vần chữ Thái Sơn La',
                                      icon: const Icon(Icons.spellcheck_rounded, size: 18),
                                      onPressed: () {
                                        final spell = TaiTransliterator.spellOutText(tai);
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(spell.isEmpty ? '$rom ($vi)' : spell),
                                            duration: const Duration(seconds: 4),
                                          ),
                                        );
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.volume_up_outlined, size: 19),
                                      onPressed: () => TaiSpeechService.speakTaiReading(rom),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.copy_rounded, size: 18),
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: tai));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('Đã sao chép: $tai ($rom)')),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openFlashcardDialog(Map<String, dynamic> lesson, List<Map<String, dynamic>> vocab) {
    int idx = 0;
    bool flipped = false;
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            final item = vocab[idx];
            return AlertDialog(
              title: Text(
                'Flashcard • Bài ${lesson['num']} (${idx + 1}/${vocab.length})',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              content: GestureDetector(
                onTap: () => setLocal(() => flipped = !flipped),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: double.maxFinite,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
                  decoration: BoxDecoration(
                    color: flipped ? const Color(0xFFEFF6FF) : const Color(0xFFFDF8EE),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: flipped ? AppTheme.primaryIndigo : AppTheme.accentGold,
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!flipped) ...[
                        Text(
                          (item['t'] ?? '').toString(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: widget.settings.taiFontFamily,
                            fontSize: 32,
                            height: 1.55,
                            color: AppTheme.primaryIndigo,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Chạm thẻ để xem phiên âm & nghĩa',
                          style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                        ),
                      ] else ...[
                        Text(
                          (item['r'] ?? '').toString(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryIndigo,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          (item['v'] ?? '').toString(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 17, color: AppTheme.textDark),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: idx > 0
                      ? () => setLocal(() {
                            idx--;
                            flipped = false;
                          })
                      : null,
                  child: const Text('Trước'),
                ),
                TextButton(
                  onPressed: () => TaiSpeechService.speakTaiReading((item['r'] ?? '').toString()),
                  child: const Text('Đọc'),
                ),
                FilledButton(
                  onPressed: idx < vocab.length - 1
                      ? () => setLocal(() {
                            idx++;
                            flipped = false;
                          })
                      : () => Navigator.of(ctx).pop(),
                  child: Text(idx < vocab.length - 1 ? 'Tiếp' : 'Xong'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _openQuizDialog(Map<String, dynamic> lesson, List<Map<String, dynamic>> vocab) {
    final pool = vocab.length >= 4
        ? vocab
        : [
            ...vocab,
            ..._lessons
                .expand((l) => (l['vocab'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>())
                .take(8),
          ];
    final rng = math.Random();
    final questions = vocab.take(6).map((target) {
      final correct = (target['v'] ?? '').toString();
      final opts = <String>{correct};
      int guard = 0;
      while (opts.length < 4 && guard < 40) {
        guard++;
        final pick = (pool[rng.nextInt(pool.length)]['v'] ?? '').toString();
        if (pick.isNotEmpty) opts.add(pick);
      }
      final list = opts.toList()..shuffle(rng);
      return {'item': target, 'options': list, 'correct': correct};
    }).toList();

    int qIdx = 0;
    int score = 0;
    String? picked;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            final done = qIdx >= questions.length;
            if (done) {
              final lid = (lesson['id'] ?? '').toString();
              if (lid.isNotEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _markLessonDone(lid, quizScore: score));
              }
              return AlertDialog(
                title: const Text('Kết quả trắc nghiệm'),
                content: Text(
                  'Bạn trả lời đúng $score / ${questions.length} câu ở Bài ${lesson['num']}!',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Đóng'),
                  ),
                ],
              );
            }
            final q = questions[qIdx];
            final item = q['item'] as Map<String, dynamic>;
            final opts = q['options'] as List<String>;
            final correct = q['correct'] as String;
            return AlertDialog(
              title: Text(
                'Câu ${qIdx + 1}/${questions.length} • Bài ${lesson['num']}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    (item['t'] ?? '').toString(),
                    style: TextStyle(
                      fontFamily: widget.settings.taiFontFamily,
                      fontSize: 30,
                      height: 1.55,
                      color: AppTheme.primaryIndigo,
                    ),
                  ),
                  Text(
                    '(${item['r']})',
                    style: const TextStyle(fontSize: 13.5, color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 12),
                  ...opts.map((opt) {
                    Color? bg;
                    if (picked != null) {
                      if (opt == correct) {
                        bg = Colors.green.shade100;
                      } else if (opt == picked) {
                        bg = Colors.red.shade100;
                      }
                    }
                    return Container(
                      width: double.maxFinite,
                      margin: const EdgeInsets.only(bottom: 6),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: bg,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        onPressed: picked != null
                            ? null
                            : () => setLocal(() {
                                  picked = opt;
                                  if (opt == correct) score++;
                                }),
                        child: Text(opt, style: const TextStyle(fontSize: 13.5, color: AppTheme.textDark)),
                      ),
                    );
                  }),
                ],
              ),
              actions: [
                FilledButton(
                  onPressed: picked == null
                      ? null
                      : () => setLocal(() {
                            qIdx++;
                            picked = null;
                          }),
                  child: Text(qIdx + 1 < questions.length ? 'Câu tiếp' : 'Xem điểm'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final items = _filtered;
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              ChoiceChip(
                label: Text('Tất cả (${_lessons.length} bài)'),
                selected: _bookFilter == 0,
                onSelected: (_) => setState(() => _bookFilter = 0),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Quyển 1 (28 bài)'),
                selected: _bookFilter == 1,
                onSelected: (_) => setState(() => _bookFilter = 1),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Quyển 2 (39 bài)'),
                selected: _bookFilter == 2,
                onSelected: (_) => setState(() => _bookFilter = 2),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          child: Row(
            children: [
              const Icon(Icons.check_circle_outline_rounded, size: 15, color: AppTheme.primaryIndigo),
              const SizedBox(width: 6),
              Text(
                'Tiến độ: ${_doneIds.length}/${_lessons.length} bài đã hoàn thành',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryIndigo),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final l = items[i];
              final vocab = (l['vocab'] as List<dynamic>? ?? []);
              final book = l['book'];
              final lid = (l['id'] ?? '').toString();
              final isDone = _doneIds.contains(lid);
              final best = _bestScores[lid];
              final taiTitle = (l['tai_title'] ?? '').toString();
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => _openLessonDetail(l),
                  leading: CircleAvatar(
                    backgroundColor: book == 1 ? const Color(0xFFE0ECFF) : const Color(0xFFFEF3C7),
                    foregroundColor: book == 1 ? AppTheme.primaryIndigo : const Color(0xFF92400E),
                    child: Text('B${l['num']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                  title: Text(
                    (l['title'] ?? '').toString(),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (taiTitle.isNotEmpty)
                        Text(
                          taiTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: widget.settings.taiFontFamily,
                            fontSize: 15,
                            color: AppTheme.primaryIndigo,
                          ),
                        ),
                      Text(
                        'Q$book • ${l['topic']} • ${vocab.length} thẻ từ${best != null ? ' • Điểm cao nhất: $best' : ''}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                  trailing: Icon(
                    isDone ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
                    color: isDone ? Colors.green.shade600 : null,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// 2. LỊCH THÁI CỔ TRUYỀN SƠN LA (100% OFFLINE)
// =============================================================================
class TaiCalendarTabView extends StatefulWidget {
  final AppSettings settings;

  const TaiCalendarTabView({super.key, required this.settings});

  @override
  State<TaiCalendarTabView> createState() => _TaiCalendarTabViewState();
}

class _TaiCalendarTabViewState extends State<TaiCalendarTabView> {
  DateTime _selected = DateTime.now();
  DateTime _now = DateTime.now();
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  void _shiftDays(int delta) {
    setState(() => _selected = _selected.add(Duration(days: delta)));
  }

  void _openReverseTaiDialog() {
    int yr = _selected.year;
    int tMonth = TaiCalendarService.convert(_selected).taiMonthNumber;
    int lDay = TaiCalendarService.convert(_selected).lunarDay;
    bool isLeap = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final found = TaiCalendarService.findSolarFromTaiDate(yr, tMonth, lDay, isLeapMonth: isLeap);
          final foundStr = found != null
              ? '${found.day.toString().padLeft(2, '0')}/${found.month.toString().padLeft(2, '0')}/${found.year}'
              : 'Không có ngày $lDay trong tháng này';
          return AlertDialog(
            title: const Text('Đổi Lịch Thái → Dương lịch', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  value: tMonth,
                  decoration: const InputDecoration(labelText: 'Tháng Thái (1–12)', border: OutlineInputBorder()),
                  items: List.generate(12, (i) => DropdownMenuItem(
                    value: i + 1,
                    child: Text('Tháng ${i + 1}: ${TaiCalendarService.taiMonths[i][0]}', overflow: TextOverflow.ellipsis),
                  )),
                  onChanged: (v) { if (v != null) setLocal(() => tMonth = v); },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: lDay,
                        decoration: const InputDecoration(labelText: 'Ngày (1–30)', border: OutlineInputBorder()),
                        items: List.generate(30, (i) => DropdownMenuItem(value: i + 1, child: Text('Ngày ${i + 1}'))),
                        onChanged: (v) { if (v != null) setLocal(() => lDay = v); },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: yr,
                        decoration: const InputDecoration(labelText: 'Năm Âm', border: OutlineInputBorder()),
                        items: List.generate(11, (i) => _selected.year - 5 + i)
                            .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
                            .toList(),
                        onChanged: (v) { if (v != null) setLocal(() => yr = v); },
                      ),
                    ),
                  ],
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tháng nhuận (nếu có)', style: TextStyle(fontSize: 13)),
                  value: isLeap,
                  onChanged: (v) => setLocal(() => isLeap = v ?? false),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.maxFinite,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Dương lịch: $foundStr',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.primaryIndigo),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Đóng')),
              FilledButton(
                onPressed: found == null
                    ? null
                    : () {
                        setState(() => _selected = found);
                        Navigator.of(ctx).pop();
                      },
                child: const Text('Xem ngày này'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selected,
      firstDate: DateTime(1920),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _selected = picked);
  }

  @override
  Widget build(BuildContext context) {
    final info = TaiCalendarService.convert(_selected);
    final clock = TaiCalendarService.readCurrentTime(_now);
    final curSlot = clock.hourSlot;
    final dStr = '${_selected.day.toString().padLeft(2, '0')}/${_selected.month.toString().padLeft(2, '0')}/${_selected.year}';
    final lStr = '${info.lunarDay}/${info.lunarMonth}${info.isLeapMonth ? ' nhuận' : ''}/${info.lunarYear}';

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          color: const Color(0xFFF8FAFC),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: AppTheme.primaryIndigo.withValues(alpha: 0.16)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.schedule_rounded, color: AppTheme.primaryIndigo, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      clock.digitalClock,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        color: AppTheme.primaryIndigo,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Giờ ${curSlot.chiTai} (${curSlot.chiVi})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  clock.taiScript,
                  style: TextStyle(
                    fontFamily: widget.settings.taiFontFamily,
                    fontSize: widget.settings.taiFontSize,
                    height: 1.55,
                    color: AppTheme.textDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${clock.taiRoman} •  ${clock.vietText}',
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: () => TaiSpeechService.speakTaiReading(clock.ttsReading, slow: false),
                      icon: const Icon(Icons.volume_up_rounded, size: 18),
                      label: const Text('Đọc giờ hiện tại'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: '${clock.taiScript} (${clock.taiRoman})'));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã sao chép giờ hiện tại bằng chữ Thái')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          color: AppTheme.primaryIndigo,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
                      onPressed: () => _shiftDays(-1),
                    ),
                    InkWell(
                      onTap: _pickDate,
                      child: Column(
                        children: [
                          Text(
                            'Dương lịch: $dStr',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Âm lịch: $lStr (${info.yearCanVi} ${info.yearChiVi})',
                            style: const TextStyle(color: Color(0xFFFFE08A), fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right_rounded, color: Colors.white),
                      onPressed: () => _shiftDays(1),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  info.dayCanChiTaiScript,
                  style: TextStyle(
                    fontFamily: widget.settings.taiFontFamily,
                    fontSize: 36,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${info.dayChiSymbol} Ngày ${info.dayCanTai} ${info.dayChiTai} (${info.dayCanVi} ${info.dayChiVi})',
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '${info.taiMonthScript} •  ${info.taiMonthName}',
                  style: TextStyle(
                    fontFamily: widget.settings.taiFontFamily,
                    fontSize: 16,
                    color: const Color(0xFFD8E4F0),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    Chip(
                      label: Text('Ngày ${info.cycleDay60}/60 Can Chi'),
                      backgroundColor: const Color(0xFFEAF0FA),
                      labelStyle: const TextStyle(color: AppTheme.primaryIndigo, fontSize: 12, fontWeight: FontWeight.w600),
                      side: BorderSide.none,
                    ),
                    ActionChip(
                      label: const Text('Hôm nay'),
                      onPressed: () => setState(() => _selected = DateTime.now()),
                    ),
                    ActionChip(
                      label: const Text('Thái → Dương'),
                      onPressed: _openReverseTaiDialog,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Quy ước 12 giờ Thái Sơn La trong ngày',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        ...TaiCalendarService.taiHours.map((slot) {
          final isNow = slot.range == curSlot.range;
          return Card(
            color: isNow ? const Color(0xFFFEF3C7) : Colors.white,
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              leading: Icon(
                isNow ? Icons.access_time_filled_rounded : Icons.access_time_rounded,
                color: isNow ? const Color(0xFFB45309) : AppTheme.primaryIndigo,
              ),
              title: Text(
                '${slot.range} •  Giờ ${slot.chiTai} (${slot.chiVi})',
                style: TextStyle(fontWeight: isNow ? FontWeight.w800 : FontWeight.w600, fontSize: 13.5),
              ),
              subtitle: Text(slot.meaning, style: const TextStyle(fontSize: 12)),
              trailing: isNow
                  ? const Text('Hiện tại', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFB45309)))
                  : null,
            ),
          );
        }),
      ],
    );
  }
}

// =============================================================================
// 3. CHUYỂN ĐỔI FONT THÁI CŨ ("Thai VietNam chuan") <-> UNICODE chữ Thái Sơn La
// =============================================================================
class FontConverterTabView extends StatefulWidget {
  final AppSettings settings;
  final ValueChanged<String>? onSendToTranslator;

  const FontConverterTabView({
    super.key,
    required this.settings,
    this.onSendToTranslator,
  });

  @override
  State<FontConverterTabView> createState() => _FontConverterTabViewState();
}

class _FontConverterTabViewState extends State<FontConverterTabView> {
  final TextEditingController _inCtrl = TextEditingController();
  bool _toUnicode = true; // true = Legacy -> Unicode, false = Unicode -> Legacy
  String _variant = 'chuan';
  String _output = '';

  @override
  void dispose() {
    _inCtrl.dispose();
    super.dispose();
  }

  void _convert() {
    final txt = _inCtrl.text;
    setState(() {
      _output = _toUnicode
          ? TaiFontConverter.legacyToUnicode(txt, variant: _variant)
          : TaiFontConverter.unicodeToLegacy(txt);
    });
  }

  @override
  Widget build(BuildContext context) {
    final samples = _toUnicode
        ? ['US& x}G', 'b*aN Yd', 'boc Ux', 'q HIN', 'Eoa f>']
        : ['ꪋꪳ꪿ ꪎꪰꪉ', 'ꪚ꫁ꪱꪙ ꪻꪒ', 'ꪚꪮꪀ ꪎꪳ', 'ꪶꪁꪙ ꪼꪕ'];
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFBFDBFE)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: AppTheme.primaryIndigo, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Công cụ kỹ thuật: Chỉ dùng khi bạn copy chữ Thái bị lỗi ký tự lạ từ file Word/PDF cũ gõ bằng font "Thai VietNam chuan" (vd: US& x}G → ꪹꪣꪉ ꪼꪕ). Không dùng để gõ tiếng Việt thường — để dịch tiếng Việt sang chữ Thái hãy dùng tab Gõ & Dịch.',
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.textDark),
                ),
              ),
            ],
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Font cũ → Unicode')),
                    ButtonSegment(value: false, label: Text('Unicode → Font cũ')),
                  ],
                  selected: {_toUnicode},
                  onSelectionChanged: (s) {
                    setState(() {
                      _toUnicode = s.first;
                      _convert();
                    });
                  },
                ),
                if (_toUnicode) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _variant,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Biến thể font nguồn',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'chuan', child: Text('Thai VietNam chuan (Lò Mai Cương)')),
                      DropdownMenuItem(value: 'co', child: Text('Thai VietNam co (Biến thể cổ)')),
                      DropdownMenuItem(value: 'tayviet', child: Text('TayViet chuan')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _variant = v);
                        _convert();
                      }
                    },
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _inCtrl,
                  minLines: 3,
                  maxLines: 6,
                  onChanged: (_) => _convert(),
                  style: TextStyle(
                    fontFamily: _toUnicode ? null : widget.settings.taiFontFamily,
                    fontSize: _toUnicode ? 15 : 22,
                  ),
                  decoration: InputDecoration(
                    labelText: _toUnicode
                        ? 'Dán văn bản font "Thai VietNam chuan" (vd: US& x}G)'
                        : 'Nhập chữ Thái Unicode chữ Thái Sơn La',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: samples
                      .map(
                        (s) => ActionChip(
                          label: Text(
                            s,
                            style: TextStyle(
                              fontFamily: _toUnicode ? null : widget.settings.taiFontFamily,
                              fontSize: _toUnicode ? 12 : 16,
                            ),
                          ),
                          onPressed: () {
                            _inCtrl.text = s;
                            _convert();
                          },
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          color: const Color(0xFFF8FAFC),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Kết quả chuyển đổi:',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  _output.isEmpty ? 'Chưa có nội dung' : _output,
                  style: TextStyle(
                    fontFamily: _toUnicode ? widget.settings.taiFontFamily : null,
                    fontSize: _toUnicode ? 28 : 16,
                    color: _output.isEmpty ? AppTheme.textMuted : AppTheme.primaryIndigo,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _output.isEmpty
                          ? null
                          : () {
                              Clipboard.setData(ClipboardData(text: _output));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Đã sao chép kết quả chuyển đổi')),
                              );
                            },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Sao chép'),
                    ),
                    const SizedBox(width: 8),
                    if (_toUnicode && widget.onSendToTranslator != null)
                      FilledButton.icon(
                        onPressed: _output.isEmpty
                            ? null
                            : () {
                                Navigator.of(context).maybePop();
                                widget.onSendToTranslator!(_output);
                              },
                        icon: const Icon(Icons.translate_rounded, size: 18),
                        label: const Text('Gửi sang Dịch'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
