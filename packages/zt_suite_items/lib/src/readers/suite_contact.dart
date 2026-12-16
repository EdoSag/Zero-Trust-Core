import 'package:flutter/foundation.dart';

import 'json_fields.dart';

/// A ZT Contacts contact, read from its JSON (ZT Contacts'
/// `VaultContact.toJson`). Contacts are items of kind `contact`; one in the
/// trash is kind `contact_trash` and isn't read.
@immutable
class SuiteContact {
  const SuiteContact({
    required this.id,
    required this.name,
    this.company = '',
    this.notes = '',
    this.phones = const [],
    this.emails = const [],
    this.addresses = const [],
    this.labels = const [],
    this.birthdays = const [],
    this.isFavorite = false,
    this.isBlocked = false,
  });

  final String id;

  /// The display name, else first and last name, else the company, the
  /// first email or the first phone number. Never empty.
  final String name;
  final String company;
  final String notes;
  final List<String> phones;
  final List<String> emails;
  final List<String> addresses;
  final List<String> labels;

  /// (month, day, year or null).
  final List<(int, int, int?)> birthdays;
  final bool isFavorite;
  final bool isBlocked;

  /// A live contact, or null for other kinds, trashed contacts and contacts
  /// with nothing to name them by.
  static SuiteContact? fromItem(String id, Map<String, Object?>? json) {
    if (json == null || json['kind'] != 'contact') return null;
    if (json['deletedAt'] != null || json['trashedAt'] != null) return null;
    final phones = strs(json['phones']);
    final emails = strs(json['emails']);
    final company = str(json['company']);
    var name = str(json['displayName']);
    if (name.isEmpty) {
      name = '${str(json['firstName'])} ${str(json['lastName'])}'.trim();
    }
    if (name.isEmpty) name = company;
    if (name.isEmpty && emails.isNotEmpty) name = emails.first;
    if (name.isEmpty && phones.isNotEmpty) name = phones.first;
    if (name.isEmpty) return null;
    return SuiteContact(
      id: id,
      name: name,
      company: company,
      notes: str(json['notes']),
      phones: phones,
      emails: emails,
      addresses: strs(json['addresses']),
      labels: strs(json['labels']),
      birthdays: [
        for (final b in strs(json['birthdays']))
          if (parseBirthday(b) case final (int, int, int?) d) d,
      ],
      isFavorite: json['isFavorite'] == true,
      isBlocked: json['isBlocked'] == true,
    );
  }

  static (int, int, int?)? parseBirthday(String raw) {
    final v = raw.trim();
    final noYear = RegExp(r'^--(\d{2})-?(\d{2})$').firstMatch(v);
    if (noYear != null) {
      final m = int.parse(noYear.group(1)!);
      final d = int.parse(noYear.group(2)!);
      return _valid(m, d) ? (m, d, null) : null;
    }
    final full = RegExp(r'^(\d{4})-?(\d{2})-?(\d{2})').firstMatch(v);
    if (full != null) {
      final y = int.parse(full.group(1)!);
      final m = int.parse(full.group(2)!);
      final d = int.parse(full.group(3)!);
      // vCard uses 1604 (and some apps 0000) for "year unknown".
      return _valid(m, d) ? (m, d, y <= 1604 ? null : y) : null;
    }
    final parsed = DateTime.tryParse(v);
    return parsed == null ? null : (parsed.month, parsed.day, parsed.year);
  }

  static bool _valid(int m, int d) => m >= 1 && m <= 12 && d >= 1 && d <= 31;
}
