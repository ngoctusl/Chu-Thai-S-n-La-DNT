import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_version.dart';
import '../models/app_models.dart';
import '../services/ai_ocr_service.dart';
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

class _SettingsScreenState extends State<SettingsScreen> {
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
  String? _updateUrl;
  bool _imeEnabled = false;
  bool _busyFontPkg = false;
  Map<String, dynamic> _deviceInfo = {};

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
    _refreshImeStatus();
    _loadDeviceInfo();
  }

  @override
  void dispose() {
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

  Future<void> _loadDeviceInfo() async {
    final info = await NativeBridgeService.getDeviceBrandInfo();
    if (mounted) setState(() => _deviceInfo = info);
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

  Future<void> _checkGithubUpdate() async {
    setState(() {
      _checkingUpdate = true;
      _updateMsg = null;
      _updateUrl = null;
    });
    try {
      final info = await AiOcrService.checkGithubUpdate(
        repo: _githubRepoCtrl.text.trim(),
        currentVersion: kAppVersion,
      );
      if (mounted) {
        if (info['hasUpdate'] == true) {
          setState(() {
            _updateMsg = 'Có bản mới v${info['latest']} (hiện tại v$kAppVersion)!';
            _updateUrl = info['url'].toString();
          });
        } else {
          setState(() => _updateMsg = 'Bạn đang dùng bản mới nhất (v$kAppVersion).');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _updateMsg = e.toString().replaceFirst('Exception: ', ''));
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
                  'Bàn phím hệ thống "Bàn phím Chữ Thái Sơn La - DNT" hiển thị chính xác bộ chữ trích xuất từ tài liệu QĐ 1428/2013, có thanh gợi ý từ Thái thông minh và đủ 4 tầng phím để gõ trong Zalo, Facebook, Word...',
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

                // Xiaomi / Redmi / POCO (MIUI & HyperOS)
                SizedBox(
                  width: double.infinity,
                  child: (_isXiaomiDevice
                      ? ElevatedButton.icon(
                          onPressed: _busyFontPkg
                              ? null
                              : () => _runFontInstallerAction(
                                    () => NativeBridgeService.exportXiaomiMtz(openAfter: true),
                                  ),
                          icon: _busyFontPkg
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.palette_rounded, size: 18),
                          label: const Text('Xiaomi / Redmi / HyperOS: Tạo & Mở gói .mtz'),
                        )
                      : OutlinedButton.icon(
                          onPressed: _busyFontPkg
                              ? null
                              : () => _runFontInstallerAction(
                                    () => NativeBridgeService.exportXiaomiMtz(openAfter: true),
                                  ),
                          icon: const Icon(Icons.palette_rounded, size: 18),
                          label: const Text('Xiaomi / Redmi / HyperOS: Tạo & Mở gói .mtz'),
                        )),
                ),
                const SizedBox(height: 8),

                // Samsung / OPPO / Realme / Vivo (zFont 3 + Cài đặt Phông chữ)
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF136F3A),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _busyFontPkg
                            ? null
                            : () => _runFontInstallerAction(
                                  () => NativeBridgeService.openFontInZFontOrShare(
                                    'assets/fonts/TaiSonLaQD1428-Regular.ttf',
                                    'TaiSonLaQD1428-Regular.ttf',
                                  ),
                                ),
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                        label: Text(
                          _hasZFont ? 'Gửi thẳng zFont 3' : 'Cài qua zFont 3',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => NativeBridgeService.openSystemFontSettings(),
                        icon: const Icon(Icons.text_fields_rounded, size: 17),
                        label: const Text('Cài đặt Phông chữ', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Máy đã Root (Magisk / KernelSU) + link tải zFont 3 nếu chưa cài
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busyFontPkg
                            ? null
                            : () => _runFontInstallerAction(
                                  () => NativeBridgeService.exportMagiskModule(shareAfter: true),
                                ),
                        icon: const Icon(Icons.security_rounded, size: 17),
                        label: const Text('Root: Tạo Magisk .zip', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    if (!_hasZFont) ...[
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () => NativeBridgeService.openUrl(
                          'https://play.google.com/store/apps/details?id=com.htetznaing.zfont2',
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('Tải zFont 3', style: TextStyle(fontSize: 12)),
                      ),
                    ],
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

        // 3. BỘ FONT CHỮ TRÍCH XUẤT TỪ TÀI LIỆU QĐ 1428/2013 & GIỌNG ĐỌC TTS NGOẠI TUYẾN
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
                        'Bộ Font QĐ 1428 (trích xuất từ tài liệu) & Đọc TTS',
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
                        'Font TaiSonLaQD1428 — Vector hóa trực tiếp từng ký tự từ Bộ chữ cổ truyền dân tộc Thái tỉnh Sơn La (QĐ 1428/QĐ-UBND 2013)',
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
                  subtitle: const Text('Tắt để hiển thị đầy đủ dấu Mai siêng 1, 2 theo QĐ 1428', style: TextStyle(fontSize: 11.5)),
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
                  subtitle: 'Đủ 70 chữ Thái QĐ 1428 + Tiếng Việt có dấu + Số 0–9',
                  assetPath: 'assets/fonts/TaiSonLaQD1428-Regular.ttf',
                  fileName: 'TaiSonLaQD1428-Regular.ttf',
                ),
                const SizedBox(height: 6),
                _fontExportRow(
                  title: 'TaiSonLaQD1428-Bold.ttf',
                  subtitle: 'Nét đậm đủ chữ Thái QĐ 1428 + Tiếng Việt + Số 0–9',
                  assetPath: 'assets/fonts/TaiSonLaQD1428-Bold.ttf',
                  fileName: 'TaiSonLaQD1428-Bold.ttf',
                ),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.system_update_rounded, color: AppTheme.primaryIndigo),
                    SizedBox(width: 8),
                    Text(
                      'Cập nhật phiên bản từ GitHub Releases',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _githubRepoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Repository GitHub (owner/repo)',
                    hintText: 'VD: ten-github/Chu-Thai-Son-La-DNT',
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _checkingUpdate ? null : _checkGithubUpdate,
                        icon: _checkingUpdate
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Kiểm tra bản mới'),
                      ),
                    ),
                    if (_updateUrl != null) ...[
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _updateUrl!));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Đã sao chép link tải APK bản mới!')),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copy link APK'),
                      ),
                    ],
                  ],
                ),
                if (_updateMsg != null) ...[
                  const SizedBox(height: 6),
                  Text(_updateMsg!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ],
              ],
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
