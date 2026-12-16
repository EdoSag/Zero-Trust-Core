import 'package:zt_recurrence/zt_recurrence.dart';

/// How urgent a typed task is: `!low`, `!medium`, `!high`, `!urgent` (also
/// `!critical`), or in Hebrew `!נמוך`, `!בינוני`, `!גבוה`, `!דחוף`.
enum Priority { low, medium, high, critical }

/// What a typed line like "Lunch with Dana tomorrow at 1" or "call mum
/// tomorrow 6pm !high #family" means. Read on the phone, never sent
/// anywhere. English and Hebrew.
class QuickAdd {
  const QuickAdd({
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
    this.hasDate = false,
    this.hasTime = false,
    this.hasLength = false,
    this.minutes,
    this.remindMinutesBefore,
    this.location,
    this.rule,
    this.repeatStartsToday = false,
    this.priority,
    this.tags = const [],
  });

  /// The line with every part that was read taken out; the whole line as
  /// typed when nothing was read from it, or when only a day was typed
  /// ("tomorrow" is a title, not a dated task without one).
  final String title;

  /// When it starts: midnight of its day when there is no time ([allDay]).
  /// Today when the line named no day; a time that has already passed
  /// today means tomorrow.
  final DateTime start;

  /// Exclusive: the midnight after the day for an all-day line; else the
  /// end of a range ("1-2pm"), the start plus [minutes], or the start plus
  /// the default length.
  final DateTime end;

  /// No time was read.
  final bool allDay;

  /// The line named a day ("tomorrow", "12/5", "fri"), not only a time or
  /// "in 2 hours".
  final bool hasDate;

  /// The line gave a time ("6pm", "at 6", "in 20 minutes", "tonight").
  final bool hasTime;

  /// The line said how long ("1-2pm", "for 2 hours", "45 min"); else the
  /// length is the default one.
  final bool hasLength;

  /// How long, in minutes, where the line said so: a length in words ("2h",
  /// "for 30 min", "שעה וחצי"), also next to no time, or a range's span.
  final int? minutes;

  /// A reminder asked for in words, in minutes before the start. The
  /// parser never sets it; a reading from ZT Assist can.
  final int? remindMinutesBefore;

  /// The place: "at Cafe Noir", "@ the office", when places are read.
  final String? location;

  /// The repeat: "every Monday", "daily", "every 2 weeks", "כל יום שני".
  final RecurrenceRule? rule;

  /// The day comes from a repeat on today's weekday ("every thursday"
  /// typed on a Thursday): it starts today, or a week on when its time
  /// today has passed.
  final bool repeatStartsToday;

  /// `!high` and the like, when tags are read.
  final Priority? priority;

  /// `#home` and the like, without the `#`, when tags are read.
  final List<String> tags;

  /// When it is due, for a task: [start] where the line named a day or a
  /// time or a repeat, else null.
  DateTime? get due => hasDate || hasTime || rule != null ? start : null;

  bool get isEmpty => title.isEmpty;

  @override
  String toString() => 'QuickAdd($title, $start - $end'
      '${allDay ? ', all day' : ''}${rule == null ? '' : ', $rule'})';
}

// Not preceded / followed by a letter or a digit. `\b` only knows ASCII, so
// it would not work for Hebrew.
const _s = r'(?<![\p{L}\p{N}])';
const _e = r'(?![\p{L}\p{N}])';

RegExp _re(String body) =>
    RegExp('$_s(?:$body)$_e', caseSensitive: false, unicode: true);

String _alt(Iterable<String> words) =>
    (words.toList()..sort((a, b) => b.length - a.length))
        .map(RegExp.escape)
        .join('|');

const _weekdaysEn = {
  'monday': 1, 'mon': 1, 'tuesday': 2, 'tue': 2, 'tues': 2, //
  'wednesday': 3, 'wed': 3, 'thursday': 4, 'thu': 4, 'thur': 4, //
  'thurs': 4, 'friday': 5, 'fri': 5, 'saturday': 6, 'sat': 6, //
  'sunday': 7, 'sun': 7,
};
const _weekdaysHe = {
  'ראשון': 7, 'שני': 1, 'שלישי': 2, 'רביעי': 3, 'חמישי': 4, 'שישי': 5, //
  'שבת': 6,
};
const _months = {
  'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3, //
  'april': 4, 'apr': 4, 'may': 5, 'june': 6, 'jun': 6, 'july': 7, //
  'jul': 7, 'august': 8, 'aug': 8, 'september': 9, 'sep': 9, 'sept': 9, //
  'october': 10, 'oct': 10, 'november': 11, 'nov': 11, 'december': 12, //
  'dec': 12,
  // From ZT Calendar.
  'ינואר': 1, 'פברואר': 2, 'מרץ': 3, 'מרס': 3, 'אפריל': 4, 'מאי': 5, //
  'יוני': 6, 'יולי': 7, 'אוגוסט': 8, 'ספטמבר': 9, 'אוקטובר': 10, //
  'נובמבר': 11, 'דצמבר': 12,
};
const _unitsEn = {
  'minute': 'min', 'minutes': 'min', 'min': 'min', 'mins': 'min', //
  'hour': 'h', 'hours': 'h', 'hr': 'h', 'hrs': 'h', 'day': 'd', //
  'days': 'd', 'week': 'w', 'weeks': 'w', 'month': 'm', 'months': 'm',
};
const _unitsHe = {
  'דקה': 'min', 'דקות': 'min', 'שעה': 'h', 'שעות': 'h', 'יום': 'd', //
  'ימים': 'd', 'שבוע': 'w', 'שבועות': 'w', 'חודש': 'm', 'חודשים': 'm',
};
// "in two hours" as single words: שעתיים, יומיים, שבועיים, חודשיים.
const _dualHe = {
  'שעתיים': 'h', 'יומיים': 'd', 'שבועיים': 'w', 'חודשיים': 'm', //
};
const _priorities = {
  'low': Priority.low, 'medium': Priority.medium, 'med': Priority.medium, //
  'high': Priority.high, 'critical': Priority.critical, //
  'urgent': Priority.critical, 'נמוך': Priority.low, //
  'בינוני': Priority.medium, 'גבוה': Priority.high, //
  'דחוף': Priority.critical,
};
const _freqEn = {
  'day': Frequency.daily, 'days': Frequency.daily, //
  'week': Frequency.weekly, 'weeks': Frequency.weekly, //
  'month': Frequency.monthly, 'months': Frequency.monthly, //
  'year': Frequency.yearly, 'years': Frequency.yearly, //
  'daily': Frequency.daily, 'weekly': Frequency.weekly, //
  'monthly': Frequency.monthly, 'yearly': Frequency.yearly, //
  'annually': Frequency.yearly,
};
const _freqHe = {
  'יום': Frequency.daily, 'שבוע': Frequency.weekly, //
  'חודש': Frequency.monthly, 'שנה': Frequency.yearly,
};

// "by friday", "until 6pm": the word leading into a part goes with it.
final _leadIn = RegExp(r'(?<![\p{L}\p{N}])(by|until|till|עד)\s+$',
    caseSensitive: false, unicode: true);

/// Reads [input], a line typed to add an event or a task, relative to
/// [now] (the phone's clock when null).
///
/// Understood, in English: today, tonight, tomorrow (tmrw, tmr), the day
/// after tomorrow, "tomorrow morning", weekday names ("fri", "next
/// monday", "on sun"), "in 3 days / 2 weeks / 4 hours / 20 minutes",
/// "next week / month", dates ("12/5", "12.5.2027", "25.12", "may 12",
/// "12 may", "the 3rd of march", "2027-05-12"), times ("6pm", "6:30 pm",
/// "18:00", "at 6", noon, midnight, "in the morning"), ranges ("1-2pm",
/// "9:30-10:15", "from 3 to 5pm"), lengths ("2h", "1.5h", "1h30", "45
/// min", "for 2 hours", "for half an hour"), repeats ("every day",
/// "weekly", "every 2 weeks", "every Monday"), a place ("at Cafe Noir",
/// "@ the office") and, for tasks, a priority ("!high") and tags
/// ("#home").
///
/// In Hebrew: היום, הערב, הלילה, מחר, מחרתיים, יום ראשון … שבת (with ב),
/// בעוד 3 ימים, בעוד שעתיים, שבוע הבא, חודש הבא, month names, בשעה 18:00,
/// ב-18:00, ב-6, בבוקר, בצהריים, אחר הצהריים, בערב, בחצות, כל יום /
/// שבוע / חודש / שנה, כל יום שני, and lengths: 2 שעות, 45 דקות, שעתיים,
/// חצי שעה, רבע שעה, שעה וחצי, למשך שעה.
///
/// Numeric dates are read day first (12/5 is 12 May) unless [dayFirst] is
/// false, and either way the other order when only that one is a date
/// (5/25 is 25 May). An hour with no am or pm after "at", "בשעה" or "ב-"
/// from 1 to 7 is in the afternoon ("at 6" is 18:00). A part of a line
/// that could be a plain word counts only where it can't be: "sun",
/// "sat", "mon" and "wed" need "on", "next" or "this" before them; a
/// Hebrew weekday needs יום (or is שבת); a part of the day needs a day
/// next to it, or "in the" or "this"; a date written with one dot needs
/// two digits after it ("25.12", not "1.5 kg").
///
/// [readPlace] reads "at Cafe Noir" into [QuickAdd.location] (ZT Calendar
/// reads places, ZT Tasks keeps them in the title). [readTags] reads `!high`
/// and `#home` (ZT Tasks does, ZT Calendar keeps them in the title).
/// [defaultMinutes] is the length of a timed line that gave none.
QuickAdd parseQuickAdd(
  String input, {
  DateTime? now,
  int defaultMinutes = 60,
  bool dayFirst = true,
  bool readPlace = true,
  bool readTags = true,
}) {
  final clock = now ?? DateTime.now();
  final today = DateTime(clock.year, clock.month, clock.day);
  var text = input;
  DateTime? date;
  int? hour;
  int? minute;
  int? endHour;
  int? endMinute;
  // A time the line implies but doesn't give ("tonight", "tomorrow
  // morning"): used when no time is given.
  int? impliedHour;
  Duration? offset; // "in 2 hours": a moment, not a day
  RecurrenceRule? rule;
  Priority? priority;
  final tags = <String>[];
  int? minutes;
  String? location;
  // "every monday" typed on a Monday starts today, unless a time was given
  // and it has already passed.
  var repeatStartsToday = false;

  /// Runs [pattern]; when [use] accepts a match (the first it accepts),
  /// removes it from the line.
  void take(RegExp pattern, bool Function(RegExpMatch m) use) {
    for (final m in pattern.allMatches(text)) {
      if (use(m)) {
        final before = text.substring(0, m.start).replaceFirst(_leadIn, '');
        text = '$before ${text.substring(m.end)}';
        return;
      }
    }
  }

  DateTime inDays(int days) =>
      DateTime(today.year, today.month, today.day + days);

  DateTime addMonths(DateTime d, int months) {
    final first = DateTime(d.year, d.month + months, 1);
    final lastDay = DateTime(first.year, first.month + 1, 0).day;
    return DateTime(first.year, first.month, d.day > lastDay ? lastDay : d.day);
  }

  /// Days until the coming [weekday] (1 to 7; never today).
  int daysUntil(int weekday) {
    final days = (weekday - today.weekday) % 7;
    return days == 0 ? 7 : days;
  }

  bool setDate(DateTime? d) {
    if (date != null || d == null) return false;
    date = d;
    return true;
  }

  bool setTime(int h, int m) {
    if (hour != null || h < 0 || h > 23 || m < 0 || m > 59) return false;
    hour = h;
    minute = m;
    return true;
  }

  bool setMinutes(num m) {
    if (minutes != null || m < 5 || m > 7 * 24 * 60) return false;
    minutes = m.round();
    return true;
  }

  /// [day] of [month] in [year], or the next one to come when [year] is
  /// null; null when there is no such day (30 February).
  DateTime? dateFor(int day, int month, int? year) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    var y = year ?? today.year;
    if (y < 100) y += 2000;
    var d = DateTime(y, month, day);
    if (d.month != month) return null;
    // "Jan 5" in December means next January.
    if (year == null && d.isBefore(today)) d = DateTime(y + 1, month, day);
    return d.month == month ? d : null;
  }

  // --- Tags and priority first: they can't be mistaken for anything else.
  if (readTags) {
    final tag = RegExp(r'(?<!\S)#([\p{L}\p{N}_-]+)', unicode: true);
    for (final m in tag.allMatches(text)) {
      tags.add(m.group(1)!);
    }
    text = text.replaceAll(tag, ' ');
    take(
        RegExp('(?<!\\S)!(${_alt(_priorities.keys)})$_e',
            caseSensitive: false, unicode: true), (m) {
      priority = _priorities[m.group(1)!.toLowerCase()];
      return true;
    });
  }

  // --- Repeats.
  take(
      _re('(?:every|each)\\s+(?:(\\d{1,2})\\s+)?'
          '(day|days|week|weeks|month|months|year|years)'), (m) {
    final interval = int.tryParse(m.group(1) ?? '') ?? 1;
    if (interval < 1) return false;
    rule = RecurrenceRule(
      frequency: _freqEn[m.group(2)!.toLowerCase()]!,
      interval: interval,
    );
    return true;
  });
  if (rule == null) {
    take(_re('daily|weekly|monthly|yearly|annually'), (m) {
      rule = RecurrenceRule(frequency: _freqEn[m.group(0)!.toLowerCase()]!);
      return true;
    });
  }
  void weekly(int weekday) {
    rule = RecurrenceRule(
      frequency: Frequency.weekly,
      byDay: [WeekdayNum(weekday)],
    );
    final onToday = today.weekday == weekday;
    if (setDate(onToday ? today : inDays(daysUntil(weekday)))) {
      repeatStartsToday = onToday;
    }
  }

  if (rule == null) {
    take(_re('(?:every|each)\\s+(${_alt(_weekdaysEn.keys)})'), (m) {
      weekly(_weekdaysEn[m.group(1)!.toLowerCase()]!);
      return true;
    });
  }
  if (rule == null) {
    take(_re('כל\\s+יום\\s+(${_alt(_weekdaysHe.keys)})|כל\\s+(שבת)'), (m) {
      weekly(_weekdaysHe[m.group(1) ?? m.group(2)!]!);
      return true;
    });
  }
  if (rule == null) {
    take(_re('כל\\s+(${_alt(_freqHe.keys)})'), (m) {
      rule = RecurrenceRule(frequency: _freqHe[m.group(1)!]!);
      return true;
    });
  }

  // --- "in 3 days", "in 20 minutes", "בעוד שעתיים".
  bool applyOffset(String unit, int n) {
    switch (unit) {
      case 'min':
        if (offset != null) return false;
        offset = Duration(minutes: n);
        return true;
      case 'h':
        if (offset != null) return false;
        offset = Duration(hours: n);
        return true;
      case 'd':
        return setDate(inDays(n));
      case 'w':
        return setDate(inDays(7 * n));
      default:
        return setDate(addMonths(today, n));
    }
  }

  take(_re('in\\s+(\\d{1,3}|an?)\\s+(${_alt(_unitsEn.keys)})'), (m) {
    final n = int.tryParse(m.group(1)!) ?? 1;
    return applyOffset(_unitsEn[m.group(2)!.toLowerCase()]!, n);
  });
  take(
      _re('(?:בעוד|עוד)\\s+(?:(\\d{1,3})\\s+)?'
          '(${_alt([..._unitsHe.keys, ..._dualHe.keys])})'), (m) {
    final word = m.group(2)!;
    final dual = _dualHe[word];
    final n = dual != null ? 2 : (int.tryParse(m.group(1) ?? '') ?? 1);
    return applyOffset(dual ?? _unitsHe[word]!, n);
  });

  // --- Ranges: "1-2pm", "10am to 11:30", "13:00-14:00", "from 3 to 5pm".
  // From ZT Calendar. One side needs am/pm or minutes, so "10-12" stays.
  int? minutesOf(String h, String? m, String? ampm) {
    var hh = int.parse(h);
    final mm = m == null ? 0 : int.parse(m);
    if (mm > 59) return null;
    final ap = ampm?.toLowerCase().replaceAll('.', '');
    if (ap == 'am' || ap == 'pm') {
      if (hh < 1 || hh > 12) return null;
      hh = hh % 12 + (ap == 'pm' ? 12 : 0);
    } else if (hh > 23) {
      return null;
    }
    return hh * 60 + mm;
  }

  // A bare "at 5" means 5pm; "at 9" means 9am (as people write them).
  int afternoon(int v) {
    final h = v ~/ 60;
    return h >= 1 && h <= 7 ? v + 12 * 60 : v;
  }

  const t = r'(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?';
  // "at" or ב- before it goes with it ("at 1-2pm").
  take(
      _re('(?:from\\s+|at\\s+|@\\s*|מ-?|משעה\\s+|בשעה\\s+|ב-?)?'
          '$t\\s*(?:-|–|to|until|till|עד)\\s*$t'), (m) {
    if (hour != null) return false;
    final marked = m.group(2) != null ||
        m.group(3) != null ||
        m.group(5) != null ||
        m.group(6) != null;
    if (!marked) return false;
    var end = minutesOf(m.group(4)!, m.group(5), m.group(6));
    var start = minutesOf(m.group(1)!, m.group(2), m.group(3));
    if (start == null || end == null) return false;
    // "1-2pm", "12-1am": the start takes the end's am or pm where that
    // puts it before the end.
    if (m.group(3) == null && m.group(6) != null) {
      final withEnd = minutesOf(m.group(1)!, m.group(2), m.group(6));
      if (withEnd != null && withEnd < end) start = withEnd;
    }
    if (m.group(3) == null && m.group(6) == null && m.group(2) == null) {
      start = afternoon(start);
      if (end < start) end = afternoon(end);
    }
    hour = start ~/ 60;
    minute = start % 60;
    endHour = end ~/ 60;
    endMinute = end % 60;
    return true;
  });

  // --- How long: "2h", "1.5h", "1h30", "45 min", "for 2 hours". After "in
  // 2 hours" (a due time), which is gone by now.
  const hoursEn = 'h|hr|hrs|hour|hours';
  const minutesEn = 'min|mins|minute|minutes';
  take(
      _re('(?:for\\s+)?(\\d{1,2})\\s*(?:$hoursEn)\\s*(?:and\\s+)?'
          '(\\d{1,2})\\s*(?:$minutesEn|m)'),
      (m) => setMinutes(int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!)));
  take(_re('(\\d{1,2})h(\\d{2})'),
      (m) => setMinutes(int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!)));
  take(_re('(?:for\\s+)?(\\d{1,2}(?:[.,]\\d{1,2})?)\\s*(?:$hoursEn)'),
      (m) => setMinutes(double.parse(m.group(1)!.replaceAll(',', '.')) * 60));
  take(_re('(?:for\\s+)?(\\d{1,3})(?:\\s*(?:$minutesEn)|m)'),
      (m) => setMinutes(int.parse(m.group(1)!)));
  // From ZT Calendar: in words, after "for".
  take(_re('for\\s+half\\s+an\\s+hour'), (_) => setMinutes(30));
  take(_re('for\\s+an?\\s+hour'), (_) => setMinutes(60));
  const lasting = '(?:למשך\\s+)?';
  take(_re('$lastingשעתיים\\s+וחצי'), (_) => setMinutes(150));
  take(_re('$lastingשעה\\s+וחצי'), (_) => setMinutes(90));
  take(_re('$lastingשעה\\s+ורבע'), (_) => setMinutes(75));
  take(_re('$lastingחצי\\s+שעה'), (_) => setMinutes(30));
  take(_re('$lastingרבע\\s+שעה'), (_) => setMinutes(15));
  take(_re('$lastingשעתיים'), (_) => setMinutes(120));
  take(_re('למשך\\s+שעה'), (_) => setMinutes(60));
  take(_re("$lasting(\\d{1,2}(?:[.,]\\d{1,2})?)\\s*(?:שעות|שעה|ש')"),
      (m) => setMinutes(double.parse(m.group(1)!.replaceAll(',', '.')) * 60));
  take(_re("$lasting(\\d{1,3})\\s*(?:דקות|דקה|דק')"),
      (m) => setMinutes(int.parse(m.group(1)!)));

  // --- Days. A part of the day only counts next to a day (or with "in
  // the" / "this", below), so "morning run" keeps its title; it gives the
  // time only where no time is given.
  const parts = {'morning': 9, 'afternoon': 15, 'evening': 19, 'night': 21};
  take(
      _re('(day after tomorrow|today|tomorrow)\\s+'
          '(morning|afternoon|evening|night)'), (m) {
    final days =
        const {'today': 0, 'tomorrow': 1}[m.group(1)!.toLowerCase()] ?? 2;
    if (!setDate(inDays(days))) return false;
    impliedHour ??= parts[m.group(2)!.toLowerCase()];
    return true;
  });
  take(_re('day after tomorrow|מחרתיים'), (_) => setDate(inDays(2)));
  take(_re('tomorrow|tmrw|tmr|מחר'), (_) => setDate(inDays(1)));
  take(_re('tonight|הערב|הלילה'), (_) {
    if (!setDate(today)) return false;
    impliedHour ??= 20;
    return true;
  });
  take(_re('today|היום'), (_) => setDate(today));
  take(_re('next week|(?:ב)?שבוע הבא'), (_) => setDate(inDays(7)));
  take(_re('next month|(?:ב)?חודש הבא'), (_) => setDate(addMonths(today, 1)));
  take(_re('(?:(next)\\s+|(on|this)\\s+)?(${_alt(_weekdaysEn.keys)})'), (m) {
    final word = m.group(3)!.toLowerCase();
    // "sun", "sat", "mon" and "wed" are also ordinary words ("sun cream",
    // "sat down"): they count as days only after next / on / this.
    const ambiguous = {'sun', 'sat', 'mon', 'wed'};
    if (ambiguous.contains(word) && m.group(1) == null && m.group(2) == null) {
      return false;
    }
    final days = daysUntil(_weekdaysEn[word]!);
    // "next friday" said on a Monday means the Friday of next week.
    final thisWeek = days <= 7 - today.weekday;
    return setDate(inDays(m.group(1) != null && thisWeek ? days + 7 : days));
  });
  take(_re('(?:ב)?יום\\s+(${_alt(_weekdaysHe.keys)})|(?:ב)?(שבת)'), (m) {
    return setDate(inDays(daysUntil(_weekdaysHe[m.group(1) ?? m.group(2)!]!)));
  });

  // --- Written dates: "may 12", "12 may 2027", "the 12th of may",
  // "3 בדצמבר".
  final monthAlt = _alt(_months.keys);
  take(
      _re('(?:on\\s+)?(?:the\\s+)?(?:ב-?)?(\\d{1,2})(?:st|nd|rd|th)?\\s+'
          '(?:of\\s+)?(?:ב)?($monthAlt)\\.?(?:,?\\s+(\\d{4}))?'), (m) {
    return setDate(dateFor(
      int.parse(m.group(1)!),
      _months[m.group(2)!.toLowerCase()]!,
      int.tryParse(m.group(3) ?? ''),
    ));
  });
  take(
      _re('(?:on\\s+)?(?:ב-?)?($monthAlt)\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?'
          '(?:,?\\s+(\\d{4}))?'), (m) {
    return setDate(dateFor(
      int.parse(m.group(2)!),
      _months[m.group(1)!.toLowerCase()]!,
      int.tryParse(m.group(3) ?? ''),
    ));
  });

  // --- Numeric dates: 2027-05-12, 12/5, 12/5/27, 12.5., 12.5.2027, 25.12.
  take(_re('(\\d{4})-(\\d{1,2})-(\\d{1,2})'), (m) {
    return setDate(dateFor(int.parse(m.group(3)!), int.parse(m.group(2)!),
        int.parse(m.group(1)!)));
  });
  bool numeric(RegExpMatch m) {
    final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
    var (day, month) = dayFirst ? (a, b) : (b, a);
    // Read the other way round when only that is a date (5/25).
    if (month > 12 && day <= 12) (day, month) = (month, day);
    return setDate(dateFor(day, month, int.tryParse(m.group(3) ?? '')));
  }

  take(_re('(?:on\\s+|ב-?)?(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?'),
      numeric);
  // With dots, a year or a closing dot is needed, or two digits on each
  // side read in the order given ("25.12"), so "1.5 kg" stays text.
  take(
      RegExp(
          '$_s(?:on\\s+|ב-?)?(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4}|\\d{2})?'
          '(?![\\p{L}\\p{N}])',
          unicode: true),
      numeric);
  take(
      RegExp('$_s(?:on\\s+|ב-?)?(\\d{2})\\.(\\d{2})(?![\\p{L}\\p{N}.])',
          unicode: true), (m) {
    final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
    final (day, month) = dayFirst ? (a, b) : (b, a);
    return setDate(dateFor(day, month, null));
  });

  // --- Parts of the day on their own: the time where no time is given.
  take(_re('(?:in the|this)\\s+afternoon|אחר הצהריים|אחרי הצהריים|אחה"צ'), (_) {
    impliedHour ??= 15;
    return true;
  });
  take(_re('(?:in the|this)\\s+morning|בבוקר'), (_) {
    impliedHour ??= 9;
    return true;
  });
  take(_re('(?:in the|this)\\s+evening|בערב'), (_) {
    impliedHour ??= 19;
    return true;
  });

  // --- Times.
  const at = '(?:at\\s+|@\\s*|בשעה\\s+|ב-?)?';
  take(_re('$at(\\d{1,2})(?:[:.](\\d{2}))?\\s*(am|pm|a\\.m\\.?|p\\.m\\.?)'),
      (m) {
    final v = minutesOf(m.group(1)!, m.group(2), m.group(3));
    return v != null && setTime(v ~/ 60, v % 60);
  });
  take(_re('$at(\\d{1,2}):(\\d{2})'),
      (m) => setTime(int.parse(m.group(1)!), int.parse(m.group(2)!)));
  take(_re('(?:at|בשעה)\\s+(\\d{1,2})|@\\s*(\\d{1,2})|ב-(\\d{1,2})'), (m) {
    final h = int.parse(m.group(1) ?? m.group(2) ?? m.group(3)!);
    if (h > 23) return false;
    // "at 6" with no am/pm: 1 to 7 is far more often the afternoon, unless
    // the line says it is the morning ("tomorrow morning at 7").
    final v = impliedHour == 9 ? h * 60 : afternoon(h * 60);
    return setTime(v ~/ 60, 0);
  });
  take(_re('(?:at\\s+|@\\s*)?noon|בצהריים|בצהרים'), (_) => setTime(12, 0));
  take(_re('(?:at\\s+|@\\s*)?midnight|ב?חצות'), (_) => setTime(0, 0));

  // --- The place: what is left after "at" or "@" at the end. From ZT
  // Calendar.
  if (readPlace) {
    final place = RegExp(r'(?:\s@\s*|\sat\s+)([A-Z֐-׿][^,;]*?)\s*$',
            caseSensitive: false, unicode: true)
        .firstMatch(' $text ');
    if (place != null) {
      location = place.group(1)!.trim();
      text = ' $text '.substring(0, place.start);
    }
  }

  if (hour == null && impliedHour != null) setTime(impliedHour!, 0);

  // --- Put it together.
  final hasDate = date != null;
  final hasLength = endHour != null || minutes != null;
  DateTime start;
  DateTime end;
  var hasTime = true;
  if (offset != null) {
    final moment = clock.add(offset!);
    start = DateTime(
        moment.year, moment.month, moment.day, moment.hour, moment.minute);
    end = start.add(Duration(minutes: minutes ?? defaultMinutes));
  } else if (hour != null) {
    var day = date ?? today;
    start = DateTime(day.year, day.month, day.day, hour!, minute!);
    // "6pm" said at 8pm, with no day: tomorrow.
    if (!hasDate && start.isBefore(clock)) {
      day = DateTime(day.year, day.month, day.day + 1);
    } else if (repeatStartsToday && start.isBefore(clock)) {
      // "every monday 10:00" said on Monday at 10:30 starts next Monday.
      day = DateTime(day.year, day.month, day.day + 7);
    }
    start = DateTime(day.year, day.month, day.day, hour!, minute!);
    if (endHour != null) {
      end = DateTime(day.year, day.month, day.day, endHour!, endMinute!);
      if (!end.isAfter(start)) {
        end = DateTime(day.year, day.month, day.day + 1, endHour!, endMinute!);
      }
      minutes ??= end.difference(start).inMinutes;
    } else {
      end = start.add(Duration(minutes: minutes ?? defaultMinutes));
    }
  } else {
    hasTime = false;
    start = date ?? today;
    end = DateTime(start.year, start.month, start.day + 1);
  }

  final nothing = QuickAdd(
    title: input.trim(),
    start: today,
    end: inDays(1),
    allDay: true,
  );
  // Nothing was read from it: the title is exactly what was typed.
  if (!hasDate &&
      !hasTime &&
      rule == null &&
      priority == null &&
      tags.isEmpty &&
      minutes == null &&
      location == null) {
    return nothing;
  }
  // Tidy the gaps left behind.
  final title = text
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'^[\s,;:-]+|[\s,;:-]+$'), '');
  // Only a date (or a length, or a tag) was typed ("tomorrow"): it is the
  // title.
  if (title.isEmpty) return nothing;
  return QuickAdd(
    title: title,
    start: start,
    end: end,
    allDay: !hasTime,
    hasDate: hasDate,
    hasTime: hasTime,
    hasLength: hasLength,
    minutes: minutes,
    location: location,
    rule: rule,
    repeatStartsToday: repeatStartsToday,
    priority: priority,
    tags: tags,
  );
}
