import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/tai_sonla_data.dart';
import '../models/app_models.dart';
import '../services/tai_speech_service.dart';
import '../theme/app_theme.dart';
import 'tools_v2_screen.dart';

class ReferenceScreen extends StatelessWidget {
  final AppSettings settings;
  final ValueChanged<String>? onSendToTranslator;

  const ReferenceScreen({super.key, required this.settings, this.onSendToTranslator});

  void _copy(BuildContext context, String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã sao chép $label ($text)'), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 7,
      child: Column(
        children: [
          Container(
            color: Colors.white,
            child: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AppTheme.primaryIndigo,
              indicatorColor: AppTheme.primaryIndigo,
              tabs: [
                Tab(text: '24 Cặp Phụ âm'),
                Tab(text: '19 Nguyên âm (May)'),
                Tab(text: '8 Thanh & Đặc biệt'),
                Tab(text: 'Hệ thống vần'),
                Tab(text: '67 Bài học'),
                Tab(text: 'Lịch Thái'),
                Tab(text: 'Đổi Font cũ'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildConsonantsTab(context),
                _buildVowelsTab(context),
                _buildTonesAndSpecialTab(context),
                _buildRhymesTab(context),
                CurriculumTabView(settings: settings, onSendToTranslator: onSendToTranslator),
                TaiCalendarTabView(settings: settings),
                FontConverterTabView(settings: settings, onSendToTranslator: onSendToTranslator),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConsonantsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Phần I — Bảng 24 cặp phụ âm (Tổ thấp & Tổ cao) theo QĐ 1428/QĐ-UBND ngày 09/7/2013 tỉnh Sơn La. Chạm vào chữ để sao chép.',
            style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
          ),
        ),
        ...TaiSonLaData.consonants.map((c) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${c.index}.',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () { TaiSpeechService.speakTaiReading(c.lowRead, slow: true); _copy(context, c.lowChar, '${c.lowRead} (tổ thấp)'); },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.softIndigo,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Text(
                                c.lowChar,
                                style: TextStyle(
                                  fontFamily: settings.taiFontFamily,
                                  fontSize: 24,
                                  color: AppTheme.primaryIndigo,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(c.lowRead, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                  const Text('Tổ thấp', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () { TaiSpeechService.speakTaiReading(c.highRead, slow: true); _copy(context, c.highChar, '${c.highRead} (tổ cao)'); },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF5E0),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Text(
                                c.highChar,
                                style: TextStyle(
                                  fontFamily: settings.taiFontFamily,
                                  fontSize: 24,
                                  color: const Color(0xFF7A4F00),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(c.highRead, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                  const Text('Tổ cao', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 62,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            c.vietEquiv,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppTheme.primaryIndigo),
                          ),
                          Text(c.latinIpa, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _buildVowelsTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'II. Bảng 19 Nguyên âm và Âm kép (May) — Trang 2–3 QĐ 1428/2013.',
            style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
          ),
        ),
        ...TaiSonLaData.vowels.map((v) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                onTap: () { TaiSpeechService.speakTaiReading('${v.name}, âm ${v.vietEquiv}', slow: true); _copy(context, v.code, v.name); },
                leading: Container(
                  width: 66,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.softIndigo,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    v.displayPattern,
                    style: TextStyle(
                      fontFamily: settings.taiFontFamily,
                      fontSize: 20,
                      color: AppTheme.primaryIndigo,
                    ),
                  ),
                ),
                title: Text(
                  '${v.index}. ${v.name}  →  ${v.vietEquiv} (${v.latinIpa})',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                subtitle: Text(
                  v.positionNote,
                  style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
              ),
            )),
      ],
    );
  }

  Widget _buildTonesAndSpecialTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          '8 Thanh điệu chính (Trang 10–11 QĐ 1428/2013)',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
        ),
        const SizedBox(height: 8),
        ...TaiSonLaData.toneRules.map((t) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppTheme.primaryIndigo,
                  foregroundColor: Colors.white,
                  radius: 16,
                  child: Text('${t.toneNumber}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                ),
                onTap: () => TaiSpeechService.speakTaiReading('${t.exampleRead}, nghĩa là ${t.exampleMeaning}', slow: true),
                title: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: Text(
                  '${t.vietToneEquiv}\nVí dụ: ${t.exampleRead} = ${t.exampleMeaning}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(
                  t.exampleTai,
                  style: TextStyle(
                    fontFamily: settings.taiFontFamily,
                    fontSize: 22,
                    color: AppTheme.primaryIndigo,
                  ),
                ),
              ),
            )),
        const SizedBox(height: 14),
        const Text(
          '5 Ký tự đặc biệt (Trang 4 QĐ 1428/2013)',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
        ),
        const SizedBox(height: 8),
        ...TaiSonLaData.specialChars.map((s) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                onTap: () => _copy(context, s.char, s.name),
                leading: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF5E0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    s.char,
                    style: TextStyle(
                      fontFamily: settings.taiFontFamily,
                      fontSize: 26,
                      color: const Color(0xFF7A4F00),
                    ),
                  ),
                ),
                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: Text(s.meaning, style: const TextStyle(fontSize: 12)),
              ),
            )),
        const SizedBox(height: 14),
        const Text(
          '8 Phụ âm thường đứng đằng sau (Phụ âm cuối — Trang 11–12)',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
        ),
        const SizedBox(height: 8),
        ...TaiSonLaData.finalConsonants.map((f) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppTheme.softIndigo,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    f['char']!,
                    style: TextStyle(
                      fontFamily: settings.taiFontFamily,
                      fontSize: 24,
                      color: AppTheme.primaryIndigo,
                    ),
                  ),
                ),
                title: Text('${f['name']}  →  ${f['sound']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: Text(f['note']!, style: const TextStyle(fontSize: 12)),
              ),
            )),
      ],
    );
  }

  Widget _buildRhymesTab(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'III. Bảng hệ thống vần đầy đủ — Trang 12–16 QĐ 1428/2013 tỉnh Sơn La.',
            style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
          ),
        ),
        ...TaiSonLaData.rhymeGroups.map((g) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${g.index}. Nhóm nguyên âm "${g.vowelRead}"',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppTheme.primaryIndigo),
                        ),
                        const Spacer(),
                        Text(
                          g.vowelPattern,
                          style: TextStyle(
                            fontFamily: settings.taiFontFamily,
                            fontSize: 20,
                            color: AppTheme.accentGold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: g.rhymes.map((r) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppTheme.softIndigo,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  r['tai']!,
                                  style: TextStyle(
                                    fontFamily: settings.taiFontFamily,
                                    fontSize: 18,
                                    color: AppTheme.primaryIndigo,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  r['read']!,
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          )).toList(),
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }
}
