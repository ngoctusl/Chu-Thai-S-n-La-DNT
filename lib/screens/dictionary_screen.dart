import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/tai_sonla_dictionary.dart';
import '../models/app_models.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../services/tai_speech_service.dart';
import '../services/tai_transliterator.dart';
import '../theme/app_theme.dart';
import '../widgets/tai_image_card_exporter.dart';

class DictionaryScreen extends StatefulWidget {
  final AppSettings settings;
  final List<CustomDictItem> customEntries;
  final ValueChanged<CustomDictItem> onAddCustomEntry;
  final ValueChanged<String> onDeleteCustomEntry;
  final ValueChanged<String> onSendToTranslator;

  const DictionaryScreen({
    super.key,
    required this.settings,
    required this.customEntries,
    required this.onAddCustomEntry,
    required this.onDeleteCustomEntry,
    required this.onSendToTranslator,
  });

  @override
  State<DictionaryScreen> createState() => _DictionaryScreenState();
}

class _DictionaryScreenState extends State<DictionaryScreen> {
  static const List<String> _letters = [
    'Tất cả', 'A', 'B', 'C', 'D', 'Đ', 'E', 'F', 'H', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'S', 'T', 'U', 'V', 'X',
  ];
  static const String _kFavCategory = '★ Yêu thích';

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _letterBarCtrl = ScrollController();
  final ScrollController _listCtrl = ScrollController();
  String _query = '';
  String _selectedCategory = 'Tất cả';
  String _selectedLetter = 'Tất cả';
  String _selectedDialect = 'ALL'; // ALL, SL, MS
  Set<String> _favoriteKeys = <String>{};
  Map<String, Map<String, String>> _dictOverrides = <String, Map<String, String>>{};
  bool _isListeningVoice = false;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
    final loaded = await StorageService.loadFavoriteKeys();
    final overrides = await StorageService.loadDictOverrides();
    if (mounted) {
      setState(() {
        _favoriteKeys = loaded;
        _dictOverrides = overrides;
      });
    }
  }

  String _overrideKey(String origTai, String origRoman) =>
      '${origTai.trim()}|${origRoman.toLowerCase().trim()}';

  Future<void> _showEditEntryDialog({
    required String origKey,
    required String tai,
    required String roman,
    required String viet,
  }) async {
    final romanCtrl = TextEditingController(text: roman);
    final taiCtrl = TextEditingController(text: tai);
    final vietCtrl = TextEditingController(text: viet);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sửa & Chuẩn hóa mục từ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: romanCtrl,
                decoration: const InputDecoration(labelText: 'Phiên âm chuẩn Sơn La *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: taiCtrl,
                style: TextStyle(fontFamily: widget.settings.taiFontFamily, fontSize: 22),
                decoration: InputDecoration(
                  labelText: 'Chữ Thái Sơn La *',
                  suffixIcon: IconButton(
                    tooltip: 'Tự sinh chữ Thái từ phiên âm',
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 19),
                    onPressed: () {
                      final r = romanCtrl.text.trim();
                      if (r.isNotEmpty) {
                        taiCtrl.text = TaiTransliterator.romanToTai(r);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: vietCtrl,
                decoration: const InputDecoration(labelText: 'Nghĩa tiếng Việt *'),
              ),
            ],
          ),
        ),
        actions: [
          if (_dictOverrides.containsKey(origKey))
            TextButton(
              onPressed: () async {
                final updated = Map<String, Map<String, String>>.from(_dictOverrides)..remove(origKey);
                await StorageService.saveDictOverrides(updated);
                if (mounted) setState(() => _dictOverrides = updated);
                if (ctx.mounted) Navigator.of(ctx).pop(false);
              },
              child: const Text('Khôi phục gốc', style: TextStyle(color: Colors.redAccent)),
            ),
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              final nt = taiCtrl.text.trim();
              final nr = romanCtrl.text.trim();
              final nv = vietCtrl.text.trim();
              if (nt.isEmpty || nr.isEmpty || nv.isEmpty) return;
              final updated = Map<String, Map<String, String>>.from(_dictOverrides);
              updated[origKey] = {'tai': nt, 'roman': nr, 'viet': nv};
              await StorageService.saveDictOverrides(updated);
              if (mounted) setState(() => _dictOverrides = updated);
              if (ctx.mounted) Navigator.of(ctx).pop(true);
            },
            child: const Text('Lưu chuẩn hóa'),
          ),
        ],
      ),
    );
    romanCtrl.dispose();
    taiCtrl.dispose();
    vietCtrl.dispose();
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã lưu bản chuẩn hóa cục bộ cho mục từ này!'),
          backgroundColor: Color(0xFF0E7C66),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _exportUserDictBackup() async {
    final payload = {
      'app': 'Chu-Thai-Son-La-DNT',
      'exportedAt': DateTime.now().toIso8601String(),
      'customEntries': widget.customEntries.map((e) => e.toJson()).toList(),
      'overrides': _dictOverrides,
    };
    final pretty = const JsonEncoder.withIndent('  ').convert(payload);
    final fname = 'TuDien_ThaiSonLa_Backup_${DateTime.now().millisecondsSinceEpoch}.json';
    try {
      await NativeBridgeService.shareTextDocument(pretty, fname);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lỗi xuất sao lưu: $e')));
      }
    }
  }

  Future<void> _importUserDictBackup() async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nhập tệp sao lưu từ điển (.json)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: ctrl,
          maxLines: 7,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Dán nội dung JSON đã xuất từ app vào đây...',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Nhập dữ liệu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.isEmpty || !mounted) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw Exception('Định dạng JSON không hợp lệ');
      int addedCustom = 0;
      int addedOverrides = 0;
      if (decoded['customEntries'] is List) {
        for (final item in (decoded['customEntries'] as List)) {
          if (item is Map) {
            final c = CustomDictItem.fromJson(Map<String, dynamic>.from(item));
            if (c.roman.isNotEmpty && c.viet.isNotEmpty) {
              widget.onAddCustomEntry(c);
              addedCustom++;
            }
          }
        }
      }
      if (decoded['overrides'] is Map) {
        final updated = Map<String, Map<String, String>>.from(_dictOverrides);
        (decoded['overrides'] as Map).forEach((k, v) {
          if (v is Map) {
            updated[k.toString()] = v.map((ik, iv) => MapEntry(ik.toString(), iv.toString()));
            addedOverrides++;
          }
        });
        await StorageService.saveDictOverrides(updated);
        if (mounted) setState(() => _dictOverrides = updated);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã khôi phục $addedCustom từ tự thêm và $addedOverrides mục đã chuẩn hóa!'),
            backgroundColor: const Color(0xFF0E7C66),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Không thể đọc JSON: $e')));
      }
    }
  }

  String _favKey(String roman, String viet) => '${roman.toLowerCase().trim()}|${viet.toLowerCase().trim()}';

  Future<void> _toggleFavorite(String roman, String viet) async {
    final k = _favKey(roman, viet);
    final updated = Set<String>.from(_favoriteKeys);
    if (updated.contains(k)) {
      updated.remove(k);
    } else {
      updated.add(k);
    }
    setState(() => _favoriteKeys = updated);
    await StorageService.saveFavoriteKeys(updated);
  }

  Future<void> _listenForSearch() async {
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
    if (text.isNotEmpty) {
      _searchCtrl.text = text;
      setState(() {
        _query = text;
        _selectedLetter = 'Tất cả';
      });
    }
  }

  void _selectLetterByIndex(int targetIdx) {
    final idx = targetIdx.clamp(0, _letters.length - 1);
    final nextLetter = _letters[idx];
    if (nextLetter == _selectedLetter) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedLetter = nextLetter);
    if (_listCtrl.hasClients) {
      _listCtrl.jumpTo(0);
    }
    if (_letterBarCtrl.hasClients) {
      final targetOffset = (idx * 36.0 - 80.0).clamp(0.0, _letterBarCtrl.position.maxScrollExtent);
      _letterBarCtrl.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _onHorizontalSwipe(DragEndDetails details) {
    final vx = details.primaryVelocity ?? 0.0;
    if (vx.abs() < 240.0) return;
    final curIdx = _letters.indexOf(_selectedLetter);
    if (curIdx < 0) return;
    if (vx < 0) {
      // Vuốt sang trái -> vần tiếp theo (Tất cả -> A -> B -> C ...)
      if (curIdx < _letters.length - 1) {
        _selectLetterByIndex(curIdx + 1);
      }
    } else {
      // Vuốt sang phải -> vần trước đó (... -> C -> B -> A -> Tất cả)
      if (curIdx > 0) {
        _selectLetterByIndex(curIdx - 1);
      }
    }
  }

  @override
  void dispose() {
    if (_isListeningVoice) {
      NativeBridgeService.stopVoiceRecognition();
    }
    _searchCtrl.dispose();
    _letterBarCtrl.dispose();
    _listCtrl.dispose();
    super.dispose();
  }

  Future<void> _showAddWordDialog() async {
    final romanCtrl = TextEditingController();
    final taiCtrl = TextEditingController();
    final vietCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm từ địa phương Sơn La', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: romanCtrl,
                decoration: const InputDecoration(
                  labelText: 'Phiên âm tiếng Thái *',
                  hintText: 'VD: bóc ban, nặm ma...',
                ),
                onChanged: (v) {
                  if (v.trim().isNotEmpty) {
                    taiCtrl.text = TaiTransliterator.romanToTai(v.trim());
                  }
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: taiCtrl,
                style: TextStyle(fontFamily: widget.settings.taiFontFamily, fontSize: 22),
                decoration: const InputDecoration(
                  labelText: 'Chữ Thái Sơn La (tự sinh hoặc sửa)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: vietCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nghĩa tiếng Việt *',
                  hintText: 'VD: hoa ban',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () {
              final roman = romanCtrl.text.trim();
              final viet = vietCtrl.text.trim();
              if (roman.isEmpty || viet.isEmpty) return;
              final tai = taiCtrl.text.trim().isEmpty
                  ? TaiTransliterator.romanToTai(roman)
                  : taiCtrl.text.trim();
              widget.onAddCustomEntry(CustomDictItem(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                tai: tai,
                roman: roman,
                viet: viet,
              ));
              Navigator.of(ctx).pop();
            },
            child: const Text('Lưu từ'),
          ),
        ],
      ),
    );
  }

  bool _matchesLetter(String romanLower, String romanNorm, String letter) {
    if (letter == 'Tất cả') return true;
    if (letter == 'Đ') return romanLower.startsWith('đ');
    if (letter == 'D') return romanLower.startsWith('d') && !romanLower.startsWith('đ');
    return romanNorm.startsWith(letter.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final allCategories = ['Tất cả', _kFavCategory, 'Từ địa phương tự thêm', ...TaiSonLaDictionary.categories.skip(1)];
    final qRaw = _query.trim();
    final qLow = qRaw.toLowerCase();
    final qNorm = TaiSonLaDictionary.normalizeLatin(qRaw);

    final exactMatches = <Map<String, dynamic>>[];
    final partialMatches = <Map<String, dynamic>>[];

    void consider({
      required String id,
      required String tai,
      required String roman,
      required String romanLower,
      required String romanNorm,
      required String viet,
      required String vietLower,
      required String vietNorm,
      required String category,
      required String dialect,
      required bool isCustom,
    }) {
      if (_selectedDialect != 'ALL' && !isCustom && dialect != _selectedDialect) return;
      final isFav = _favoriteKeys.contains(_favKey(roman, viet));
      if (_selectedCategory == _kFavCategory) {
        if (!isFav) return;
      } else if (_selectedCategory != 'Tất cả' && category != _selectedCategory) {
        return;
      }
      if (!_matchesLetter(romanLower, romanNorm, _selectedLetter)) return;

      if (qLow.isEmpty) {
        partialMatches.add({
          'id': id,
          'tai': tai,
          'roman': roman,
          'viet': viet,
          'category': category,
          'dialect': dialect,
          'isCustom': isCustom,
          'isFav': isFav,
        });
        return;
      }

      final isExactOrPrefix = romanLower == qLow ||
          romanNorm == qNorm ||
          vietLower == qLow ||
          vietNorm == qNorm ||
          romanLower.startsWith(qLow) ||
          romanNorm.startsWith(qNorm) ||
          tai == qRaw;

      if (isExactOrPrefix) {
        exactMatches.add({
          'id': id,
          'tai': tai,
          'roman': roman,
          'viet': viet,
          'category': category,
          'dialect': dialect,
          'isCustom': isCustom,
          'isFav': isFav,
        });
      } else if (romanLower.contains(qLow) ||
          romanNorm.contains(qNorm) ||
          vietLower.contains(qLow) ||
          vietNorm.contains(qNorm) ||
          tai.contains(qRaw)) {
        partialMatches.add({
          'id': id,
          'tai': tai,
          'roman': roman,
          'viet': viet,
          'category': category,
          'dialect': dialect,
          'isCustom': isCustom,
          'isFav': isFav,
        });
      }
    }

    for (final c in widget.customEntries) {
      consider(
        id: c.id,
        tai: c.tai,
        roman: c.roman,
        romanLower: c.roman.toLowerCase(),
        romanNorm: TaiSonLaDictionary.normalizeLatin(c.roman),
        viet: c.viet,
        vietLower: c.viet.toLowerCase(),
        vietNorm: TaiSonLaDictionary.normalizeLatin(c.viet),
        category: c.category,
        dialect: 'SL',
        isCustom: true,
      );
    }

    for (final e in TaiSonLaDictionary.entries) {
      final oKey = _overrideKey(e.tai, e.roman);
      final ov = _dictOverrides[oKey];
      final useTai = ov?['tai'] ?? e.tai;
      final useRoman = ov?['roman'] ?? e.roman;
      final useViet = ov?['viet'] ?? e.viet;
      consider(
        id: oKey,
        tai: useTai,
        roman: useRoman,
        romanLower: ov != null ? useRoman.toLowerCase() : e.romanLower,
        romanNorm: ov != null ? TaiSonLaDictionary.normalizeLatin(useRoman) : e.romanNorm,
        viet: useViet,
        vietLower: ov != null ? useViet.toLowerCase() : e.vietLower,
        vietNorm: ov != null ? TaiSonLaDictionary.normalizeLatin(useViet) : e.vietNorm,
        category: e.category,
        dialect: ov != null ? 'SL' : e.dialect,
        isCustom: false,
      );
    }

    final filtered = [...exactMatches, ...partialMatches];
    final totalCount = TaiSonLaDictionary.entries.length + widget.customEntries.length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: _isListeningVoice
                        ? 'Đang nghe giọng nói để tra từ...'
                        : 'Tra 3 chiều: Chữ Thái, cách đọc hoặc nghĩa Việt...',
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_query.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          ),
                        IconButton(
                          tooltip: _isListeningVoice ? 'Dừng nghe' : 'Nói để tra từ',
                          icon: Icon(
                            _isListeningVoice ? Icons.stop_circle_rounded : Icons.mic_rounded,
                            color: _isListeningVoice ? Colors.red : AppTheme.primaryIndigo,
                            size: 21,
                          ),
                          onPressed: _listenForSearch,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _showAddWordDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Thêm', style: TextStyle(fontSize: 12.5)),
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14)),
              ),
            ],
          ),
        ),
        // Dải lọc nguồn từ điển (Tất cả / Chỉ Sơn La / Mường So) + Sao lưu JSON
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Tất cả', style: TextStyle(fontSize: 11.5)),
                selected: _selectedDialect == 'ALL',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _selectedDialect = 'ALL'),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Chỉ Sơn La', style: TextStyle(fontSize: 11.5)),
                selected: _selectedDialect == 'SL',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _selectedDialect = 'SL'),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Mường So', style: TextStyle(fontSize: 11.5)),
                selected: _selectedDialect == 'MS',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _selectedDialect = 'MS'),
              ),
              const Spacer(),
              PopupMenuButton<String>(
                tooltip: 'Sao lưu / Khôi phục từ đã sửa',
                icon: const Icon(Icons.import_export_rounded, size: 20, color: AppTheme.primaryIndigo),
                onSelected: (v) {
                  if (v == 'export') _exportUserDictBackup();
                  if (v == 'import') _importUserDictBackup();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'export', child: Text('Xuất sao lưu từ tự thêm & đã sửa (.json)')),
                  PopupMenuItem(value: 'import', child: Text('Nhập / Khôi phục từ sao lưu (.json)')),
                ],
              ),
            ],
          ),
        ),
        // Dải lọc nhóm chủ đề
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: allCategories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, idx) {
              final cat = allCategories[idx];
              final selected = cat == _selectedCategory;
              final label = cat == _kFavCategory && _favoriteKeys.isNotEmpty
                  ? '$cat (${_favoriteKeys.length})'
                  : cat;
              return ChoiceChip(
                label: Text(label, style: const TextStyle(fontSize: 12)),
                selected: selected,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _selectedCategory = cat),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        // Dải nhảy nhanh A–Z (chạm hoặc vuốt trái/phải trên danh sách để chuyển vần)
        SizedBox(
          height: 32,
          child: ListView.separated(
            controller: _letterBarCtrl,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: _letters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 4),
            itemBuilder: (context, idx) {
              final lt = _letters[idx];
              final selected = lt == _selectedLetter;
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _selectLetterByIndex(idx),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? AppTheme.primaryIndigo : const Color(0xFFEDF2F7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    lt,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppTheme.primaryIndigo,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${_selectedLetter == 'Tất cả' ? 'Tất cả vần' : 'Vần $_selectedLetter'} • ${filtered.length} / $totalCount mục từ • Vuốt ◀ ▶ đổi vần',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
              ),
              if (qLow.isNotEmpty)
                TextButton.icon(
                  onPressed: () => NativeBridgeService.searchGoogleReading(_query),
                  icon: const Icon(Icons.travel_explore_rounded, size: 16, color: Color(0xFF1A73E8)),
                  label: const Text('Tra Google', style: TextStyle(fontSize: 12, color: Color(0xFF1A73E8))),
                ),
            ],
          ),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: _onHorizontalSwipe,
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _selectedCategory == _kFavCategory
                            ? 'Chưa có từ yêu thích nào. Chạm biểu tượng ★ ở mục từ để lưu lại.'
                            : 'Không tìm thấy mục từ phù hợp ở vần $_selectedLetter. Vuốt trái/phải để sang vần khác.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13.5, color: AppTheme.textMuted),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _listCtrl,
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final isCustom = item['isCustom'] == true;
                    final isFav = item['isFav'] == true;
                    final tai = item['tai'] as String;
                    final roman = item['roman'] as String;
                    final viet = item['viet'] as String;
                    final cat = item['category'] as String;
                    final dCode = (item['dialect'] ?? 'MS') as String;
                    final dBadge = dCode == 'SL' ? 'chữ Thái Sơn La' : 'Mường So';

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Dòng 1: Chữ Thái Sơn La (chạm để phóng to) + nút Yêu thích, Nghe đọc, Sao chép
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => _showTaiZoomDialog(
                                      context,
                                      origKey: isCustom ? null : (item['id'] as String),
                                      tai: tai,
                                      roman: roman,
                                      viet: viet,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: isCustom ? const Color(0xFFFFF5E0) : AppTheme.softIndigo,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              tai,
                                              style: TextStyle(
                                                fontFamily: widget.settings.taiFontFamily,
                                                fontSize: widget.settings.taiFontSize,
                                                height: 1.55,
                                                color: AppTheme.textDark,
                                              ),
                                            ),
                                          ),
                                          Icon(
                                            Icons.zoom_in_rounded,
                                            size: 16,
                                            color: AppTheme.primaryIndigo.withValues(alpha: 0.45),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: isFav ? 'Bỏ yêu thích' : 'Lưu yêu thích',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                  icon: Icon(
                                    isFav ? Icons.star_rounded : Icons.star_border_rounded,
                                    color: isFav ? const Color(0xFFE69B00) : AppTheme.textMuted,
                                    size: 21,
                                  ),
                                  onPressed: () => _toggleFavorite(roman, viet),
                                ),
                                IconButton(
                                  tooltip: 'Nghe đọc chữ Thái',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                  icon: const Icon(Icons.volume_up_rounded, color: AppTheme.primaryIndigo, size: 20),
                                  onPressed: () => TaiSpeechService.speakTaiReading(roman, slow: true),
                                ),
                                IconButton(
                                  tooltip: 'Sao chép chữ Thái',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                  icon: const Icon(Icons.copy_rounded, color: AppTheme.primaryIndigo, size: 19),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: tai));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Đã sao chép: $tai ($roman)'),
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Copy ảnh chữ Thái dán Zalo/Messenger',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                  icon: const Icon(Icons.image_outlined, color: AppTheme.primaryIndigo, size: 19),
                                  onPressed: () => TaiImageCardExporter.copyImageDirectly(
                                    context,
                                    taiText: tai,
                                    fontFamily: widget.settings.taiFontFamily,
                                    readingText: roman,
                                    meaningText: viet,
                                  ),
                                ),
                                if (isCustom)
                                  IconButton(
                                    tooltip: 'Xóa từ tự thêm',
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 19),
                                    onPressed: () => widget.onDeleteCustomEntry(item['id'] as String),
                                  )
                                else
                                  IconButton(
                                    tooltip: 'Sửa & chuẩn hóa từ này',
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    icon: Icon(
                                      Icons.edit_outlined,
                                      color: _dictOverrides.containsKey(item['id'])
                                          ? const Color(0xFF0E7C66)
                                          : AppTheme.textMuted,
                                      size: 18,
                                    ),
                                    onPressed: () => _showEditEntryDialog(
                                      origKey: item['id'] as String,
                                      tai: tai,
                                      roman: roman,
                                      viet: viet,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            // Dòng 2: Phiên âm + Nghĩa tiếng Việt + Nhãn chủ đề gọn gàng
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Expanded(
                                    child: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: roman,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                              color: AppTheme.textDark,
                                            ),
                                          ),
                                          const TextSpan(
                                            text: ' •  ',
                                            style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                                          ),
                                          TextSpan(
                                            text: viet,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              color: Color(0xFF134E2E),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '$dBadge • $cat',
                                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          ),
        ),
      ],
    );
  }

  List<TaiDictEntry> _findContextExamples(String tai, String roman) {
    final res = <TaiDictEntry>[];
    final rLow = roman.toLowerCase().trim();
    final tTrim = tai.trim();
    if (tTrim.isEmpty) return res;
    for (final e in TaiSonLaDictionary.entries) {
      if (e.tai == tTrim && e.romanLower == rLow) continue;
      if (e.tai.contains(' ') && (e.tai.split(' ').contains(tTrim) || (rLow.length >= 2 && e.romanLower.split(' ').contains(rLow)))) {
        res.add(e);
        if (res.length >= 4) break;
      }
    }
    return res;
  }

  void _showTaiZoomDialog(
    BuildContext context, {
    String? origKey,
    required String tai,
    required String roman,
    required String viet,
  }) {
    final analysis = TaiTransliterator.translateOffline(tai).breakdown;
    final examples = _findContextExamples(tai, roman);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.zoom_in_rounded, color: AppTheme.primaryIndigo, size: 20),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Phóng to chữ Thái Sơn La',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppTheme.primaryIndigo),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                height: 240,
                decoration: BoxDecoration(
                  color: AppTheme.softIndigo,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.primaryIndigo.withValues(alpha: 0.18)),
                ),
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 5.0,
                  boundaryMargin: const EdgeInsets.all(32),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          tai,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: widget.settings.taiFontFamily,
                            fontSize: 96,
                            height: 1.45,
                            color: AppTheme.textDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Chụm hai ngón tay để phóng to / thu nhỏ nét chữ',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 10),
              Text(
                roman,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: AppTheme.textDark),
              ),
              const SizedBox(height: 3),
              Text(
                viet,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14.5, color: Color(0xFF134E2E), fontWeight: FontWeight.w500),
              ),
              if (analysis.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Giải phẫu âm tiết & Đánh vần',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                      const SizedBox(height: 4),
                      ...analysis.take(4).map((s) => Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              '• ${s.roman} (${s.series}${s.toneDesc.isNotEmpty ? " • ${s.toneDesc}" : ""})${s.spelling.isNotEmpty ? " — ${s.spelling}" : ""}',
                              style: const TextStyle(fontSize: 11.5, color: AppTheme.textDark),
                            ),
                          )),
                    ],
                  ),
                ),
              ],
              if (examples.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDF7F1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBFE3CE)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Ví dụ & Ngữ cảnh sử dụng',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF134E2E)),
                      ),
                      const SizedBox(height: 4),
                      ...examples.map((ex) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  ex.tai,
                                  style: TextStyle(
                                    fontFamily: widget.settings.taiFontFamily,
                                    fontSize: 17,
                                    color: AppTheme.textDark,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${ex.roman}: ${ex.viet}',
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF134E2E)),
                                  ),
                                ),
                              ],
                            ),
                          )),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => TaiSpeechService.speakTaiReading(roman, slow: true),
                      icon: const Icon(Icons.volume_up_rounded, size: 17),
                      label: const Text('Đọc', style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: tai));
                        Navigator.of(ctx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Đã sao chép: $tai ($roman)'),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copy chữ', style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        TaiImageCardExporter.copyImageDirectly(
                          context,
                          taiText: tai,
                          fontFamily: widget.settings.taiFontFamily,
                          readingText: roman,
                          meaningText: viet,
                        );
                      },
                      icon: const Icon(Icons.image_outlined, size: 17),
                      label: const Text('Copy ảnh', style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

}
