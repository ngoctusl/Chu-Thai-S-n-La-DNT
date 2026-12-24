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
import 'services/app_update_service.dart';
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
  AppUpdateInfo? _availableUpdate;
  bool _checkingUpdate = false;
  bool _hideUpdateBanner = false;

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
      _checkForUpdate(manual: false);
    }
  }

  Future<void> _checkForUpdate({required bool manual}) async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final info = await AppUpdateService.checkForUpdate(ignoreSkipped: manual);
      if (!mounted) return;
      if (info != null) {
        setState(() {
          _availableUpdate = info;
          _hideUpdateBanner = false;
        });
        final autoDl = await AppUpdateService.isAutoDownloadEnabled();
        if (autoDl && !manual) {
          final ready = await AppUpdateService.prepareAutoDownload(info);
          if (!mounted) return;
          if (ready) {
            await AppUpdateService.showUpdateDialog(context, info);
          }
        } else {
          await AppUpdateService.syncDownloadState(info);
          if (!mounted) return;
          await AppUpdateService.showUpdateDialog(context, info);
        }
      } else if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Bạn đang ở phiên bản mới nhất (v$kAppVersion)'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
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
        onSettingsChanged: _updateSettings,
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
                  Tab(text: 'Bảng chữ Thái'),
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
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ValueListenableBuilder<AppUpdateDownloadState>(
              valueListenable: AppUpdateService.downloadState,
              builder: (context, dlState, _) {
                final isDl = _availableUpdate != null &&
                    dlState.isDownloading &&
                    dlState.version == _availableUpdate!.version;
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    if (_availableUpdate != null) {
                      AppUpdateService.showUpdateDialog(context, _availableUpdate!);
                    } else {
                      _checkForUpdate(manual: true);
                    }
                  },
                  child: Tooltip(
                    message: _availableUpdate != null
                        ? 'Có phiên bản mới v${_availableUpdate!.version} — chạm để cập nhật'
                        : 'Kiểm tra cập nhật phiên bản mới',
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_checkingUpdate || isDl) ...[
                                const SizedBox(
                                  width: 10,
                                  height: 10,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                    color: Color(0xFFFFE08A),
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              Text(
                                isDl ? '${dlState.percent}%' : 'v$kAppVersion',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFFFE08A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_availableUpdate != null)
                          Positioned(
                            right: -3,
                            top: -3,
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF5252),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 1.2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_availableUpdate != null && !_hideUpdateBanner)
            ValueListenableBuilder<AppUpdateDownloadState>(
              valueListenable: AppUpdateService.downloadState,
              builder: (context, dlState, _) {
                final sameVer = dlState.version == _availableUpdate!.version;
                final isDl = sameVer && dlState.isDownloading;
                final isReady = sameVer && dlState.isReady && !isDl;
                return Material(
                  color: isReady ? const Color(0xFFE6F4EA) : const Color(0xFFFFF8E1),
                  elevation: 1,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        child: Row(
                          children: [
                            Icon(
                              isReady
                                  ? Icons.download_done_rounded
                                  : (isDl ? Icons.downloading_rounded : Icons.system_update_rounded),
                              size: 18,
                              color: isReady ? const Color(0xFF1E7E34) : const Color(0xFF8A5A00),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isReady
                                    ? 'Đã tải sẵn bản mới v${_availableUpdate!.version} — bấm Cài đặt để cập nhật'
                                    : (isDl
                                        ? 'Đang tải bản mới v${_availableUpdate!.version} (${dlState.percent}%)...'
                                        : 'Có bản mới v${_availableUpdate!.version} — bấm Cập nhật'),
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w600,
                                  color: isReady ? const Color(0xFF1E7E34) : const Color(0xFF6B4500),
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                backgroundColor: isReady ? const Color(0xFF1E7E34) : AppTheme.primaryIndigo,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              onPressed: () {
                                AppUpdateService.showUpdateDialog(context, _availableUpdate!);
                              },
                              child: Text(
                                isDl ? 'Xem' : (isReady ? 'Cài đặt' : 'Cập nhật'),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 17),
                              padding: const EdgeInsets.only(left: 4),
                              constraints: const BoxConstraints(),
                              onPressed: () => setState(() => _hideUpdateBanner = true),
                            ),
                          ],
                        ),
                      ),
                      if (isDl)
                        LinearProgressIndicator(
                          value: dlState.percent > 0 ? dlState.percent / 100.0 : null,
                          minHeight: 3,
                        ),
                    ],
                  ),
                );
              },
            ),
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: pages,
            ),
          ),
        ],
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
