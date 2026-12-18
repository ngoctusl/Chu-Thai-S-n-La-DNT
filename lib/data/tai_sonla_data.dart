/// Dữ liệu trích xuất đầy đủ từ:
/// "BỘ CHỮ CỔ TRUYỀN DÂN TỘC THÁI TỈNH SƠN LA"
/// (Phê chuẩn kèm theo Quyết định số 1428/QĐ-UBND ngày 09/7/2013 của UBND tỉnh Sơn La)

class TaiConsonantPair {
  final int index;
  final String lowChar;
  final String lowRead;
  final String highChar;
  final String highRead;
  final String vietEquiv;
  final String latinIpa;

  const TaiConsonantPair({
    required this.index,
    required this.lowChar,
    required this.lowRead,
    required this.highChar,
    required this.highRead,
    required this.vietEquiv,
    required this.latinIpa,
  });
}

class TaiVowel {
  final int index;
  final String code;
  final String displayPattern;
  final String name;
  final String vietEquiv;
  final String latinIpa;
  final String positionNote;
  final String positionType; // 'before', 'above', 'below', 'after_mid', 'around', 'special'

  const TaiVowel({
    required this.index,
    required this.code,
    required this.displayPattern,
    required this.name,
    required this.vietEquiv,
    required this.latinIpa,
    required this.positionNote,
    required this.positionType,
  });
}

class TaiSpecialChar {
  final String char;
  final String name;
  final String equivTai;
  final String meaning;

  const TaiSpecialChar({
    required this.char,
    required this.name,
    required this.equivTai,
    required this.meaning,
  });
}

class TaiToneRule {
  final int toneNumber;
  final String title;
  final String consonantSeries;
  final String markChar;
  final String vietToneEquiv;
  final String exampleTai;
  final String exampleRead;
  final String exampleMeaning;

  const TaiToneRule({
    required this.toneNumber,
    required this.title,
    required this.consonantSeries,
    required this.markChar,
    required this.vietToneEquiv,
    required this.exampleTai,
    required this.exampleRead,
    required this.exampleMeaning,
  });
}

class TaiRhymeGroup {
  final int index;
  final String vowelPattern;
  final String vowelRead;
  final List<Map<String, String>> rhymes; // {'tai': '...', 'read': '...'}

  const TaiRhymeGroup({
    required this.index,
    required this.vowelPattern,
    required this.vowelRead,
    required this.rhymes,
  });
}

class TaiSonLaData {
  TaiSonLaData._();

  /// I. BẢNG PHỤ ÂM (24 cặp = 48 chữ cái, chia làm Tổ thấp & Tổ cao) — Trang 1–2 chữ Thái Sơn La
  static const List<TaiConsonantPair> consonants = [
    TaiConsonantPair(index: 1, lowChar: '\uAA9A', lowRead: 'bo', highChar: '\uAA9B', highRead: 'bŏ', vietEquiv: 'b', latinIpa: '/b/'),
    TaiConsonantPair(index: 2, lowChar: '\uAA80', lowRead: 'co', highChar: '\uAA81', highRead: 'cŏ', vietEquiv: 'c, k, q', latinIpa: '/k/'),
    TaiConsonantPair(index: 3, lowChar: '\uAAA4', lowRead: 'do', highChar: '\uAAA5', highRead: 'dŏ', vietEquiv: 'd', latinIpa: '/j/'),
    TaiConsonantPair(index: 4, lowChar: '\uAA92', lowRead: 'đo', highChar: '\uAA93', highRead: 'đŏ', vietEquiv: 'đ', latinIpa: '/d/'),
    TaiConsonantPair(index: 5, lowChar: '\uAAAC', lowRead: 'ho', highChar: '\uAAAD', highRead: 'hŏ', vietEquiv: 'h', latinIpa: '/h/'),
    TaiConsonantPair(index: 6, lowChar: '\uAAA8', lowRead: 'lo', highChar: '\uAAA9', highRead: 'lŏ', vietEquiv: 'l', latinIpa: '/l/'),
    TaiConsonantPair(index: 7, lowChar: '\uAAA2', lowRead: 'mo', highChar: '\uAAA3', highRead: 'mŏ', vietEquiv: 'm', latinIpa: '/m/'),
    TaiConsonantPair(index: 8, lowChar: '\uAA98', lowRead: 'no', highChar: '\uAA99', highRead: 'nŏ', vietEquiv: 'n', latinIpa: '/n/'),
    TaiConsonantPair(index: 9, lowChar: '\uAA9C', lowRead: 'po', highChar: '\uAA9D', highRead: 'pŏ', vietEquiv: 'p', latinIpa: '/p/'),
    TaiConsonantPair(index: 10, lowChar: '\uAA88', lowRead: 'ngo', highChar: '\uAA89', highRead: 'ngŏ', vietEquiv: 'ng, ngh', latinIpa: '/ŋ/'),
    TaiConsonantPair(index: 11, lowChar: '\uAA8E', lowRead: 'xo', highChar: '\uAA8F', highRead: 'xŏ', vietEquiv: 'x, s', latinIpa: '/s/'),
    TaiConsonantPair(index: 12, lowChar: '\uAA94', lowRead: 'to', highChar: '\uAA95', highRead: 'tŏ', vietEquiv: 't', latinIpa: '/t/'),
    TaiConsonantPair(index: 13, lowChar: '\uAA96', lowRead: 'tho', highChar: '\uAA97', highRead: 'thŏ', vietEquiv: 'th', latinIpa: '/th/'),
    TaiConsonantPair(index: 14, lowChar: '\uAAAA', lowRead: 'vo', highChar: '\uAAAB', highRead: 'vŏ', vietEquiv: 'v', latinIpa: '/v/'),
    TaiConsonantPair(index: 15, lowChar: '\uAAA0', lowRead: 'pho', highChar: '\uAAA1', highRead: 'phŏ', vietEquiv: 'ph, f', latinIpa: '/f/'),
    TaiConsonantPair(index: 16, lowChar: '\uAA8A', lowRead: 'cho', highChar: '\uAA8B', highRead: 'chŏ', vietEquiv: 'ch', latinIpa: '/c/'),
    TaiConsonantPair(index: 17, lowChar: '\uAA90', lowRead: 'nho', highChar: '\uAA91', highRead: 'nhŏ', vietEquiv: 'nh', latinIpa: '/ɲ/'),
    TaiConsonantPair(index: 18, lowChar: '\uAA82', lowRead: 'kho', highChar: '\uAA83', highRead: 'khŏ', vietEquiv: 'kh', latinIpa: '/kh/'),
    TaiConsonantPair(index: 19, lowChar: '\uAAAE', lowRead: 'o', highChar: '\uAAAF', highRead: 'ŏ', vietEquiv: 'o (âm đệm)', latinIpa: '/ʔ/'),
    TaiConsonantPair(index: 20, lowChar: '\uAA84', lowRead: 'khho', highChar: '\uAA85', highRead: 'khhŏ', vietEquiv: 'kh (cổ)', latinIpa: '/x/'),
    TaiConsonantPair(index: 21, lowChar: '\uAA8C', lowRead: 'Tro', highChar: '\uAA8D', highRead: 'Trŏ', vietEquiv: 'Tr', latinIpa: '/ʈ/'),
    TaiConsonantPair(index: 22, lowChar: '\uAA9E', lowRead: 'phho', highChar: '\uAA9F', highRead: 'phhŏ', vietEquiv: 'ph (bật hơi)', latinIpa: '/ph/'),
    TaiConsonantPair(index: 23, lowChar: '\uAA86', lowRead: 'Go', highChar: '\uAA87', highRead: 'gŏ', vietEquiv: 'g', latinIpa: '/g/'),
    TaiConsonantPair(index: 24, lowChar: '\uAAA6', lowRead: 'Ro', highChar: '\uAAA7', highRead: 'Rŏ', vietEquiv: 'r', latinIpa: '/r/'),
  ];

  /// II. BẢNG NGUYÊN ÂM VÀ ÂM KÉP (19 May) — Trang 2–3 chữ Thái Sơn La
  static const List<TaiVowel> vowels = [
    TaiVowel(index: 1, code: '\uAAB1', displayPattern: '...\uAAB1...', name: 'may ca', vietEquiv: 'a', latinIpa: '/a/', positionNote: 'Ở giữa nếu từ có 3 ký tự, đứng sau phụ âm nếu từ có 2 ký tự', positionType: 'after_mid'),
    TaiVowel(index: 2, code: '\uAABA', displayPattern: '...\uAABA...', name: 'may cua', vietEquiv: 'ua, uô', latinIpa: '/uə/', positionNote: 'Ở giữa nếu từ có 3 ký tự, đứng sau phụ âm nếu từ có 2 ký tự', positionType: 'after_mid'),
    TaiVowel(index: 3, code: '\uAAAE', displayPattern: '...\uAAAE...', name: 'may o', vietEquiv: 'o', latinIpa: '/ɔ/', positionNote: 'Ở giữa nếu từ có 3 ký tự (vừa là may vừa là tô)', positionType: 'after_mid'),
    TaiVowel(index: 4, code: '\uAAB9', displayPattern: '\uAAB9...', name: 'may cưa', vietEquiv: 'ưa, ươ', latinIpa: '/wə/', positionNote: 'Đứng trước phụ âm (tô)', positionType: 'before'),
    TaiVowel(index: 5, code: '\uAAB5', displayPattern: '\uAAB5...', name: 'may ke', vietEquiv: 'e', latinIpa: '/ɛ/', positionNote: 'Đứng trước phụ âm (tô)', positionType: 'before'),
    TaiVowel(index: 6, code: '\uAABC', displayPattern: '\uAABC...', name: 'may cay', vietEquiv: 'ay', latinIpa: '/aj/', positionNote: 'Đứng trước phụ âm (tô), kết hợp trực tiếp thành từ', positionType: 'before'),
    TaiVowel(index: 7, code: '\uAAB9\uAAB8', displayPattern: '\uAAB9...\uAAB8', name: 'may kê', vietEquiv: 'ê', latinIpa: '/e/', positionNote: 'Đứng trước phụ âm kết hợp dấu trên (ꪹ + tô + ꪸ)', positionType: 'around'),
    TaiVowel(index: 8, code: '\uAAB9\uAAB7', displayPattern: '\uAAB9...\uAAB7', name: 'may cơ', vietEquiv: 'ơ', latinIpa: '/ə/', positionNote: 'Đứng trước phụ âm kết hợp dấu trên (ꪹ + tô + ꪷ)', positionType: 'around'),
    TaiVowel(index: 9, code: '\uAAB6', displayPattern: '\uAAB6...', name: 'may cô', vietEquiv: 'ô', latinIpa: '/o/', positionNote: 'Đứng trước phụ âm (tô)', positionType: 'before'),
    TaiVowel(index: 10, code: '\uAABB', displayPattern: '\uAABB...', name: 'may cau', vietEquiv: 'aư', latinIpa: '/aɯ/', positionNote: 'Đứng trước phụ âm (tô), kết hợp trực tiếp thành từ', positionType: 'before'),
    TaiVowel(index: 11, code: '\uAAB2', displayPattern: '...\uAAB2', name: 'may ki', vietEquiv: 'i, y', latinIpa: '/i/', positionNote: 'Ở trên phụ âm (tô)', positionType: 'above'),
    TaiVowel(index: 12, code: '\uAAB8', displayPattern: '...\uAAB8', name: 'may kia', vietEquiv: 'ia, iê', latinIpa: '/iə/', positionNote: 'Ở trên phụ âm (tô)', positionType: 'above'),
    TaiVowel(index: 13, code: '\uAABE', displayPattern: '...\uAABE', name: 'may căm', vietEquiv: 'ăm', latinIpa: '/am/', positionNote: 'Ở trên phụ âm (tô)', positionType: 'above'),
    TaiVowel(index: 14, code: '\uAAB3', displayPattern: '...\uAAB3', name: 'may cư', vietEquiv: 'ư', latinIpa: '/ɯ/', positionNote: 'Ở trên phụ âm (tô)', positionType: 'above'),
    TaiVowel(index: 15, code: '\uAAB7', displayPattern: '...\uAAB7', name: 'may khít', vietEquiv: 'o', latinIpa: '/ɔ/', positionNote: 'Ở trên phụ âm (tô), đóng vai trò nguyên âm o mở', positionType: 'above'),
    TaiVowel(index: 16, code: '\uAAB4', displayPattern: '...\uAAB4', name: 'may cu', vietEquiv: 'u', latinIpa: '/u/', positionNote: 'Ở dưới phụ âm (tô)', positionType: 'below'),
    TaiVowel(index: 17, code: '\uAABD', displayPattern: '...\uAABD', name: 'may căn', vietEquiv: 'ăn', latinIpa: '/an/', positionNote: 'Ở đuôi phụ âm n tổ cao (ꪙ), kết hợp trực tiếp thành từ', positionType: 'special'),
    TaiVowel(index: 18, code: '\uAAB9\uAAB1', displayPattern: '\uAAB9...\uAAB1', name: 'may cau (lọm)', vietEquiv: 'au', latinIpa: '/au/', positionNote: 'Bao lấy phụ âm (ꪹ + tô + ꪱ), kết hợp trực tiếp thành từ', positionType: 'around'),
    TaiVowel(index: 19, code: '\uAAB0', displayPattern: '...\uAAB0\uAA89 / \uAA92 / \uAA80', name: 'may căng / cắt / cắc', vietEquiv: 'ăng, ăt, ăc', latinIpa: '/aŋ, at, ak/', positionNote: 'Dấu ꪰ trên phụ âm đầu kết hợp phụ âm cuối ꪉ, ꪒ, ꪀ', positionType: 'above'),
  ];

  /// MỘT SỐ KÝ TỰ ĐẶC BIỆT — Trang 4 chữ Thái Sơn La
  static const List<TaiSpecialChar> specialChars = [
    TaiSpecialChar(
      char: '\uAADF',
      name: 'Koi koi (Kết thúc)',
      equivTai: '\uAAA9\uAAB1\uAAAB \uAAB9\uAA9A\uAAB7',
      meaning: 'Chỉ dùng sau khi kết thúc bài thơ, bài hát — thể hiện ý niệm đẹp, không dùng thán từ đau thương, buồn phiền',
    ),
    TaiSpecialChar(
      char: '\uAADE',
      name: 'Ho hoi (Mở đầu)',
      equivTai: '\uAAAC\uAAB7 \uAAB9\uAA9A\uAAB7',
      meaning: 'Thường dùng mở đầu bài thơ, bài hát',
    ),
    TaiSpecialChar(
      char: '\uAADB',
      name: 'Côn (Người)',
      equivTai: '\uAAB6\uAA80\uAA99',
      meaning: 'Viết tắt chữ "người" (côn)',
    ),
    TaiSpecialChar(
      char: '\uAADC',
      name: 'Nưng (Một)',
      equivTai: '\uAA99\uAAB3\uAA89',
      meaning: 'Viết tắt chữ "một" (nưng)',
    ),
    TaiSpecialChar(
      char: '\uAADD',
      name: 'Xặm (Lặp lại)',
      equivTai: '\uAA8F\uAABE',
      meaning: 'Nhắc lại từ đã viết phía trước',
    ),
  ];

  /// 8 THANH ĐIỆU CHÍNH — Trang 10–11 chữ Thái Sơn La (chuẩn hóa đọc Sơn La)
  static const List<TaiToneRule> toneRules = [
    TaiToneRule(toneNumber: 1, title: 'Thanh 1 (Tổ thấp không dấu)', consonantSeries: 'Tổ thấp', markChar: 'Không dấu', vietToneEquiv: 'Đọc như dấu huyền (`)', exampleTai: '\uAAA2\uAAB1', exampleRead: 'mà', exampleMeaning: 'chó'),
    TaiToneRule(toneNumber: 2, title: 'Thanh 2 (Tổ thấp + Mai xiêng nưng)', consonantSeries: 'Tổ thấp', markChar: '\uAABF (mai xiêng nưng)', vietToneEquiv: 'Đọc như dấu sắc (´)', exampleTai: '\uAAA2\uAABF\uAAB1', exampleRead: 'má', exampleMeaning: 'ngâm (gạo)'),
    TaiToneRule(toneNumber: 3, title: 'Thanh 3 (Tổ thấp + Mai xiêng song)', consonantSeries: 'Tổ thấp', markChar: '\uAAC1 (mai xiêng song)', vietToneEquiv: 'Đọc như dấu hỏi (̉)', exampleTai: '\uAAA2\uAAC1\uAAB1', exampleRead: 'mả', exampleMeaning: 'lãi'),
    TaiToneRule(toneNumber: 4, title: 'Thanh 4 (Tổ cao không dấu)', consonantSeries: 'Tổ cao', markChar: 'Không dấu', vietToneEquiv: 'Đọc âm cao không dấu', exampleTai: '\uAAA3\uAAB1', exampleRead: 'ma', exampleMeaning: 'về'),
    TaiToneRule(toneNumber: 5, title: 'Thanh 5 (Tổ cao + Mai xiêng nưng)', consonantSeries: 'Tổ cao', markChar: '\uAABF (mai xiêng nưng)', vietToneEquiv: 'Âm kéo dài giữa không dấu và huyền (ˉ)', exampleTai: '\uAAA3\uAABF\uAAB1', exampleRead: 'maˉ', exampleMeaning: 'nặm ma (ngâm)'),
    TaiToneRule(toneNumber: 6, title: 'Thanh 6 (Tổ cao + Mai xiêng song)', consonantSeries: 'Tổ cao', markChar: '\uAAC1 (mai xiêng song)', vietToneEquiv: 'Đọc như dấu nặng (.)', exampleTai: '\uAAA3\uAAC1\uAAB1', exampleRead: 'mạ', exampleMeaning: 'ngựa'),
    TaiToneRule(toneNumber: 7, title: 'Thanh 7 (Âm tắc cuối + Tổ thấp)', consonantSeries: 'Tổ thấp', markChar: 'Cuối ꪀ (-k) / ꪚ (-p) / ꪒ (-t)', vietToneEquiv: 'Đuôi -k (ꪀ) không dấu đọc như sắc bỏ âm cuối (mák → má); đuôi -t, -p đọc dấu sắc giữ âm cuối (bốp, mát); có Mai xiêng đọc đủ bình thường', exampleTai: '\uAAA2\uAAB1\uAA80', exampleRead: 'má', exampleMeaning: 'quả (mák)'),
    TaiToneRule(toneNumber: 8, title: 'Thanh 8 (Âm tắc cuối + Tổ cao)', consonantSeries: 'Tổ cao', markChar: 'Cuối ꪀ (-c) / ꪚ (-p) / ꪒ (-t)', vietToneEquiv: 'Đọc như dấu nặng giữ đủ âm cuối (-c, -t, -p); có Mai xiêng đọc đủ bình thường', exampleTai: '\uAAA3\uAAB1\uAA80', exampleRead: 'mạc', exampleMeaning: 'mẩy, chắc'),
  ];

  /// 8 PHỤ ÂM THƯỜNG ĐỨNG ĐẰNG SAU (PHỤ ÂM CUỐI) — Trang 11–12 chữ Thái Sơn La
  static const List<Map<String, String>> finalConsonants = [
    {'char': '\uAA99', 'name': 'nŏ (tổ cao)', 'sound': '-n', 'note': 'Phụ âm cuối n'},
    {'char': '\uAAA3', 'name': 'mŏ (tổ cao)', 'sound': '-m', 'note': 'Phụ âm cuối m'},
    {'char': '\uAA89', 'name': 'ngŏ (tổ cao)', 'sound': '-ng', 'note': 'Phụ âm cuối ng'},
    {'char': '\uAA9A', 'name': 'bo (tổ thấp)', 'sound': '-p', 'note': 'Đứng cuối đọc thành p (âm tắc, không cần dấu thanh)'},
    {'char': '\uAAA5', 'name': 'dŏ (tổ cao)', 'sound': '-i / -y', 'note': 'Bán nguyên âm cuối i/y'},
    {'char': '\uAA80', 'name': 'co (tổ thấp)', 'sound': '-c', 'note': 'Âm tắc (không dấu) hoặc âm thường (có dấu thanh)'},
    {'char': '\uAA92', 'name': 'đo (tổ thấp)', 'sound': '-t', 'note': 'Đứng cuối đọc thành t (âm tắc, không cần dấu thanh)'},
    {'char': '\uAAAB', 'name': 'vŏ (tổ cao)', 'sound': '-o / -u', 'note': 'Bán nguyên âm cuối o/u; đứng giữa tạo vần ngược oa/uê/uy'},
  ];

  /// BẢNG HỆ THỐNG VẦN TÓM TẮT — Trang 12–16 chữ Thái Sơn La
  static const List<TaiRhymeGroup> rhymeGroups = [
    TaiRhymeGroup(index: 1, vowelPattern: '...\uAAB1...', vowelRead: 'a', rhymes: [
      {'tai': '...\uAAB1\uAA99', 'read': 'an'},
      {'tai': '...\uAAB1\uAAA3', 'read': 'am'},
      {'tai': '...\uAAB1\uAA89', 'read': 'ang'},
      {'tai': '...\uAAB1\uAAA5', 'read': 'ai'},
      {'tai': '...\uAAB1\uAA9A', 'read': 'ap'},
      {'tai': '...\uAAB1\uAA92', 'read': 'at'},
      {'tai': '...\uAAB1\uAA80', 'read': 'ac'},
      {'tai': '...\uAAB1\uAAAB', 'read': 'ao'},
      {'tai': '...\uAAAB\uAAB1', 'read': 'oa'},
      {'tai': '...\uAAAB\uAAB1\uAA99', 'read': 'oan'},
      {'tai': '...\uAAAB\uAAB1\uAAA3', 'read': 'oam'},
      {'tai': '...\uAAAB\uAAB1\uAA89', 'read': 'oang'},
      {'tai': '...\uAAAB\uAAB1\uAA92', 'read': 'oat'},
      {'tai': '...\uAAAB\uAAB1\uAAA5', 'read': 'oai'},
      {'tai': '...\uAAAB\uAAB1\uAA80', 'read': 'oac'},
    ]),
    TaiRhymeGroup(index: 2, vowelPattern: '...\uAABE / \uAAB0 / \uAABD', vowelRead: 'ă', rhymes: [
      {'tai': '...\uAABE', 'read': 'ăm'},
      {'tai': '...\uAABE\uAA9A', 'read': 'ăp'},
      {'tai': '...\uAAB0\uAA80', 'read': 'ăc'},
      {'tai': '...\uAAB0\uAA92', 'read': 'ăt'},
      {'tai': '...\uAAB0\uAA89', 'read': 'ăng'},
      {'tai': '...\uAABD', 'read': 'ăn'},
    ]),
    TaiRhymeGroup(index: 3, vowelPattern: '\uAAB9...\uAAB7', vowelRead: 'ơ', rhymes: [
      {'tai': '\uAAB9...\uAAB7\uAA99', 'read': 'ơn'},
      {'tai': '\uAAB9...\uAAB7\uAAA3', 'read': 'ơm'},
      {'tai': '\uAAB9...\uAAB7\uAA89', 'read': 'ơng'},
      {'tai': '\uAAB9...\uAAB7\uAA9A', 'read': 'ơp'},
      {'tai': '\uAAB9...\uAAB7\uAA80', 'read': 'ơc'},
      {'tai': '\uAAB9...\uAAB7\uAA92', 'read': 'ơt'},
      {'tai': '\uAAB9...\uAAB7\uAAA5', 'read': 'ơi'},
    ]),
    TaiRhymeGroup(index: 4, vowelPattern: '\uAAB5...', vowelRead: 'e', rhymes: [
      {'tai': '\uAAB5...\uAA99', 'read': 'en'},
      {'tai': '\uAAB5...\uAAA3', 'read': 'em'},
      {'tai': '\uAAB5...\uAA89', 'read': 'eng, anh'},
      {'tai': '\uAAB5...\uAA9A', 'read': 'ep'},
      {'tai': '\uAAB5...\uAA92', 'read': 'et'},
      {'tai': '\uAAB5...\uAA80', 'read': 'ec, ek'},
      {'tai': '\uAAB5...\uAAAB', 'read': 'eo'},
      {'tai': '\uAAB5...\uAAAB\uAA99', 'read': 'oen, uen'},
      {'tai': '\uAAB5...\uAAAB\uAAA3', 'read': 'oem, uem'},
      {'tai': '\uAAB5...\uAAAB\uAA89', 'read': 'oanh, uanh'},
      {'tai': '\uAAB5...\uAAAB\uAAA5', 'read': 'oe, ue'},
    ]),
    TaiRhymeGroup(index: 5, vowelPattern: '\uAAB9...\uAAB8', vowelRead: 'ê', rhymes: [
      {'tai': '\uAAB9...\uAAB8\uAA99', 'read': 'ên'},
      {'tai': '\uAAB9...\uAAB8\uAAA3', 'read': 'êm'},
      {'tai': '\uAAB9...\uAAB8\uAA89', 'read': 'êng, ênh'},
      {'tai': '\uAAB9...\uAAB8\uAA9A', 'read': 'êp'},
      {'tai': '\uAAB9...\uAAB8\uAA92', 'read': 'êt'},
      {'tai': '\uAAB9...\uAAB8\uAA80', 'read': 'êc, êk'},
      {'tai': '\uAAB9...\uAAB8\uAAAB', 'read': 'êu'},
      {'tai': '\uAAB9...\uAAB8\uAAAB\uAAA5', 'read': 'uê'},
      {'tai': '\uAAB9...\uAAB8\uAAAB\uAA99', 'read': 'uên'},
      {'tai': '\uAAB9...\uAAB8\uAAAB\uAA80', 'read': 'uêch'},
    ]),
    TaiRhymeGroup(index: 6, vowelPattern: '...\uAAB2', vowelRead: 'i, y', rhymes: [
      {'tai': '...\uAAB2\uAA99', 'read': 'in'},
      {'tai': '...\uAAB2\uAAA3', 'read': 'im'},
      {'tai': '...\uAAB2\uAA89', 'read': 'inh, ing'},
      {'tai': '...\uAAB2\uAA9A', 'read': 'ip'},
      {'tai': '...\uAAB2\uAA92', 'read': 'it'},
      {'tai': '...\uAAB2\uAA80', 'read': 'ich, ik'},
      {'tai': '...\uAAB2\uAAAB', 'read': 'iu'},
      {'tai': '...\uAAAB\uAAB2\uAAA5', 'read': 'uy'},
      {'tai': '...\uAAAB\uAAB2\uAA99', 'read': 'uyn'},
      {'tai': '...\uAAAB\uAAB2\uAA80', 'read': 'uych'},
    ]),
    TaiRhymeGroup(index: 7, vowelPattern: '...\uAAB8', vowelRead: 'iê, ia', rhymes: [
      {'tai': '...\uAAB8\uAA99', 'read': 'iên'},
      {'tai': '...\uAAB8\uAAA3', 'read': 'iêm'},
      {'tai': '...\uAAB8\uAA89', 'read': 'iêng'},
      {'tai': '...\uAAB8\uAA9A', 'read': 'iêp'},
      {'tai': '...\uAAB8\uAA92', 'read': 'iêt'},
      {'tai': '...\uAAB8\uAA80', 'read': 'iêc, iêk'},
      {'tai': '...\uAAB8\uAAAB', 'read': 'iêu'},
    ]),
    TaiRhymeGroup(index: 8, vowelPattern: '\uAAB6...', vowelRead: 'ô', rhymes: [
      {'tai': '\uAAB6...\uAA99', 'read': 'ôn'},
      {'tai': '\uAAB6...\uAAA3', 'read': 'ôm'},
      {'tai': '\uAAB6...\uAA89', 'read': 'ông'},
      {'tai': '\uAAB6...\uAA9A', 'read': 'ôp'},
      {'tai': '\uAAB6...\uAA92', 'read': 'ôt'},
      {'tai': '\uAAB6...\uAA80', 'read': 'ôc'},
      {'tai': '\uAAB6...\uAAA5', 'read': 'ôi'},
    ]),
    TaiRhymeGroup(index: 9, vowelPattern: '...\uAAB4', vowelRead: 'u', rhymes: [
      {'tai': '...\uAAB4\uAA99', 'read': 'un'},
      {'tai': '...\uAAB4\uAAA3', 'read': 'um'},
      {'tai': '...\uAAB4\uAA89', 'read': 'ung'},
      {'tai': '...\uAAB4\uAA9A', 'read': 'up'},
      {'tai': '...\uAAB4\uAA92', 'read': 'ut'},
      {'tai': '...\uAAB4\uAA80', 'read': 'uc'},
      {'tai': '...\uAAB4\uAAA5', 'read': 'ui'},
    ]),
    TaiRhymeGroup(index: 10, vowelPattern: '\uAAB9...', vowelRead: 'ưa, ươ', rhymes: [
      {'tai': '\uAAB9...\uAA99', 'read': 'ươn'},
      {'tai': '\uAAB9...\uAAA3', 'read': 'ươm'},
      {'tai': '\uAAB9...\uAA89', 'read': 'ương'},
      {'tai': '\uAAB9...\uAA9A', 'read': 'ươp'},
      {'tai': '\uAAB9...\uAA92', 'read': 'ươt'},
      {'tai': '\uAAB9...\uAA80', 'read': 'ươc'},
      {'tai': '\uAAB9...\uAAA5', 'read': 'ươi'},
    ]),
    TaiRhymeGroup(index: 11, vowelPattern: '...\uAABA...', vowelRead: 'ua, uô', rhymes: [
      {'tai': '...\uAABA\uAA99', 'read': 'uôn'},
      {'tai': '...\uAABA\uAAA3', 'read': 'uôm'},
      {'tai': '...\uAABA\uAA89', 'read': 'uông'},
      {'tai': '...\uAABA\uAA9A', 'read': 'uôp'},
      {'tai': '...\uAABA\uAA92', 'read': 'uôt'},
      {'tai': '...\uAABA\uAA80', 'read': 'uôc'},
      {'tai': '...\uAABA\uAAA5', 'read': 'uôi'},
    ]),
    TaiRhymeGroup(index: 12, vowelPattern: '...\uAAB3', vowelRead: 'ư', rhymes: [
      {'tai': '...\uAAB3\uAA99', 'read': 'ưn'},
      {'tai': '...\uAAB3\uAAA3', 'read': 'ưm'},
      {'tai': '...\uAAB3\uAA89', 'read': 'ưng'},
      {'tai': '...\uAAB3\uAA9A', 'read': 'ưp'},
      {'tai': '...\uAAB3\uAA92', 'read': 'ưt'},
      {'tai': '...\uAAB3\uAA80', 'read': 'ưc, ưk'},
      {'tai': '...\uAAB3\uAAA5', 'read': 'ưi'},
    ]),
    TaiRhymeGroup(index: 13, vowelPattern: '...\uAAAE...', vowelRead: 'o', rhymes: [
      {'tai': '...\uAAAE\uAA99', 'read': 'on'},
      {'tai': '...\uAAAE\uAAA3', 'read': 'om'},
      {'tai': '...\uAAAE\uAA89', 'read': 'ong'},
      {'tai': '...\uAAAE\uAA9A', 'read': 'op'},
      {'tai': '...\uAAAE\uAA92', 'read': 'ot'},
      {'tai': '...\uAAAE\uAA80', 'read': 'oc, ok'},
      {'tai': '...\uAAAE\uAAA5', 'read': 'oi'},
    ]),
  ];
}
