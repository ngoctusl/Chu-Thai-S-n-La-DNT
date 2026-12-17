/// Bộ chuyển đổi 2 chiều giữa font chữ Thái cổ điển "Thai VietNam chuan"
/// (Lò Mai Cương — dùng trong giáo trình Sơn La 2021) và Unicode Tai Viet
/// (QĐ 1428/2013, dải mã U+AA80..U+AADF).
class TaiFontConverter {
  static const Map<String, String> _legacyToUni = {
    // 24 cặp phụ âm (tổ thấp / tổ cao)
    'b': '\uAA9A', 'B': '\uAA9B',
    'c': '\uAA80', 'C': '\uAA81',
    'j': '\uAAA4', 'J': '\uAAA5',
    'd': '\uAA92', 'D': '\uAA93',
    'h': '\uAAAC', 'H': '\uAAAD',
    'l': '\uAAA8', 'L': '\uAAA9',
    'm': '\uAAA2', 'M': '\uAAA3',
    'n': '\uAA98', 'N': '\uAA99',
    'p': '\uAA9C', 'P': '\uAA9D',
    'g': '\uAA88', 'G': '\uAA89',
    'x': '\uAA8E', 'X': '\uAA8F',
    't': '\uAA94', 'T': '\uAA95',
    'w': '\uAA96', 'W': '\uAA97',
    'v': '\uAAAA', 'V': '\uAAAB',
    'f': '\uAAA0', 'F': '\uAAA1',
    's': '\uAA8A', 'S': '\uAA8B',
    'z': '\uAA90', 'Z': '\uAA91',
    'k': '\uAA82', 'K': '\uAA83',
    'o': '\uAAAE', 'O': '\uAAAF',
    '\\': '\uAA86', '|': '\uAA87',
    // Nguyên âm đứng trước
    'E': '\uAAB9', // may cưa
    'e': '\uAAB5', // may ke
    'y': '\uAABC', // may cay
    '<': '\uAAB6', // may cô
    'Y': '\uAABB', // may cau (aư)
    // Nguyên âm đứng sau
    'a': '\uAAB1', // may ca
    '>': '\uAABA', // may cua
    r'$': '\uAABD', // may căn
    // Dấu tổ hợp
    'i': '\uAAB2', // may ki
    'I': '\uAAB8', // may kia
    'U': '\uAAB3', // may cư
    'u': '\uAAB4', // may cu
    '[': '\uAAB7', // may khít
    '{': '\uAABE', // may căm
    '}': '\uAAB0', // may căng/cắt/cắc
    // Dấu thanh
    '&': '\uAABF', // mai xiêng 1
    '*': '\uAAC1', // mai xiêng 2
    // Ký tự đặc biệt
    'q': '\uAADB', // người (côn)
    'Q': '\uAADC', // một (nưng)
    '^': '\uAADD', // lặp từ (xăm)
    '~': '\uAADE', // mở đầu (hô họi)
    '`': '\uAADF', // kết thúc (coi coi)
  };

  static const Set<String> _preCombining = {'i', 'I', 'U', 'u', '[', '{'};
  static const Set<String> _combUni = {
    '\uAAB0', '\uAAB2', '\uAAB3', '\uAAB4', '\uAAB7', '\uAAB8', '\uAABE',
  };
  static const Set<String> _toneUni = {'\uAABF', '\uAAC1'};

  static final Map<String, String> _uniToLegacy = {
    for (final e in _legacyToUni.entries) e.value: e.key,
  };

  static bool _isLegacyConsonant(String ch) {
    final mapped = _legacyToUni[ch];
    if (mapped == null || mapped.isEmpty) return false;
    final cp = mapped.codeUnitAt(0);
    return cp >= 0xAA80 && cp <= 0xAAAF;
  }

  static bool _isUniConsonant(String ch) {
    if (ch.isEmpty) return false;
    final cp = ch.codeUnitAt(0);
    return cp >= 0xAA80 && cp <= 0xAAAF;
  }

  /// Chuyển font cũ ("Thai VietNam chuan", "Thai VietNam co", "TayViet chuan") -> Unicode Tai Viet (QĐ 1428).
  static String legacyToUnicode(String input, {String variant = 'chuan'}) {
    if (variant == 'co' || variant == 'tayviet') {
      input = input.replaceAll(']', '\uAAB7').replaceAll('`', '\uAADF');
    }
    if (input.trim().isEmpty) return '';
    final sepRe = RegExp(r'([ \t\r\n/,.;:()?!\"' "'" r'“”–—-]+)');
    final matches = sepRe.allMatches(input).toList();
    if (matches.isEmpty) return _convertLegacyToken(input);

    final buf = StringBuffer();
    int pos = 0;
    for (final m in matches) {
      if (m.start > pos) {
        buf.write(_convertLegacyToken(input.substring(pos, m.start)));
      }
      buf.write(m.group(0));
      pos = m.end;
    }
    if (pos < input.length) {
      buf.write(_convertLegacyToken(input.substring(pos)));
    }
    return buf.toString();
  }

  static String _convertLegacyToken(String tok) {
    final out = <String>[];
    int i = 0;
    final n = tok.length;
    bool seenCons = false;

    while (i < n) {
      final ch = tok[i];
      if (ch == '#' || ch == 'A') {
        final post = ch == '#' ? '\uAAB8' : '\uAAB7';
        if (i + 1 < n && _isLegacyConsonant(tok[i + 1])) {
          out.add('\uAAB9${_legacyToUni[tok[i + 1]]!}$post');
          seenCons = true;
          i += 2;
          continue;
        }
        out.add('\uAAB9$post');
        i += 1;
        continue;
      }

      if (!seenCons && _preCombining.contains(ch)) {
        final marks = <String>[];
        int j = i;
        while (j < n && _preCombining.contains(tok[j])) {
          marks.add(_legacyToUni[tok[j]]!);
          j++;
        }
        if (j < n && _isLegacyConsonant(tok[j])) {
          out.add(_legacyToUni[tok[j]]!);
          out.addAll(marks);
          seenCons = true;
          i = j + 1;
          continue;
        }
        out.addAll(marks);
        i = j;
        continue;
      }

      if (seenCons && _preCombining.contains(ch) && out.isNotEmpty && _toneUni.contains(out.last)) {
        final tone = out.removeLast();
        out.add(_legacyToUni[ch]!);
        out.add(tone);
        i += 1;
        continue;
      }

      if (_isLegacyConsonant(ch)) seenCons = true;
      out.add(_legacyToUni[ch] ?? ch);
      i += 1;
    }
    return out.join();
  }

  /// Chuyển Unicode Tai Viet (QĐ 1428) -> font cũ "Thai VietNam chuan".
  static String unicodeToLegacy(String input) {
    if (input.trim().isEmpty) return '';
    final sepRe = RegExp(r'([ \t\r\n/,.;:()?!\"' "'" r'“”–—-]+)');
    final matches = sepRe.allMatches(input).toList();
    if (matches.isEmpty) return _convertUniTokenToLegacy(input);

    final buf = StringBuffer();
    int pos = 0;
    for (final m in matches) {
      if (m.start > pos) {
        buf.write(_convertUniTokenToLegacy(input.substring(pos, m.start)));
      }
      buf.write(m.group(0));
      pos = m.end;
    }
    if (pos < input.length) {
      buf.write(_convertUniTokenToLegacy(input.substring(pos)));
    }
    return buf.toString();
  }

  static String _convertUniTokenToLegacy(String tok) {
    final out = <String>[];
    int i = 0;
    final n = tok.length;
    int consCount = 0;
    for (int k = 0; k < n; k++) {
      if (_isUniConsonant(tok[k])) consCount++;
    }

    while (i < n) {
      final ch = tok[i];
      if (ch == '\uAAB9' && i + 2 < n && _isUniConsonant(tok[i + 1])) {
        if (tok[i + 2] == '\uAAB8') {
          out.add('#${_uniToLegacy[tok[i + 1]] ?? tok[i + 1]}');
          i += 3;
          continue;
        }
        if (tok[i + 2] == '\uAAB7') {
          out.add('A${_uniToLegacy[tok[i + 1]] ?? tok[i + 1]}');
          i += 3;
          continue;
        }
      }
      if (consCount == 1 && _isUniConsonant(ch)) {
        int j = i + 1;
        final marks = <String>[];
        while (j < n && _combUni.contains(tok[j]) && tok[j] != '\uAAB0') {
          marks.add(_uniToLegacy[tok[j]] ?? tok[j]);
          j++;
        }
        if (marks.isNotEmpty) {
          out.addAll(marks);
          out.add(_uniToLegacy[ch] ?? ch);
          i = j;
          continue;
        }
      }
      out.add(_uniToLegacy[ch] ?? ch);
      i += 1;
    }
    return out.join();
  }
}
