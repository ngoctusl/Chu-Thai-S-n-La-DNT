import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/tai_dam_dictionary.dart';
import '../models/app_models.dart';
import '../services/tai_speech_service.dart';
import '../theme/app_theme.dart';

class DictionaryScreen extends StatefulWidget {
  final AppSettings settings;
  final ValueChanged<String> onSendToTranslator;

  const DictionaryScreen({
    super.key,
    required this.settings,
    required this.onSendToTranslator,
  });

  @override
  State<DictionaryScreen> createState() => _DictionaryScreenState();
}

class _DictionaryScreenState extends State<DictionaryScreen> {
  String _query = '';
  String _selectedCategory = 'Tất cả';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = TaiDamDictionary.entries.where((e) {
      if (_selectedCategory != 'Tất cả' && e.category != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.tai.contains(q) ||
          e.roman.toLowerCase().contains(q) ||
          e.viet.toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Tìm từ Thái Đen Sơn La, phiên âm hoặc tiếng Việt...',
            ),
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: TaiDamDictionary.categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, idx) {
              final cat = TaiDamDictionary.categories[idx];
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
              Text(
                'Tìm thấy ${filtered.length} mục từ Tai Dam Sơn La',
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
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
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  leading: Container(
                    constraints: const BoxConstraints(minWidth: 68),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.softIndigo,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      item.tai,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: widget.settings.taiFontFamily,
                        fontSize: 22,
                        color: AppTheme.primaryIndigo,
                      ),
                    ),
                  ),
                  title: Text(
                    item.roman,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.viet,
                        style: const TextStyle(fontSize: 13.5, color: Color(0xFF134E2E), fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.category,
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Nghe đọc chữ Thái',
                        icon: const Icon(Icons.volume_up_rounded, color: AppTheme.primaryIndigo, size: 20),
                        onPressed: () => TaiSpeechService.speakTaiReading(item.roman, slow: true),
                      ),
                      PopupMenuButton<String>(
                    onSelected: (val) {
                      if (val == 'copy') {
                        Clipboard.setData(ClipboardData(text: '${item.tai} (${item.roman}): ${item.viet}'));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã sao chép mục từ'), duration: Duration(seconds: 2)),
                        );
                      } else if (val == 'type') {
                        widget.onSendToTranslator(item.tai);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'copy', child: Text('Sao chép')),
                      PopupMenuItem(value: 'type', child: Text('Đưa sang Gõ & Dịch')),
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
