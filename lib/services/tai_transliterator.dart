import '../data/tai_sonla_dictionary.dart';
import '../models/app_models.dart';

class SyllableAnalysis {
  final String tai;
  final String roman;
  final String series; // 'Tổ thấp' | 'Tổ cao' | 'Đặc biệt'
  final String toneDesc;
  final String spelling; // Cách đánh vần chuẩn Trang 5 chữ Thái Sơn La
  final String vietGloss;

  const SyllableAnalysis({
    required this.tai,
    required this.roman,
    required this.series,
    required this.toneDesc,
    this.spelling = '',
    this.vietGloss = '',
  });
}

class OfflineTranslationResult {
  final String taiScript;
  final String transliteration;
  final String spellingGuide;
  final String vietnamese;
  final List<SyllableAnalysis> breakdown;

  const OfflineTranslationResult({
    required this.taiScript,
    required this.transliteration,
    this.spellingGuide = '',
    required this.vietnamese,
    required this.breakdown,
  });
}

/// Bộ máy phiên âm 2 chiều, đánh vần chuẩn Trang 5 chữ Thái Sơn La và dịch 2 chiều Thái Sơn La ↔ Tiếng Việt
class TaiTransliterator {
  TaiTransliterator._();

  static List<TaiDictEntry> _customEntries = const [];

  /// Nạp thêm từ điển địa phương do người dùng tự thêm
  static void setCustomDictionary(List<CustomDictItem> items) {
    _customEntries = items
        .map((e) => TaiDictEntry(tai: e.tai, roman: e.roman, viet: e.viet, category: e.category))
        .toList();
  }

  static Iterable<TaiDictEntry> get _allEntries sync* {
    yield* _customEntries;
    yield* TaiSonLaDictionary.entries;
  }

  /// Bỏ dấu thanh Mai siêng (꪿, ꫀ, ꫁, ꫂ) để hiển thị theo dạng chữ Thái cổ truyền thống
  static String stripToneMarks(String taiText) {
    return taiText.replaceAll(RegExp(r'[\uAABF\uAAC0\uAAC1\uAAC2]'), '');
  }

  // Phụ âm đầu: codepoint -> [âm Việt, isHigh, cách đọc trong bảng chữ Thái Sơn La]
  static const Map<int, List<dynamic>> _initials = {
    0xAA80: ['c', false, 'co'], 0xAA81: ['c', true, 'cŏ'],
    0xAA82: ['kh', false, 'kho'], 0xAA83: ['kh', true, 'khŏ'],
    0xAA84: ['kh', false, 'khho'], 0xAA85: ['kh', true, 'khhŏ'],
    0xAA86: ['g', false, 'go'], 0xAA87: ['g', true, 'gŏ'],
    0xAA88: ['ng', false, 'ngo'], 0xAA89: ['ng', true, 'ngŏ'],
    0xAA8A: ['ch', false, 'cho'], 0xAA8B: ['ch', true, 'chŏ'],
    0xAA8C: ['tr', false, 'tro'], 0xAA8D: ['tr', true, 'trŏ'],
    0xAA8E: ['x', false, 'xo'], 0xAA8F: ['x', true, 'xŏ'],
    0xAA90: ['nh', false, 'nho'], 0xAA91: ['nh', true, 'nhŏ'],
    0xAA92: ['đ', false, 'đo'], 0xAA93: ['đ', true, 'đŏ'],
    0xAA94: ['t', false, 'to'], 0xAA95: ['t', true, 'tŏ'],
    0xAA96: ['th', false, 'tho'], 0xAA97: ['th', true, 'thŏ'],
    0xAA98: ['n', false, 'no'], 0xAA99: ['n', true, 'nŏ'],
    0xAA9A: ['b', false, 'bo'], 0xAA9B: ['b', true, 'bŏ'],
    0xAA9C: ['p', false, 'po'], 0xAA9D: ['p', true, 'pŏ'],
    0xAA9E: ['ph', false, 'phho'], 0xAA9F: ['ph', true, 'phhŏ'],
    0xAAA0: ['ph', false, 'pho'], 0xAAA1: ['ph', true, 'phŏ'],
    0xAAA2: ['m', false, 'mo'], 0xAAA3: ['m', true, 'mŏ'],
    0xAAA4: ['d', false, 'do'], 0xAAA5: ['d', true, 'dŏ'],
    0xAAA6: ['r', false, 'ro'], 0xAAA7: ['r', true, 'rŏ'],
    0xAAA8: ['l', false, 'lo'], 0xAAA9: ['l', true, 'lŏ'],
    0xAAAA: ['v', false, 'vo'], 0xAAAB: ['v', true, 'vŏ'],
    0xAAAC: ['h', false, 'ho'], 0xAAAD: ['h', true, 'hŏ'],
    0xAAAE: ['', false, 'o'], 0xAAAF: ['', true, 'ŏ'],
  };

  // 8 phụ âm cuối chuẩn Trang 11–12 chữ Thái Sơn La: [âm cuối, tên đọc khi đánh vần]
  static const Map<int, List<String>> _finals = {
    0xAA99: ['n', 'nŏ'],
    0xAAA3: ['m', 'mŏ'],
    0xAA89: ['ng', 'ngŏ'],
    0xAA9A: ['p', 'bo'],
    0xAAA5: ['i', 'dŏ'],
    0xAA80: ['c', 'co'],
    0xAA92: ['t', 'đo'],
    0xAAAB: ['o', 'vŏ'],
  };

  static bool _isPreposedVowel(int cp) =>
      cp == 0xAAB5 || cp == 0xAAB6 || cp == 0xAAB9 || cp == 0xAABB || cp == 0xAABC;

  static bool _isConsonant(int cp) => cp >= 0xAA80 && cp <= 0xAAAF;

  static bool _isCombiningVowel(int cp) =>
      cp == 0xAAB0 || cp == 0xAAB2 || cp == 0xAAB3 || cp == 0xAAB4 ||
      cp == 0xAAB7 || cp == 0xAAB8 || cp == 0xAABE;

  static bool _isFollowingVowel(int cp) =>
      cp == 0xAAB1 || cp == 0xAABA || cp == 0xAABD;

  static bool _isToneMark(int cp) =>
      cp == 0xAABF || cp == 0xAAC0 || cp == 0xAAC1 || cp == 0xAAC2;

  static bool _isTaiSonLaChar(int cp) => cp >= 0xAA80 && cp <= 0xAADF;

  /// Phiên âm toàn bộ đoạn văn bản chữ Thái Sơn La sang cách đọc tiếng Việt
  static String taiToRoman(String input) {
    final analyzed = analyzeText(input);
    return analyzed.map((s) => s.roman).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Xuất chuỗi đánh vần chuẩn Trang 5 chữ Thái Sơn La cho toàn văn bản chữ Thái
  static String spellOutText(String taiInput) {
    final analyzed = analyzeText(taiInput);
    return analyzed
        .where((s) => s.spelling.isNotEmpty)
        .map((s) => s.spelling)
        .join('; ');
  }

  /// Dịch chiều 1: Chữ Thái (hoặc phiên âm) → Tiếng Việt (Sơn La Offline)
  static OfflineTranslationResult translateOffline(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return const OfflineTranslationResult(
        taiScript: '',
        transliteration: '',
        spellingGuide: '',
        vietnamese: '',
        breakdown: [],
      );
    }

    final hasTai = trimmed.runes.any(_isTaiSonLaChar);
    final rawLines = trimmed.split(RegExp(r'\r?\n'));
    final allSyllables = <SyllableAnalysis>[];
    final taiLinesOut = <String>[];
    final romanLinesOut = <String>[];
    final vietLinesOut = <String>[];

    for (final line in rawLines) {
      final lt = line.trim();
      if (lt.isEmpty) continue;
      if (hasTai) {
        final syls = analyzeText(lt);
        allSyllables.addAll(syls);
        taiLinesOut.add(lt);
        romanLinesOut.add(syls.map((s) => s.roman).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim());
        vietLinesOut.add(_lookupSentenceOffline(lt, syls));
      } else {
        final tai = romanToTai(lt);
        final syls = analyzeText(tai);
        allSyllables.addAll(syls);
        taiLinesOut.add(tai);
        romanLinesOut.add(lt);
        vietLinesOut.add(_lookupSentenceOffline(tai, syls));
      }
    }

    final spellFull = allSyllables.where((s) => s.spelling.isNotEmpty).map((s) => s.spelling).join(' • ');
    return OfflineTranslationResult(
      taiScript: taiLinesOut.join('\n'),
      transliteration: romanLinesOut.join('\n'),
      spellingGuide: spellFull,
      vietnamese: vietLinesOut.join('\n'),
      breakdown: allSyllables,
    );
  }

  /// Dịch chiều 2 (Dịch ngược): Tiếng Việt → Chữ Thái cổ Sơn La (Sơn La Offline)
  static const Set<String> _vnSurnames = {
    'lò', 'cầm', 'quàng', 'lường', 'tòng', 'vì', 'lù', 'điêu', 'bạc', 'đèo',
    'nguyễn', 'trần', 'lê', 'phạm', 'hoàng', 'huỳnh', 'phan', 'vũ', 'võ',
    'đặng', 'bùi', 'đỗ', 'hồ', 'ngô', 'dương', 'lý', 'đào', 'đinh', 'đoàn',
    'tạ', 'trịnh', 'mai', 'chu', 'lương', 'hà', 'tô', 'vương', 'phùng',
    'trương', 'vàng', 'sùng', 'giàng', 'thào', 'hạng', 'lầu', 'mùa', 'châu',
    'nông', 'vi', 'hứa', 'la', 'triệu', 'bàn', 'đàm', 'phương', 'nghiêm',
  };

  static const Set<String> _vnMiddleNames = {
    'văn', 'thị', 'ngọc', 'minh', 'quốc', 'đức', 'hoàng', 'thanh', 'anh',
    'thu', 'thúy', 'kim', 'hồng', 'xuân', 'hải', 'trung', 'tiến', 'duy',
    'tuấn', 'quang', 'khánh', 'bảo', 'gia', 'phương', 'khắc', 'đình', 'hữu',
    'công', 'thế', 'mạnh', 'tấn', 'viết', 'trọng', 'bá', 'đăng', 'nhật',
    'thảo', 'linh', 'hương', 'lan', 'mai', 'nguyệt', 'phúc', 'như', 'mỹ',
    'yến', 'huyền', 'tuệ', 'nhã', 'khải', 'tùng', 'chí', 'huy', 'bích',
    'diệu', 'kiều', 'tuyết', 'phạm', 'nguyễn', 'trần', 'lê', 'vũ',
  };

  static bool _looksLikePersonName(List<String> words) {
    if (words.length < 2 || words.length > 5) return false;
    final first = words[0].toLowerCase();
    if (!_vnSurnames.contains(first)) return false;
    if (words.length >= 3 && _vnMiddleNames.contains(words[1].toLowerCase())) {
      return true;
    }
    return false;
  }

  /// Cụm ngữ pháp, phó danh từ (loại từ) & mẫu câu nghi vấn/phủ định chuẩn Sơn La
  /// (Ngôn Ngữ Học Đại Cương tr. 40, 52–56 & Giáo trình Q2).
  static const Map<String, List<String>> _sonLaGrammarPhrases = {
    'rồi hay chưa': ['ꪵꪩꪫ꫁ ꪫꪱ꪿ ꪹꪭ', 'lẹo va hê'],
    'rồi chưa': ['ꪵꪩꪫ꫁ ꪫꪱ꪿ ꪹꪭ', 'lẹo va hê'],
    'hay chưa': ['ꪫꪱ꪿ ꪹꪭ', 'va hê'],
    'được không': ['ꪼꪒ꫁ ꪹꪚꪱ꪿', 'đảy báu'],
    'có không': ['ꪣꪲ ꪹꪚꪱ꪿', 'mì báu'],
    'không có': ['ꪹꪚꪱ꪿ ꪣꪲ', 'báu mì'],
    'chưa ăn': ['ꪹꪚꪱ꪿ ꪹꪭ ꪀꪲꪙ', 'báu hê kin'],
    'không biết': ['ꪹꪚꪱ꪿ ꪭꪴ꫁', 'báu hụ'],
    'không đi': ['ꪹꪚꪱ꪿ ꪼꪜ', 'báu pây'],
    'con người': ['ꪠꪴ꫁ ꪶꪁꪙ', 'phủ côn'],
    'con đường': ['ꪹꪎꪸꪣ ꪕꪱꪉ', 'xểm tang'],
    'con mắt': ['ꪵꪀꪙ ꪔꪱ', 'kén ta'],
    'con dao': ['ꪢꪱꪀ ꪣꪲꪒ', 'mák mít'],
    'cái rìu': ['ꪢꪱꪀ ꪂꪫꪱꪙ', 'mák khoan'],
    'con thuyền': ['ꪚꪰꪉ ꪹꪭ꪿', 'bẳng hưa'],
    'con suối': ['ꪵꪣ꪿ ꪙꪾ꫁', 'mè nặm'],
    'tên gì': ['ꪋꪳ꪿ ꪎꪰꪉ', 'chừ xằng'],
    'ở đâu': ['ꪤꪴ꪿ ꪻꪒ', 'dú đàư'],
    'cái gì': ['ꪎꪰꪉ', 'xằng'],
    'người thái': ['ꪶꪁꪙ ꪼꪕ', 'côn tay'],
    'chữ thái': ['ꪶꪔ ꪼꪕ', 'tô Tay'],
    'không': ['ꪹꪚꪱ꪿', 'báu'],
  };

  static OfflineTranslationResult translateVietnameseToTaiOffline(
    String vietInput, {
    bool phoneticNameMode = false,
  }) {
    final trimmed = vietInput.trim();
    if (trimmed.isEmpty) {
      return const OfflineTranslationResult(
        taiScript: '',
        transliteration: '',
        spellingGuide: '',
        vietnamese: '',
        breakdown: [],
      );
    }

    final taiOut = <String>[];
    final romanOut = <String>[];
    final breakdown = <SyllableAnalysis>[];

    void addPhoneticWords(String rawSpan, {String seriesLabel = 'Phiên âm tên riêng'}) {
      final words = rawSpan
          .replaceAll(RegExp(r'''[.,!?;:()"'“”‘’\[\]]'''), ' ')
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      for (final w in words) {
        final taiWord = _convertSingleRomanSyllable(w);
        final spell = spellOutText(taiWord);
        taiOut.add(taiWord);
        romanOut.add(w);
        breakdown.add(SyllableAnalysis(
          tai: taiWord,
          roman: w,
          series: seriesLabel,
          toneDesc: 'Chuyển âm trực tiếp',
          spelling: spell,
          vietGloss: w,
        ));
      }
    }

    // Nếu bật chế độ Viết tên riêng toàn câu -> chuyển âm trực tiếp toàn bộ
    if (phoneticNameMode) {
      addPhoneticWords(trimmed);
      final taiFull = taiOut.join(' ');
      final romanFull = romanOut.join(' ');
      final spellFull = breakdown.where((b) => b.spelling.isNotEmpty).map((b) => b.spelling).join(' • ');
      return OfflineTranslationResult(
        taiScript: taiFull,
        transliteration: romanFull,
        spellingGuide: spellFull,
        vietnamese: trimmed,
        breakdown: breakdown,
      );
    }

    // Tách các đoạn nằm trong ngoặc "..." / '...' / “...” / ‘...’ để dịch như tên riêng (không dịch nghĩa)
    final quoteRe = RegExp(r'''"([^"]+)"|'([^']+)'|“([^”]+)”|‘([^’]+)’''');
    final segments = <Map<String, dynamic>>[];
    int cursor = 0;
    for (final m in quoteRe.allMatches(trimmed)) {
      if (m.start > cursor) {
        segments.add({'text': trimmed.substring(cursor, m.start), 'quoted': false});
      }
      final inner = m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4) ?? '';
      if (inner.trim().isNotEmpty) {
        segments.add({'text': inner, 'quoted': true});
      }
      cursor = m.end;
    }
    if (cursor < trimmed.length) {
      segments.add({'text': trimmed.substring(cursor), 'quoted': false});
    }

    // Nếu không có ngoặc và toàn câu là họ tên tiếng Việt quen thuộc -> chuyển âm tên riêng
    if (segments.length == 1 && segments.first['quoted'] == false) {
      final onlyWords = trimmed
          .replaceAll(RegExp(r'''[.,!?;:()"'“”‘’\[\]]'''), ' ')
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (_looksLikePersonName(onlyWords)) {
        addPhoneticWords(trimmed);
        final taiFull = taiOut.join(' ');
        final romanFull = romanOut.join(' ');
        final spellFull = breakdown.where((b) => b.spelling.isNotEmpty).map((b) => b.spelling).join(' • ');
        return OfflineTranslationResult(
          taiScript: taiFull,
          transliteration: romanFull,
          spellingGuide: spellFull,
          vietnamese: trimmed,
          breakdown: breakdown,
        );
      }
    }

    for (final seg in segments) {
      final segText = (seg['text'] as String).trim();
      if (segText.isEmpty) continue;
      if (seg['quoted'] == true) {
        addPhoneticWords(segText, seriesLabel: 'Tên riêng (trong ngoặc)');
        continue;
      }

      final cleanedWords = segText
          .replaceAll(RegExp(r'''[.,!?;:()"'“”‘’\[\]]'''), ' ')
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();

      int i = 0;
      while (i < cleanedWords.length) {
      TaiDictEntry? bestMatch;
      int bestLen = 0;

      // Ưu tiên cụm ngữ pháp, loại từ & mẫu câu chuẩn Sơn La dài nhất (4 → 1 từ)
      List<String>? grammarHit;
      for (int len = 4; len >= 1; len--) {
        if (i + len > cleanedWords.length) continue;
        final phraseLow = cleanedWords.sublist(i, i + len).join(' ').toLowerCase();
        final g = _sonLaGrammarPhrases[phraseLow];
        if (g != null) {
          grammarHit = g;
          bestLen = len;
          break;
        }
      }
      if (grammarHit != null) {
        final gTai = grammarHit[0];
        final gRom = grammarHit[1];
        taiOut.add(gTai);
        romanOut.add(gRom);
        final spell = spellOutText(gTai);
        breakdown.add(SyllableAnalysis(
          tai: gTai,
          roman: gRom,
          series: 'Ngữ pháp Sơn La',
          toneDesc: cleanedWords.sublist(i, i + bestLen).join(' '),
          spelling: spell,
          vietGloss: cleanedWords.sublist(i, i + bestLen).join(' '),
        ));
        i += bestLen;
        continue;
      }

      // Ưu tiên khớp cụm từ tiếng Việt dài nhất (6 → 1 từ)
      for (int len = 6; len >= 1; len--) {
        if (i + len > cleanedWords.length) continue;
        final phrase = cleanedWords.sublist(i, i + len).join(' ');
        final matched = _findByVietnameseMeaning(phrase);
        if (matched != null) {
          bestMatch = matched;
          bestLen = len;
          break;
        }
      }

      if (bestMatch != null) {
        taiOut.add(bestMatch.tai);
        romanOut.add(bestMatch.roman);
        final spell = spellOutText(bestMatch.tai);
        breakdown.add(SyllableAnalysis(
          tai: bestMatch.tai,
          roman: bestMatch.roman,
          series: 'Từ điển Thái Sơn La',
          toneDesc: cleanedWords.sublist(i, i + bestLen).join(' '),
          spelling: spell,
          vietGloss: bestMatch.viet,
        ));
        i += bestLen;
      } else {
        // Từ chưa có trong từ điển offline (VD tên riêng / địa danh) → chuyển âm sang chữ Thái
        final w = cleanedWords[i];
        final taiWord = romanToTai(w);
        final spell = spellOutText(taiWord);
        taiOut.add(taiWord);
        romanOut.add(w);
        breakdown.add(SyllableAnalysis(
          tai: taiWord,
          roman: w,
          series: 'Phiên âm trực tiếp',
          toneDesc: 'Chuyển âm',
          spelling: spell,
          vietGloss: w,
        ));
        i++;
      }
    }
    }

    final taiFull = taiOut.join(' ');
    final romanFull = romanOut.join(' ');
    final spellFull = breakdown.where((b) => b.spelling.isNotEmpty).map((b) => b.spelling).join(' • ');

    return OfflineTranslationResult(
      taiScript: taiFull,
      transliteration: romanFull,
      spellingGuide: spellFull,
      vietnamese: trimmed,
      breakdown: breakdown,
    );
  }

  static TaiDictEntry? _findByVietnameseMeaning(String vietPhrase) {
    final targetLower = vietPhrase.toLowerCase().trim();
    if (targetLower.isEmpty) return null;
    final targetNorm = TaiSonLaDictionary.normalizeLatin(targetLower);
    final hasDiacritics = targetLower != targetNorm;

    // Ưu tiên từ địa phương người dùng tự thêm
    for (final e in _customEntries) {
      final parts = e.vietLower
          .replaceAll(RegExp(r'\([^)]*\)'), '')
          .split(RegExp(r'[,;/]'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty);
      for (final p in parts) {
        if (p == targetLower) return e;
        if (!hasDiacritics && TaiSonLaDictionary.normalizeLatin(p) == targetNorm) return e;
      }
    }

    // Tra cứu O(1) chính xác có dấu trên toàn bộ 13.200+ mục từ hợp nhất.
    // Chỉ dùng so khớp không dấu (lookupVietNorm) khi người dùng gõ tiếng Việt không dấu,
    // tránh nhầm dấu thanh (VD: 'bạn đi' bị nhầm thành 'bán đi', 'Sơn' thành 'sớn').
    final exactHit = TaiSonLaDictionary.lookupVietExact(targetLower) ??
        TaiSonLaDictionary.lookupVietCore(targetLower);
    if (exactHit != null) return exactHit;
    if (!hasDiacritics) {
      return TaiSonLaDictionary.lookupVietNorm(targetNorm);
    }
    return null;
  }

  static bool _isSpecialSymbol(int cp) =>
      cp == 0xAADB || cp == 0xAADC || cp == 0xAADD || cp == 0xAADE || cp == 0xAADF;

  /// Xóa sạch mọi ký tự chữ Thái lạc (U+AA80..U+AADF) để đảm bảo phần phiên âm & dịch Việt
  /// không bao giờ hiển thị ký tự thô hoặc rơi về font hệ thống khác.
  static String _stripRawTaiChars(String s) =>
      s.replaceAll(RegExp(r'[\uAA80-\uAADF]+'), '').trim();

  /// Tách chuỗi chữ Thái viết liền không dấu cách (hoặc từ OCR) thành từng âm tiết chữ Thái Sơn La hợp lệ.
  /// Hỗ trợ đầy đủ cả 2 cách đặt dấu nguyên âm trên/dưới theo Trang 5–6 & Trang 11 chữ Thái Sơn La:
  /// - Trên/dưới phụ âm đầu (từ mở: bi, bu, bơ, bê...)
  /// - Trên/dưới phụ âm cuối (từ khép: bin, bun, pắt, pắc, băng...)
  static List<String> _segmentTaiWord(String rawWord) {
    final cps = rawWord.runes.toList();
    final out = <String>[];
    int i = 0;

    while (i < cps.length) {
      final cp = cps[i];

      // Ký tự đặc biệt Trang 4 chữ Thái Sơn La (côn, nưng, xặm, ho hoi, koi koi)
      if (_isSpecialSymbol(cp)) {
        out.add(String.fromCharCode(cp));
        i++;
        continue;
      }

      // Ký tự không phải chữ Thái (số 0-9, dấu câu, chữ Latinh) -> gom thành 1 cụm riêng
      if (!_isTaiSonLaChar(cp)) {
        final buf = StringBuffer();
        while (i < cps.length && !_isTaiSonLaChar(cps[i])) {
          buf.writeCharCode(cps[i]);
          i++;
        }
        final tok = buf.toString().trim();
        if (tok.isNotEmpty) out.add(tok);
        continue;
      }

      // Bắt đầu 1 âm tiết chữ Thái: [May đứng trước?] + [Phụ âm đầu]
      final syl = <int>[];
      int? preV;
      if (_isPreposedVowel(cp)) {
        // Nếu có may đứng trước nhưng phía sau không có phụ âm đầu -> bỏ dấu lạc (nhiễu OCR)
        if (i + 1 >= cps.length || !_isConsonant(cps[i + 1])) {
          i++;
          continue;
        }
        preV = cp;
        syl.add(cp);
        i++;
      }

      if (i >= cps.length || !_isConsonant(cps[i])) {
        // Dấu nguyên âm/thanh điệu lạc không có phụ âm đi kèm -> bỏ qua
        i++;
        continue;
      }

      // Phụ âm đầu (tô chính)
      syl.add(cps[i]);
      i++;

      bool hasVowel = preV != null;
      bool hasMedialW = false;

      // Gom dấu thanh đặt ngay trên phụ âm đầu trước khi xét âm đệm vŏ (VD: ꪭ꪿ꪫꪱꪙ -> hoàn)
      while (i < cps.length && _isToneMark(cps[i])) {
        syl.add(cps[i]);
        i++;
      }

      // Âm đệm giữa vŏ (ꪫ) theo Quy tắc 1.2 Trang 5 & Trang 8 chữ Thái Sơn La (VD: Quang, Khoan, Que, Hùy)
      // Đồng thời tự chuẩn hóa khi OCR nhận nhầm ꪫ (vŏ) thành ꪯ/ꪮ (o) đứng ngay trước nguyên âm (ꪱ/ꪲ/ꪸ/ꪵ)
      if (i < cps.length && i + 1 < cps.length) {
        final curW = cps[i];
        final next = cps[i + 1];
        final isExplicitV = curW == 0xAAAB &&
            (_isFollowingVowel(next) || _isCombiningVowel(next) || _isToneMark(next) || _finals.containsKey(next));
        final isConfusedOAsV = (curW == 0xAAAE || curW == 0xAAAF) &&
            (next == 0xAAB1 || next == 0xAAB2 || next == 0xAAB8 || next == 0xAAB5);
        if (isExplicitV || isConfusedOAsV) {
          hasMedialW = true;
          syl.add(0xAAAB);
          i++;
        }
      }

      // Gom dấu thanh điệu & nguyên âm trên/dưới/sau gắn trực tiếp vào phụ âm đầu
      while (i < cps.length) {
        final cur = cps[i];
        if (_isToneMark(cur)) {
          syl.add(cur);
          i++;
        } else if (_isCombiningVowel(cur)) {
          syl.add(cur);
          hasVowel = true;
          i++;
        } else if (_isFollowingVowel(cur)) {
          // May ca (ꪱ), may cua (ꪺ), may căn (ꪽ)
          // Lưu ý: may cơ/kê/cau lọm có thể kết hợp preV=ꪹ + ꪱ (au)
          if (hasVowel && !(preV == 0xAAB9 && cur == 0xAAB1)) break;
          syl.add(cur);
          hasVowel = true;
          i++;
        } else if (cur == 0xAAAE && !hasVowel && i + 1 < cps.length && _finals.containsKey(cps[i + 1])) {
          // Quy tắc 2.5 Trang 6: May o (ꪯ) đứng giữa khi từ có 3 ký tự (bon, mon, óc)
          syl.add(cur);
          hasVowel = true;
          i++;
        } else {
          break;
        }
      }

      // Kiểm tra phụ âm cuối (8 phụ âm cuối chuẩn Trang 11–12 chữ Thái Sơn La)
      // Không lấy phụ âm cuối nếu nguyên âm là may cay (ꪼ), may cau (ꪻ), may căn (ꪽ), hoặc may cau lọm (ꪹ...ꪱ)
      final bool isClosedByVowel =
          preV == 0xAABC || preV == 0xAABB || syl.contains(0xAABD) || (preV == 0xAAB9 && syl.contains(0xAAB1));

      if (!isClosedByVowel && i < cps.length && _finals.containsKey(cps[i])) {
        final cand = cps[i];
        final next = (i + 1 < cps.length) ? cps[i + 1] : -1;

        // Lookahead quyết định cand là phụ âm cuối của âm tiết này hay phụ âm đầu của âm tiết sau:
        // - Nếu sau cand là may đứng sau (ꪱ/ꪺ/ꪽ) hoặc dấu thanh -> cand là phụ âm đầu của âm tiết sau!
        // - Nếu sau cand là may trên/dưới (ꪲ/ꪸ/ꪳ/ꪴ/ꪰ/ꪷ/ꪾ):
        //   + Nếu âm tiết hiện tại CHƯA có nguyên âm (hasVowel == false), thì may trên/dưới đó đang đặt
        //     trên phụ âm cuối đúng chuẩn Trang 6 & Trang 11 chữ Thái Sơn La (bin, bun, pắt, băng)!
        //   + Nếu âm tiết hiện tại ĐÃ có nguyên âm (hasVowel == true), thì cand + may trên/dưới là âm tiết mới!
        bool candStartsNext = false;
        if (next != -1) {
          if (_isFollowingVowel(next) || _isToneMark(next)) {
            candStartsNext = true;
          } else if (_isCombiningVowel(next) && hasVowel) {
            candStartsNext = true;
          } else if (next == 0xAAAE && i + 2 < cps.length && _finals.containsKey(cps[i + 2])) {
            candStartsNext = true;
          } else if (next == 0xAAAB && i + 2 < cps.length && (_isFollowingVowel(cps[i + 2]) || _isCombiningVowel(cps[i + 2]))) {
            candStartsNext = true;
          }
        }

        // Chỉ nhận phụ âm cuối khi đã có nguyên âm HOẶC sắp nhận nguyên âm trên/dưới ở chính phụ âm cuối này
        final bool vowelOnFinal = !hasVowel && next != -1 && _isCombiningVowel(next);
        if (!candStartsNext && (hasVowel || vowelOnFinal || hasMedialW)) {
          syl.add(cand);
          i++;
          // Nếu may trên/dưới (ki, kia, cư, cu, cắt/cắc/căng) đặt trên phụ âm cuối theo Trang 6 & 11
          if (vowelOnFinal && i < cps.length && _isCombiningVowel(cps[i])) {
            syl.add(cps[i]);
            hasVowel = true;
            i++;
          }
          // Một số văn bản đặt dấu thanh ở cuối âm tiết
          if (i < cps.length && _isToneMark(cps[i])) {
            syl.add(cps[i]);
            i++;
          }
        }
      }

      if (syl.isNotEmpty) {
        out.add(String.fromCharCodes(syl));
      }
    }

    return out;
  }

  /// Phân tích chi tiết từng âm tiết chữ Thái Sơn La kèm cách đánh vần Trang 5 chữ Thái Sơn La
  static List<SyllableAnalysis> analyzeText(String text) {
    final results = <SyllableAnalysis>[];
    final rawTokens = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);

    String lastWordRoman = '';
    for (final rawToken in rawTokens) {
      if (!rawToken.runes.any(_isTaiSonLaChar)) {
        results.add(SyllableAnalysis(
          tai: rawToken,
          roman: rawToken,
          series: 'Khác',
          toneDesc: '',
          spelling: '',
          vietGloss: rawToken,
        ));
        continue;
      }

      // Tách từ dính liền thành từng âm tiết chữ Thái Sơn La chuẩn
      final syllables = _segmentTaiWord(rawToken);
      for (final rawWord in syllables) {
        if (!rawWord.runes.any(_isTaiSonLaChar)) {
          results.add(SyllableAnalysis(
            tai: rawWord,
            roman: rawWord,
            series: 'Khác',
            toneDesc: '',
            spelling: '',
            vietGloss: rawWord,
          ));
          continue;
        }

        if (rawWord == '\uAADB') {
          lastWordRoman = 'côn';
          results.add(const SyllableAnalysis(
            tai: '\uAADB',
            roman: 'côn',
            series: 'Đặc biệt',
            toneDesc: 'Viết tắt chữ "người"',
            spelling: 'cô - nŏ - co lò côn',
            vietGloss: 'người',
          ));
          continue;
        }
        if (rawWord == '\uAADC') {
          lastWordRoman = 'nưng';
          results.add(const SyllableAnalysis(
            tai: '\uAADC',
            roman: 'nưng',
            series: 'Đặc biệt',
            toneDesc: 'Viết tắt chữ "một"',
            spelling: 'cư - ngŏ - nŏ lò nưng',
            vietGloss: 'một',
          ));
          continue;
        }
        if (rawWord == '\uAADD') {
          final rep = lastWordRoman.isNotEmpty ? lastWordRoman : 'xặm';
          results.add(SyllableAnalysis(
            tai: '\uAADD',
            roman: rep,
            series: 'Đặc biệt',
            toneDesc: 'Nhắc lại từ trước',
            spelling: 'nhắc lại: $rep',
            vietGloss: '(lặp lại)',
          ));
          continue;
        }
        if (rawWord == '\uAADE') {
          results.add(const SyllableAnalysis(
            tai: '\uAADE',
            roman: '[mở bài]',
            series: 'Đặc biệt',
            toneDesc: 'Ho hoi — mở đầu bài thơ/hát',
            spelling: 'ký tự mở đầu bài thơ/hát',
            vietGloss: '(mở đầu bài thơ/hát)',
          ));
          continue;
        }
        if (rawWord == '\uAADF') {
          results.add(const SyllableAnalysis(
            tai: '\uAADF',
            roman: '[kết bài]',
            series: 'Đặc biệt',
            toneDesc: 'Koi koi — kết thúc bài thơ/hát',
            spelling: 'ký tự kết thúc bài thơ/hát',
            vietGloss: '(kết thúc bài thơ/hát)',
          ));
          continue;
        }

        final parsed = _parseSingleSyllable(rawWord);
        if (parsed.roman.isNotEmpty) {
          lastWordRoman = parsed.roman;
          results.add(parsed);
        }
      }
    }
    return results;
  }

  static SyllableAnalysis _parseSingleSyllable(String word) {
    final cps = word.runes.toList();
    int i = 0;

    int? preVowel;
    if (i < cps.length && _isPreposedVowel(cps[i])) {
      preVowel = cps[i];
      i++;
    }

    int? initialCp;
    if (i < cps.length && _isConsonant(cps[i])) {
      initialCp = cps[i];
      i++;
    }

    if (initialCp == null) {
      final safe = _stripRawTaiChars(word);
      return SyllableAnalysis(
        tai: word,
        roman: safe,
        series: 'Khác',
        toneDesc: '',
      );
    }

    final initInfo = _initials[initialCp]!;
    String initialSound = initInfo[0] as String;
    final bool isHigh = initInfo[1] as bool;
    final String initialSpellName = initInfo[2] as String;

    int? earlyToneMark;
    while (i < cps.length && _isToneMark(cps[i])) {
      earlyToneMark ??= cps[i];
      i++;
    }

    bool hasMedialW = false;
    String? clusterSecond;
    String? clusterSecondSpell;
    if (i < cps.length && (i + 1 < cps.length) &&
        (cps[i] == 0xAAAB || ((cps[i] == 0xAAAE || cps[i] == 0xAAAF) &&
            (cps[i + 1] == 0xAAB1 || cps[i + 1] == 0xAAB2 || cps[i + 1] == 0xAAB8 || cps[i + 1] == 0xAAB5)))) {
      final next = cps[i + 1];
      if (_isFollowingVowel(next) || _isCombiningVowel(next) || _isToneMark(next) || _finals.containsKey(next)) {
        hasMedialW = true;
        i++;
      }
    } else if (i < cps.length &&
        _isConsonant(cps[i]) &&
        cps[i] != 0xAAAE &&
        !_finals.containsKey(cps[i]) &&
        (i + 1 < cps.length)) {
      final secondInfo = _initials[cps[i]];
      if (secondInfo != null) {
        clusterSecond = secondInfo[0] as String;
        clusterSecondSpell = secondInfo[2] as String;
        i++;
      }
    }

    int? combVowel;
    int? followVowel;
    int? toneMark = earlyToneMark;
    int? finalCp;

    while (i < cps.length) {
      final cp = cps[i];
      if (_isToneMark(cp)) {
        toneMark ??= cp;
      } else if (_isCombiningVowel(cp)) {
        combVowel ??= cp;
      } else if (_isFollowingVowel(cp)) {
        followVowel ??= cp;
      } else if (cp == 0xAAAE && i < cps.length - 1 && followVowel == null && combVowel == null && preVowel == null) {
        followVowel = 0xAAAE;
      } else if (_finals.containsKey(cp)) {
        finalCp ??= cp;
      }
      i++;
    }

    String finalSound = finalCp != null ? (_finals[finalCp]?[0] ?? '') : '';
    final String finalSpellName = finalCp != null ? (_finals[finalCp]?[1] ?? '') : '';
    final bool isDeadFinal = finalCp == 0xAA80 || finalCp == 0xAA9A || finalCp == 0xAA92;

    // Xác định nguyên âm và tên gọi May chuẩn Trang 2–3 & Trang 5–6 chữ Thái Sơn La
    String vowel = '';
    String maySpellName = '';
    if (preVowel == 0xAAB9 && combVowel == 0xAAB8) {
      vowel = hasMedialW ? 'uê' : 'ê';
      maySpellName = 'kê';
    } else if (preVowel == 0xAAB9 && combVowel == 0xAAB7) {
      vowel = 'ơ';
      maySpellName = 'cơ';
    } else if (preVowel == 0xAAB9 && followVowel == 0xAAB1) {
      vowel = 'au';
      maySpellName = 'cau lọm';
    } else if (preVowel == 0xAAB9) {
      vowel = finalSound.isNotEmpty ? 'ươ' : 'ưa';
      maySpellName = 'cưa';
    } else if (preVowel == 0xAAB5) {
      vowel = hasMedialW ? 'oe' : 'e';
      maySpellName = 'ke';
    } else if (preVowel == 0xAAB6) {
      vowel = 'ô';
      maySpellName = 'cô';
    } else if (preVowel == 0xAABC) {
      vowel = 'ay';
      maySpellName = 'cay';
    } else if (preVowel == 0xAABB) {
      vowel = 'aư';
      maySpellName = 'cau';
    } else if (followVowel == 0xAAB1) {
      vowel = hasMedialW ? 'oa' : 'a';
      maySpellName = 'ca';
    } else if (followVowel == 0xAABA) {
      vowel = finalSound.isNotEmpty ? 'uô' : 'ua';
      maySpellName = 'cua';
    } else if (followVowel == 0xAAAE) {
      vowel = 'o';
      maySpellName = 'o';
    } else if (followVowel == 0xAABD) {
      vowel = 'ăn';
      maySpellName = 'căn';
    } else if (combVowel == 0xAAB2) {
      vowel = hasMedialW ? 'uy' : 'i';
      maySpellName = 'ki';
    } else if (combVowel == 0xAAB8) {
      if (hasMedialW) {
        vowel = finalSound.isNotEmpty ? 'uyê' : 'uya';
      } else {
        vowel = finalSound.isNotEmpty ? 'iê' : 'ia';
      }
      maySpellName = 'kia';
    } else if (combVowel == 0xAABE) {
      vowel = finalSound.isEmpty ? 'ăm' : 'ă';
      maySpellName = 'căm';
    } else if (combVowel == 0xAAB3) {
      vowel = 'ư';
      maySpellName = 'cư';
    } else if (combVowel == 0xAAB7) {
      vowel = 'o';
      maySpellName = 'khít';
    } else if (combVowel == 0xAAB4) {
      vowel = 'u';
      maySpellName = 'cu';
    } else if (combVowel == 0xAAB0) {
      vowel = 'ă';
      maySpellName = finalCp == 0xAA89
          ? 'căng'
          : (finalCp == 0xAA92 ? 'cắt' : 'cắc');
    } else if (hasMedialW && finalCp == null) {
      // Phụ âm + vŏ không có may -> âm o
      vowel = 'o';
      maySpellName = 'vŏ';
    } else {
      // Phụ âm đứng một mình theo bảng chữ cái chữ Thái Sơn La (bo, co, đo, ho...)
      vowel = 'o';
    }

    // Điều chỉnh bán nguyên âm cuối vŏ (ꪫ) & dŏ (ꪥ) theo bảng vần Trang 5–6 & 11–16 chữ Thái Sơn La
    if (finalCp == 0xAAAB) {
      if (vowel == 'i' || vowel == 'iê' || vowel == 'ê' || vowel == 'e') {
        finalSound = vowel == 'e' ? 'o' : 'u';
      } else {
        finalSound = 'o';
      }
    }
    if (finalCp == 0xAAA5 && (vowel == 'uy' || vowel == 'oe' || vowel == 'uê')) {
      // Quy tắc Trang 5 (Que = ke - vŏ - dŏ - cŏ) & Trang 6 (Hùy = ki - vŏ - dŏ - hŏ)
      finalSound = '';
    }

    // Quy tắc chính tả tiếng Việt cho cách đọc (c/k/q, ng/ngh)
    if (initialSound == 'c') {
      if (vowel.startsWith('oa') || vowel.startsWith('oe') || vowel.startsWith('uy') || vowel.startsWith('uê')) {
        initialSound = 'q';
        if (vowel.startsWith('o')) {
          vowel = 'u${vowel.substring(1)}';
        }
      } else if (vowel.startsWith('i') || vowel.startsWith('e') || vowel.startsWith('ê')) {
        initialSound = 'k';
      }
    }
    if (initialSound == 'ng' && (vowel.startsWith('i') || vowel.startsWith('e') || vowel.startsWith('ê'))) {
      initialSound = 'ngh';
    }

    int toneNum;
    String toneDesc;
    String toneType = 'none';
    String toneSpell = '';
    bool isProlongedHigh = false;
    bool dropDeadFinalInDisplay = false;

    if (toneMark == 0xAABF || toneMark == 0xAAC0) {
      if (!isHigh) {
        toneNum = 2;
        toneDesc = 'Thanh 2 (Tổ thấp + Mai xiêng nưng → sắc)';
        toneType = 'sac';
        toneSpell = 'xiêng nưng';
      } else {
        toneNum = 5;
        toneDesc = 'Thanh 5 (Tổ cao + Mai xiêng nưng → kéo dài giữa không dấu & huyền)';
        toneType = 'none';
        isProlongedHigh = true;
        toneSpell = 'xiêng nưng';
      }
    } else if (toneMark == 0xAAC1 || toneMark == 0xAAC2) {
      if (!isHigh) {
        toneNum = 3;
        toneDesc = 'Thanh 3 (Tổ thấp + Mai xiêng song → hỏi)';
        toneType = 'hoi';
        toneSpell = 'xiêng song';
      } else {
        toneNum = 6;
        toneDesc = 'Thanh 6 (Tổ cao + Mai xiêng song → nặng)';
        toneType = 'nang';
        toneSpell = 'xiêng song';
      }
    } else if (isDeadFinal) {
      if (!isHigh) {
        toneNum = 7;
        toneType = 'sac';
        // Chỉ bỏ âm cuối khi là chữ co tổ thấp (-k / ꪀ) không có Mai xiêng (vd: mák → má);
        // còn đuôi -t (ꪒ) và -p (ꪚ) giữ đủ âm cuối đọc dấu sắc (vd: bốp, mát)
        if (finalSound == 'c') {
          toneDesc = 'Thanh 7 (Tổ thấp + âm tắc -k ꪀ → đọc như dấu sắc bỏ âm cuối)';
          dropDeadFinalInDisplay = true;
        } else {
          toneDesc = 'Thanh 7 (Tổ thấp + âm tắc -t/-p → dấu sắc giữ đủ âm cuối)';
          dropDeadFinalInDisplay = false;
        }
      } else {
        toneNum = 8;
        toneDesc = 'Thanh 8 (Tổ cao + âm tắc cuối -c/-t/-p → dấu nặng giữ đủ âm cuối)';
        toneType = 'nang';
      }
    } else {
      if (!isHigh) {
        toneNum = 1;
        toneDesc = 'Thanh 1 (Tổ thấp không dấu → huyền)';
        toneType = 'huyen';
      } else {
        toneNum = 4;
        toneDesc = 'Thanh 4 (Tổ cao không dấu → âm cao không dấu)';
        toneType = 'none';
      }
    }

    final tonedVowel = _applyVietnameseTone(vowel, toneType);
    final onset = clusterSecond != null ? '$initialSound$clusterSecond' : initialSound;
    final fullRoman = _stripRawTaiChars('$onset$tonedVowel$finalSound');
    final baseRoman = dropDeadFinalInDisplay
        ? _stripRawTaiChars('$onset$tonedVowel')
        : fullRoman;
    final roman = isProlongedHigh ? '$baseRomanˉ' : baseRoman;

    // Ghép cách đánh vần chuẩn Trang 5 chữ Thái Sơn La:
    // 1.1: Nguyên âm (may) - phụ âm cuối - phụ âm chính (tô) - (dấu thanh) lò <tiếng>
    // 1.2: Nguyên âm (may) - phụ âm giữa (vŏ) - phụ âm cuối - phụ âm chính (tô) lò <tiếng>
    final spellParts = <String>[];
    if (maySpellName.isNotEmpty) spellParts.add(maySpellName);
    if (hasMedialW && maySpellName != 'vŏ') spellParts.add('vŏ');
    if (finalSpellName.isNotEmpty) spellParts.add(finalSpellName);
    spellParts.add(initialSpellName);
    if (clusterSecondSpell != null) spellParts.add(clusterSecondSpell);
    if (toneSpell.isNotEmpty) spellParts.add(toneSpell);
    final spelling = '${spellParts.join(' - ')} lò $roman';

    String gloss = lookupWordGloss(word, fullRoman);
    if (gloss.isEmpty && fullRoman.endsWith('c')) {
      gloss = lookupWordGloss(word, '${fullRoman.substring(0, fullRoman.length - 1)}k');
    }
    if (gloss.isEmpty && roman != fullRoman) {
      gloss = lookupWordGloss(word, roman);
    }

    return SyllableAnalysis(
      tai: word,
      roman: roman,
      series: isHigh ? 'Tổ cao (Thanh $toneNum)' : 'Tổ thấp (Thanh $toneNum)',
      toneDesc: toneDesc,
      spelling: spelling,
      vietGloss: gloss,
    );
  }

  static String _applyVietnameseTone(String vowel, String toneType) {
    if (toneType == 'none' || vowel.isEmpty) return vowel;
    const map = <String, List<String>>{
      'a': ['á', 'à', 'ả', 'ạ'],
      'ă': ['ắ', 'ằ', 'ẳ', 'ặ'],
      'â': ['ấ', 'ầ', 'ẩ', 'ậ'],
      'e': ['é', 'è', 'ẻ', 'ẹ'],
      'ê': ['ế', 'ề', 'ể', 'ệ'],
      'i': ['í', 'ì', 'ỉ', 'ị'],
      'o': ['ó', 'ò', 'ỏ', 'ọ'],
      'ô': ['ố', 'ồ', 'ổ', 'ộ'],
      'ơ': ['ớ', 'ờ', 'ở', 'ợ'],
      'u': ['ú', 'ù', 'ủ', 'ụ'],
      'ư': ['ứ', 'ừ', 'ử', 'ự'],
      'y': ['ý', 'ỳ', 'ỷ', 'ỵ'],
    };
    final idx = switch (toneType) {
      'sac' => 0,
      'huyen' => 1,
      'hoi' => 2,
      'nang' => 3,
      _ => -1,
    };
    if (idx < 0) return vowel;

    final chars = vowel.split('');
    int target = -1;
    for (int k = 0; k < chars.length; k++) {
      if ('ăâêôơư'.contains(chars[k])) {
        target = k;
        break;
      }
    }
    if (target == -1) {
      if (chars.length >= 2 && (chars[0] == 'o' || chars[0] == 'u') && map.containsKey(chars[1])) {
        target = 1;
      } else {
        target = chars.indexWhere((c) => map.containsKey(c));
      }
    }
    if (target >= 0 && map.containsKey(chars[target])) {
      chars[target] = map[chars[target]]![idx];
    }
    return chars.join();
  }

  static String romanToTai(String input) {
    final words = input.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final out = <String>[];
    for (final w in words) {
      final lower = w.toLowerCase().trim();
      // Chỉ tra từ điển khi khớp CHÍNH XÁC CÓ DẤU THANH; tuyệt đối không xóa dấu thanh
      // để tránh ghép nhầm dấu (VD: 'tú' bị ghép nhầm thành 'tụ' ꪕꪴ꫁).
      final exactHit = TaiSonLaDictionary.lookupRomanExact(lower);
      if (exactHit != null) {
        out.add(exactHit.tai);
        continue;
      }
      out.add(_convertSingleRomanSyllable(w));
    }
    return out.join(' ');
  }

  static String _convertSingleRomanSyllable(String raw) {
    final lower = raw.toLowerCase();
    String tone = 'none';
    final sb = StringBuffer();
    for (final ch in lower.split('')) {
      if (ch == 'ˉ') {
        tone = 'prolonged';
        continue;
      }
      final info = _stripTone(ch);
      if (info[1] != 'none') tone = info[1];
      sb.write(info[0]);
    }
    String s = sb.toString();

    const onsetMap = <String, List<String>>{
      'ngh': ['\uAA88', '\uAA89'],
      'kh': ['\uAA82', '\uAA83'],
      'ng': ['\uAA88', '\uAA89'],
      'gh': ['\uAA86', '\uAA87'],
      'gi': ['\uAAA4', '\uAAA5'],
      'ch': ['\uAA8A', '\uAA8B'],
      'ts': ['\uAA8A', '\uAA8B'],
      'nh': ['\uAA90', '\uAA91'],
      'th': ['\uAA96', '\uAA97'],
      'ph': ['\uAAA0', '\uAAA1'],
      'tr': ['\uAA8C', '\uAA8D'],
      'qu': ['\uAA80\uAAAB', '\uAA81\uAAAB'],
      'b': ['\uAA9A', '\uAA9B'],
      'c': ['\uAA80', '\uAA81'],
      'k': ['\uAA80', '\uAA81'],
      'd': ['\uAAA4', '\uAAA5'],
      'đ': ['\uAA92', '\uAA93'],
      'h': ['\uAAAC', '\uAAAD'],
      'l': ['\uAAA8', '\uAAA9'],
      'm': ['\uAAA2', '\uAAA3'],
      'n': ['\uAA98', '\uAA99'],
      'p': ['\uAA9C', '\uAA9D'],
      'x': ['\uAA8E', '\uAA8F'],
      's': ['\uAA8E', '\uAA8F'],
      't': ['\uAA94', '\uAA95'],
      'v': ['\uAAAA', '\uAAAB'],
      'f': ['\uAAA0', '\uAAA1'],
      'g': ['\uAA86', '\uAA87'],
      'r': ['\uAAA6', '\uAAA7'],
    };

    String? matchedOnsetKey;
    if (s.startsWith('gi')) {
      matchedOnsetKey = 'gi';
      final rest = s.substring(2);
      // Nếu sau 'gi' không có nguyên âm khác (VD: gì, gìn, giết) thì giữ lại 'i' làm nguyên âm chính;
      // ngược lại (VD: giang, gia, giàu, giáp, giờ) thì 'gi' là phụ âm đầu hoàn chỉnh.
      final startsWithVowel = rest.isNotEmpty && 'aăâeêoôơuư'.contains(rest[0]);
      s = startsWithVowel ? rest : 'i$rest';
    } else {
      for (final key in onsetMap.keys) {
        if (s.startsWith(key)) {
          matchedOnsetKey = key;
          s = s.substring(key.length);
          break;
        }
      }
    }

    // Xử lý âm đệm tròn môi (-w- viết bằng ꪫ) cho oa, oă, oe, uy, uê, uâ, uơ (VD: hoa, hoàng, xuân, tuấn, nguyễn)
    String medialGlide = '';
    if (matchedOnsetKey != 'qu') {
      if (s.length >= 2 && s.startsWith('o') && 'aăe'.contains(s[1])) {
        medialGlide = '\uAAAB';
        s = s.substring(1);
      } else if (s.length >= 2 && s.startsWith('u') && 'yêâơ'.contains(s[1])) {
        medialGlide = '\uAAAB';
        s = s.substring(1);
      }
    }

    String finalTai = '';
    if (s.endsWith('ng')) {
      finalTai = '\uAA89';
      s = s.substring(0, s.length - 2);
    } else if (s.endsWith('nh')) {
      finalTai = '\uAA89';
      s = s.substring(0, s.length - 2);
    } else if (s.endsWith('ch')) {
      finalTai = '\uAA80';
      s = s.substring(0, s.length - 2);
    } else if (s.endsWith('n') && s != 'ăn' && s != 'ân') {
      finalTai = '\uAA99';
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('m') && s != 'ăm' && s != 'âm') {
      finalTai = '\uAAA3';
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('p')) {
      finalTai = '\uAA9A';
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('t')) {
      finalTai = '\uAA92';
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('c') || s.endsWith('k')) {
      finalTai = '\uAA80';
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('i') && s.length > 1 && s != 'ia' && s != 'iê') {
      finalTai = '\uAAA5';
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('o') && s.length > 1) {
      finalTai = '\uAAAB';
      s = s.substring(0, s.length - 1);
    } else if (s.endsWith('u') && s.length > 1 && s != 'au' && s != 'âu' && s != 'ua' && s != 'uô') {
      finalTai = '\uAAAB';
      s = s.substring(0, s.length - 1);
    }

    // Quy tắc Quyển 1 & Ngôn ngữ học đại cương (tr. 15 & 18):
    // - Phụ âm cuối -p (ꪚ), -t (ꪒ) và may cắc (ă/â + ꪀ): không dùng mai xiêng;
    //   Tổ thấp đọc dấu sắc, Tổ cao đọc dấu nặng.
    // - Phụ âm cuối -c/-k (ꪀ, trừ may cắc) đọc âm thường (giữ đủ -c như Ngọc, Phác, Pạc, Pớc, Lợc, Púc, Pục):
    //   PHẢI có mai xiêng nưng (꪿) cho dấu sắc Tổ thấp và mai xiêng song (꫁) cho dấu nặng Tổ cao.
    final bool isNoToneDeadFinal = finalTai == '\uAA92' ||
        finalTai == '\uAA9A' ||
        (finalTai == '\uAA80' && (s == 'ă' || s == 'â'));
    bool useHigh;
    String toneTai = '';
    if (isNoToneDeadFinal) {
      useHigh = tone == 'nang' || tone == 'huyen' || tone == 'nga';
      toneTai = '';
    } else {
      switch (tone) {
        case 'huyen':
          useHigh = false;
          toneTai = '';
        case 'sac':
          useHigh = false;
          toneTai = '\uAABF';
        case 'hoi':
          useHigh = false;
          toneTai = '\uAAC1';
        case 'prolonged':
        case 'nga':
          useHigh = true;
          toneTai = '\uAABF';
        case 'nang':
          useHigh = true;
          toneTai = '\uAAC1';
        default: // 'none' -> Tổ cao không dấu
          useHigh = true;
          toneTai = '';
      }
    }

    final String baseInitial = matchedOnsetKey != null
        ? (useHigh ? onsetMap[matchedOnsetKey]![1] : onsetMap[matchedOnsetKey]![0])
        : (useHigh ? '\uAAAF' : '\uAAAE');
    final String initialTai = '$baseInitial$medialGlide';

    // Quy tắc vị trí nguyên âm (Quyển 1 & Ngôn ngữ học đại cương tr. 13–15):
    // - Dấu thanh (mai xiêng) đặt trên phụ âm đầu.
    // - Nguyên âm trên/dưới (ki ꪲ, kia ꪸ, cư ꪳ, cu ꪴ, căm ꪾ, cắt/cắc/căng ꪰ):
    //   + Từ không có phụ âm cuối: đặt trên/dưới phụ âm đầu.
    //   + Từ có vần (có phụ âm cuối): đặt trên/dưới PHỤ ÂM CUỐI, KHÔNG đặt ở phụ âm đầu.
    switch (s) {
      case 'a':
        return '$initialTai$toneTai\uAAB1$finalTai';
      case 'ăn':
      case 'ân':
        return '$initialTai$toneTai\uAABD';
      case 'ăm':
      case 'âm':
        return finalTai.isNotEmpty
            ? '$initialTai$toneTai$finalTai\uAABE'
            : '$initialTai\uAABE$toneTai';
      case 'ă':
      case 'â':
        return finalTai.isNotEmpty
            ? '$initialTai$toneTai$finalTai\uAAB0'
            : '$initialTai\uAAB0$toneTai';
      case 'e':
        return '\uAAB5$initialTai$toneTai$finalTai';
      case 'ê':
        return '\uAAB9$initialTai\uAAB8$toneTai$finalTai';
      case 'ơ':
        return '\uAAB9$initialTai\uAAB7$toneTai$finalTai';
      case 'ô':
        return '\uAAB6$initialTai$toneTai$finalTai';
      case 'o':
        return finalTai.isNotEmpty
            ? '$initialTai$toneTai\uAAAE$finalTai'
            : '$initialTai\uAAB7$toneTai';
      case 'i':
      case 'y':
        return finalTai.isNotEmpty
            ? '$initialTai$toneTai$finalTai\uAAB2'
            : '$initialTai\uAAB2$toneTai';
      case 'ia':
      case 'iê':
        return finalTai.isNotEmpty
            ? '$initialTai$toneTai$finalTai\uAAB8'
            : '$initialTai\uAAB8$toneTai';
      case 'u':
        return finalTai.isNotEmpty
            ? '$initialTai$toneTai$finalTai\uAAB4'
            : '$initialTai\uAAB4$toneTai';
      case 'ư':
        return finalTai.isNotEmpty
            ? '$initialTai$toneTai$finalTai\uAAB3'
            : '$initialTai\uAAB3$toneTai';
      case 'ua':
      case 'uô':
        return '$initialTai$toneTai\uAABA$finalTai';
      case 'ưa':
      case 'ươ':
        return '\uAAB9$initialTai$toneTai$finalTai';
      case 'ay':
      case 'ây':
        return '\uAABC$initialTai$toneTai';
      case 'aư':
      case 'ăư':
      case 'âư':
        return '\uAABB$initialTai$toneTai';
      case 'au':
      case 'âu':
        return '\uAAB9$initialTai$toneTai\uAAB1';
      default:
        return '$initialTai$toneTai$finalTai';
    }
  }

  /// Tra nghĩa CHỈ THEO CÁCH ĐỌC TIẾNG VIỆT (không phụ thuộc mặt chữ viết Thái),
  /// hỗ trợ khớp chính xác có dấu -> khớp không dấu thanh -> khớp phiên âm tương đương (-c/-k, x/s, i/y).
  static String lookupWordGloss(String taiWord, String romanWord) {
    final rLower = romanWord.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (rLower.isEmpty) return '';
    final rToneFree = TaiSonLaDictionary.stripTonesKeepVowels(rLower);
    final rPhonetic = TaiSonLaDictionary.normalizePhonetic(rLower);

    // Ưu tiên từ tự thêm của người dùng
    for (final e in _customEntries) {
      final er = e.romanLower.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (er == rLower || TaiSonLaDictionary.stripTonesKeepVowels(er) == rToneFree || TaiSonLaDictionary.normalizePhonetic(er) == rPhonetic) {
        return e.viet;
      }
    }

    // Tra cứu O(1) trên toàn bộ kho từ điển hợp nhất:
    // - Từ đơn (1 âm tiết): giữ nguyên âm chuẩn (o != ô != ơ) qua Exact -> ToneFree để không ghép nhầm nghĩa lạ
    // - Cụm nhiều từ (2+ âm tiết): mở rộng qua cầu nối ngữ âm Sơn La <-> Mường So
    final isMultiWord = rLower.contains(' ');
    final exactOrTone = TaiSonLaDictionary.lookupRomanExact(rLower) ??
        TaiSonLaDictionary.lookupRomanToneFree(rToneFree);
    if (exactOrTone != null) return exactOrTone.viet;
    if (isMultiWord) {
      final rBridge = TaiSonLaDictionary.normalizeBridge(rLower);
      final hit = TaiSonLaDictionary.lookupRomanPhonetic(rPhonetic) ??
          TaiSonLaDictionary.lookupRomanBridge(rBridge);
      return hit?.viet ?? '';
    }
    return '';
  }

  static String _stripTonesKeepVowels(String s) {
    final lower = s.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
    final sb = StringBuffer();
    for (final ch in lower.split('')) {
      sb.write(_stripTone(ch)[0]);
    }
    return sb.toString();
  }

  static String _normalizePhonetic(String s) {
    var norm = _normalizeLatin(s).replaceAll(RegExp(r'\s+'), ' ');
    norm = norm.replaceAll(RegExp(r'k\b'), 'c');
    norm = norm.replaceAll('s', 'x');
    norm = norm.replaceAll('y', 'i');
    return norm;
  }

  static String _cleanGlossForSentence(String rawGloss) {
    var g = rawGloss.replaceAll(RegExp(r'\([^)]*\)'), '').trim();
    g = g.split(RegExp(r'[,;/]')).first.trim();
    return g.isNotEmpty ? g : rawGloss.trim();
  }

  static String _lookupSentenceOffline(String taiText, List<SyllableAnalysis> syllables) {
    if (syllables.isEmpty) return '';
    final out = <String>[];
    int idx = 0;
    while (idx < syllables.length) {
      bool matched = false;
      // 1. Ưu tiên khớp trọn cụm dài nhất (5 -> 2 âm tiết) theo từ điển & cầu nối Sơn La <-> Mường So
      for (int len = 5; len >= 2; len--) {
        if (idx + len > syllables.length) continue;
        final slice = syllables.sublist(idx, idx + len);
        final phraseTai = slice.map((e) => e.tai).join(' ');
        final phraseRoman = slice.map((e) => e.roman).join(' ');
        var gloss = lookupWordGloss(phraseTai, phraseRoman);
        if (gloss.isEmpty && len <= 4) {
          final fuzzy = TaiSonLaDictionary.fuzzyLookupMultiWord(phraseRoman);
          if (fuzzy != null) gloss = fuzzy.viet;
        }
        if (gloss.isNotEmpty) {
          out.add(_cleanGlossForSentence(gloss));
          idx += len;
          matched = true;
          break;
        }
      }
      if (!matched) {
        final s = syllables[idx];
        final g = s.vietGloss.isNotEmpty ? s.vietGloss : lookupWordGloss(s.tai, s.roman);
        if (g.isNotEmpty) {
          out.add(_cleanGlossForSentence(g));
        } else {
          final safeRoman = _stripRawTaiChars(s.roman);
          if (safeRoman.isNotEmpty) {
            out.add(safeRoman);
          }
        }
        idx++;
      }
    }
    return out.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<String> _stripTone(String ch) {
    const groups = <String, List<String>>{
      'a': ['á', 'à', 'ả', 'ã', 'ạ'],
      'ă': ['ắ', 'ằ', 'ẳ', 'ẵ', 'ặ'],
      'â': ['ấ', 'ầ', 'ẩ', 'ẫ', 'ậ'],
      'e': ['é', 'è', 'ẻ', 'ẽ', 'ẹ'],
      'ê': ['ế', 'ề', 'ể', 'ễ', 'ệ'],
      'i': ['í', 'ì', 'ỉ', 'ĩ', 'ị'],
      'o': ['ó', 'ò', 'ỏ', 'õ', 'ọ'],
      'ô': ['ố', 'ồ', 'ổ', 'ỗ', 'ộ'],
      'ơ': ['ớ', 'ờ', 'ở', 'ỡ', 'ợ'],
      'u': ['ú', 'ù', 'ủ', 'ũ', 'ụ'],
      'ư': ['ứ', 'ừ', 'ử', 'ữ', 'ự'],
      'y': ['ý', 'ỳ', 'ỷ', 'ỹ', 'ỵ'],
    };
    const toneNames = ['sac', 'huyen', 'hoi', 'nga', 'nang'];
    for (final entry in groups.entries) {
      final pos = entry.value.indexOf(ch);
      if (pos >= 0) {
        return [entry.key, toneNames[pos]];
      }
    }
    return [ch, 'none'];
  }

  static String _normalizeLatin(String s) {
    final lower = s.toLowerCase().replaceAll('ˉ', '').trim();
    final sb = StringBuffer();
    for (final ch in lower.split('')) {
      final base = _stripTone(ch)[0];
      switch (base) {
        case 'ă':
        case 'â':
          sb.write('a');
        case 'ê':
          sb.write('e');
        case 'ô':
        case 'ơ':
          sb.write('o');
        case 'ư':
          sb.write('u');
        case 'đ':
          sb.write('d');
        default:
          sb.write(base);
      }
    }
    return sb.toString();
  }
}
