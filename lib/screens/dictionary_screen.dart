import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/tai_sonla_dictionary.dart';
import '../models/app_models.dart';
import '../services/native_bridge_service.dart';
import '../services/tai_speech_service.dart';
import '../services/tai_transliterator.dart';
import '../theme/app_theme.dart';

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
  String _query = '';
  String _selectedCategory = 'Tất cả';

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

  @override
  Widget build(BuildContext context) {
    final allCategories = ['Tất cả', 'Từ địa phương tự thêm', ...TaiSonLaDictionary.categories.skip(1)];
    final q = _query.trim().toLowerCase();

    final combined = <Map<String, dynamic>>[
      ...widget.customEntries.map((c) => {
            'id': c.id,
            'tai': c.tai,
            'roman': c.roman,
            'viet': c.viet,
            'category': c.category,
            'isCustom': true,
          }),
      ...TaiSonLaDictionary.entries.map((e) => {
            'id': '',
            'tai': e.tai,
            'roman': e.roman,
            'viet': e.viet,
            'category': e.category,
            'isCustom': false,
          }),
    ];

    final filtered = combined.where((e) {
      if (_selectedCategory != 'Tất cả' && e['category'] != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      final rLow = (e['roman'] as String).toLowerCase();
      final vLow = (e['viet'] as String).toLowerCase();
      return rLow.contains(q) || vLow.contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Tra theo cách đọc (VD: mương hau, óc nóc) hoặc nghĩa Việt...',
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
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: allCategories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, idx) {
              final cat = allCategories[idx];
              final selected = cat == _selectedCategory;
              return ChoiceChip(
                label: Text(cat, style: const TextStyle(fontSize: 12)),
                selected: selected,
                onSelected: (_) => setState(() => _selectedCategory = cat),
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
                  'Tìm thấy ${filtered.length} mục từ theo cách đọc (${widget.customEntries.length} từ tự thêm)',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
              ),
              if (q.isNotEmpty)
                TextButton.icon(
                  onPressed: () => NativeBridgeService.searchGoogleReading(_query),
                  icon: const Icon(Icons.travel_explore_rounded, size: 16, color: Color(0xFF1A73E8)),
                  label: const Text('Tra Google', style: TextStyle(fontSize: 12, color: Color(0xFF1A73E8))),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final item = filtered[index];
              final isCustom = item['isCustom'] == true;
              final tai = item['tai'] as String;
              final roman = item['roman'] as String;
              final viet = item['viet'] as String;
              final cat = item['category'] as String;

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  leading: Container(
                    constraints: const BoxConstraints(minWidth: 68),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: isCustom ? const Color(0xFFFFF5E0) : AppTheme.softIndigo,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      tai,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: widget.settings.taiFontFamily,
                        fontSize: 22,
                        color: AppTheme.primaryIndigo,
                      ),
                    ),
                  ),
                  title: Text(roman, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        viet,
                        style: const TextStyle(fontSize: 13.5, color: Color(0xFF134E2E), fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 2),
                      Text(cat, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Nghe đọc chữ Thái',
                        icon: const Icon(Icons.volume_up_rounded, color: AppTheme.primaryIndigo, size: 20),
                        onPressed: () => TaiSpeechService.speakTaiReading(roman, slow: true),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (val) {
                          if (val == 'copy') {
                            Clipboard.setData(ClipboardData(text: '$tai ($roman): $viet'));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Đã sao chép mục từ'), duration: Duration(seconds: 2)),
                            );
                          } else if (val == 'type') {
                            widget.onSendToTranslator(tai);
                          } else if (val == 'delete' && isCustom) {
                            widget.onDeleteCustomEntry(item['id'] as String);
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'copy', child: Text('Sao chép')),
                          const PopupMenuItem(value: 'type', child: Text('Đưa sang Gõ & Dịch')),
                          if (isCustom)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Xóa từ tự thêm', style: TextStyle(color: Colors.red)),
                            ),
                        ],
                      ),
                    ],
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
