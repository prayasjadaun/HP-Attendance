import 'package:flutter/material.dart' show DateTimeRange, DateUtils, TimeOfDay;
import 'package:intl/intl.dart';

class Fmt {
  Fmt._();

  static final _time = DateFormat('hh:mm a');
  static final _day = DateFormat('EEE, dd MMM yyyy');
  static final _short = DateFormat('dd MMM');
  static final _month = DateFormat('MMMM yyyy');
  static final _api = DateFormat('yyyy-MM-dd');
  static final _apiMonth = DateFormat('yyyy-MM');

  static String time(DateTime? d) => d == null ? '--:--' : _time.format(d);
  static String day(DateTime d) => _day.format(d);
  static String shortDay(DateTime d) => _short.format(d);
  static String month(DateTime d) => _month.format(d);
  static String apiDate(DateTime d) => _api.format(d);
  static String apiMonth(DateTime d) => _apiMonth.format(d);

  /// "09:20" (24h, from reports) -> "09:20 AM"
  static String hhmm(String? v) {
    if (v == null || v.isEmpty) return '--';
    final p = v.split(':');
    return _time.format(DateTime(2000, 1, 1, int.parse(p[0]), int.parse(p[1])));
  }

  /// 545 -> "9h 05m"
  static String minutes(int m) {
    if (m <= 0) return '0m';
    final h = m ~/ 60;
    final r = m % 60;
    if (h == 0) return '${r}m';
    return '${h}h ${r.toString().padLeft(2, '0')}m';
  }

  static String duration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  static String hm24(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String tod24(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String todLabel(TimeOfDay t) => _time.format(DateTime(2000, 1, 1, t.hour, t.minute));

  /// 1.5 -> "1.5", 2.0 -> "2"
  static String days(double d) => d == d.roundToDouble() ? d.toInt().toString() : d.toString();

  static String range(DateTimeRange r) {
    final s = r.start, e = r.end;
    if (DateUtils.isSameDay(s, e)) return DateFormat('dd MMM yyyy').format(s);
    final isMonth = s.day == 1 && DateUtils.isSameDay(e, DateTime(s.year, s.month + 1, 0));
    if (isMonth) return _month.format(s);
    if (s.year == e.year) return '${DateFormat('dd MMM').format(s)} - ${DateFormat('dd MMM yyyy').format(e)}';
    return '${DateFormat('dd MMM yy').format(s)} - ${DateFormat('dd MMM yy').format(e)}';
  }

  static String leaveDates(DateTime s, DateTime e) {
    if (DateUtils.isSameDay(s, e)) return DateFormat('EEE, dd MMM').format(s);
    if (s.month == e.month && s.year == e.year) {
      return '${DateFormat('dd').format(s)} - ${DateFormat('dd MMM').format(e)}';
    }
    return '${DateFormat('dd MMM').format(s)} - ${DateFormat('dd MMM').format(e)}';
  }

  static String greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }
}
