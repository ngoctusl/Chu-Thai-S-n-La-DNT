import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_version.dart';
import '../models/app_models.dart';
import '../services/ai_ocr_service.dart';
import '../services/app_update_service.dart';
import '../services/native_bridge_service.dart';
import '../services/tai_speech_service.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  final AppSettings settings;
  final ValueChanged<AppSettings> onSaveSettings;

  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onSaveSettings,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  late String _provider;
  late TextEditingController _apiKeyCtrl;
  late TextEditingController _modelCtrl;
  late TextEditingController _baseUrlCtrl;
  late TextEditingController _githubRepoCtrl;
  late String _fontFamily;
  late double _fontSize;
  late double _ttsSpeed;
  late bool _ancientNoToneMode;
  late bool _useOnlineAiOcr;

  bool _obscureKey = true;
  bool _testingApi = false;
  String? _testResult;
  bool _checkingUpdate = false;
  String? _updateMsg;
  bool _autoDownloadUpdate = true;
  AppUpdateInfo? _foundUpdate;
  bool _imeEnabled = false;
  bool _busyFontPkg = false;
  Map<String, dynamic> _deviceInfo = {};
  bool _sysFontActive = false;
  int _sysFontMatched = 0;
  int _sysFontTotal = 8;
  bool _fontGuardEnabled = false;
  bool _checkingSysFont = false;
  bool _hasAllFilesPerm = false;
  bool _hasAccessibilityPerm = false;
  bool _autoWatchdogSynced = false;
  bool _onnxLoaded = false;
  String _onnxSource = 'none';
  List<Map<String, dynamic>> _ocrSamples = const [];
  bool _loadingOcrSamples = false;
  bool _busyOcrSamples = false;
  bool _showOcrSampleList = false;

  @override
  void initState() {
    super.initState();
    _provider = widget.settings.apiProvider;
    _apiKeyCtrl = TextEditingController(text: widget.settings.apiKey);
    _modelCtrl = TextEditingController(text: widget.settings.modelName);
    _baseUrlCtrl = TextEditingController(text: widget.settings.customBaseUrl);
    _githubRepoCtrl = TextEditingController(text: widget.settings.githubRepo);
    _fontFamily = 'TaiSonLaQD1428';
    _fontSize = widget.settings.taiFontSize;
    _ttsSpeed = widget.settings.ttsSpeed;
    _ancientNoToneMode = widget.settings.ancientNoToneMode;
    _useOnlineAiOcr = widget.settings.useOnlineAiOcr;
    WidgetsBinding.instance.addObserver(this);
    _refreshImeStatus();
    _loadDeviceInfo();
    _refreshSystemFontStatus();
    _refreshAutoInstallPerms();
    _loadAutoUpdatePref();
    _refreshOcrSamples();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshImeStatus();
      _refreshSystemFontStatus();
      _refreshAutoInstallPerms();
      _refreshOcrSamples();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _baseUrlCtrl.dispose();
    _githubRepoCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshImeStatus() async {
    final enabled = await NativeBridgeService.isTaiKeyboardEnabled();
    if (mounted) setState(() => _imeEnabled = enabled);
  }

  Future<void> _refreshOcrSamples() async {
    if (mounted) setState(() => _loadingOcrSamples = true);
    try {
      final st = await NativeBridgeService.getOcrEngineStatus();
      final samples = await NativeBridgeService.listOcrTrainingSamples();
      if (!mounted) return;
      setState(() {
        _onnxLoaded = st['onnxLoaded'] == true;
        _onnxSource = (st['source'] ?? 'none').toString();
        _ocrSamples = samples;
        _loadingOcrSamples = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOcrSamples = false);
    }
  }

  Future<void> _exportOcrSamples() async {
    if (_busyOcrSamples) return;
    setState(() => _busyOcrSamples = true);
    try {
      final res = await NativeBridgeService.exportOcrTrainingSamplesZip();
      if (!mounted) return;
      final cnt = res['count'] ?? _ocrSamples.length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã xuất $cnt mẫu thành TaiSonLa_OCR_Samples.zip vào thư mục Download!'),
          backgroundColor: const Color(0xFF0E7C66),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busyOcrSamples = false);
    }
  }

  Future<void> _importOcrSamples() async {
    if (_busyOcrSamples) return;
    setState(() => _busyOcrSamples = true);
    try {
      final res = await NativeBridgeService.importOcrTrainingSamplesZip();
      await _refreshOcrSamples();
      if (!mounted) return;
      if (res['cancelled'] == true) return;
      final ok = res['ok'] == true;
      final msg = (res['message'] ?? (ok ? 'Đã nhập thêm mẫu học!' : 'Không nhập được mẫu')).toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: ok ? const Color(0xFF0E7C66) : Colors.redAccent,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busyOcrSamples = false);
    }
  }

  Future<void> _importOnnxModel() async {
    if (_busyOcrSamples) return;
    setState(() => _busyOcrSamples = true);
    try {
      final res = await NativeBridgeService.importOnnxOcrModel();
      await _refreshOcrSamples();
      if (!mounted) return;
      final ok = res['ok'] == true;
      final msg = (res['message'] ?? (ok ? 'Đã nạp model ONNX!' : 'Chưa nạp được model')).toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: ok ? const Color(0xFF0E7C66) : Colors.amber.shade800,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busyOcrSamples = false);
    }
  }

  Future<void> _deleteSingleOcrSample(String id) async {
    if (_busyOcrSamples) return;
    setState(() => _busyOcrSamples = true);
    try {
      await NativeBridgeService.deleteOcrTrainingSample(id);
      await _refreshOcrSamples();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã xóa mẫu đã chọn.'),
          duration: Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyOcrSamples = false);
    }
  }

  Future<void> _deduplicateOcrSamples() async {
    if (_busyOcrSamples) return;
    setState(() => _busyOcrSamples = true);
    try {
      final res = await NativeBridgeService.deduplicateOcrTrainingSamples();
      await _refreshOcrSamples();
      if (!mounted) return;
      final removed = (res['removed'] is num) ? (res['removed'] as num).toInt() : 0;
      final cnt = (res['count'] is num) ? (res['count'] as num).toInt() : _ocrSamples.length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            removed > 0
                ? 'Đã dọn $removed mẫu bị trùng (còn $cnt mẫu duy nhất)!'
                : 'Kho mẫu đang sạch, không có bản trùng lặp nào!',
          ),
          backgroundColor: const Color(0xFF0E7C66),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyOcrSamples = false);
    }
  }

  Future<void> _confirmClearAllOcrSamples() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa toàn bộ mẫu đã học?'),
        content: Text('Bạn có chắc muốn xóa tất cả ${_ocrSamples.length} mẫu OCR đã lưu/đã nhập trên máy? Hành động này không thể hoàn tác.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xóa tất cả'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busyOcrSamples = true);
    try {
      await NativeBridgeService.clearOcrTrainingSamples();
      await _refreshOcrSamples();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã xóa toàn bộ mẫu OCR đã học.')),
      );
    } finally {
      if (mounted) setState(() => _busyOcrSamples = false);
    }
  }

  Future<void> _loadDeviceInfo() async {
    final info = await NativeBridgeService.getDeviceBrandInfo();
    if (mounted) setState(() => _deviceInfo = info);
  }

  Future<void> _refreshAutoInstallPerms() async {
    final perms = await NativeBridgeService.getAutoInstallPermissions();
    if (!mounted) return;
    setState(() {
      _hasAllFilesPerm = perms['allFiles'] == true;
      _hasAccessibilityPerm = perms['accessibility'] == true;
    });
  }

  Future<void> _refreshSystemFontStatus() async {
    if (mounted) setState(() => _checkingSysFont = true);
    final st = await NativeBridgeService.checkSystemFontStatus();
    if (!mounted) return;
    setState(() {
      _sysFontActive = st['active'] == true;
      _sysFontMatched = (st['matchedGlyphs'] as num?)?.toInt() ?? 0;
      _sysFontTotal = (st['totalGlyphs'] as num?)?.toInt() ?? 8;
      _fontGuardEnabled = st['guardEnabled'] == true;
      if (_sysFontActive && !_fontGuardEnabled && !_autoWatchdogSynced) {
        _autoWatchdogSynced = true;
        NativeBridgeService.setFontGuardEnabled(true).then((ok) {
          if (mounted && ok) setState(() => _fontGuardEnabled = true);
        });
      }
      _checkingSysFont = false;
    });
  }

  Future<void> _toggleFontGuard(bool value) async {
    final ok = await NativeBridgeService.setFontGuardEnabled(value);
    if (!mounted) return;
    setState(() => _fontGuardEnabled = value && ok);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          value
              ? 'Đã bật tự động kiểm tra Font hệ thống (mỗi 6 giờ & sau khi khởi động lại máy)'
              : 'Đã tắt chế độ tự động kiểm tra Font hệ thống',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String get _deviceFamily => (_deviceInfo['deviceFamily'] ?? 'generic_android').toString();
  bool get _isRootedDevice => _deviceInfo['isRooted'] == true;
  String get _displayModel {
    final dm = (_deviceInfo['displayModel'] ?? '').toString().trim();
    return dm.isNotEmpty ? dm : _detectedBrandLabel;
  }

  String get _autoMethodSummary {
    if (_isRootedDevice) return 'Phát hiện máy đã Root → Cài trực tiếp qua Module Magisk / KernelSU (.zip)';
    switch (_deviceFamily) {
      case 'xiaomi_hyperos':
        return 'Phát hiện Xiaomi / Redmi / HyperOS → Tạo gói Sao lưu (.bak) không cần zFont 3';
      case 'samsung_oneui':
        return 'Phát hiện Samsung One UI → Xuất font .ttf & mở cài đặt Phông chữ / zFont 3';
      case 'oppo_realme_oneplus':
        return 'Phát hiện OPPO / Realme / OnePlus → Xuất font .ttf & hỗ trợ vùng Myanmar (ký tự Dai)';
      case 'vivo_iqoo':
        return 'Phát hiện Vivo / iQOO → Xuất font .ttf & áp dụng qua iTheme / zFont 3';
      case 'huawei_honor':
        return 'Phát hiện Huawei / Honor → Xuất font .ttf & áp dụng qua Chủ đề / zFont 3';
      default:
        return 'Tự động xuất bộ font TaiSonLaQD1428 (.ttf) kèm hướng dẫn cho máy Android';
    }
  }

  Future<void> _autoInstallFontForDetectedDevice() async {
    if (_busyFontPkg) return;
    if (_isRootedDevice) {
      await _runFontInstallerAction(() => NativeBridgeService.exportMagiskModule(shareAfter: true));
      return;
    }
    switch (_deviceFamily) {
      case 'xiaomi_hyperos':
        await _installHyperOsBackupFont();
        return;
      case 'samsung_oneui':
        await _runGuidedBrandInstall(
          title: 'Cài Font tự động cho Samsung ($_displayModel)',
          steps: '1. Font TaiSonLaQD1428-Regular.ttf đã được lưu vào Download/ThaiSonLa_Fonts.\n'
              '2. Bấm "Mở zFont 3" (hoặc cài zFont 3 miễn phí) → chọn mục Local → chọn file TaiSonLaQD1428-Regular.ttf → Apply → chọn One UI (Samsung Cloud Backup).\n'
              '3. Hoặc bấm "Cài đặt Phông chữ" để chọn font đã cài trên máy.',
          primaryLabel: _hasZFont ? 'Gửi thẳng zFont 3' : 'Mở Cài đặt Phông chữ',
          onPrimary: () => _hasZFont
              ? NativeBridgeService.openFontInZFontOrShare('assets/fonts/TaiSonLaQD1428-Regular.ttf', 'TaiSonLaQD1428-Regular.ttf')
              : NativeBridgeService.openSystemFontSettings(),
          secondaryLabel: 'Cài đặt Phông chữ',
          onSecondary: () => NativeBridgeService.openSystemFontSettings(),
        );
        return;
      case 'oppo_realme_oneplus':
        await _runGuidedBrandInstall(
          title: 'Cài Font tự động cho $_displayModel (ColorOS)',
          steps: '1. Font TaiSonLaQD1428-Regular.ttf đã được lưu vào Download/ThaiSonLa_Fonts.\n'
              '2. Gửi font sang zFont 3 → chọn Apply (Method Support Dai Characters).\n'
              '3. Vào Cài đặt → Ngôn ngữ & Khu vực → đổi Khu vực sang Myanmar → bật "Hỗ trợ ký tự Dai" trong Cài đặt Màn hình.',
          primaryLabel: _hasZFont ? 'Gửi thẳng zFont 3' : 'Mở Ngôn ngữ & Khu vực',
          onPrimary: () => _hasZFont
              ? NativeBridgeService.openFontInZFontOrShare('assets/fonts/TaiSonLaQD1428-Regular.ttf', 'TaiSonLaQD1428-Regular.ttf')
              : NativeBridgeService.openRegionSettings(),
          secondaryLabel: 'Mở Ngôn ngữ & Khu vực',
          onSecondary: () => NativeBridgeService.openRegionSettings(),
        );
        return;
      case 'vivo_iqoo':
      case 'huawei_honor':
        await _runGuidedBrandInstall(
          title: 'Cài Font tự động cho $_displayModel',
          steps: '1. Font TaiSonLaQD1428-Regular.ttf đã được lưu vào Download/ThaiSonLa_Fonts.\n'
              '2. Bấm nút bên dưới để gửi thẳng sang zFont 3 (tự tạo gói iTheme / Chủ đề cho máy) và bấm Áp dụng.',
          primaryLabel: _hasZFont ? 'Gửi thẳng zFont 3' : 'Tải zFont 3',
          onPrimary: () => _hasZFont
              ? NativeBridgeService.openFontInZFontOrShare('assets/fonts/TaiSonLaQD1428-Regular.ttf', 'TaiSonLaQD1428-Regular.ttf')
              : NativeBridgeService.openUrl('https://play.google.com/store/apps/details?id=com.htetznaing.zfont2'),
          secondaryLabel: 'Cài đặt Phông chữ',
          onSecondary: () => NativeBridgeService.openSystemFontSettings(),
        );
        return;
      default:
        await _runGuidedBrandInstall(
          title: 'Cài Font cho $_displayModel',
          steps: '1. Font TaiSonLaQD1428-Regular.ttf đã được lưu vào Download/ThaiSonLa_Fonts.\n'
              '2. Android gốc cần dùng zFont 3 (nếu hãng hỗ trợ) hoặc Module Magisk (.zip) nếu máy đã Root.',
          primaryLabel: _hasZFont ? 'Gửi thẳng zFont 3' : 'Mở Cài đặt Phông chữ',
          onPrimary: () => _hasZFont
              ? NativeBridgeService.openFontInZFontOrShare('assets/fonts/TaiSonLaQD1428-Regular.ttf', 'TaiSonLaQD1428-Regular.ttf')
              : NativeBridgeService.openSystemFontSettings(),
          secondaryLabel: 'Tạo Magisk .zip',
          onSecondary: () => NativeBridgeService.exportMagiskModule(shareAfter: true),
        );
    }
  }

  Future<void> _runGuidedBrandInstall({
    required String title,
    required String steps,
    required String primaryLabel,
    required Future<dynamic> Function() onPrimary,
    required String secondaryLabel,
    required Future<dynamic> Function() onSecondary,
  }) async {
    setState(() => _busyFontPkg = true);
    try {
      await NativeBridgeService.saveFontToDownloads('assets/fonts/TaiSonLaQD1428-Regular.ttf', 'TaiSonLaQD1428-Regular.ttf');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
          content: Text(steps, style: const TextStyle(fontSize: 12.5, height: 1.45)),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Đóng')),
            OutlinedButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                onSecondary();
              },
              child: Text(secondaryLabel),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                onPrimary();
              },
              child: Text(primaryLabel),
            ),
          ],
        ),
      );
      await _refreshSystemFontStatus();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi xuất font: ${e.toString().replaceFirst("Exception: ", "")}')),
      );
    } finally {
      if (mounted) setState(() => _busyFontPkg = false);
    }
  }

  Future<void> _installHyperOsBackupFont() async {
    if (_busyFontPkg) return;
    setState(() => _busyFontPkg = true);
    try {
      await _refreshAutoInstallPerms();
      if (!mounted) return;

      // Nếu đã đủ cả 2 quyền tự động -> chạy thẳng 1 chạm không cần hiện hộp thoại hướng dẫn thủ công
      if (_hasAllFilesPerm && _hasAccessibilityPerm) {
        final res = await NativeBridgeService.startAutoHyperOsFontInstall();
        if (!mounted) return;
        setState(() => _fontGuardEnabled = true);
        final inAllBackup = res['inAllBackup'] == true;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              inAllBackup
                  ? 'Đã ghi thẳng vào MIUI/backup và bật Trợ lý tự động khôi phục + áp dụng Font!'
                  : 'Đang mở Sao lưu máy và chạy Trợ lý tự động cài Font...',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
        await _refreshSystemFontStatus();
        return;
      }

      // Chưa đủ quyền tự động -> hiện bảng cấp quyền 1 chạm (không cần chép file tay hay bấm 3 bước tay)
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) {
            Future<void> recheck() async {
              await _refreshAutoInstallPerms();
              setDlgState(() {});
            }

            return AlertDialog(
              title: const Text(
                'Tự động hóa cài Font HyperOS / MIUI',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Cấp 2 quyền dưới đây 1 lần duy nhất để ứng dụng tự ghi thẳng gói Font vào MIUI/backup, tự khôi phục, tự áp dụng trong Chủ đề và tự bật giám sát Font:',
                      style: TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _hasAllFilesPerm ? const Color(0xFFEAF7EE) : AppTheme.softIndigo,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _hasAllFilesPerm ? Icons.check_circle_rounded : Icons.folder_open_rounded,
                            color: _hasAllFilesPerm ? const Color(0xFF137333) : AppTheme.primaryIndigo,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('1. Tự ghi thẳng MIUI/backup', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                Text('Không cần tự chép từ thư mục Download', style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          _hasAllFilesPerm
                              ? const Text('Đã cấp', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF137333)))
                              : OutlinedButton(
                                  onPressed: () async {
                                    await NativeBridgeService.openAllFilesPermissionSettings();
                                    await Future<void>.delayed(const Duration(milliseconds: 600));
                                    await recheck();
                                  },
                                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                                  child: const Text('Cấp quyền', style: TextStyle(fontSize: 12)),
                                ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _hasAccessibilityPerm ? const Color(0xFFEAF7EE) : AppTheme.softIndigo,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _hasAccessibilityPerm ? Icons.check_circle_rounded : Icons.smart_toy_rounded,
                            color: _hasAccessibilityPerm ? const Color(0xFF137333) : AppTheme.primaryIndigo,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('2. Trợ lý tự bấm Khôi phục & Chủ đề', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                Text('Bật "Trợ lý tự động cài Font Chữ Thái Sơn La"', style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          _hasAccessibilityPerm
                              ? const Text('Đã bật', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF137333)))
                              : OutlinedButton(
                                  onPressed: () async {
                                    await NativeBridgeService.openAccessibilitySettings();
                                    await Future<void>.delayed(const Duration(milliseconds: 600));
                                    await recheck();
                                  },
                                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                                  child: const Text('Bật trợ lý', style: TextStyle(fontSize: 12)),
                                ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: recheck,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Kiểm tra lại quyền', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Đóng')),
                OutlinedButton(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    await NativeBridgeService.exportHyperOsBackupPackage();
                    await NativeBridgeService.setFontGuardEnabled(true);
                    if (mounted) setState(() => _fontGuardEnabled = true);
                    await NativeBridgeService.openMiuiBackupSettings();
                  },
                  child: const Text('Mở Sao lưu ngay'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    await recheck();
                    if (!ctx.mounted) return;
                    Navigator.of(ctx).pop();
                    final res = await NativeBridgeService.startAutoHyperOsFontInstall();
                    if (!mounted) return;
                    setState(() => _fontGuardEnabled = true);
                    final inAll = res['inAllBackup'] == true;
                    final auto = res['autoStarted'] == true;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          auto
                              ? (inAll
                                  ? 'Đã ghi thẳng MIUI/backup & khởi chạy Trợ lý tự động cài Font!'
                                  : 'Đang chạy Trợ lý tự động cài Font...')
                              : (inAll
                                  ? 'Đã ghi thẳng vào MIUI/backup/AllBackup/ChuThaiSonLa_Font! Hãy chọn khôi phục.'
                                  : 'Đã xuất gói sao lưu và mở Sao lưu máy.'),
                        ),
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  },
                  child: const Text('Tự động cài ngay'),
                ),
              ],
            );
          },
        ),
      );
      await _refreshSystemFontStatus();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi tự động cài Font: ${e.toString().replaceFirst("Exception: ", "")}')),
      );
    } finally {
      if (mounted) setState(() => _busyFontPkg = false);
    }
  }

  String get _detectedBrandLabel {
    final manu = (_deviceInfo['manufacturer'] ?? '').toString().toLowerCase();
    final brand = (_deviceInfo['brand'] ?? '').toString().toLowerCase();
    final combined = '$manu $brand';
    if (combined.contains('xiaomi') || combined.contains('redmi') || combined.contains('poco')) {
      return 'Xiaomi / Redmi / POCO';
    }
    if (combined.contains('samsung')) return 'Samsung (One UI)';
    if (combined.contains('oppo') || combined.contains('realme') || combined.contains('oneplus')) {
      return 'OPPO / Realme / OnePlus';
    }
    if (combined.contains('vivo') || combined.contains('iqoo')) return 'Vivo / iQOO';
    if (manu.isNotEmpty) return manu.toUpperCase();
    return 'Android';
  }

  bool get _isXiaomiDevice {
    final combined =
        '${_deviceInfo['manufacturer'] ?? ''} ${_deviceInfo['brand'] ?? ''}'.toLowerCase();
    return combined.contains('xiaomi') || combined.contains('redmi') || combined.contains('poco');
  }

  bool get _hasZFont => _deviceInfo['hasZFont'] == true;

  void _save() {
    TaiSpeechService.setDefaultRate(_ttsSpeed);
    final updated = widget.settings.copyWith(
      apiProvider: _provider,
      apiKey: _apiKeyCtrl.text.trim(),
      modelName: _modelCtrl.text.trim(),
      customBaseUrl: _baseUrlCtrl.text.trim(),
      githubRepo: _githubRepoCtrl.text.trim(),
      taiFontFamily: _fontFamily,
      taiFontSize: _fontSize,
      ttsSpeed: _ttsSpeed,
      ancientNoToneMode: _ancientNoToneMode,
      useOnlineAiOcr: _useOnlineAiOcr,
    );
    widget.onSaveSettings(updated);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã lưu cài đặt thành công!'), duration: Duration(seconds: 2)),
    );
  }

  Future<void> _testApi() async {
    setState(() {
      _testingApi = true;
      _testResult = null;
    });
    final candidate = widget.settings.copyWith(
      apiProvider: _provider,
      apiKey: _apiKeyCtrl.text.trim(),
      modelName: _modelCtrl.text.trim(),
      customBaseUrl: _baseUrlCtrl.text.trim(),
    );
    try {
      final msg = await AiOcrService.testConnection(candidate);
      final count = candidate.apiKeysList.length;
      if (mounted) {
        setState(() => _testResult = '✓ $msg (${count > 1 ? 'Đang có $count key xoay vòng' : '1 key'})');
      }
    } catch (e) {
      if (mounted) setState(() => _testResult = '✗ ${e.toString().replaceFirst('Exception: ', '')}');
    } finally {
      if (mounted) setState(() => _testingApi = false);
    }
  }

  Future<void> _loadAutoUpdatePref() async {
    final enabled = await AppUpdateService.isAutoDownloadEnabled();
    if (mounted) setState(() => _autoDownloadUpdate = enabled);
  }

  Future<void> _toggleAutoDownloadUpdate(bool val) async {
    setState(() => _autoDownloadUpdate = val);
    await AppUpdateService.setAutoDownloadEnabled(val);
  }

  Future<void> _checkAppUpdate() async {
    setState(() {
      _checkingUpdate = true;
      _updateMsg = null;
    });
    try {
      final info = await AppUpdateService.checkForUpdate(ignoreSkipped: true);
      if (!mounted) return;
      if (info != null) {
        final ready = await AppUpdateService.syncDownloadState(info);
        if (!mounted) return;
        setState(() {
          _foundUpdate = info;
          _updateMsg = ready
              ? 'Đã tải sẵn bản mới v${info.version} — bấm Cài đặt ngay!'
              : 'Có phiên bản mới v${info.version} (hiện tại v$kAppVersion).';
        });
        if (!ready && _autoDownloadUpdate) {
          // Bắt đầu tải ngầm song song, đồng thời mở ngay hộp thoại để người dùng theo dõi hoặc Thu gọn
          AppUpdateService.prepareAutoDownload(info);
        }
        await AppUpdateService.showUpdateDialog(context, info);
      } else {
        setState(() => _updateMsg = 'Bạn đang ở phiên bản mới nhất (v$kAppVersion).');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Bạn đang ở phiên bản mới nhất (v$kAppVersion)'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _updateMsg = 'Không kiểm tra được lúc này, vui lòng thử lại sau.');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không kiểm tra được phiên bản mới lúc này, vui lòng thử lại sau.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _exportFont(String assetPath, String fileName, {bool share = false}) async {
    try {
      if (share) {
        await NativeBridgeService.shareFontFile(assetPath, fileName);
      } else {
        final msg = await NativeBridgeService.saveFontToDownloads(assetPath, fileName);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi xuất font: ${e.toString().replaceFirst('Exception: ', '')}')),
        );
      }
    }
  }

  Future<void> _runFontInstallerAction(Future<String> Function() action) async {
    if (_busyFontPkg) return;
    setState(() => _busyFontPkg = true);
    try {
      final msg = await action();
      if (mounted && msg.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _busyFontPkg = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 1. BÀN PHÍM HỆ THỐNG ANDROID (IME)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.keyboard_alt_rounded, color: AppTheme.primaryIndigo),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Bàn phím chữ Thái Sơn La trên điện thoại',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _imeEnabled ? const Color(0xFFE6F6EC) : const Color(0xFFFFF4DC),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _imeEnabled ? 'Đã bật' : 'Chưa bật',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _imeEnabled ? const Color(0xFF136F3A) : const Color(0xFF8A5A00),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Bàn phím hệ thống "Bàn phím Chữ Thái Sơn La - DNT" hiển thị chính xác bộ chữ trích xuất từ tài liệu chữ Thái Sơn La, có thanh gợi ý từ Thái thông minh và đủ 4 tầng phím để gõ trong Zalo, Facebook, Word...',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textDark),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          await NativeBridgeService.openKeyboardSettings();
                          await Future.delayed(const Duration(seconds: 1));
                          await _refreshImeStatus();
                        },
                        icon: const Icon(Icons.settings_input_component, size: 17),
                        label: const Text('Bước 1: Bật bàn phím', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await NativeBridgeService.showKeyboardPicker();
                          await _refreshImeStatus();
                        },
                        icon: const Icon(Icons.swap_horiz, size: 17),
                        label: const Text('Bước 2: Chọn gõ', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 2. CÀI ĐẶT FONT CHO GIAO DIỆN MÁY (HIỂN THỊ Ở ZALO, FACEBOOK, APP KHÁC)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.phonelink_setup_rounded, color: AppTheme.primaryIndigo),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Cài Font cho giao diện máy (Zalo, App khác)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.softIndigo,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _detectedBrandLabel,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryIndigo,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Bộ font TaiSonLaQD1428 đã tích hợp sẵn chữ tiếng Việt có dấu + số 0–9 nên khi áp dụng toàn hệ thống sẽ không lỗi font tiếng Việt. Chọn 1 chạm theo máy của bạn:',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textDark),
                ),
                const SizedBox(height: 10),

                // Trạng thái Font hệ thống trực tiếp + Duy trì chống HyperOS tự reset
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _sysFontActive ? const Color(0xFFEAF7EE) : const Color(0xFFFFF7E6),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _sysFontActive ? const Color(0xFF81C784) : const Color(0xFFFFCC80),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _sysFontActive ? Icons.verified_rounded : Icons.warning_amber_rounded,
                            color: _sysFontActive ? const Color(0xFF1B7A3E) : const Color(0xFFC66900),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _sysFontActive
                                  ? 'Font hệ thống đang hiển thị Chữ Thái ($_sysFontMatched/$_sysFontTotal)'
                                  : 'Hệ thống chưa có Font Chữ Thái ($_sysFontMatched/$_sysFontTotal)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _sysFontActive ? const Color(0xFF1B7A3E) : const Color(0xFF9A5000),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Kiểm tra lại ngay',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            icon: _checkingSysFont
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.refresh_rounded, size: 19),
                            onPressed: _checkingSysFont ? null : _refreshSystemFontStatus,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Hiển thị thực tế ngoài Zalo:', style: TextStyle(fontSize: 10.5, color: AppTheme.textMuted)),
                                  SizedBox(height: 2),
                                  Text(
                                    'ꪹꪣꪉ ꪬꪹꪱ • ꪚꪮꪀ ꪚꪱꪙ',
                                    style: TextStyle(fontSize: 18, color: AppTheme.textDark),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Font chuẩn trong app:', style: TextStyle(fontSize: 10.5, color: AppTheme.textMuted)),
                                  const SizedBox(height: 2),
                                  Text(
                                    'ꪹꪣꪉ ꪬꪹꪱ • ꪚꪮꪀ ꪚꪱꪙ',
                                    style: TextStyle(fontFamily: _fontFamily, fontSize: 18, color: AppTheme.primaryIndigo),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text(
                          'Duy trì & tự kiểm tra Font hệ thống',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text(
                          'Tự kiểm tra mỗi 6 giờ và sau khi khởi động lại; báo ngay để khôi phục 1 chạm nếu HyperOS tự đặt lại font gốc.',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        value: _fontGuardEnabled,
                        onChanged: _toggleFontGuard,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Tự động nhận diện hãng/dòng máy & chọn đúng phương pháp cài Font 1 chạm
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.softIndigo.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.smartphone_rounded, size: 16, color: AppTheme.primaryIndigo),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Thiết bị: $_displayModel (Android ${(_deviceInfo['androidRelease'] ?? '').toString()})',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _autoMethodSummary,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textDark, height: 1.35),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryIndigo,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          onPressed: _busyFontPkg ? null : _autoInstallFontForDetectedDevice,
                          icon: _busyFontPkg
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.auto_awesome_rounded, size: 19),
                          label: Text(
                            'Cài Font tự động cho $_displayModel',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                // Tùy chọn cài thủ công cho các hãng khác (thu gọn cho gọn gàng)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 6),
                  title: const Text(
                    'Tùy chọn cài thủ công / hãng khác',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textMuted),
                  ),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busyFontPkg ? null : _installHyperOsBackupFont,
                            icon: const Icon(Icons.backup_rounded, size: 16),
                            label: const Text('Gói .bak HyperOS', style: TextStyle(fontSize: 11.5)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busyFontPkg
                                ? null
                                : () => _runFontInstallerAction(() => NativeBridgeService.exportXiaomiMtz(openAfter: true)),
                            icon: const Icon(Icons.palette_rounded, size: 16),
                            label: const Text('Gói .mtz Xiaomi', style: TextStyle(fontSize: 11.5)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busyFontPkg
                                ? null
                                : () => _runFontInstallerAction(
                                      () => NativeBridgeService.openFontInZFontOrShare(
                                        'assets/fonts/TaiSonLaQD1428-Regular.ttf',
                                        'TaiSonLaQD1428-Regular.ttf',
                                      ),
                                    ),
                            icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                            label: Text(_hasZFont ? 'Gửi zFont 3' : 'Chia sẻ .ttf', style: const TextStyle(fontSize: 11.5)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busyFontPkg
                                ? null
                                : () => _runFontInstallerAction(() => NativeBridgeService.exportMagiskModule(shareAfter: true)),
                            icon: const Icon(Icons.security_rounded, size: 16),
                            label: const Text('Root Magisk .zip', style: TextStyle(fontSize: 11.5)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            onPressed: () => NativeBridgeService.openMiuiBackupSettings(),
                            icon: const Icon(Icons.restore_rounded, size: 15),
                            label: const Text('Sao lưu máy', style: TextStyle(fontSize: 11.5)),
                          ),
                        ),
                        Expanded(
                          child: TextButton.icon(
                            onPressed: () => NativeBridgeService.openThemesApp(),
                            icon: const Icon(Icons.palette_outlined, size: 15),
                            label: const Text('Chủ đề', style: TextStyle(fontSize: 11.5)),
                          ),
                        ),
                        Expanded(
                          child: TextButton.icon(
                            onPressed: () => NativeBridgeService.openSystemFontSettings(),
                            icon: const Icon(Icons.text_fields_rounded, size: 15),
                            label: const Text('Phông chữ', style: TextStyle(fontSize: 11.5)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E8),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEBD08A)),
                  ),
                  child: const Text(
                    'Mẹo: Trên Android chưa Root, hệ điều hành không cho app tự ghi đè font hệ thống ngầm. Bạn chỉ cần nhấn nút trên để mở gói font qua Chủ đề (Xiaomi) hoặc zFont 3 (Samsung/OPPO/Vivo/HyperOS) rồi bấm Áp dụng. Nếu muốn gửi sang Zalo mà người nhận chưa cài font, dùng nút "Xuất ảnh PNG" ở tab Gõ & Dịch.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF5A3B00)),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 3. BỘ FONT CHỮ TRÍCH XUẤT TỪ TÀI LIỆU chữ Thái Sơn La & GIỌNG ĐỌC TTS NGOẠI TUYẾN
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.font_download_rounded, color: AppTheme.primaryIndigo),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Bộ Font chữ Thái Sơn La (trích xuất từ tài liệu) & Đọc TTS',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF8F3),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '\uAADE \uAAB9\uAAA2\uAA89 \uAAB9\uAAAC\uAAB1 \uAABC\uAA95 \uAA92\uAABE \uAA8F\uAABF\uAAAB\uAA99 \uAAA9\uAAB1 \uAADF',
                        style: TextStyle(
                          fontFamily: _fontFamily,
                          fontSize: _fontSize,
                          color: AppTheme.primaryIndigo,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Font TaiSonLaQD1428 — Vector hóa trực tiếp từng ký tự từ Bộ chữ cổ truyền dân tộc Thái tỉnh Sơn La (chữ Thái Sơn La/QĐ-UBND 2013)',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('Cỡ chữ: ${_fontSize.round()} pt', style: const TextStyle(fontSize: 13)),
                    Expanded(
                      child: Slider(
                        min: 18,
                        max: 36,
                        divisions: 9,
                        value: _fontSize,
                        onChanged: (v) => setState(() => _fontSize = v),
                        onChangeEnd: (_) => _save(),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text('Tốc độ đọc TTS:', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SegmentedButton<double>(
                        segments: const [
                          ButtonSegment(value: 0.34, label: Text('Chậm', style: TextStyle(fontSize: 11.5))),
                          ButtonSegment(value: 0.45, label: Text('Vừa', style: TextStyle(fontSize: 11.5))),
                          ButtonSegment(value: 0.56, label: Text('Nhanh', style: TextStyle(fontSize: 11.5))),
                        ],
                        selected: {_ttsSpeed},
                        onSelectionChanged: (s) {
                          setState(() => _ttsSpeed = s.first);
                          _save();
                        },
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mặc định xuất chữ Thái cổ (không dấu thanh)', style: TextStyle(fontSize: 13)),
                  subtitle: const Text('Tắt để hiển thị đầy đủ dấu Mai siêng 1, 2', style: TextStyle(fontSize: 11.5)),
                  value: _ancientNoToneMode,
                  onChanged: (v) {
                    setState(() => _ancientNoToneMode = v);
                    _save();
                  },
                ),
                const Divider(height: 16),
                const Text('Xuất tệp Font (.ttf) thủ công vào Download:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                _fontExportRow(
                  title: 'TaiSonLaQD1428-Regular.ttf',
                  subtitle: 'Đủ 70 chữ Thái chữ Thái Sơn La + Tiếng Việt có dấu + Số 0–9',
                  assetPath: 'assets/fonts/TaiSonLaQD1428-Regular.ttf',
                  fileName: 'TaiSonLaQD1428-Regular.ttf',
                ),
                const SizedBox(height: 6),
                _fontExportRow(
                  title: 'TaiSonLaQD1428-Bold.ttf',
                  subtitle: 'Nét đậm đủ chữ Thái chữ Thái Sơn La + Tiếng Việt + Số 0–9',
                  assetPath: 'assets/fonts/TaiSonLaQD1428-Bold.ttf',
                  fileName: 'TaiSonLaQD1428-Bold.ttf',
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 3B. QUẢN LÝ MẪU AI ONNX OCR ĐÃ HỌC (XUẤT / NHẬP THÊM / XÓA)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome_rounded, color: Color(0xFF0E7C66)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Mẫu AI ONNX OCR đã học',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E7C66).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_ocrSamples.length} mẫu',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0E7C66),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _onnxLoaded
                      ? 'Lõi AI ONNX CTC (${_onnxSource == "imported" ? "đã nạp bản mới" : "sẵn"}) • Lưu các ảnh dòng chữ Thái & nhãn chuẩn bạn đã bấm "Duyệt & Tự học" trong tab Quét OCR.'
                      : 'Lưu các ảnh dòng chữ Thái & nhãn chuẩn bạn đã duyệt để xuất gói .zip huấn luyện hoặc nhập thêm mẫu đã học từ máy khác.',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textMuted, height: 1.4),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: (_busyOcrSamples || _ocrSamples.isEmpty) ? null : _exportOcrSamples,
                      icon: const Icon(Icons.archive_outlined, size: 17),
                      label: Text('Xuất mẫu (${_ocrSamples.length})', style: const TextStyle(fontSize: 12.5)),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busyOcrSamples ? null : _importOcrSamples,
                      icon: const Icon(Icons.file_upload_outlined, size: 17),
                      label: const Text('Học thêm (Nhập .zip)', style: const TextStyle(fontSize: 12.5)),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busyOcrSamples ? null : _importOnnxModel,
                      icon: const Icon(Icons.memory_rounded, size: 17),
                      label: const Text('Nạp model ONNX', style: const TextStyle(fontSize: 12.5)),
                    ),
                    if (_ocrSamples.length >= 2)
                      OutlinedButton.icon(
                        onPressed: _busyOcrSamples ? null : _deduplicateOcrSamples,
                        icon: const Icon(Icons.cleaning_services_outlined, size: 17),
                        label: const Text('Lọc trùng', style: TextStyle(fontSize: 12.5)),
                      ),
                    if (_ocrSamples.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: _busyOcrSamples ? null : _confirmClearAllOcrSamples,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent),
                        ),
                        icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                        label: const Text('Xóa tất cả', style: const TextStyle(fontSize: 12.5)),
                      ),
                  ],
                ),
                if (_loadingOcrSamples) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(minHeight: 2),
                ],
                if (_ocrSamples.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _showOcrSampleList = !_showOcrSampleList),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            _showOcrSampleList ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                            size: 20,
                            color: AppTheme.primaryIndigo,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _showOcrSampleList
                                ? 'Ẩn danh sách mẫu đã lưu'
                                : 'Xem & xóa từng mẫu đã lưu (${_ocrSamples.length})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryIndigo,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showOcrSampleList) ...[
                    const SizedBox(height: 6),
                    ..._ocrSamples.take(40).map((s) {
                      final sid = (s['id'] ?? '').toString();
                      final lbl = (s['label'] ?? '').toString();
                      final imgPath = (s['imagePath'] ?? '').toString();
                      final isImported = sid.startsWith('imp_');
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF8F3),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (imgPath.isNotEmpty && File(imgPath).existsSync())
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: Image.file(
                                  File(imgPath),
                                  width: 72,
                                  height: 36,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    lbl.isNotEmpty ? lbl : '(trống)',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: _fontFamily,
                                      fontSize: 18,
                                      height: 1.3,
                                      color: AppTheme.textDark,
                                    ),
                                  ),
                                  Text(
                                    isImported ? 'Mẫu đã nhập' : 'Tự học trong app',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: isImported ? AppTheme.primaryIndigo : const Color(0xFF0E7C66),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Xóa mẫu này',
                              visualDensity: VisualDensity.compact,
                              onPressed: _busyOcrSamples ? null : () => _deleteSingleOcrSample(sid),
                              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: Colors.redAccent),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 4. TÙY CHỌN NÂNG CAO: TĂNG CƯỜNG AI TRỰC TUYẾN (KHÔNG BẮT BUỘC)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.offline_bolt_rounded, color: Color(0xFF136F3A)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Chế độ Quét OCR & Tùy chọn AI (Không bắt buộc)',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bật tăng cường AI trực tuyến cho chữ viết tay khó', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Mặc định TẮT: Ứng dụng quét OCR, phiên âm, đánh vần và đọc phát âm 100% ngoại tuyến không cần API Key.', style: TextStyle(fontSize: 11.5)),
                  value: _useOnlineAiOcr,
                  onChanged: (v) {
                    setState(() => _useOnlineAiOcr = v);
                    _save();
                  },
                ),
                if (_useOnlineAiOcr) ...[
                  const Divider(height: 14),
                  DropdownButtonFormField<String>(
                    value: _provider,
                    decoration: const InputDecoration(labelText: 'Nhà cung cấp AI'),
                    items: const [
                      DropdownMenuItem(value: 'gemini', child: Text('Google Gemini')),
                      DropdownMenuItem(value: 'openai', child: Text('OpenAI (GPT-4o / GPT-4o-mini)')),
                      DropdownMenuItem(value: 'custom', child: Text('API Tương thích OpenAI (Custom URL)')),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _provider = v;
                        if (v == 'gemini' && !_modelCtrl.text.startsWith('gemini')) {
                          _modelCtrl.text = 'gemini-2.5-flash';
                        } else if (v == 'openai' && _modelCtrl.text.startsWith('gemini')) {
                          _modelCtrl.text = 'gpt-4o-mini';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _apiKeyCtrl,
                    obscureText: _obscureKey,
                    maxLines: _obscureKey ? 1 : 3,
                    decoration: InputDecoration(
                      labelText: 'API Key (tùy chọn, hỗ trợ nhiều key xoay vòng)',
                      hintText: _provider == 'gemini' ? 'AIzaSy...' : 'sk-...',
                      suffixIcon: IconButton(
                        icon: Icon(_obscureKey ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _modelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên Model Vision',
                      hintText: 'gemini-2.5-flash hoặc gpt-4o-mini',
                    ),
                  ),
                  if (_provider == 'custom') ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _baseUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Custom Base URL',
                        hintText: 'https://api.openai.com/v1',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _testingApi ? null : _testApi,
                          icon: _testingApi
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.wifi_tethering, size: 17),
                          label: const Text('Kiểm tra API'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _save,
                          icon: const Icon(Icons.save_rounded, size: 17),
                          label: const Text('Lưu cài đặt'),
                        ),
                      ),
                    ],
                  ),
                  if (_testResult != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _testResult!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _testResult!.startsWith('✓') ? const Color(0xFF136F3A) : Colors.redAccent,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 5. KIỂM TRA CẬP NHẬT GITHUB RELEASES
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: ValueListenableBuilder<AppUpdateDownloadState>(
              valueListenable: AppUpdateService.downloadState,
              builder: (context, dlState, _) {
                final hasFound = _foundUpdate != null;
                final sameVer = hasFound && dlState.version == _foundUpdate!.version;
                final isDl = sameVer && dlState.isDownloading;
                final isReady = sameVer && dlState.isReady && !isDl;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.system_update_rounded, color: AppTheme.primaryIndigo),
                        SizedBox(width: 8),
                        Text(
                          'Cập nhật phiên bản mới',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _autoDownloadUpdate,
                      onChanged: _toggleAutoDownloadUpdate,
                      title: const Text(
                        'Tự động tải phiên bản mới',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Tự tải sẵn bản cập nhật ở nền và nhắc bạn ấn nút Cập nhật để cài đặt',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _checkingUpdate ? null : _checkAppUpdate,
                            icon: _checkingUpdate
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.refresh_rounded, size: 17),
                            label: Text(_checkingUpdate ? 'Đang kiểm tra...' : 'Kiểm tra phiên bản mới'),
                          ),
                        ),
                        if (hasFound) ...[
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: () => AppUpdateService.showUpdateDialog(context, _foundUpdate!),
                            icon: Icon(
                              isDl
                                  ? Icons.downloading_rounded
                                  : (isReady ? Icons.install_mobile_rounded : Icons.system_update_rounded),
                              size: 16,
                            ),
                            label: Text(
                              isDl ? '${dlState.percent}%' : (isReady ? 'Cài đặt ngay' : 'Cập nhật'),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (isDl) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: dlState.percent > 0 ? dlState.percent / 100.0 : null,
                        minHeight: 5,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Đang tải bản cập nhật v${_foundUpdate!.version}: ${dlState.percent}%',
                        style: const TextStyle(fontSize: 12, color: AppTheme.primaryIndigo, fontWeight: FontWeight.w600),
                      ),
                    ] else if (_updateMsg != null) ...[
                      const SizedBox(height: 6),
                      Text(_updateMsg!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ],
                  ],
                );
              },
            ),
          ),
        ),

        const SizedBox(height: 18),

        const Center(
          child: Text(
            'Chữ Thái Sơn La - DNT • Phiên bản v$kAppVersion\nZalo: 0345511996',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppTheme.textMuted, height: 1.5),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _fontExportRow({
    required String title,
    required String subtitle,
    required String assetPath,
    required String fileName,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                Text(subtitle, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Lưu vào Download',
            onPressed: () => _exportFont(assetPath, fileName, share: false),
            icon: const Icon(Icons.download_rounded, color: AppTheme.primaryIndigo),
          ),
          IconButton(
            tooltip: 'Chia sẻ file .ttf',
            onPressed: () => _exportFont(assetPath, fileName, share: true),
            icon: const Icon(Icons.share_rounded, color: AppTheme.accentGold),
          ),
        ],
      ),
    );
  }
}
