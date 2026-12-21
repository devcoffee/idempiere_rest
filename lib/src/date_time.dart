// Copyright (c) 2026, devCoffee Business Solutions. Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// How the server reads and writes `DateTime` columns (AD_Reference 16).
enum DateTimeMode {
  /// idempiere-rest release 14 and later (bxservice/idempiere-rest#495):
  /// the server answers the time with its real offset
  /// (`2026-12-21T10:00:00-03:00`) and reads a value ending in `Z` or with an
  /// offset as an instant (`Z` is UTC). Values are sent in UTC (`...Z`).
  release14,

  /// Before release 14: the server answers its local time followed by a
  /// literal `Z` (`2026-12-21T10:00:00Z` meaning 10:00 at the server) and
  /// reads the value the same way. Values are sent as the local time of the
  /// device followed by `Z`, which only works when the device and the server
  /// are in the same time zone.
  legacy,
}

/// Reads and writes the dates of the REST API: `Date` (`yyyy-MM-dd`),
/// `DateTime` and `TimestampWithTimeZone`.
///
/// Use it in `fromJson`/`toJson` of the models instead of `DateTime.parse`
/// and a fixed `'Z'` pattern: since release 14 the server sends `DateTime`
/// with its real offset, and a `Z` sent by the client means UTC.
class IdempiereDateTime {
  IdempiereDateTime._();

  /// Behaviour of [parse] and [format]; also set by
  /// `IdempiereClient().configure(dateTimeMode:)`.
  static DateTimeMode mode = DateTimeMode.release14;

  static final RegExp _offset = RegExp(r'([+-]\d{2}:?\d{2}|Z)$');

  /// The value of a date column as a local [DateTime] (null for null/empty
  /// or an invalid value).
  ///
  /// - `yyyy-MM-dd` (Date): midnight, local time;
  /// - with an offset (`-03:00`): the same instant, in local time;
  /// - ending in `Z`: in [DateTimeMode.release14] an instant in UTC,
  ///   converted to local time; in [DateTimeMode.legacy] the wall-clock time
  ///   of the server, kept as local time.
  static DateTime? parse(Object? value, {DateTimeMode? mode}) {
    if (value == null) return null;
    if (value is DateTime) return value.toLocal();
    final String text = value.toString().trim();
    if (text.isEmpty) return null;
    final m = mode ?? IdempiereDateTime.mode;
    final match = _offset.firstMatch(text);
    if (match == null) return DateTime.tryParse(text);
    if (match.group(1) == 'Z' && m == DateTimeMode.legacy) {
      return DateTime.tryParse(text.substring(0, text.length - 1));
    }
    return DateTime.tryParse(text)?.toLocal();
  }

  /// [value] as a `DateTime` column value: in [DateTimeMode.release14] the
  /// instant in UTC (`2026-12-21T13:00:00Z` for 10:00 at UTC-3); in
  /// [DateTimeMode.legacy] the local time followed by `Z`. Milliseconds are
  /// sent only when [withMillis] is true (`TimestampWithTimeZone` columns).
  static String format(DateTime value,
      {DateTimeMode? mode, bool withMillis = false}) {
    final m = mode ?? IdempiereDateTime.mode;
    final DateTime v =
        m == DateTimeMode.release14 ? value.toUtc() : value.toLocal();
    final buffer = StringBuffer()
      ..write(_date(v))
      ..write('T')
      ..write(_two(v.hour))
      ..write(':')
      ..write(_two(v.minute))
      ..write(':')
      ..write(_two(v.second));
    if (withMillis) {
      buffer.write('.${v.millisecond.toString().padLeft(3, '0')}');
    }
    buffer.write('Z');
    return buffer.toString();
  }

  /// [value] as a `Date` column value (`yyyy-MM-dd`, local date).
  static String formatDate(DateTime value) => _date(value.toLocal());

  static String _date(DateTime v) =>
      '${v.year.toString().padLeft(4, '0')}-${_two(v.month)}-${_two(v.day)}';

  static String _two(int n) => n.toString().padLeft(2, '0');
}
