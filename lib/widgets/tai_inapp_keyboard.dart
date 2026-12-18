import 'package:flutter/material.dart';
import '../data/tai_sonla_data.dart';
import '../theme/app_theme.dart';

/// Bàn phím chữ Thái Sơn La tích hợp ngay trong ứng dụng (hiển thị bộ chữ trích xuất từ tài liệu chữ Thái Sơn La)
/// Chia 3 bảng rõ ràng: Phụ âm Tổ thấp (24) | Phụ âm Tổ cao (24) | Nguyên âm May (19) + Thanh điệu + Đặc biệt (5)
class TaiInAppKeyboard extends StatefulWidget {
  final String fontFamily;
  final ValueChanged<String> onInsertText;
  final VoidCallback onBackspace;
  final VoidCallback onSpace;
  final VoidCallback onNewLine;

  const TaiInAppKeyboard({
    super.key,
    required this.fontFamily,
    required this.onInsertText,
    required this.onBackspace,
    required this.onSpace,
    required this.onNewLine,
  });

  @override
  State<TaiInAppKeyboard> createState() => _TaiInAppKeyboardState();
}

class _TaiInAppKeyboardState extends State<TaiInAppKeyboard> {
  int _layer = 0; // 0: Tổ thấp, 1: Tổ cao, 2: Nguyên âm & Thanh điệu

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFECEFF4),
        border: Border(top: BorderSide(color: Colors.grey.shade300)),
      ),
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Thanh chuyển tầng phím + Dấu thanh nhanh
          Row(
            children: [
              _layerChip(0, 'Tổ thấp (24)'),
              const SizedBox(width: 4),
              _layerChip(1, 'Tổ cao (24)'),
              const SizedBox(width: 4),
              _layerChip(2, 'May & Thanh'),
              const Spacer(),
              _quickToneBtn('\uAABF', 'S1'),
              const SizedBox(width: 4),
              _quickToneBtn('\uAAC1', 'S2'),
            ],
          ),
          const SizedBox(height: 6),
          if (_layer == 0) _buildConsonantGrid(isHigh: false),
          if (_layer == 1) _buildConsonantGrid(isHigh: true),
          if (_layer == 2) _buildVowelAndSpecialGrid(),
          const SizedBox(height: 6),
          // Hàng phím điều khiển
          Row(
            children: [
              Expanded(
                flex: 2,
                child: _actionKey(
                  icon: Icons.keyboard_return,
                  label: 'Xuống dòng',
                  onTap: widget.onNewLine,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 4,
                child: _actionKey(
                  icon: Icons.space_bar,
                  label: 'Dấu cách',
                  onTap: widget.onSpace,
                  isPrimary: true,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: _actionKey(
                  icon: Icons.backspace_outlined,
                  label: 'Xóa',
                  onTap: widget.onBackspace,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _layerChip(int idx, String label) {
    final active = _layer == idx;
    return InkWell(
      onTap: () => setState(() => _layer = idx),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppTheme.primaryIndigo : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? AppTheme.primaryIndigo : Colors.grey.shade300,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppTheme.textDark,
          ),
        ),
      ),
    );
  }

  Widget _quickToneBtn(String mark, String hint) {
    return InkWell(
      onTap: () => widget.onInsertText(mark),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3D6),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.accentGold),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '◌$mark',
              style: TextStyle(
                fontFamily: widget.fontFamily,
                fontSize: 15,
                height: 1.1,
                color: AppTheme.primaryIndigo,
              ),
            ),
            const SizedBox(width: 3),
            Text(
              hint,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryIndigo,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConsonantGrid({required bool isHigh}) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: TaiSonLaData.consonants.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 6,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        childAspectRatio: 1.04,
      ),
      itemBuilder: (context, index) {
        final pair = TaiSonLaData.consonants[index];
        final ch = isHigh ? pair.highChar : pair.lowChar;
        final sub = isHigh ? pair.highRead : pair.lowRead;
        return _charKey(ch, sub, ch);
      },
    );
  }

  Widget _buildVowelAndSpecialGrid() {
    final keys = <Map<String, String>>[
      {'disp': '\uAAB1', 'sub': 'a', 'ins': '\uAAB1'},
      {'disp': '\uAABA', 'sub': 'ua/uô', 'ins': '\uAABA'},
      {'disp': '\uAAAE', 'sub': 'o giữa', 'ins': '\uAAAE'},
      {'disp': '\uAAB9', 'sub': 'ưa/ươ', 'ins': '\uAAB9'},
      {'disp': '\uAAB5', 'sub': 'e', 'ins': '\uAAB5'},
      {'disp': '\uAABC', 'sub': 'ay', 'ins': '\uAABC'},
      {'disp': '\uAAB6', 'sub': 'ô', 'ins': '\uAAB6'},
      {'disp': '\uAABB', 'sub': 'aư', 'ins': '\uAABB'},
      {'disp': '◌\uAAB2', 'sub': 'i/y', 'ins': '\uAAB2'},
      {'disp': '◌\uAAB8', 'sub': 'ia/iê', 'ins': '\uAAB8'},
      {'disp': '◌\uAABE', 'sub': 'ăm', 'ins': '\uAABE'},
      {'disp': '◌\uAAB3', 'sub': 'ư', 'ins': '\uAAB3'},
      {'disp': '◌\uAAB7', 'sub': 'khít(o)', 'ins': '\uAAB7'},
      {'disp': '◌\uAAB4', 'sub': 'u', 'ins': '\uAAB4'},
      {'disp': '\uAABD', 'sub': 'ăn', 'ins': '\uAABD'},
      {'disp': '◌\uAAB0', 'sub': 'ă(kăng)', 'ins': '\uAAB0'},
      {'disp': '◌\uAABF', 'sub': 'siêng 1', 'ins': '\uAABF'},
      {'disp': '◌\uAAC1', 'sub': 'siêng 2', 'ins': '\uAAC1'},
      {'disp': '\uAADB', 'sub': 'côn', 'ins': '\uAADB'},
      {'disp': '\uAADC', 'sub': 'nưng', 'ins': '\uAADC'},
      {'disp': '\uAADD', 'sub': 'xặm', 'ins': '\uAADD'},
      {'disp': '\uAADE', 'sub': 'mở bài', 'ins': '\uAADE'},
      {'disp': '\uAADF', 'sub': 'kết bài', 'ins': '\uAADF'},
      {'disp': '\uAAAB', 'sub': 'vŏ(-w)', 'ins': '\uAAAB'},
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: keys.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 6,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        childAspectRatio: 1.04,
      ),
      itemBuilder: (context, index) {
        final k = keys[index];
        return _charKey(k['disp']!, k['sub']!, k['ins']!);
      },
    );
  }

  Widget _charKey(String display, String label, String insertValue) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      elevation: 0.5,
      child: InkWell(
        onTap: () => widget.onInsertText(insertValue),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    display,
                    style: TextStyle(
                      fontFamily: widget.fontFamily,
                      fontSize: 21,
                      height: 1.05,
                      color: AppTheme.textDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9.5,
                  color: AppTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionKey({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isPrimary = false,
  }) {
    return Material(
      color: isPrimary ? AppTheme.primaryIndigo : Colors.white,
      borderRadius: BorderRadius.circular(8),
      elevation: 0.5,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isPrimary ? Colors.white : AppTheme.textDark,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isPrimary ? Colors.white : AppTheme.textDark,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
