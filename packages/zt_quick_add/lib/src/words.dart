/// Days, times and lengths read from a sentence in Hebrew or English. From
/// ZT Assist, unchanged but for [tidy]'s fix: one fact at a time from something said, with
/// where it was, so the rest can become a title (see `parseQuickAdd` for
/// a whole typed line).
///
/// Code reads these, not the model: a small model is poor at counting days
/// and drops times (see the quick add phone test), while a rule gets
/// "tomorrow at 9" right every time. Each reader returns what it found and
/// the part of the sentence it came from, so the rest can become a title.
library;

/// A piece of a sentence that was read, and where it was.
class Found<T> {
  const Found(this.value, this.start, this.end);

  final T value;
  final int start;
  final int end;
}

/// [text] without the parts [found] came from, spaces tidied.
///
/// Parts may overlap ("at 9 tonight" holds "tonight"); overlapping parts are
/// joined first, so each piece of the sentence is cut once.
String without(String text, Iterable<Found<Object?>> found) {
  final parts = [for (final part in found) (part.start, part.end)]
    ..sort((a, b) => a.$1.compareTo(b.$1));
  final joined = <(int, int)>[];
  for (final part in parts) {
    if (joined.isNotEmpty && part.$1 <= joined.last.$2) {
      final last = joined.removeLast();
      joined.add((last.$1, part.$2 > last.$2 ? part.$2 : last.$2));
    } else {
      joined.add(part);
    }
  }
  var rest = text;
  for (final (start, end) in joined.reversed) {
    rest = rest.replaceRange(start, end, ' ');
  }
  return tidy(rest);
}

/// Whether two parts of a sentence share any letters.
bool overlaps(Found<Object?> a, Found<Object?> b) =>
    a.start < b.end && b.start < a.end;

/// Single spaces, no space before punctuation, no loose ends.
String tidy(String text) => text
    .replaceAll(RegExp(r'\s+'), ' ')
    // replaceAll would insert a literal `$1` (ZT Assist's copy did).
    .replaceAllMapped(RegExp(r'\s+([,.!?:;])'), (m) => m[1]!)
    .replaceAll(RegExp(r'^[\s,.:;\-–]+|[\s,:;\-–]+$'), '')
    .trim();

/// `YYYY-MM-DD`.
String isoDay(DateTime day) => '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// `HH:MM`.
String clock(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

DateTime _plus(DateTime today, int days) =>
    DateTime(today.year, today.month, today.day + days);

// Hebrew words may carry a one-letter prefix: ב (at, on), ל (to, for),
// ו (and), ה (the), ש (that). `\b` does not work for Hebrew letters in
// Dart, so words are bounded by start, end, space or punctuation.
const String _edge = r'(?<=^|[\s,.!?:;()"])';
const String _end = r'(?=$|[\s,.!?:;()"])';

const _englishDays = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

// DateTime.weekday order, Monday first.
const _hebrewDays = [
  ['שני', 'ב׳', "ב'"],
  ['שלישי', 'ג׳', "ג'"],
  ['רביעי', 'ד׳', "ד'"],
  ['חמישי', 'ה׳', "ה'"],
  ['שישי', 'ו׳', "ו'"],
  ['שבת'],
  ['ראשון', 'א׳', "א'"],
];

/// The day [text] names, worked out from [now], or null.
///
/// Today, tonight, tomorrow, the day after tomorrow, a day of the week (the
/// coming one, never today: "on Sunday" said on a Sunday means the next),
/// "next Monday", and "in 3 days", in both languages.
Found<String>? findDay(String text, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final lower = text.toLowerCase();

  Found<String>? first;
  void consider(RegExp pattern, DateTime Function(Match) day) {
    for (final match in pattern.allMatches(lower)) {
      if (first == null || match.start < first!.start) {
        first = Found(isoDay(day(match)), match.start, match.end);
      }
      break;
    }
  }

  consider(RegExp(r'\b(?:the )?day after tomorrow\b'), (_) => _plus(today, 2));
  consider(RegExp('$_edge(?:ו|ב)?מחרתיים$_end'), (_) => _plus(today, 2));
  consider(
    RegExp(r'\b(?:by |for )?tomorrow(?: morning| evening| night)?\b'),
    (match) => match[0]!.contains('after') ? _plus(today, 2) : _plus(today, 1),
  );
  consider(
    RegExp('$_edge(?:ו|ל|עד )?מחר(?: בבוקר| בערב| בלילה)?$_end'),
    (_) => _plus(today, 1),
  );
  consider(
    RegExp(r'\b(?:for |by )?(?:today|tonight|this (?:morning|evening))\b'),
    (_) => today,
  );
  consider(RegExp('$_edge(?:ו|ל|עד )?(?:היום|הערב|הלילה)$_end'), (_) => today);
  consider(
    RegExp(r'\bin (\d{1,2}) days?\b'),
    (match) => _plus(today, int.parse(match[1]!)),
  );
  consider(
    RegExp('$_edge(?:בעוד|עוד) (\\d{1,2}) ימים$_end'),
    (match) => _plus(today, int.parse(match[1]!)),
  );
  consider(RegExp('$_edge(?:בעוד|עוד) יומיים$_end'), (_) => _plus(today, 2));

  for (var i = 0; i < 7; i++) {
    final weekday = i + 1;
    // "Next Monday" reads the same as "on Monday": the coming one. Said on
    // a Monday, both mean a week on.
    DateTime coming(Match _) {
      var ahead = (weekday - today.weekday) % 7;
      if (ahead == 0) ahead = 7;
      return _plus(today, ahead);
    }

    consider(
      RegExp('\\b(?:on |this |next |by )?${_englishDays[i]}\\b'),
      coming,
    );
    final names = _hebrewDays[i].map(RegExp.escape).join('|');
    consider(
      RegExp(
        '$_edge(?:ב|ל|עד )?(?:יום |שבת$_end)?(?:$names)(?: הבא| הקרוב)?$_end',
      ),
      coming,
    );
  }
  return first;
}

const _englishNumbers = {
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'fifteen': 15,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'forty five': 45,
  'fifty': 50,
  'sixty': 60,
  'ninety': 90,
  'a': 1,
  'an': 1,
};

// Longest first, so "אחת עשרה" is read before "אחת".
const _hebrewHours = [
  ('שתים עשרה', 12),
  ('אחת עשרה', 11),
  ('שתיים', 2),
  ('שלוש', 3),
  ('ארבע', 4),
  ('חמש', 5),
  ('שש', 6),
  ('שבע', 7),
  ('שמונה', 8),
  ('תשע', 9),
  ('עשר', 10),
  ('אחת', 1),
];

/// A time of day, `HH:MM` in 24-hour time.
///
/// "at 9", "9:30", "9.30", "9am", "9 pm", "noon", "midnight", "half past
/// 7", "ב-9", "בשבע וחצי בערב", "ב-21:00". An hour of 1 to 11 with "pm",
/// "evening", בערב, אחר הצהריים or בלילה moves to the afternoon. A bare
/// number needs "at" or ב before it, so "3 apples" is not a time.
Found<String>? findTime(String text) {
  final lower = text.toLowerCase();

  int afternoon(int hour, String? marker) {
    if (marker == null) return hour;
    final m = marker.replaceAll('.', '').trim();
    final late = m == 'pm' ||
        m.contains('evening') ||
        m.contains('night') ||
        m.contains('afternoon') ||
        m.contains('בערב') ||
        m.contains('בלילה') ||
        m.contains('אחר הצהריים') ||
        m.contains('אחה"צ') ||
        m.contains('אחה״צ');
    if (late && hour < 12) return hour + 12;
    final early = m == 'am' || m.contains('morning') || m.contains('בבוקר');
    if (early && hour == 12) return 0;
    return hour;
  }

  const englishMarker =
      r'(?:\s*(a\.?m\.?|p\.?m\.?)|\s+(in the morning|in the evening|in the afternoon|at night|tonight))?';
  const hebrewMarker = '(?:\\s+(בבוקר|בערב|בלילה|אחר הצהריים|אחה"צ|אחה״צ))?';

  if (RegExp(r'\b(?:at )?noon\b').firstMatch(lower) case final m?) {
    return Found('12:00', m.start, m.end);
  }
  if (RegExp(r'\b(?:at )?midnight\b').firstMatch(lower) case final m?) {
    return Found('00:00', m.start, m.end);
  }
  if (RegExp('$_edge(?:ב|ב-)?(?:12 |שתים עשרה )?בצהריים$_end').firstMatch(lower)
      case final m?) {
    return Found('12:00', m.start, m.end);
  }
  if (RegExp('$_edge(?:ב|ב-)?חצות$_end').firstMatch(lower) case final m?) {
    return Found('00:00', m.start, m.end);
  }

  // half past 7, quarter past 7, quarter to 8
  final past = RegExp(
    '\\b(?:at )?(half|quarter) (past|to) (\\d{1,2})$englishMarker\\b',
  ).firstMatch(lower);
  if (past != null) {
    var hour = int.parse(past[3]!);
    var minute = past[1] == 'half' ? 30 : 15;
    if (past[2] == 'to') {
      hour = (hour - 1) % 24;
      minute = 45;
    }
    if (hour <= 23) {
      hour = afternoon(hour, past[4] ?? past[5]);
      return Found(clock(hour, minute), past.start, past.end);
    }
  }

  // 9:30, 21:00, 9.30 with or without "at" / ב.
  final colon = RegExp(
    '(?:\\bat |$_edge(?:ב|ב-|ל|ל-|עד ))?(\\d{1,2})[:.](\\d{2})$englishMarker$hebrewMarker(?![\\d.:])',
  ).firstMatch(lower);
  if (colon != null) {
    var hour = int.parse(colon[1]!);
    final minute = int.parse(colon[2]!);
    if (hour <= 23 && minute <= 59) {
      hour = afternoon(hour, colon[3] ?? colon[4] ?? colon[5]);
      return Found(clock(hour, minute), colon.start, colon.end);
    }
  }

  // 9am, 9 pm: the marker alone is enough.
  final marked = RegExp(
    r'\b(?:at )?(\d{1,2})\s*(a\.?m\.?|p\.?m\.?)(?![a-z])',
  ).firstMatch(lower);
  if (marked != null) {
    final hour = int.parse(marked[1]!);
    if (hour >= 1 && hour <= 12) {
      return Found(
        clock(afternoon(hour, marked[2]), 0),
        marked.start,
        marked.end,
      );
    }
  }

  // at 9, at 9 in the evening, at seven
  final at = RegExp(
    '\\bat (\\d{1,2}|${_englishNumbers.keys.where((k) => k.length > 2).join('|')})(?: o\'?clock)?$englishMarker\\b',
  ).firstMatch(lower);
  if (at != null) {
    final hour = int.tryParse(at[1]!) ?? _englishNumbers[at[1]!];
    if (hour != null && hour <= 23) {
      return Found(clock(afternoon(hour, at[2] ?? at[3]), 0), at.start, at.end);
    }
  }

  // ב-9, ב9, בשבע, בשבע וחצי, ברבע לשמונה. A quarter to comes first: its
  // ל would otherwise read as the hour's own.
  final hebrewNumber = _hebrewHours.map((e) => e.$1).join('|');
  final quarterTo = RegExp(
    '$_edge(?:ב)?רבע ל(\\d{1,2}|$hebrewNumber)$hebrewMarker$_end',
  ).firstMatch(lower);
  if (quarterTo != null) {
    final word = quarterTo[1]!;
    final next = int.tryParse(word) ??
        _hebrewHours.firstWhere((entry) => entry.$1 == word).$2;
    final hour = afternoon((next - 1) % 24, quarterTo[2]);
    return Found(clock(hour, 45), quarterTo.start, quarterTo.end);
  }
  // ב-9, ב9, בשבע, בשבע וחצי, ברבע לשמונה
  final hebrew = RegExp(
    '$_edge(?:ב-?|ל-?|עד )(\\d{1,2}|$hebrewNumber)( וחצי| ורבע| ועשרים| ועשר| וחמישה)?(?: בדיוק)?$hebrewMarker$_end',
  ).firstMatch(lower);
  if (hebrew != null) {
    final word = hebrew[1]!;
    var hour = int.tryParse(word) ??
        _hebrewHours.firstWhere((entry) => entry.$1 == word).$2;
    final minute = switch (hebrew[2]?.trim()) {
      'וחצי' => 30,
      'ורבע' => 15,
      'ועשרים' => 20,
      'ועשר' => 10,
      'וחמישה' => 5,
      _ => 0,
    };
    if (hour <= 23) {
      hour = afternoon(hour, hebrew[3]);
      return Found(clock(hour, minute), hebrew.start, hebrew.end);
    }
  }
  return null;
}

/// A length of time in seconds: "10 minutes", "an hour and a half", "1h
/// 30m", "90 seconds", "half an hour", "5 דקות", "שעה וחצי", "חצי שעה",
/// "רבע שעה", "שעתיים", "דקה".
/// Hebrew number words for lengths, in both genders ("חמש דקות", "שלוש
/// שעות"). Longer words first, so "חמש עשרה" wins over "חמש".
const _hebrewNumbers = <String, int>{
  'חמש עשרה': 15,
  'עשרים וחמש': 25,
  'ארבעים וחמש': 45,
  'שתיים': 2,
  'שתי': 2,
  'שלוש': 3,
  'שלושה': 3,
  'ארבע': 4,
  'ארבעה': 4,
  'חמש': 5,
  'חמישה': 5,
  'שש': 6,
  'שישה': 6,
  'שבע': 7,
  'שבעה': 7,
  'שמונה': 8,
  'תשע': 9,
  'תשעה': 9,
  'עשר': 10,
  'עשרה': 10,
  'עשרים': 20,
  'שלושים': 30,
  'ארבעים': 40,
  'חמישים': 50,
  'שישים': 60,
  'תשעים': 90,
};

Found<int>? findLength(String text) {
  final lower = text.toLowerCase();
  final words = _englishNumbers.keys.join('|');
  final english = RegExp(
    '\\b(?:for )?(?:(half an hour|half a minute|a quarter of an hour|quarter of an hour)|'
    '(\\d+(?:\\.\\d+)?|$words)\\s*(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\\b'
    '(?:(?: and)?(?: a)? (half)\\b)?'
    '(?:\\s*(?:and )?(\\d+|$words)\\s*(minutes?|mins?|m|seconds?|secs?|s)\\b)?)',
  ).firstMatch(lower);
  if (english != null) {
    if (english[1] != null) {
      final seconds = switch (english[1]!) {
        'half an hour' => 1800,
        'half a minute' => 30,
        _ => 900,
      };
      return Found(seconds, english.start, english.end);
    }
    final amount =
        num.tryParse(english[2]!) ?? _englishNumbers[english[2]!] ?? 0;
    var seconds = (amount * _unit(english[3]!)).round();
    if (english[4] != null) seconds += _unit(english[3]!) ~/ 2;
    if (english[5] != null) {
      final more = num.tryParse(english[5]!) ?? _englishNumbers[english[5]!];
      if (more != null) seconds += (more * _unit(english[6]!)).round();
    }
    if (seconds > 0) return Found(seconds, english.start, english.end);
  }

  final hebrewWords = _hebrewNumbers.keys.join('|');
  final hebrew = RegExp(
    '$_edge(?:ל-?|של |ל)?(?:(חצי שעה|רבע שעה|חצי דקה|שעתיים|שעה|דקה|דקותיים)|'
    '(\\d+(?:\\.\\d+)?|$hebrewWords)\\s*(שעות|שעה|דקות|דק[׳\']|דקה|שניות|שנייה|שניה))'
    '( וחצי| ורבע)?'
    '(?:\\s*(?:ו-?|ו)(\\d+)\\s*(דקות|שניות))?$_end',
  ).firstMatch(lower);
  if (hebrew != null) {
    int seconds;
    var unit = 60;
    if (hebrew[1] != null) {
      (seconds, unit) = switch (hebrew[1]!) {
        'חצי שעה' => (1800, 3600),
        'רבע שעה' => (900, 3600),
        'חצי דקה' => (30, 60),
        'שעתיים' => (7200, 3600),
        'שעה' => (3600, 3600),
        'דקותיים' => (120, 60),
        _ => (60, 60),
      };
    } else {
      final word = hebrew[3]!;
      unit = word.startsWith('שע')
          ? 3600
          : word.startsWith('שנ')
              ? 1
              : 60;
      final amount = num.tryParse(hebrew[2]!) ?? _hebrewNumbers[hebrew[2]!]!;
      seconds = (amount * unit).round();
    }
    if (hebrew[4] != null) {
      seconds += hebrew[4]!.contains('חצי') ? unit ~/ 2 : unit ~/ 4;
    }
    if (hebrew[5] != null) {
      seconds += int.parse(hebrew[5]!) * (hebrew[6] == 'שניות' ? 1 : 60);
    }
    return Found(seconds, hebrew.start, hebrew.end);
  }
  return null;
}

int _unit(String word) {
  if (word.startsWith('h')) return 3600;
  if (word.startsWith('s')) return 1;
  return 60;
}

/// Whether most letters of [text] are Hebrew.
bool mostlyHebrew(String text) {
  var hebrew = 0;
  var latin = 0;
  for (final rune in text.runes) {
    if (rune >= 0x0590 && rune <= 0x05FF) {
      hebrew++;
    } else if ((rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A)) {
      latin++;
    }
  }
  return hebrew > latin;
}
