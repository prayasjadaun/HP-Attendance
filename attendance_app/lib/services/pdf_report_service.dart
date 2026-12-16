import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart' show rootBundle;

import '../core/formatters.dart';
import '../models/models.dart';

/// Builds the attendance PDFs on the device.
///   * [company]  — all employees for a period (+ optional page per employee)
///   * [employee] — one employee, day by day
class PdfReportService {
  PdfReportService._();

  static const companyName = 'HP Presence';

  static const _ink = PdfColor.fromInt(0xFF14151F);
  static const _primary = PdfColor.fromInt(0xFF4F46E5);
  static const _muted = PdfColor.fromInt(0xFF6B6F85);
  static const _line = PdfColor.fromInt(0xFFE6E7EF);
  static const _zebra = PdfColor.fromInt(0xFFF7F8FB);
  static const _primaryDeep = PdfColor.fromInt(0xFF3730A3);
  static const _primarySoft = PdfColor.fromInt(0xFFEEF0FF);

  /// [c] mixed with white; f = strength of the colour (0..1).
  static PdfColor _tint(PdfColor c, double f) =>
      PdfColor(1 - (1 - c.red) * f, 1 - (1 - c.green) * f, 1 - (1 - c.blue) * f);

  static const _status = {
    'on_time': ('On time', PdfColor.fromInt(0xFF10B981)),
    'late': ('Late', PdfColor.fromInt(0xFFF59E0B)),
    'half_day': ('Half day', PdfColor.fromInt(0xFFCA8A04)),
    'absent': ('Absent', PdfColor.fromInt(0xFFE11D48)),
    'leave': ('Leave', PdfColor.fromInt(0xFF0EA5E9)),
    'wfh': ('WFH', PdfColor.fromInt(0xFF14B8A6)),
    'holiday': ('Holiday', PdfColor.fromInt(0xFFA855F7)),
    'weekly_off': ('Week off', PdfColor.fromInt(0xFFA1A4B8)),
    'not_marked': ('Not marked', PdfColor.fromInt(0xFF8A8DA3)),
    'upcoming': ('-', PdfColor.fromInt(0xFFD0D2DD)),
    'not_joined': ('-', PdfColor.fromInt(0xFFD0D2DD)),
  };

  static String _hm(int m) => Fmt.minutes(m);
  static String _t(String? v) => v == null ? '-' : Fmt.hhmm(v);

  static pw.ImageProvider? _logo;

  static Future<pw.ThemeData> _theme() async {
    try {
      _logo ??= pw.MemoryImage((await rootBundle.load('assets/logo/hp_presence_icon.png')).buffer.asUint8List());
    } catch (_) {
      _logo = null;
    }
    try {
      // Bundled fonts: works offline.
      return pw.ThemeData.withFont(
        base: pw.Font.ttf(await rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf')),
        bold: pw.Font.ttf(await rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf')),
      );
    } catch (_) {
      return pw.ThemeData.base();
    }
  }

  static String fileName(String prefix, String label) =>
      '${prefix}_${label.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_').replaceAll(RegExp(r'_+$'), '')}.pdf';

  // ─────────────────────────────────────────────── page frame

  static pw.Widget _header(String title, String subtitle, String period) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 14),
    decoration: pw.BoxDecoration(
      borderRadius: pw.BorderRadius.circular(12),
      gradient: const pw.LinearGradient(
        colors: [_primary, _primaryDeep],
        begin: pw.Alignment.topLeft,
        end: pw.Alignment.bottomRight,
      ),
    ),
    child: pw.Stack(
      children: [
        // Soft decorative rings, echoing the app splash.
        pw.Positioned(
          right: 150,
          top: -30,
          child: pw.Container(
            width: 110,
            height: 110,
            decoration: pw.BoxDecoration(
              shape: pw.BoxShape.circle,
              border: pw.Border.all(color: _tint(PdfColors.white, 0.25) , width: 0.6),
            ),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (_logo != null) ...[
                pw.Container(
                  padding: const pw.EdgeInsets.all(2),
                  decoration: pw.BoxDecoration(color: PdfColors.white, borderRadius: pw.BorderRadius.circular(11)),
                  child: pw.ClipRRect(horizontalRadius: 9, verticalRadius: 9, child: pw.Image(_logo!, width: 38, height: 38)),
                ),
                pw.SizedBox(width: 12),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(companyName.toUpperCase(),
                        style: const pw.TextStyle(color: PdfColor.fromInt(0xFFC7D2FE), fontSize: 7, letterSpacing: 1.4)),
                    pw.SizedBox(height: 2),
                    pw.Text(title, style: pw.TextStyle(color: PdfColors.white, fontSize: 17, fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(height: 2),
                    pw.Text(subtitle, style: const pw.TextStyle(color: PdfColor.fromInt(0xFFE0E7FF), fontSize: 8.5)),
                  ],
                ),
              ),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: pw.BoxDecoration(color: PdfColors.white, borderRadius: pw.BorderRadius.circular(8)),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('REPORT PERIOD', style: const pw.TextStyle(color: _muted, fontSize: 6.5, letterSpacing: 1)),
                    pw.SizedBox(height: 2),
                    pw.Text(period, style: pw.TextStyle(color: _primary, fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  static pw.Widget _footer(pw.Context ctx, DateTime at) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 10),
    padding: const pw.EdgeInsets.only(top: 6),
    decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _line))),
    child: pw.Row(
      children: [
        if (_logo != null) ...[
          pw.ClipRRect(horizontalRadius: 2.5, verticalRadius: 2.5, child: pw.Image(_logo!, width: 11, height: 11)),
          pw.SizedBox(width: 5),
        ],
        pw.Text(companyName, style: pw.TextStyle(fontSize: 7.5, color: _ink, fontWeight: pw.FontWeight.bold)),
        pw.Text('  |  Generated ${DateFormat('dd MMM yyyy, hh:mm a').format(at)}',
            style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
        pw.Spacer(),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: pw.BoxDecoration(color: _primarySoft, borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}',
              style: pw.TextStyle(fontSize: 7.5, color: _primary, fontWeight: pw.FontWeight.bold)),
        ),
      ],
    ),
  );

  static pw.Widget _section(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
    child: pw.Row(
      children: [
        pw.Container(
          width: 4,
          height: 12,
          decoration: pw.BoxDecoration(color: _primary, borderRadius: pw.BorderRadius.circular(2)),
        ),
        pw.SizedBox(width: 7),
        pw.Text(text.toUpperCase(), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, letterSpacing: 0.9, color: _ink)),
        pw.SizedBox(width: 8),
        pw.Expanded(child: pw.Container(height: 0.6, color: _line)),
      ],
    ),
  );

  static pw.Widget _kpis(List<(String, String, PdfColor)> items) => pw.Row(
    children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) pw.SizedBox(width: 6),
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(9, 8, 8, 8),
            decoration: pw.BoxDecoration(
              color: _tint(items[i].$3, 0.08),
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: _tint(items[i].$3, 0.22), width: 0.6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  children: [
                    pw.Container(
                      width: 6,
                      height: 6,
                      decoration: pw.BoxDecoration(color: items[i].$3, shape: pw.BoxShape.circle),
                    ),
                    pw.SizedBox(width: 4),
                    pw.Expanded(
                      child: pw.Text(items[i].$2.toUpperCase(),
                          maxLines: 1, style: const pw.TextStyle(fontSize: 6, color: _muted, letterSpacing: 0.5)),
                    ),
                  ],
                ),
                pw.SizedBox(height: 5),
                pw.Text(items[i].$1, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _ink)),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  /// Status as a small coloured pill (table cells).
  static pw.Widget _pill(String text, PdfColor c, {double fontSize = 7}) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: pw.BoxDecoration(color: _tint(c, 0.14), borderRadius: pw.BorderRadius.circular(6)),
    child: pw.Text(text, style: pw.TextStyle(fontSize: fontSize, color: c, fontWeight: pw.FontWeight.bold)),
  );

  /// Attendance % as text + thin bar.
  static pw.Widget _percentBar(double p, {double width = 46}) {
    final c = p >= 90 ? _status['on_time']!.$2 : (p >= 75 ? _status['late']!.$2 : _status['absent']!.$2);
    final f = (p / 100).clamp(0.0, 1.0);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text('${p.toStringAsFixed(0)}%', style: pw.TextStyle(fontSize: 7.5, color: c, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 1.5),
        pw.Container(
          width: width,
          height: 2.5,
          decoration: pw.BoxDecoration(color: _line, borderRadius: pw.BorderRadius.circular(1.25)),
          alignment: pw.Alignment.centerLeft,
          child: pw.Container(
            width: width * f,
            height: 2.5,
            decoration: pw.BoxDecoration(color: c, borderRadius: pw.BorderRadius.circular(1.25)),
          ),
        ),
      ],
    );
  }

  /// One coloured square per day: a month at a glance.
  static pw.Widget _dayStrip(List<ReportDay> days) {
    if (days.isEmpty) return pw.SizedBox();
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: 0.6), borderRadius: pw.BorderRadius.circular(8)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Wrap(
            spacing: 3,
            runSpacing: 3,
            children: [
              for (final d in days)
                pw.Container(
                  width: 15.5,
                  height: 19,
                  decoration: pw.BoxDecoration(
                    color: _tint(_status[d.status]?.$2 ?? _line, d.status == 'upcoming' || d.status == 'not_joined' ? 0.15 : 0.85),
                    borderRadius: pw.BorderRadius.circular(3),
                  ),
                  alignment: pw.Alignment.center,
                  child: pw.Text('${d.date.day}',
                      style: pw.TextStyle(fontSize: 6.5, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
                ),
            ],
          ),
          pw.SizedBox(height: 7),
          pw.Wrap(
            spacing: 10,
            runSpacing: 3,
            children: [
              for (final k in ['on_time', 'late', 'half_day', 'absent', 'leave', 'wfh', 'holiday', 'weekly_off'])
                pw.Row(
                  mainAxisSize: pw.MainAxisSize.min,
                  children: [
                    pw.Container(
                      width: 6,
                      height: 6,
                      decoration: pw.BoxDecoration(color: _tint(_status[k]!.$2, 0.85), borderRadius: pw.BorderRadius.circular(1.5)),
                    ),
                    pw.SizedBox(width: 3),
                    pw.Text(_status[k]!.$1, style: const pw.TextStyle(fontSize: 6.5, color: _muted)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _table({
    required List<String> headers,
    required List<List<String>> rows,
    Map<int, pw.TableColumnWidth>? widths,
    PdfColor? Function(int row, int col)? colorFor,
    pw.Widget? Function(int row, int col)? cellFor,
    double fontSize = 7.5,
    Set<int> leftAligned = const {0, 1},
  }) {
    return pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: 0.6), borderRadius: pw.BorderRadius.circular(8)),
      child: pw.ClipRRect(
        horizontalRadius: 8,
        verticalRadius: 8,
        child: pw.Table(
          columnWidths: widths,
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.5)),
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: _primarySoft),
              children: [
                for (var c = 0; c < headers.length; c++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                    child: pw.Text(
                      headers[c].toUpperCase(),
                      textAlign: leftAligned.contains(c) ? pw.TextAlign.left : pw.TextAlign.center,
                      style: pw.TextStyle(color: _primary, fontSize: fontSize - 1, fontWeight: pw.FontWeight.bold, letterSpacing: 0.4),
                    ),
                  ),
              ],
            ),
            for (var r = 0; r < rows.length; r++)
              pw.TableRow(
                decoration: pw.BoxDecoration(color: r.isOdd ? _zebra : PdfColors.white),
                children: [
                  for (var c = 0; c < rows[r].length; c++)
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4.5),
                      child: () {
                        final custom = cellFor?.call(r, c);
                        if (custom != null) {
                          return leftAligned.contains(c) ? pw.Align(alignment: pw.Alignment.centerLeft, child: custom) : pw.Center(child: custom);
                        }
                        final color = colorFor?.call(r, c);
                        return pw.Text(
                          rows[r][c],
                          textAlign: leftAligned.contains(c) ? pw.TextAlign.left : pw.TextAlign.center,
                          style: pw.TextStyle(
                            fontSize: fontSize,
                            color: color ?? (c == 1 ? _ink : null),
                            fontWeight: color != null || c == 1 ? pw.FontWeight.bold : null,
                          ),
                        );
                      }(),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static String _leaveText(ReportSummary s) {
    final m = s.leaveByType;
    if (m.isEmpty) return s.leave > 0 ? '${s.leave}' : '-';
    return m.entries.map((e) => '${e.key} ${Fmt.days(e.value)}').join(', ');
  }

  // ─────────────────────────────────────────────── company report

  static Future<Uint8List> company(RangeReport r, {bool includeEmployeePages = false}) async {
    final theme = await _theme();
    final now = DateTime.now();
    final doc = pw.Document(title: 'Attendance ${r.label}', author: companyName);
    final office = '${Fmt.hhmm(r.office['office_start'])} - ${Fmt.hhmm(r.office['office_end'])}, '
        'late after ${Fmt.hhmm(r.office['grace_until'])}';

    final rows = [...r.rows]..sort((a, b) => a.name.compareTo(b.name));
    final lateRows = <(ReportDay, EmployeeReportRow)>[
      for (final e in rows)
        for (final d in e.days)
          if (d.lateMinutes > 0) (d, e),
    ]..sort((a, b) => a.$1.date.compareTo(b.$1.date));

    doc.addPage(
      pw.MultiPage(
        theme: theme,
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        footer: (ctx) => _footer(ctx, now),
        build: (ctx) => [
          _header('Attendance Report', '${r.total('employees')} employees  |  Office $office', r.label),
          _kpis([
            ('${r.total('present')}', 'Present days', _status['on_time']!.$2),
            ('${r.total('on_time')}', 'On time', _status['on_time']!.$2),
            ('${r.total('late')}', 'Late arrivals', _status['late']!.$2),
            ('${r.total('half_day')}', 'Half days', _status['half_day']!.$2),
            ('${r.total('absent')}', 'Absent days', _status['absent']!.$2),
            (Fmt.days(r.totals['leave_days'] ?? 0), 'Leave days', _status['leave']!.$2),
            ('${r.holidays.length}', 'Holidays', _status['holiday']!.$2),
            (_hm(r.total('total_worked_minutes')), 'Total worked', _primary),
          ]),
          _section('Employee summary'),
          _table(
            headers: ['Code', 'Employee', 'Work days', 'Present', 'On time', 'Late', 'Half', 'Absent', 'Leave', 'Worked', 'Avg/day', 'Late time', 'Overtime', 'Avg in', '%'],
            widths: {0: const pw.FixedColumnWidth(40), 1: const pw.FlexColumnWidth(2.6), 8: const pw.FlexColumnWidth(1.6), 14: const pw.FixedColumnWidth(56)},
            rows: [
              for (final e in rows)
                [
                  e.code,
                  e.name,
                  '${e.summary.workingDays}',
                  '${e.summary.present}',
                  '${e.summary.onTime}',
                  '${e.summary.late}',
                  '${e.summary.halfDay}',
                  '${e.summary.absent}',
                  _leaveText(e.summary),
                  _hm(e.summary.totalWorked),
                  _hm(e.summary.avgWorked),
                  _hm(e.summary.totalLate),
                  _hm(e.summary.overtime),
                  _t(e.summary.avgPunchIn),
                  '${e.summary.attendancePercent.toStringAsFixed(0)}%',
                ],
            ],
            colorFor: (row, col) {
              final s = rows[row].summary;
              if (col == 5 && s.late > 0) return _status['late']!.$2;
              if (col == 7 && s.absent > 0) return _status['absent']!.$2;
              return null;
            },
            cellFor: (row, col) => col == 14 ? _percentBar(rows[row].summary.attendancePercent) : null,
          ),
          if (lateRows.isNotEmpty) ...[
            _section('Late arrivals (${lateRows.length})'),
            _table(
              headers: ['Date', 'Employee', 'Code', 'Punch in', 'Late by'],
              widths: {0: const pw.FixedColumnWidth(90), 1: const pw.FlexColumnWidth(3)},
              rows: [
                for (final (d, e) in lateRows)
                  [DateFormat('dd MMM yyyy, EEE').format(d.date), e.name, e.code, _t(d.punchIn), _hm(d.lateMinutes)],
              ],
              cellFor: (row, col) => col == 4 ? _pill(_hm(lateRows[row].$1.lateMinutes), _status['late']!.$2) : null,
            ),
          ],
          if (rows.any((e) => e.summary.leaveDays > 0)) ...[
            _section('Leaves taken'),
            _table(
              headers: ['Code', 'Employee', 'Leave days', 'By type'],
              widths: {0: const pw.FixedColumnWidth(40), 1: const pw.FlexColumnWidth(3)},
              rows: [
                for (final e in rows.where((e) => e.summary.leaveDays > 0))
                  [e.code, e.name, Fmt.days(e.summary.leaveDays), _leaveText(e.summary)],
              ],
            ),
          ],
          if (r.holidays.isNotEmpty) ...[
            _section('Holidays'),
            _table(
              headers: ['Date', 'Holiday'],
              widths: {0: const pw.FixedColumnWidth(120)},
              rows: [
                for (final h in r.holidays)
                  [DateFormat('dd MMM yyyy, EEE').format(DateTime.parse(h['date'])), '${h['name']}'],
              ],
            ),
          ],
        ],
      ),
    );

    if (includeEmployeePages) {
      for (final e in rows) {
        _addEmployeePages(
          doc,
          theme: theme,
          now: now,
          label: r.label,
          office: office,
          name: e.name,
          subtitle: [e.code, if (e.designation.isNotEmpty) e.designation, if (e.department.isNotEmpty) e.department].join('  |  '),
          summary: e.summary,
          days: e.days,
        );
      }
    }
    return doc.save();
  }

  // ─────────────────────────────────────────────── employee report

  static Future<Uint8List> employee(EmployeeRangeReport r) async {
    final theme = await _theme();
    final doc = pw.Document(title: '${r.employee.name} ${r.label}', author: companyName);
    final e = r.employee;
    _addEmployeePages(
      doc,
      theme: theme,
      now: DateTime.now(),
      label: r.label,
      office: '${Fmt.hhmm(r.office['office_start'])} - ${Fmt.hhmm(r.office['office_end'])}, late after ${Fmt.hhmm(r.office['grace_until'])}',
      name: e.name,
      subtitle: [e.empCode, if (e.designation.isNotEmpty) e.designation, if (e.department.isNotEmpty) e.department].join('  |  '),
      summary: r.summary,
      days: r.days,
    );
    return doc.save();
  }

  static void _addEmployeePages(
    pw.Document doc, {
    required pw.ThemeData theme,
    required DateTime now,
    required String label,
    required String office,
    required String name,
    required String subtitle,
    required ReportSummary? summary,
    required List<ReportDay> days,
  }) {
    final today = DateTime.now();
    final shown = days
        .where((d) => d.status != 'upcoming' && d.status != 'not_joined' && !d.date.isAfter(today))
        .toList();
    doc.addPage(
      pw.MultiPage(
        theme: theme,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        footer: (ctx) => _footer(ctx, now),
        build: (ctx) => [
          _header(name, subtitle, label),
          if (summary != null) ...[
            _kpis([
              ('${summary.present}/${summary.workingDays}', 'Present / work days', _status['on_time']!.$2),
              ('${summary.onTime}', 'On time', _status['on_time']!.$2),
              ('${summary.late}', 'Late', _status['late']!.$2),
              ('${summary.absent}', 'Absent', _status['absent']!.$2),
              (Fmt.days(summary.leaveDays), 'Leave days', _status['leave']!.$2),
              ('${summary.attendancePercent.toStringAsFixed(0)}%', 'Attendance', _primary),
            ]),
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: pw.BoxDecoration(color: _zebra, borderRadius: pw.BorderRadius.circular(7)),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  for (final (k, v) in [
                    ('Total worked', _hm(summary.totalWorked)),
                    ('Avg per day', _hm(summary.avgWorked)),
                    ('Avg punch in', _t(summary.avgPunchIn)),
                    ('Total late', _hm(summary.totalLate)),
                    ('Overtime', _hm(summary.overtime)),
                    ('Half days', '${summary.halfDay}'),
                    ('Holidays', '${summary.holiday}'),
                  ])
                    pw.Column(
                      children: [
                        pw.Text(v, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Text(k, style: const pw.TextStyle(fontSize: 7, color: _muted)),
                      ],
                    ),
                ],
              ),
            ),
            if (summary.leaveByType.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text('Leave by type: ${_leaveText(summary)}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
            ],
          ],
          if (days.length <= 62) ...[
            _section('At a glance'),
            _dayStrip(days),
          ],
          _section('Day by day  |  Office $office'),
          _table(
            headers: ['Date', 'Day', 'Status', 'In', 'Out', 'Worked', 'Late', 'OT', 'Note'],
            widths: {
              0: const pw.FixedColumnWidth(58),
              1: const pw.FixedColumnWidth(30),
              2: const pw.FixedColumnWidth(58),
              8: const pw.FlexColumnWidth(2.4),
            },
            leftAligned: const {0, 1, 2, 8},
            rows: [
              for (final d in shown)
                [
                  DateFormat('dd MMM yy').format(d.date),
                  d.weekday,
                  _status[d.status]?.$1 ?? d.status,
                  _t(d.punchIn),
                  _t(d.punchOut),
                  d.workedMinutes > 0 ? _hm(d.workedMinutes) : '-',
                  d.lateMinutes > 0 ? _hm(d.lateMinutes) : '-',
                  d.overtimeMinutes > 0 ? _hm(d.overtimeMinutes) : '-',
                  [if (d.holidayName != null) d.holidayName!, if (d.note.isNotEmpty) d.note].join(' - '),
                ],
            ],
            colorFor: (row, col) => col == 6 && shown[row].lateMinutes > 0 ? _status['late']!.$2 : null,
            cellFor: (row, col) {
              if (col != 2) return null;
              final st = _status[shown[row].status];
              return st == null ? null : _pill(st.$1, st.$2, fontSize: 6.8);
            },
          ),
          pw.SizedBox(height: 30),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              for (final s in ['Employee signature', 'Authorised signatory'])
                pw.Column(
                  children: [
                    pw.SizedBox(height: 26),
                    pw.Container(width: 150, height: 0.7, color: _muted),
                    pw.SizedBox(height: 4),
                    pw.Text(s, style: const pw.TextStyle(fontSize: 8, color: _muted)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
