import 'package:flutter/material.dart';
import '../app_version.dart';
import '../models/app_models.dart';
import '../services/ai_ocr_service.dart';
import '../services/native_bridge_service.dart';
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
  late String _fontFamily;
  late double _fontSize;

  bool _obscureKey = true;
  bool _testingApi = false;
  String? _testResult;
  bool _imeEnabled = false;

  @override
  void initState() {
    super.initState();
    _provider = widget.settings.apiProvider;
    _apiKeyCtrl = TextEditingController(text: widget.settings.apiKey);
    _modelCtrl = TextEditingController(text: widget.settings.modelName);
    _baseUrlCtrl = TextEditingController(text: widget.settings.customBaseUrl);
    _fontFamily = widget.settings.taiFontFamily;
    _fontSize = widget.settings.taiFontSize;
    _refreshImeStatus();
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _baseUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshImeStatus() async {
    final enabled = await NativeBridgeService.isTaiKeyboardEnabled();
    if (mounted) setState(() => _imeEnabled = enabled);
  }

  void _save() {
    final updated = widget.settings.copyWith(
      apiProvider: _provider,
      apiKey: _apiKeyCtrl.text.trim(),
      modelName: _modelCtrl.text.trim(),
      customBaseUrl: _baseUrlCtrl.text.trim(),
      taiFontFamily: _fontFamily,
      taiFontSize: _fontSize,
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
      if (mounted) setState(() => _testResult = '✓ $msg');
    } catch (e) {
      if (mounted) setState(() => _testResult = '✗ ${e.toString().replaceFirst('Exception: ', '')}');
    } finally {
      if (mounted) setState(() => _testingApi = false);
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

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 1. CÀI ĐẶT BÀN PHÍM HỆ THỐNG ANDROID (IME)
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
                  'Ứng dụng tích hợp sẵn bàn phím hệ thống Android "Bàn phím Chữ Thái Sơn La - DNT" (đủ 24 phụ âm tổ thấp, 24 tổ cao, 19 nguyên âm May, 2 dấu thanh & 5 ký tự đặc biệt) để bạn gõ trực tiếp trong Zalo, Facebook, Tin nhắn, Word...',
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

        // 2. BỘ FONT CHỮ THÁI SƠN LA & XUẤT FILE .TTF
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
                        'Hiển thị & Cài đặt Bộ Font chữ Thái Sơn La',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // Khung xem trước trực tiếp bằng font chữ Thái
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
                        '\uAADE \uAAB9\uAAA3\uAA89 \uAAAC\uAAB9\uAAB1 \uAABC\uAA95 \uAA92\uAABE \uAAB9\uAA8E\uAAB7\uAA99 \uAAA9\uAAB1 \uAADF',
                        style: TextStyle(
                          fontFamily: _fontFamily,
                          fontSize: _fontSize,
                          color: AppTheme.primaryIndigo,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Mẫu hiển thị: mương hau Táy Đăm Sơn La (Unicode Tai Viet U+AA80–U+AADF)',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _fontFamily,
                  decoration: const InputDecoration(labelText: 'Kiểu Font hiển thị trong ứng dụng'),
                  items: const [
                    DropdownMenuItem(
                      value: 'TaiHeritagePro',
                      child: Text('Tai Heritage Pro (Nét viết tay cổ truyền Sơn La)'),
                    ),
                    DropdownMenuItem(
                      value: 'NotoSansTaiViet',
                      child: Text('Noto Sans Tai Viet (Nét đều hiện đại)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _fontFamily = v);
                      _save();
                    }
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('Cỡ chữ Thái: ${_fontSize.round()} pt', style: const TextStyle(fontSize: 13)),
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
                const Divider(height: 20),
                const Text(
                  'Xuất tệp Font (.ttf) để cài lên điện thoại / máy tính:',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                _fontExportRow(
                  title: 'TaiHeritagePro-Regular.ttf',
                  subtitle: 'Nét chữ cổ truyền Sơn La (khuyên dùng)',
                  assetPath: 'assets/fonts/TaiHeritagePro-Regular.ttf',
                  fileName: 'TaiHeritagePro-SonLa-Regular.ttf',
                ),
                const SizedBox(height: 6),
                _fontExportRow(
                  title: 'NotoSansTaiViet-Regular.ttf',
                  subtitle: 'Nét đều hiện đại, dễ đọc trên màn hình nhỏ',
                  assetPath: 'assets/fonts/NotoSansTaiViet-Regular.ttf',
                  fileName: 'NotoSansTaiViet-SonLa.ttf',
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.softIndigo,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Mẹo cài Font hệ thống điện thoại (để hiển thị chữ Thái trong Zalo/Facebook không bị ô vuông):\n'
                    '• Xiaomi / Redmi (HyperOS / MIUI): Lưu file .ttf → mở ứng dụng zFont 3 (CH Play) → chọn Local → chọn file .ttf vừa lưu → Apply qua Themes.\n'
                    '• Samsung / Oppo / Vivo: Dùng zFont 3 chọn file .ttf trong Download/ThaiSonLa_Fonts.\n'
                    '• Word / WPS / Canva: Nhập trực tiếp file .ttf từ thư mục Download/ThaiSonLa_Fonts.',
                    style: TextStyle(fontSize: 11.8, height: 1.4, color: AppTheme.textDark),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 3. CẤU HÌNH AI OCR & DỊCH NGỮ CẢNH
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, color: AppTheme.primaryIndigo),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cấu hình AI Quét ảnh OCR & Dịch Tai Dam',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryIndigo),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _provider,
                  decoration: const InputDecoration(labelText: 'Nhà cung cấp AI'),
                  items: const [
                    DropdownMenuItem(value: 'gemini', child: Text('Google Gemini (Khuyên dùng - có gói miễn phí)')),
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
                  decoration: InputDecoration(
                    labelText: 'API Key',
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
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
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
            ),
          ),
        ),

        const SizedBox(height: 18),

        // Footer hiển thị phiên bản giống Zalo Tools - DNT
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
