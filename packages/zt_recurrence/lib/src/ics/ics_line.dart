// The lowest layer of reading and writing iCalendar (.ics) files: content
// lines, TEXT escapes and line folding. Merged from ZT Calendar
// (lib/ics/ics.dart), ZT Mail (lib/suite/invite.dart) and ZT Clock
// (lib/holidays/holiday_feed.dart), taking the strictest handling of each.

/// One content line of an iCalendar file (RFC 5545 3.1), unfolded:
/// `NAME;PARAM=VALUE:value`.
class IcsLine {
  const IcsLine(this.name, this.params, this.value, this.raw);

  /// The property's name, in upper case (`DTSTART`).
  final String name;

  /// Parameters by name in upper case (`TZID`), with the quotes around a
  /// quoted value taken off.
  final Map<String, String> params;

  /// The value as written, TEXT escapes still in (see [icsText]).
  final String value;

  /// The whole line as it was in the file, unfolded. ZT Mail copies an
  /// invite's own DTSTART and DTEND lines into its reply.
  final String raw;

  /// The parameter [name], in any case, or null.
  String? param(String name) => params[name.toUpperCase()];

  @override
  String toString() => raw;
}

/// Splits [text] into unfolded content lines (RFC 5545 3.1).
///
/// - CRLF, a bare LF and a bare CR all end a line, and a leading byte
///   order mark is dropped.
/// - A line that starts with a space or a tab goes on the one before,
///   without that one character (two spaces keep one).
/// - Empty lines, and lines with no name before the first `:` outside
///   quotes, are skipped.
/// - Parameters are split on `;` outside quotes, so `CN="Cohen; Noa"`
///   stays one parameter.
List<IcsLine> icsLines(String text) {
  var t = text;
  if (t.startsWith('\uFEFF')) t = t.substring(1);
  final unfolded = <String>[];
  for (final line in t.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split(
        '\n',
      )) {
    if ((line.startsWith(' ') || line.startsWith('\t')) &&
        unfolded.isNotEmpty) {
      unfolded[unfolded.length - 1] += line.substring(1);
    } else if (line.trim().isNotEmpty) {
      unfolded.add(line);
    }
  }
  final out = <IcsLine>[];
  for (final raw in unfolded) {
    // The value starts at the first ':' outside a quoted parameter.
    var quoted = false;
    var colon = -1;
    for (var i = 0; i < raw.length; i++) {
      final c = raw[i];
      if (c == '"') quoted = !quoted;
      if (c == ':' && !quoted) {
        colon = i;
        break;
      }
    }
    if (colon <= 0) continue;
    final head = _splitOutsideQuotes(raw.substring(0, colon));
    final name = head.first.trim().toUpperCase();
    if (name.isEmpty) continue;
    final params = <String, String>{};
    for (final p in head.skip(1)) {
      final eq = p.indexOf('=');
      if (eq <= 0) continue;
      var v = p.substring(eq + 1);
      if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
        v = v.substring(1, v.length - 1);
      }
      params[p.substring(0, eq).trim().toUpperCase()] = v;
    }
    out.add(IcsLine(name, params, raw.substring(colon + 1), raw));
  }
  return out;
}

List<String> _splitOutsideQuotes(String head) {
  final out = <String>[];
  var quoted = false;
  var start = 0;
  for (var i = 0; i < head.length; i++) {
    if (head[i] == '"') quoted = !quoted;
    if (head[i] == ';' && !quoted) {
      out.add(head.substring(start, i));
      start = i + 1;
    }
  }
  out.add(head.substring(start));
  return out;
}

/// A TEXT value without its escapes (RFC 5545 3.3.11): `\n` and `\N` are
/// a new line, `\\`, `\;` and `\,` the character itself.
///
/// One pass, so an escaped backslash before an `n` (`C:\\new`) stays a
/// backslash and an `n`; the apps' copies turned it into a new line. Any
/// other backslash is kept as written.
String icsText(String value) {
  if (!value.contains(r'\')) return value;
  final out = StringBuffer();
  var i = 0;
  while (i < value.length) {
    final c = value[i];
    final next = i + 1 < value.length ? value[i + 1] : '';
    if (c == r'\' && (next == 'n' || next == 'N')) {
      out.write('\n');
      i += 2;
    } else if (c == r'\' && (next == r'\' || next == ';' || next == ',')) {
      out.write(next);
      i += 2;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// [value] as a TEXT value: backslash, `;` and `,` escaped, and every line
/// break (CRLF, LF or CR) written as `\n`.
String icsEscape(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll('\r\n', r'\n')
    .replaceAll('\r', r'\n')
    .replaceAll('\n', r'\n');

/// A parameter value (a name in `CN=`): a `"` becomes `'`, and the value is
/// quoted when it holds `:`, `;` or `,`.
String icsParam(String value) {
  final clean = value.replaceAll('"', "'");
  return RegExp('[:;,]').hasMatch(clean) ? '"$clean"' : clean;
}

/// [line] folded at 75 octets of UTF-8 (RFC 5545 3.1), never inside a
/// character: the parts joined by CRLF and a space, with no CRLF at the
/// end.
String icsFold(String line) {
  final out = StringBuffer();
  var rest = line;
  var first = true;
  while (true) {
    final limit = first ? 75 : 74;
    if (_utf8Length(rest) <= limit) {
      out.write(first ? rest : '\r\n $rest');
      return out.toString();
    }
    var cut = 0;
    var bytes = 0;
    for (final rune in rest.runes) {
      final len = _runeLength(rune);
      if (bytes + len > limit) break;
      bytes += len;
      cut += rune > 0xFFFF ? 2 : 1;
    }
    final part = rest.substring(0, cut);
    out.write(first ? part : '\r\n $part');
    rest = rest.substring(cut);
    first = false;
  }
}

int _runeLength(int rune) => rune < 0x80
    ? 1
    : rune < 0x800
        ? 2
        : rune < 0x10000
            ? 3
            : 4;

int _utf8Length(String s) {
  var n = 0;
  for (final rune in s.runes) {
    n += _runeLength(rune);
  }
  return n;
}
