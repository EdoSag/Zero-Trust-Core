/// Lenient field readers for another app's JSON: a newer version may add,
/// and an older one may lack, any field.
String str(Object? v) => v is String ? v.trim() : '';

List<String> strs(Object? v) => [
      if (v is List)
        for (final e in v)
          if (e is String && e.trim().isNotEmpty) e.trim(),
    ];

/// An ISO time, as the phone's local time.
DateTime? localTime(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

String dayKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
