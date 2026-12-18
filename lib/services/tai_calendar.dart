import 'dart:math' as math;

/// Kết quả quy đổi Dương lịch -> Âm lịch Việt Nam -> Lịch Thái cổ truyền Sơn La.
/// Dựa theo Giáo trình Tiếng Thái Quyển 1 (trang 13 - 12 Địa Chi) và Quyển 2 (Chương 3).
class TaiCalendarDate {
  final DateTime solar;
  final int lunarDay;
  final int lunarMonth;
  final int lunarYear;
  final bool isLeapMonth;

  /// Tháng Thái (lệch 6 tháng so với Âm lịch: Tháng Giêng Thái = Tháng 7 Âm lịch)
  final int taiMonthNumber;
  final String taiMonthName;
  final String taiMonthScript;

  /// Can Chi ngày & năm (tiếng Việt + tiếng Thái Sơn La)
  final String dayCanVi;
  final String dayChiVi;
  final String dayCanTai;
  final String dayChiTai;
  final String dayCanChiTaiScript;

  final String yearCanVi;
  final String yearChiVi;
  final String yearCanTai;
  final String yearChiTai;

  /// Vị trí trong chu kỳ 60 ngày (1..60)
  final int cycleDay60;
  final String dayChiSymbol;

  const TaiCalendarDate({
    required this.solar,
    required this.lunarDay,
    required this.lunarMonth,
    required this.lunarYear,
    required this.isLeapMonth,
    required this.taiMonthNumber,
    required this.taiMonthName,
    required this.taiMonthScript,
    required this.dayCanVi,
    required this.dayChiVi,
    required this.dayCanTai,
    required this.dayChiTai,
    required this.dayCanChiTaiScript,
    required this.yearCanVi,
    required this.yearChiVi,
    required this.yearCanTai,
    required this.yearChiTai,
    required this.cycleDay60,
    required this.dayChiSymbol,
  });
}

class TaiHourSlot {
  final String range;
  final String chiVi;
  final String chiTai;
  final String meaning;

  const TaiHourSlot({
    required this.range,
    required this.chiVi,
    required this.chiTai,
    required this.meaning,
  });
}


class TaiClockReading {
  final DateTime now;
  final String digitalClock;
  final String taiScript;
  final String taiRoman;
  final String vietText;
  final String ttsReading;
  final TaiHourSlot hourSlot;

  const TaiClockReading({
    required this.now,
    required this.digitalClock,
    required this.taiScript,
    required this.taiRoman,
    required this.vietText,
    required this.ttsReading,
    required this.hourSlot,
  });
}

class TaiCalendarService {
  // 10 Thiên Can (Việt, Thái phiên âm, chữ Thái)
  static const List<List<String>> thienCan = [
    ['Giáp', 'Cáp', 'ꪀꪱꪚ'],
    ['Ất', 'Háp', 'ꪭꪱꪚ'],
    ['Bính', 'Hải', 'ꪬ꫁ꪱꪥ'],
    ['Đinh', 'Mưng', 'ꪣꪉꪳ'],
    ['Mậu', 'Pớc', 'ꪹꪜ꪿ꪷꪀ'],
    ['Kỷ', 'Cắt', 'ꪀꪒꪰ'],
    ['Canh', 'Cốt', 'ꪶꪀꪒ'],
    ['Tân', 'Huổng', 'ꪬ꫁ꪺꪉ'],
    ['Nhâm', 'Táu', 'ꪹꪔ꪿ꪱ'],
    ['Quý', 'Cả', 'ꪀ꫁ꪱ'],
  ];

  // 12 ký hiệu Địa Chi cổ (biểu tượng trực quan theo bảng trang 13 Q1)
  static const List<String> diaChiSymbols = [
    '↑', '↥', '⊞', '⟐', '⟜', '⟝', '⇕', '⟁', '⩓', '⩔', '⟠', '◈',
  ];

  // 12 Địa Chi chuẩn Q1 trang 13 (Việt, Thái phiên âm, chữ Thái)
  static const List<List<String>> diaChi = [
    ['Tý', 'Chaủ', 'ꪹꪊꪱ꫁'],
    ['Sửu', 'Pẩu', 'ꪹꪜꪱ꫁'],
    ['Dần', 'Nhĩ', 'ꪑꪲ꪿'],
    ['Mão', 'Mẩu', 'ꪹꪣꪱ꫁'],
    ['Thìn', 'Xi', 'ꪎꪲ'],
    ['Tỵ', 'Xaử', 'ꪻꪎ꫁'],
    ['Ngọ', 'X-ngạ', 'ꪎꪉ꫁ꪱ'],
    ['Mùi', 'Một', 'ꪶꪣꪒ'],
    ['Thân', 'Xăn', 'ꪎꪽ'],
    ['Dậu', 'Hậu', 'ꪹꪭꪱ꫁'],
    ['Tuất', 'Mệt', 'ꪹꪣꪸꪒ'],
    ['Hợi', 'Caự', 'ꪻꪁ꫁'],
  ];

  // 12 Tháng Lịch Thái Sơn La (Tháng Giêng Thái = Tháng 7 Âm lịch)
  static const List<List<String>> taiMonths = [
    ['bươn chiêng (Tháng 1 Thái)', 'ꪹꪚꪙ ꪋꪉꪸ'],
    ['bươn nhì (Tháng 2 Thái)', 'ꪹꪚꪙ ꪑꪲ꪿'],
    ['bươn xam (Tháng 3 Thái)', 'ꪹꪚꪙ ꪎꪱꪣ'],
    ['bươn xì (Tháng 4 Thái)', 'ꪹꪚꪙ ꪎꪲ'],
    ['bươn hả (Tháng 5 Thái)', 'ꪹꪚꪙ ꪬꪱ꫁'],
    ['bươn hốc (Tháng 6 Thái)', 'ꪹꪚꪙ ꪶꪬꪀ'],
    ['bươn chết (Tháng 7 Thái)', 'ꪹꪚꪙ ꪹꪊꪸꪒ'],
    ['bươn pét (Tháng 8 Thái)', 'ꪹꪚꪙ ꪵꪜꪒ'],
    ['bươn cảu (Tháng 9 Thái)', 'ꪹꪚꪙ ꪹꪀꪱ꫁'],
    ['bươn xíp (Tháng 10 Thái)', 'ꪹꪚꪙ ꪎꪚꪲ'],
    ['bươn xíp ết (Tháng 11 Thái)', 'ꪹꪚꪙ ꪎꪚꪲ ꪹꪮꪸꪒ'],
    ['bươn xíp xong (Tháng 12 Thái)', 'ꪹꪚꪙ ꪎꪚꪲ ꪎꪮꪉ'],
  ];

  // 12 giờ Thái cổ truyền trong ngày
  static const List<TaiHourSlot> taiHours = [
    TaiHourSlot(range: '23:00–01:00', chiVi: 'Tý', chiTai: 'Chaủ', meaning: 'Đêm khuya'),
    TaiHourSlot(range: '01:00–03:00', chiVi: 'Sửu', chiTai: 'Pẩu', meaning: 'Gà gáy đầu'),
    TaiHourSlot(range: '03:00–05:00', chiVi: 'Dần', chiTai: 'Nhĩ', meaning: 'Sắp sáng'),
    TaiHourSlot(range: '05:00–07:00', chiVi: 'Mão', chiTai: 'Mẩu', meaning: 'Rạng đông'),
    TaiHourSlot(range: '07:00–09:00', chiVi: 'Thìn', chiTai: 'Xi', meaning: 'Sáng sớm'),
    TaiHourSlot(range: '09:00–11:00', chiVi: 'Tỵ', chiTai: 'Xaử', meaning: 'Nắng lên'),
    TaiHourSlot(range: '11:00–13:00', chiVi: 'Ngọ', chiTai: 'X-ngạ', meaning: 'Giữa trưa'),
    TaiHourSlot(range: '13:00–15:00', chiVi: 'Mùi', chiTai: 'Một', meaning: 'Xế chiều'),
    TaiHourSlot(range: '15:00–17:00', chiVi: 'Thân', chiTai: 'Xăn', meaning: 'Chiều tà'),
    TaiHourSlot(range: '17:00–19:00', chiVi: 'Dậu', chiTai: 'Hậu', meaning: 'Hoàng hôn'),
    TaiHourSlot(range: '19:00–21:00', chiVi: 'Tuất', chiTai: 'Mệt', meaning: 'Chập tối'),
    TaiHourSlot(range: '21:00–23:00', chiVi: 'Hợi', chiTai: 'Caự', meaning: 'Đêm'),
  ];


  // Số đếm 0..9 chuẩn Thái Sơn La (chữ Thái, phiên âm)
  static const List<List<String>> _digitsTai = [
    ['ꪎꪙꪴ', 'xun'],       // 0
    ['ꪘ꪿ꪉꪳ', 'nưng'],     // 1
    ['ꪎꪮꪉ', 'xong'],      // 2
    ['ꪎꪱꪣ', 'xam'],       // 3
    ['ꪎꪲ', 'xì'],         // 4
    ['ꪬꪱ꫁', 'hả'],        // 5
    ['ꪶꪬꪀ', 'hốc'],       // 6
    ['ꪹꪊꪸꪒ', 'chết'],     // 7
    ['ꪵꪜꪒ', 'pét'],       // 8
    ['ꪹꪀꪱ꫁', 'cảu'],      // 9
  ];

  static List<String> _numberToTai(int n) {
    if (n < 0) n = 0;
    if (n <= 9) return _digitsTai[n];
    if (n == 10) return const ['ꪎꪚꪲ', 'xíp'];
    if (n < 20) {
      final u = n % 10;
      if (u == 1) return const ['ꪎꪚꪲ ꪹꪮꪸꪒ', 'xíp ết'];
      return ['ꪎꪚꪲ ${_digitsTai[u][0]}', 'xíp ${_digitsTai[u][1]}'];
    }
    if (n < 30) {
      final u = n % 10;
      if (u == 0) return const ['ꪋꪱꪫ', 'xao'];
      if (u == 1) return const ['ꪋꪱꪫ ꪹꪮꪸꪒ', 'xao ết'];
      return ['ꪋꪱꪫ ${_digitsTai[u][0]}', 'xao ${_digitsTai[u][1]}'];
    }
    final tens = n ~/ 10;
    final u = n % 10;
    final tScript = '${_digitsTai[tens][0]} ꪎꪚꪲ';
    final tRom = '${_digitsTai[tens][1]} xíp';
    if (u == 0) return [tScript, tRom];
    if (u == 1) return ['$tScript ꪹꪮꪸꪒ', '$tRom ết'];
    return ['$tScript ${_digitsTai[u][0]}', '$tRom ${_digitsTai[u][1]}'];
  }

  /// Đọc giờ, phút, giây hiện tại sang tiếng Thái Sơn La (chữ Thái + phiên âm + TTS).
  static TaiClockReading readCurrentTime(DateTime now) {
    final h = now.hour;
    final m = now.minute;
    final s = now.second;
    final digital =
        '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';

    // Giờ 12h + buổi theo cách nói Thái Sơn La
    final h12 = (h % 12 == 0) ? 12 : (h % 12);
    String periodScript;
    String periodRom;
    String periodVi;
    if (h >= 5 && h <= 10) {
      periodScript = 'ꪹꪋꪱ꫁';
      periodRom = 'chạu';
      periodVi = 'sáng';
    } else if (h >= 11 && h <= 13) {
      periodScript = 'ꪹꪕꪸ꫁ꪉ';
      periodRom = 'tệng';
      periodVi = 'trưa';
    } else if (h >= 14 && h <= 17) {
      periodScript = 'ꪵꪨꪉ';
      periodRom = 'leng';
      periodVi = 'chiều';
    } else if (h >= 18 && h <= 21) {
      periodScript = 'ꪃꪾ';
      periodRom = 'khằm';
      periodVi = 'tối';
    } else {
      periodScript = 'ꪃꪙꪳ';
      periodRom = 'khưn';
      periodVi = 'đêm';
    }

    final hTai = _numberToTai(h12);
    final mTai = _numberToTai(m);
    final sTai = _numberToTai(s);

    final script = '${hTai[0]} ꪶꪣꪉ ${mTai[0]} ꪠꪒꪴ ${sTai[0]} ꪼꪥ $periodScript';
    final rom = '${hTai[1]} mông ${mTai[1]} phút ${sTai[1]} giây $periodRom';
    final viet = '$h12 giờ $m phút $s giây $periodVi';
    final tts = '${hTai[1]} mông, ${mTai[1]} phút, ${sTai[1]} giây, $periodRom';

    return TaiClockReading(
      now: now,
      digitalClock: digital,
      taiScript: script,
      taiRoman: rom,
      vietText: viet,
      ttsReading: tts,
      hourSlot: currentHourSlot(now),
    );
  }

  static TaiHourSlot currentHourSlot(DateTime dt) {
    final h = dt.hour;
    final idx = ((h + 1) ~/ 2) % 12;
    return taiHours[idx];
  }

  /// Quy đổi ngày Dương lịch sang Âm lịch Việt Nam (UTC+7) & Lịch Thái Sơn La.
  static TaiCalendarDate convert(DateTime date) {
    final d = date.day;
    final m = date.month;
    final y = date.year;
    final jd = _jdFromDate(d, m, y);
    final lunar = _convertSolar2Lunar(d, m, y, 7.0);
    final lDay = lunar[0];
    final lMonth = lunar[1];
    final lYear = lunar[2];
    final isLeap = lunar[3] == 1;

    // Lịch Thái Sơn La lệch 6 tháng: Tháng 7 Âm = Tháng Giêng (1) Thái
    final taiMonthIdx = (lMonth - 7 + 12) % 12;
    final taiMonthNum = taiMonthIdx + 1;

    // Can Chi ngày (theo Julian Day)
    final dayCanIdx = (jd + 9) % 10;
    final dayChiIdx = (jd + 1) % 12;
    final cycleDay60 = ((jd + 49) % 60) + 1;

    // Can Chi năm Âm lịch
    final yearCanIdx = (lYear + 6) % 10;
    final yearChiIdx = (lYear + 8) % 12;

    return TaiCalendarDate(
      solar: date,
      lunarDay: lDay,
      lunarMonth: lMonth,
      lunarYear: lYear,
      isLeapMonth: isLeap,
      taiMonthNumber: taiMonthNum,
      taiMonthName: taiMonths[taiMonthIdx][0],
      taiMonthScript: taiMonths[taiMonthIdx][1],
      dayCanVi: thienCan[dayCanIdx][0],
      dayChiVi: diaChi[dayChiIdx][0],
      dayCanTai: thienCan[dayCanIdx][1],
      dayChiTai: diaChi[dayChiIdx][1],
      dayCanChiTaiScript: '${thienCan[dayCanIdx][2]} ${diaChi[dayChiIdx][2]}',
      yearCanVi: thienCan[yearCanIdx][0],
      yearChiVi: diaChi[yearChiIdx][0],
      yearCanTai: thienCan[yearCanIdx][1],
      yearChiTai: diaChi[yearChiIdx][1],
      cycleDay60: cycleDay60,
      dayChiSymbol: diaChiSymbols[dayChiIdx],
    );
  }


  /// Tìm ngày Dương lịch tương ứng với (năm Âm lịch, Tháng Thái 1..12, Ngày Âm 1..30).
  /// Quy ước Sơn La: Tháng Giêng Thái (1) = Tháng 7 Âm lịch.
  static DateTime? findSolarFromTaiDate(int lunarYear, int taiMonthNumber, int lunarDay, {bool isLeapMonth = false}) {
    final targetLunarMonth = ((taiMonthNumber - 1 + 6) % 12) + 1;
    // Quét tối đa 420 ngày quanh năm đó (chạy < 1ms offline)
    final start = DateTime(lunarYear, 1, 1);
    for (int i = 0; i < 420; i++) {
      final candidate = start.add(Duration(days: i));
      final l = _convertSolar2Lunar(candidate.day, candidate.month, candidate.year, 7.0);
      final wantLeap = isLeapMonth ? 1 : 0;
      if (l[2] == lunarYear && l[1] == targetLunarMonth && l[0] == lunarDay && l[3] == wantLeap) {
        return candidate;
      }
    }
    return null;
  }

  // --- Thuật toán Âm lịch Việt Nam chuẩn (Hồ Ngọc Đức, UTC+7) ---
  static int _jdFromDate(int dd, int mm, int yy) {
    final a = (14 - mm) ~/ 12;
    final y = yy + 4800 - a;
    final m = mm + 12 * a - 3;
    int jd = dd +
        ((153 * m + 2) ~/ 5) +
        365 * y +
        (y ~/ 4) -
        (y ~/ 100) +
        (y ~/ 400) -
        32045;
    if (jd < 2299161) {
      jd = dd + ((153 * m + 2) ~/ 5) + 365 * y + (y ~/ 4) - 32083;
    }
    return jd;
  }

  static double _newMoon(int k) {
    final t = k / 1236.85;
    final t2 = t * t;
    final t3 = t2 * t;
    final dr = math.pi / 180;
    double jd1 = 2415020.75933 + 29.53058868 * k + 0.0001178 * t2 - 0.000000155 * t3;
    jd1 += 0.00033 * math.sin((166.56 + 132.87 * t - 0.009173 * t2) * dr);
    final m = 359.2242 + 29.10535608 * k - 0.0000333 * t2 - 0.00000347 * t3;
    final mpr = 306.0253 + 385.81691806 * k + 0.0107306 * t2 + 0.00001236 * t3;
    final f = 21.2964 + 390.67050646 * k - 0.0016528 * t2 - 0.00000239 * t3;
    double c1 = (0.1734 - 0.000393 * t) * math.sin(m * dr) + 0.0021 * math.sin(2 * dr * m);
    c1 = c1 - 0.4068 * math.sin(mpr * dr) + 0.0161 * math.sin(dr * 2 * mpr);
    c1 = c1 - 0.0004 * math.sin(dr * 3 * mpr);
    c1 = c1 + 0.0104 * math.sin(dr * 2 * f) - 0.0051 * math.sin(dr * (m + mpr));
    c1 = c1 - 0.0074 * math.sin(dr * (m - mpr)) + 0.0004 * math.sin(dr * (2 * f + m));
    c1 = c1 - 0.0004 * math.sin(dr * (2 * f - m)) - 0.0006 * math.sin(dr * (2 * f + mpr));
    c1 = c1 + 0.0010 * math.sin(dr * (2 * f - mpr)) + 0.0005 * math.sin(dr * (2 * mpr + m));
    final deltat = t < -11
        ? 0.001 + 0.000839 * t + 0.0002261 * t2 - 0.00000845 * t3 - 0.000000081 * t * t3
        : -0.000278 + 0.000265 * t + 0.000262 * t2;
    return jd1 + c1 - deltat;
  }

  static double _sunLongitude(double jdn) {
    final t = (jdn - 2451545.0) / 36525;
    final t2 = t * t;
    final dr = math.pi / 180;
    final m = 357.52910 + 35999.05030 * t - 0.0001559 * t2 - 0.00000048 * t * t2;
    final l0 = 280.46645 + 36000.76983 * t + 0.0003032 * t2;
    double dl = (1.914600 - 0.004817 * t - 0.000014 * t2) * math.sin(dr * m);
    dl = dl + (0.019993 - 0.000101 * t) * math.sin(dr * 2 * m) + 0.000290 * math.sin(dr * 3 * m);
    double l = (l0 + dl) * dr;
    l = l - math.pi * 2 * ((l / (math.pi * 2)).floor());
    return l;
  }

  static int _getSunLongitude(int dayNumber, double timeZone) =>
      (_sunLongitude(dayNumber - 0.5 - timeZone / 24) / math.pi * 6).floor();

  static int _getNewMoonDay(int k, double timeZone) =>
      (_newMoon(k) + 0.5 + timeZone / 24).floor();

  static int _getLunarMonth11(int yy, double timeZone) {
    final off = _jdFromDate(31, 12, yy) - 2415021;
    final k = (off / 29.530588853).floor();
    int nm = _getNewMoonDay(k, timeZone);
    final sunLong = _getSunLongitude(nm, timeZone);
    if (sunLong >= 9) nm = _getNewMoonDay(k - 1, timeZone);
    return nm;
  }

  static int _getLeapMonthOffset(int a11, double timeZone) {
    final k = ((a11 - 2415021.076998695) / 29.530588853 + 0.5).floor();
    int last = 0;
    int i = 1;
    int arc = _getSunLongitude(_getNewMoonDay(k + i, timeZone), timeZone);
    do {
      last = arc;
      i++;
      arc = _getSunLongitude(_getNewMoonDay(k + i, timeZone), timeZone);
    } while (arc != last && i < 14);
    return i - 1;
  }

  static List<int> _convertSolar2Lunar(int dd, int mm, int yy, double timeZone) {
    final dayNumber = _jdFromDate(dd, mm, yy);
    final k = ((dayNumber - 2415021.076998695) / 29.530588853).floor();
    int monthStart = _getNewMoonDay(k + 1, timeZone);
    if (monthStart > dayNumber) monthStart = _getNewMoonDay(k, timeZone);
    int a11 = _getLunarMonth11(yy, timeZone);
    int b11 = a11;
    int lunarYear;
    if (a11 >= monthStart) {
      lunarYear = yy;
      a11 = _getLunarMonth11(yy - 1, timeZone);
    } else {
      lunarYear = yy + 1;
      b11 = _getLunarMonth11(yy + 1, timeZone);
    }
    final lunarDay = dayNumber - monthStart + 1;
    final diff = ((monthStart - a11) / 29).floor();
    int lunarLeap = 0;
    int lunarMonth = diff + 11;
    if (b11 - a11 > 365) {
      final leapMonthDiff = _getLeapMonthOffset(a11, timeZone);
      if (diff >= leapMonthDiff) {
        lunarMonth = diff + 10;
        if (diff == leapMonthDiff) lunarLeap = 1;
      }
    }
    if (lunarMonth > 12) lunarMonth -= 12;
    if (lunarMonth >= 11 && diff < 4) lunarYear -= 1;
    return [lunarDay, lunarMonth, lunarYear, lunarLeap];
  }
}
