import 'package:flutter/material.dart';
import 'app_version.dart';
import 'data/tai_sonla_dictionary.dart';
import 'models/app_models.dart';
import 'screens/dictionary_screen.dart';
import 'screens/reference_screen.dart';
import 'screens/scan_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/type_translate_screen.dart';
import 'screens/tools_v2_screen.dart';
import 'screens/voice_dialog_screen.dart';
import 'services/storage_service.dart';
import 'services/tai_speech_service.dart';
import 'services/tai_transliterator.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChuThaiSonLaApp());
}

class ChuThaiSonLaApp extends StatelessWidget {
  const ChuThaiSonLaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chữ Thái Sơn La - DNT',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;
  AppSettings _settings = const AppSettings();
  List<OcrResult> _history = [];
  List<CustomDictItem> _customDict = [];
  String? _pendingTranslatorText;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    await TaiSonLaDictionary.ensureLoaded();
    final loadedSettings = await StorageService.loadSettings();
    final loadedHistory = await StorageService.loadHistory();
    final loadedCustom = await StorageService.loadCustomDict();
    TaiSpeechService.setDefaultRate(loadedSettings.ttsSpeed);
    TaiTransliterator.setCustomDictionary(loadedCustom);
    if (mounted) {
      setState(() {
        _settings = loadedSettings;
        _history = loadedHistory;
        _customDict = loadedCustom;
        _loading = false;
      });
    }
  }

  Future<void> _updateSettings(AppSettings updated) async {
    TaiSpeechService.setDefaultRate(updated.ttsSpeed);
    setState(() => _settings = updated);
    await StorageService.saveSettings(updated);
  }

  Future<void> _addHistory(OcrResult item) async {
    final next = [item, ..._history.where((e) => e.id != item.id)];
    setState(() => _history = next);
    await StorageService.saveHistory(next);
  }

  Future<void> _addCustomDictEntry(CustomDictItem item) async {
    final next = [item, ..._customDict];
    TaiTransliterator.setCustomDictionary(next);
    setState(() => _customDict = next);
    await StorageService.saveCustomDict(next);
  }

  Future<void> _deleteCustomDictEntry(String id) async {
    final next = _customDict.where((e) => e.id != id).toList();
    TaiTransliterator.setCustomDictionary(next);
    setState(() => _customDict = next);
    await StorageService.saveCustomDict(next);
  }

  void _openTranslatorWith(String text) {
    setState(() {
      _pendingTranslatorText = text;
      _tabIndex = 1;
    });
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: const Text('Cài đặt Font & IME'),
          ),
          body: DefaultTabController(
            length: 2,
            child: Column(
              children: [
                Container(
                  color: Colors.white,
                  child: const TabBar(
                    labelColor: AppTheme.primaryIndigo,
                    indicatorColor: AppTheme.primaryIndigo,
                    tabs: [
                      Tab(text: 'Font & Bàn phím IME'),
                      Tab(text: 'Đổi Font cũ'),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      SettingsScreen(
                        settings: _settings,
                        onSaveSettings: _updateSettings,
                      ),
                      FontConverterTabView(
                        settings: _settings,
                        onSendToTranslator: _openTranslatorWith,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final pages = [
      ScanScreen(
        settings: _settings,
        history: _history,
        onNewResult: _addHistory,
        onOpenSettings: _openSettings,
        onSendToTranslator: _openTranslatorWith,
      ),
      TypeTranslateScreen(
        settings: _settings,
        initialText: _pendingTranslatorText,
      ),
      DefaultTabController(
        length: 2,
        child: Column(
          children: [
            Container(
              color: Colors.white,
              child: const TabBar(
                labelColor: AppTheme.primaryIndigo,
                indicatorColor: AppTheme.primaryIndigo,
                tabs: [
                  Tab(text: 'Tra từ điển'),
                  Tab(text: 'Bảng chữ QĐ 1428'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  DictionaryScreen(
                    settings: _settings,
                    customEntries: _customDict,
                    onAddCustomEntry: _addCustomDictEntry,
                    onDeleteCustomEntry: _deleteCustomDictEntry,
                    onSendToTranslator: _openTranslatorWith,
                  ),
                  ReferenceScreen(
                    settings: _settings,
                    onSendToTranslator: _openTranslatorWith,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      CurriculumTabView(
        settings: _settings,
        onSendToTranslator: _openTranslatorWith,
      ),
      TaiCalendarTabView(
        settings: _settings,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 30,
                height: 30,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chữ Thái Sơn La - DNT',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Phiên bản v$kAppVersion',
                    style: TextStyle(fontSize: 11, color: Color(0xFFD8E4F0)),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Thoại 2 chiều (Việt ⇄ Thái)',
            icon: const Icon(Icons.record_voice_over_rounded, color: Color(0xFFFFE08A)),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => VoiceDialogScreen(
                    settings: _settings,
                    onSendToTranslator: _openTranslatorWith,
                  ),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Cài đặt Font, IME & Đổi Font cũ',
            icon: const Icon(Icons.tune_rounded, color: Color(0xFFFFE08A)),
            onPressed: _openSettings,
          ),
          Container(
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'v$kAppVersion',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFFFE08A)),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.document_scanner_outlined),
            selectedIcon: Icon(Icons.document_scanner_rounded),
            label: 'Quét OCR',
          ),
          NavigationDestination(
            icon: Icon(Icons.translate_outlined),
            selectedIcon: Icon(Icons.translate_rounded),
            label: 'Gõ & Dịch',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book_rounded),
            label: 'Từ điển',
          ),
          NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school_rounded),
            label: 'Bài học',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded),
            label: 'Lịch Thái',
          ),
        ],
      ),
    );
  }
}
