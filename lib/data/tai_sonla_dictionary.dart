import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

/// Từ điển hợp nhất Chữ Thái cổ truyền Sơn La (QĐ 1428/2013) & Từ vựng Thái - Việt (Mường So, Lai Châu)
/// Tải ngoại tuyến 100% từ assets/data/thai_sonla_dictionary.json (13.247 mục từ) cùng chỉ mục băm O(1).

class TaiDictEntry {
  final String tai;
  final String roman;
  final String viet;
  final String category;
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
  })  : romanLower = roman.toLowerCase(),
        romanNorm = TaiSonLaDictionary.normalizeLatin(roman),
        romanLoose = TaiSonLaDictionary.loosePhonetic(roman.toLowerCase()),
        wordCount = _countWords(roman),
        vietLower = viet.toLowerCase(),
        vietNorm = TaiSonLaDictionary.normalizeLatin(viet);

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
    'Ví dụ QĐ 1428',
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

      const prefixes = ['con ', 'quả ', 'cây ', 'người ', 'bàn ', 'buổi ', 'ngôi ', 'bông '];

      for (final item in decoded) {
        if (item is! Map) continue;
        final tai = (item['t'] ?? '').toString();
        final roman = (item['r'] ?? '').toString();
        final viet = (item['v'] ?? '').toString();
        final cat = (item['c'] ?? 'Từ vựng tổng hợp').toString();
        if (roman.isEmpty || viet.isEmpty) continue;

        final entry = TaiDictEntry(tai: tai, roman: roman, viet: viet, category: cat);
        list.add(entry);

        // Chỉ mục theo phiên âm (giữ ưu tiên mục từ xuất hiện trước — 214 mục QĐ 1428 nằm đầu)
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
    final lower = s.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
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
    final lower = s.toLowerCase().trim();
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

  /// Chuẩn hóa cầu nối ngữ âm giữa phát âm Sơn La (QĐ 1428) và từ điển Mường So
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
}
