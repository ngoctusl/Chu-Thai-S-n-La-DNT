import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

/// Từ điển hợp nhất Chữ Thái cổ truyền Sơn La & Từ vựng Thái - Việt (Mường So, Lai Châu)
/// Tải ngoại tuyến 100% từ assets/data/thai_sonla_dictionary.json (13.247 mục từ) cùng chỉ mục băm O(1).

class TaiDictEntry {
  final String tai;
  final String roman;
  final String viet;
  final String category;
  final String dialect;
  final String romanLower;
  final String romanNorm;
  final String romanLoose;
  final int wordCount;
  final String vietLower;
  final String vietNorm;

  TaiDictEntry({
    required this.tai,
    required this.roman,
    required this.viet,
    required this.category,
    this.dialect = 'MS',
  })  : romanLower = roman.toLowerCase(),
        romanNorm = TaiSonLaDictionary.normalizeLatin(roman),
        romanLoose = TaiSonLaDictionary.loosePhonetic(roman.toLowerCase()),
        wordCount = _countWords(roman),
        vietLower = viet.toLowerCase(),
        vietNorm = TaiSonLaDictionary.normalizeLatin(viet);

  bool get isSonLaStandard => dialect == 'SL';

  static int _countWords(String s) {
    final t = s.trim();
    if (t.isEmpty) return 0;
    return t.split(RegExp(r'\s+')).length;
  }
}

class TaiSonLaDictionary {
  TaiSonLaDictionary._();

  static const List<String> categories = [
    'Tất cả',
    'Ví dụ chuẩn',
    'Giao tiếp & Xưng hô',
    'Gia đình & Con người',
    'Thiên nhiên & Bản mường',
    'Thực vật',
    'Động vật',
    'Ẩm thực & Đời sống',
    'Bệnh lý & Y học',
    'Văn hóa & Tín ngưỡng',
    'Động từ & Hoạt động',
    'Tính từ & Trạng thái',
    'Thời gian & Số đếm',
    'Gia đình & Dòng tộc',
    'Bản làng & Quê hương',
    'Thiên nhiên & Thời gian',
    'Văn hóa dân tộc',
    'Đất nước & Con người',
    'Đảng & Bác Hồ',
    'Lao động & Sản xuất',
    'Khoa học & Giáo dục',
    'Chăm sóc sức khỏe',
    'Bảo vệ Tổ quốc',
    'Từ vựng tổng hợp',
  ];

  static bool _loaded = false;
  static List<TaiDictEntry> _entries = [];

  // Chỉ mục băm O(1) phục vụ tra cứu & dịch ngoại tuyến tức thì trên 13.200+ mục từ
  static final Map<String, TaiDictEntry> _byRomanExact = {};
  static final Map<String, TaiDictEntry> _byRomanToneFree = {};
  static final Map<String, TaiDictEntry> _byRomanPhonetic = {};
  static final Map<String, TaiDictEntry> _byRomanBridge = {};
  static final Map<String, TaiDictEntry> _byVietExact = {};
  static final Map<String, TaiDictEntry> _byVietNorm = {};
  static final Map<String, TaiDictEntry> _byVietCore = {};
  // Chỉ mục gom theo số âm tiết giúp so khớp giọng nói mờ nhanh gấp ~15-20 lần
  static final Map<int, List<TaiDictEntry>> _byWordCount = {};
  // Chỉ mục âm tiết & cụm từ chữ Thái chữ Thái Sơn La phục vụ tinh chỉnh dấu cách chữ viết tay (Global Viterbi)
  static final Set<String> _validTaiSyls = {};
  static final Set<String> _validTaiSylsNoTone = {};
  static final Set<String> _validTaiSylsSeriesFree = {};
  static final Set<String> _validTaiPhrases = {};

  static List<TaiDictEntry> get entries => _entries;
  static bool get isLoaded => _loaded;

  /// Nạp toàn bộ kho từ điển hợp nhất từ JSON asset & dựng chỉ mục băm O(1)
  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    try {
      final raw = await rootBundle.loadString('assets/data/thai_sonla_dictionary.json');
      final decoded = jsonDecode(raw) as List<dynamic>;
      final list = <TaiDictEntry>[];
      _byRomanExact.clear();
      _byRomanToneFree.clear();
      _byRomanPhonetic.clear();
      _byRomanBridge.clear();
      _byVietExact.clear();
      _byVietNorm.clear();
      _byVietCore.clear();
      _byWordCount.clear();
      _validTaiSyls.clear();
      _validTaiSylsNoTone.clear();
      _validTaiSylsSeriesFree.clear();
      _validTaiPhrases.clear();

      const prefixes = ['con ', 'quả ', 'cây ', 'người ', 'bàn ', 'buổi ', 'ngôi ', 'bông '];

      for (final item in decoded) {
        if (item is! Map) continue;
        final tai = (item['t'] ?? '').toString();
        final roman = (item['r'] ?? '').toString();
        final viet = (item['v'] ?? '').toString();
        final cat = (item['c'] ?? 'Từ vựng tổng hợp').toString();
        final src = (item['s'] ?? '').toString();
        final dialect = (item['d'] ?? (src == 'chữ Thái Sơn La' ? 'SL' : 'MS')).toString();
        if (roman.isEmpty || viet.isEmpty) continue;

        final entry = TaiDictEntry(tai: tai, roman: roman, viet: viet, category: cat, dialect: dialect);
        list.add(entry);

        // Chỉ mục theo phiên âm (giữ ưu tiên mục từ xuất hiện trước — 214 mục chữ Thái Sơn La nằm đầu)
        final rKey = entry.romanLower.replaceAll(RegExp(r'\s+'), ' ').trim();
        _byRomanExact.putIfAbsent(rKey, () => entry);
        final rTf = stripTonesKeepVowels(rKey);
        _byRomanToneFree.putIfAbsent(rTf, () => entry);
        final rPh = normalizePhonetic(rKey);
        _byRomanPhonetic.putIfAbsent(rPh, () => entry);
        final rBr = normalizeBridge(rKey);
        _byRomanBridge.putIfAbsent(rBr, () => entry);
        if (entry.wordCount > 0) {
          _byWordCount.putIfAbsent(entry.wordCount, () => <TaiDictEntry>[]).add(entry);
        }

        // Nạp chỉ mục âm tiết & cụm chữ Thái chữ Thái Sơn La cho bộ sửa dấu cách viết tay (Viterbi)
        final taiClean = tai.trim();
        if (taiClean.isNotEmpty) {
          final tParts = taiClean.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
          if (tParts.isNotEmpty && tParts.every(_isPureTaiWord)) {
            for (final p in tParts) {
              // Bỏ qua các mục 1 ký tự đơn lẻ trong bảng chữ cái (trừ ꫛ côn / ꫜ nưng) để không bao giờ xé rời âm tiết 3 ký tự
              if (p.runes.length <= 1 && p != 'ꫛ' && p != 'ꫜ') continue;
              _validTaiSyls.add(p);
              final nt = _stripTaiTones(p);
              if (nt.runes.length >= 2 || nt == 'ꫛ' || nt == 'ꫜ') {
                _validTaiSylsNoTone.add(nt);
                _validTaiSylsSeriesFree.add(_foldTaiSeries(nt));
              }
            }
            if (tParts.length >= 2) {
              final joined = tParts.join(' ');
              _validTaiPhrases.add(joined);
              _validTaiPhrases.add(_stripTaiTones(joined));
            }
          }
        }

        // Chỉ mục theo nghĩa tiếng Việt
        final parts = entry.vietLower
            .replaceAll(RegExp(r'\([^)]*\)'), '')
            .split(RegExp(r'[,;/]'))
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty);
        for (final p in parts) {
          _byVietExact.putIfAbsent(p, () => entry);
          final pn = normalizeLatin(p);
          if (pn.isNotEmpty) {
            _byVietNorm.putIfAbsent(pn, () => entry);
          }
          for (final pref in prefixes) {
            if (p.startsWith(pref)) {
              final core = p.substring(pref.length).trim();
              if (core.isNotEmpty) {
                _byVietCore.putIfAbsent(core, () => entry);
              }
            }
          }
        }
      }

      _entries = list;
      _loaded = true;
    } catch (_) {
      _loaded = true;
    }
  }

  static TaiDictEntry? lookupRomanExact(String rLower) => _byRomanExact[rLower];
  static TaiDictEntry? lookupRomanToneFree(String rToneFree) => _byRomanToneFree[rToneFree];
  static TaiDictEntry? lookupRomanPhonetic(String rPhonetic) => _byRomanPhonetic[rPhonetic];
  static TaiDictEntry? lookupRomanBridge(String rBridge) => _byRomanBridge[rBridge];
  static TaiDictEntry? lookupVietExact(String vLower) => _byVietExact[vLower];
  static TaiDictEntry? lookupVietNorm(String vNorm) => _byVietNorm[vNorm];
  static TaiDictEntry? lookupVietCore(String vLower) => _byVietCore[vLower];

  static String stripTonesKeepVowels(String s) {
    final lower = s.toLowerCase().replaceAll('ˉ', '').trim().replaceAll(RegExp(r'\s+'), ' ');
    const map = {
      'á': 'a', 'à': 'a', 'ả': 'a', 'ã': 'a', 'ạ': 'a',
      'ắ': 'ă', 'ằ': 'ă', 'ẳ': 'ă', 'ẵ': 'ă', 'ặ': 'ă',
      'ấ': 'â', 'ầ': 'â', 'ẩ': 'â', 'ẫ': 'â', 'ậ': 'â',
      'é': 'e', 'è': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ẹ': 'e',
      'ế': 'ê', 'ề': 'ê', 'ể': 'ê', 'ễ': 'ê', 'ệ': 'ê',
      'í': 'i', 'ì': 'i', 'ỉ': 'i', 'ĩ': 'i', 'ị': 'i',
      'ó': 'o', 'ò': 'o', 'ỏ': 'o', 'õ': 'o', 'ọ': 'o',
      'ố': 'ô', 'ồ': 'ô', 'ổ': 'ô', 'ỗ': 'ô', 'ộ': 'ô',
      'ớ': 'ơ', 'ờ': 'ơ', 'ở': 'ơ', 'ỡ': 'ơ', 'ợ': 'ơ',
      'ú': 'u', 'ù': 'u', 'ủ': 'u', 'ũ': 'u', 'ụ': 'u',
      'ứ': 'ư', 'ừ': 'ư', 'ử': 'ư', 'ữ': 'ư', 'ự': 'ư',
      'ý': 'y', 'ỳ': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ỵ': 'y',
    };
    final sb = StringBuffer();
    for (int i = 0; i < lower.length; i++) {
      final ch = lower[i];
      sb.write(map[ch] ?? ch);
    }
    return sb.toString();
  }

  static String normalizeLatin(String s) {
    final lower = s.toLowerCase().replaceAll('ˉ', '').trim();
    const map = {
      'á': 'a', 'à': 'a', 'ả': 'a', 'ã': 'a', 'ạ': 'a',
      'ă': 'a', 'ắ': 'a', 'ằ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a',
      'â': 'a', 'ấ': 'a', 'ầ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a',
      'đ': 'd',
      'é': 'e', 'è': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ẹ': 'e',
      'ê': 'e', 'ế': 'e', 'ề': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
      'í': 'i', 'ì': 'i', 'ỉ': 'i', 'ĩ': 'i', 'ị': 'i',
      'ó': 'o', 'ò': 'o', 'ỏ': 'o', 'õ': 'o', 'ọ': 'o',
      'ô': 'o', 'ố': 'o', 'ồ': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o',
      'ơ': 'o', 'ớ': 'o', 'ờ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o',
      'ú': 'u', 'ù': 'u', 'ủ': 'u', 'ũ': 'u', 'ụ': 'u',
      'ư': 'u', 'ứ': 'u', 'ừ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u',
      'ý': 'y', 'ỳ': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ỵ': 'y',
    };
    final sb = StringBuffer();
    for (int i = 0; i < lower.length; i++) {
      final ch = lower[i];
      sb.write(map[ch] ?? ch);
    }
    return sb.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String normalizePhonetic(String s) {
    var norm = normalizeLatin(s);
    norm = norm.replaceAll(RegExp(r'k\b'), 'c');
    norm = norm.replaceAll('s', 'x');
    norm = norm.replaceAll('y', 'i');
    return norm;
  }

  /// Chuẩn hóa cầu nối ngữ âm giữa phát âm Sơn La và từ điển Mường So
  /// giúp khớp trọn cụm 2–5 từ thay vì tách rời từng âm tiết.
  static String normalizeBridge(String s) {
    var p = normalizePhonetic(s);
    p = p.replaceAll('uong', 'ong').replaceAll('uon', 'on').replaceAll('uom', 'om');
    p = p.replaceAll('uoc', 'oc').replaceAll('uot', 'ot').replaceAll('uo', 'o');
    p = p.replaceAll('ie', 'ia');
    p = p.replaceAll(RegExp(r'\bcun\b'), 'con');
    p = p.replaceAll(RegExp(r'\bhon\b'), 'huon');
    return p;
  }

  /// So khớp mờ tốc độ cao dành riêng cho cụm 2–4 âm tiết (ngưỡng chặt >= 0.84)
  static TaiDictEntry? fuzzyLookupMultiWord(String phrase) {
    final targetLoose = loosePhonetic(phrase);
    final words = targetLoose.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.length < 2 || words.length > 4) return null;
    final bucket = _byWordCount[words.length];
    if (bucket == null || bucket.isEmpty) return null;
    final firstCh = targetLoose[0];
    TaiDictEntry? best;
    double bestSim = 0.0;
    for (final e in bucket) {
      final cand = e.romanLoose;
      if (cand.isEmpty || cand[0] != firstCh) continue;
      final maxLen = cand.length > targetLoose.length ? cand.length : targetLoose.length;
      if ((cand.length - targetLoose.length).abs() > 2) continue;
      final sim = 1.0 - (_levenshtein(targetLoose, cand) / maxLen);
      if (sim > bestSim) {
        bestSim = sim;
        best = e;
        if (bestSim >= 0.96) break;
      }
    }
    return bestSim >= 0.84 ? best : null;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);
    for (int i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        final del = prev[j] + 1;
        final ins = curr[j - 1] + 1;
        final sub = prev[j - 1] + cost;
        curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      for (int j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[b.length];
  }

  static String loosePhonetic(String s) {
    var p = normalizePhonetic(s);
    p = p.replaceAll('q', 'c').replaceAll('k', 'c');
    p = p.replaceAll('ph', 'f');
    p = p.replaceAll('gi', 'd').replaceAll('r', 'd');
    p = p.replaceAll('tr', 'ch');
    return p;
  }

  static TaiDictEntry? _fuzzyLookupPhrase(String phrase) {
    final pLow = phrase.toLowerCase().trim();
    if (pLow.isEmpty) return null;
    final exact = _byRomanExact[pLow] ??
        _byRomanToneFree[stripTonesKeepVowels(pLow)] ??
        _byRomanPhonetic[normalizePhonetic(pLow)];
    if (exact != null) return exact;

    final targetLoose = loosePhonetic(pLow);
    if (targetLoose.length < 2) return null;
    final targetWords = targetLoose.split(' ').length;
    final bucket = _byWordCount[targetWords];
    if (bucket == null || bucket.isEmpty) return null;
    final firstCh = targetLoose[0];

    TaiDictEntry? best;
    double bestSim = 0.0;
    for (final e in bucket) {
      final candLoose = e.romanLoose;
      if (candLoose.isEmpty) continue;
      if (candLoose[0] != firstCh && (candLoose.length - targetLoose.length).abs() > 2) continue;
      final maxLen = candLoose.length > targetLoose.length ? candLoose.length : targetLoose.length;
      if ((candLoose.length - targetLoose.length).abs() > (maxLen * 0.35).ceil()) continue;
      final dist = _levenshtein(targetLoose, candLoose);
      final sim = 1.0 - (dist / maxLen);
      if (sim > bestSim) {
        bestSim = sim;
        best = e;
        if (bestSim >= 0.96) break;
      }
    }
    return bestSim >= 0.72 ? best : null;
  }

  /// So khớp giọng nói tiếng Thái (nhận qua ASR vi-VN) trên toàn bộ 13.247 mục từ
  static Map<String, String> matchSpokenTaiPhrase(List<String> candidates) {
    if (candidates.isEmpty) return const {'tai': '', 'roman': '', 'viet': ''};

    // 1. Thử khớp nguyên cụm trên cả 5 ứng viên ASR trả về
    for (final c in candidates) {
      final clean = c.replaceAll(RegExp(r'[.,!?;:()"\[\]]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final hit = _fuzzyLookupPhrase(clean);
      if (hit != null) {
        return {'tai': hit.tai, 'roman': hit.roman, 'viet': hit.viet};
      }
    }

    // 2. Ghép cụm dài nhất (4 -> 1 từ) trên ứng viên tốt nhất
    final words = candidates.first
        .replaceAll(RegExp(r'[.,!?;:()"\[\]]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final taiParts = <String>[];
    final romanParts = <String>[];
    final vietParts = <String>[];
    int i = 0;
    while (i < words.length) {
      TaiDictEntry? matched;
      int usedLen = 1;
      for (int len = 4; len >= 1; len--) {
        if (i + len > words.length) continue;
        final phrase = words.sublist(i, i + len).join(' ');
        final hit = _fuzzyLookupPhrase(phrase);
        if (hit != null) {
          matched = hit;
          usedLen = len;
          break;
        }
      }
      if (matched != null) {
        taiParts.add(matched.tai);
        romanParts.add(matched.roman);
        vietParts.add(matched.viet.split(',').first.trim());
        i += usedLen;
      } else {
        romanParts.add(words[i]);
        vietParts.add('[${words[i]}]');
        i++;
      }
    }
    return {
      'tai': taiParts.join(' ').trim(),
      'roman': romanParts.join(' ').trim(),
      'viet': vietParts.join(' ').trim(),
    };
  }

  // ===========================================================================
  // BỘ TINH CHỈNH DẤU CÁCH CHỮ VIẾT TAY (GLOBAL VITERBI + TỪ ĐIỂN chữ Thái Sơn La)
  // Tự xử lý cả 2 trường hợp viết tay:
  //   1) Khoảng trống trong từ quá rộng -> tự ghép lại thành từ có nghĩa
  //   2) Khoảng trống giữa hai từ quá hẹp/dính nhau -> tự tách đúng ranh giới từ
  // Giữ nguyên 100% ký tự đã nhận diện, chỉ tối ưu vị trí dấu cách.
  // ===========================================================================
  static bool _isPureTaiWord(String s) {
    if (s.isEmpty) return false;
    for (final cp in s.runes) {
      if (cp < 0xAA80 || cp > 0xAADF) return false;
    }
    return true;
  }

  static bool _isTaiPreVowel(int cp) =>
      cp == 0xAAB5 || cp == 0xAAB6 || cp == 0xAAB9 || cp == 0xAABB || cp == 0xAABC;

  static bool _isTaiRightVowel(int cp) =>
      cp == 0xAAB1 || cp == 0xAABA || cp == 0xAABD;

  static bool _isTaiAboveBelowVowel(int cp) =>
      cp == 0xAAB0 || cp == 0xAAB2 || cp == 0xAAB3 || cp == 0xAAB4 ||
      cp == 0xAAB7 || cp == 0xAAB8 || cp == 0xAABE;

  static bool _isTaiTone(int cp) => cp == 0xAABF || cp == 0xAAC1;

  static String _stripTaiTones(String s) {
    final sb = StringBuffer();
    for (final cp in s.runes) {
      if (!_isTaiTone(cp)) sb.writeCharCode(cp);
    }
    return sb.toString();
  }

  /// Gộp cặp tổ thấp/tổ cao (0xAA80..0xAAAF) về cùng mã để nhận diện biến thể âm tiết
  static String _foldTaiSeries(String s) {
    final sb = StringBuffer();
    for (final cp in s.runes) {
      if (cp >= 0xAA80 && cp <= 0xAAAF) {
        sb.writeCharCode(cp & ~1);
      } else {
        sb.writeCharCode(cp);
      }
    }
    return sb.toString();
  }

  static bool _isLegalQd1428Candidate(List<String> clusters) {
    if (clusters.isEmpty || clusters.length > 5) return false;
    for (int idx = 1; idx < clusters.length; idx++) {
      if (_isTaiPreVowel(clusters[idx].runes.first)) return false;
    }
    final firstCp = clusters.first.runes.first;
    if (_isTaiRightVowel(firstCp) || _isTaiAboveBelowVowel(firstCp) || _isTaiTone(firstCp)) {
      return false;
    }
    if (_isTaiPreVowel(clusters.last.runes.first)) return false;
    return true;
  }

  static bool _isValidQd1428Shape(List<String> clusters) {
    if (!_isLegalQd1428Candidate(clusters)) return false;
    bool hasVowel = false;
    for (int idx = 0; idx < clusters.length; idx++) {
      for (final cp in clusters[idx].runes) {
        if (_isTaiPreVowel(cp) || _isTaiRightVowel(cp) || _isTaiAboveBelowVowel(cp)) {
          hasVowel = true;
          break;
        }
      }
      if (idx > 0 && clusters[idx].runes.first == 0xAAAE) {
        hasVowel = true;
      }
    }
    if (clusters.length == 1 && !hasVowel) return false;
    return true;
  }

  static String _globalViterbiTaiSpan(List<String> taiTokens) {
    if (_validTaiSyls.isEmpty) return taiTokens.join(' ');
    final clusters = <String>[];
    final hadSpaceBefore = <bool>[];
    for (int ti = 0; ti < taiTokens.length; ti++) {
      final tok = taiTokens[ti];
      bool firstInTok = true;
      for (final cp in tok.runes) {
        final ch = String.fromCharCode(cp);
        if (_isTaiAboveBelowVowel(cp) || _isTaiTone(cp)) {
          if (clusters.isNotEmpty) {
            clusters[clusters.length - 1] += ch;
          } else {
            clusters.add(ch);
            hadSpaceBefore.add(ti > 0 && firstInTok);
            firstInTok = false;
          }
        } else {
          clusters.add(ch);
          hadSpaceBefore.add(ti > 0 && firstInTok);
          firstInTok = false;
        }
      }
    }

    final n = clusters.length;
    if (n <= 1) return taiTokens.join(' ');

    final dpScore = List<double>.filled(n + 1, double.negativeInfinity);
    final dpWords = List<List<String>?>.filled(n + 1, null);
    dpScore[0] = 0.0;
    dpWords[0] = const <String>[];

    for (int i = 1; i <= n; i++) {
      double bestSc = double.negativeInfinity;
      List<String>? bestWords;
      final startJ = (i - 5) > 0 ? (i - 5) : 0;
      for (int j = startJ; j < i; j++) {
        if (dpWords[j] == null) continue;
        final sub = clusters.sublist(j, i);
        final cand = sub.join();
        double sc;
        if (!_isLegalQd1428Candidate(sub)) {
          if (i - j == 1) {
            sc = -25.0;
          } else {
            continue;
          }
        } else {
          final candNt = _stripTaiTones(cand);
          if (_validTaiSyls.contains(cand)) {
            sc = 15.0;
          } else if (_validTaiSylsNoTone.contains(candNt)) {
            sc = 10.0;
          } else if (_validTaiSylsSeriesFree.contains(_foldTaiSeries(candNt))) {
            sc = 7.0;
          } else if (_isValidQd1428Shape(sub)) {
            sc = 1.5;
          } else {
            sc = -14.0;
          }
          if (sc > 0) {
            sc += 0.35 * (i - j);
          }
          // Phạt cố định cho mỗi ranh giới từ mới để không bao giờ xé một âm tiết hợp lệ thành 2 mảnh rời
          sc -= 6.0;
          if (i - j == 1 && cand != 'ꫛ' && cand != 'ꫜ' && cand.runes.length <= 1) {
            sc -= 14.0;
          }
        }

        // Ưu tiên mềm theo khoảng trống hình học OCR đo được (từ điển vẫn dễ dàng sửa khi viết tay quá rộng/hẹp)
        if (j > 0 && hadSpaceBefore[j]) {
          sc += 2.4;
        }
        for (int k = j + 1; k < i; k++) {
          if (hadSpaceBefore[k]) sc -= 1.2;
        }

        final prevWords = dpWords[j]!;
        if (prevWords.isNotEmpty) {
          final bi = '${prevWords.last} $cand';
          if (_validTaiPhrases.contains(bi)) {
            sc += 9.0;
          } else if (_validTaiPhrases.contains(_stripTaiTones(bi))) {
            sc += 5.5;
          }
        }

        final total = dpScore[j] + sc;
        if (total > bestSc) {
          bestSc = total;
          bestWords = <String>[...prevWords, cand];
        }
      }
      if (bestWords != null) {
        dpScore[i] = bestSc;
        dpWords[i] = bestWords;
      }
    }

    final res = dpWords[n];
    return res != null ? res.join(' ') : taiTokens.join(' ');
  }

  /// Tinh chỉnh dấu cách trên toàn bộ văn bản (hỗ trợ nhiều dòng & song ngữ Thái + Việt)
  static String refineHandwrittenSpacing(String rawText) {
    if (rawText.trim().isEmpty || _validTaiSyls.isEmpty) return rawText;
    final lines = rawText.split('\n');
    final outLines = <String>[];
    for (final line in lines) {
      final tokens = line.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
      if (tokens.isEmpty) {
        outLines.add('');
        continue;
      }
      final out = <String>[];
      final taiBuf = <String>[];
      for (final tok in tokens) {
        if (_isPureTaiWord(tok)) {
          taiBuf.add(tok);
        } else {
          if (taiBuf.isNotEmpty) {
            out.add(_globalViterbiTaiSpan(taiBuf));
            taiBuf.clear();
          }
          out.add(tok);
        }
      }
      if (taiBuf.isNotEmpty) {
        out.add(_globalViterbiTaiSpan(taiBuf));
      }
      outLines.add(out.join(' '));
    }
    return outLines.join('\n').trim();
  }
}
