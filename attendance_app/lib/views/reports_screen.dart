import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import 'employee_detail_screen.dart';

enum _Sort { name, late, absent, hours, percent }

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _api = ApiService.instance;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  MonthReport? _report;
  bool _loading = true;
  bool _exporting = false;
  String? _error;
  _Sort _sort = _Sort.name;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _report = await _api.monthReport(_month);
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final file = await _api.downloadMonthExcel(_month);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'Attendance report ${Fmt.month(_month)}',
          text: 'Attendance report - ${Fmt.month(_month)}',
        ),
      );
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    } catch (e) {
      if (mounted) context.showSnack('Could not export: $e', isError: true);
    }
    if (mounted) setState(() => _exporting = false);
  }

  List<EmployeeReportRow> get _rows {
    final rows = [...?_report?.rows];
    switch (_sort) {
      case _Sort.name:
        rows.sort((a, b) => a.name.compareTo(b.name));
      case _Sort.late:
        rows.sort((a, b) => b.summary.late.compareTo(a.summary.late));
      case _Sort.absent:
        rows.sort((a, b) => b.summary.absent.compareTo(a.summary.absent));
      case _Sort.hours:
        rows.sort((a, b) => b.summary.totalWorked.compareTo(a.summary.totalWorked));
      case _Sort.percent:
        rows.sort((a, b) => b.summary.attendancePercent.compareTo(a.summary.attendancePercent));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports'),
        actions: [
          IconButton(
            tooltip: 'Export Excel',
            onPressed: _exporting || _report == null ? null : _export,
            icon: _exporting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Iconsax.document_download),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            MonthSwitcher(
              month: _month,
              onChanged: (m) {
                setState(() => _month = m);
                _load();
              },
            ),
            AppSpacing.md.vGap,
            if (_loading && _report == null)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.xxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _report == null)
              EmptyState(
                icon: Iconsax.wifi_square,
                title: 'Could not load report',
                message: _error,
                action: OutlinedButton(onPressed: _load, child: const Text('Retry')),
              )
            else if (_report != null)
              AnimatedOpacity(
                opacity: _loading ? 0.5 : 1,
                duration: const Duration(milliseconds: 200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _totals(_report!),
                    AppSpacing.md.vGap,
                    _exportCard(),
                    AppSpacing.lg.vGap,
                    SectionTitle('Employees (${_report!.rows.length})'),
                    _sortChips(),
                    AppSpacing.sm.vGap,
                    if (_report!.rows.isEmpty)
                      const EmptyState(icon: Iconsax.people, title: 'No employees in this month'),
                    for (final r in _rows) ...[
                      _EmployeeReportCard(
                        row: r,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => EmployeeDetailScreen(
                              employee: Employee(
                                id: r.id,
                                empCode: r.code,
                                name: r.name,
                                designation: r.designation,
                              ),
                              initialMonth: _month,
                            ),
                          ),
                        ),
                      ),
                      AppSpacing.sm.vGap,
                    ],
                  ],
                ),
              ),
            AppSpacing.xl.vGap,
          ],
        ),
      ),
    );
  }

  Widget _totals(MonthReport r) {
    final t = r.totals;
    final tiles = [
      ('${t['present'] ?? 0}', 'Present days', AppColors.success, Iconsax.tick_circle),
      ('${t['on_time'] ?? 0}', 'On time', AppColors.onTime, Iconsax.like_1),
      ('${t['late'] ?? 0}', 'Late', AppColors.late, Iconsax.timer_1),
      ('${t['absent'] ?? 0}', 'Absent', AppColors.absent, Iconsax.close_circle),
      ('${t['leave'] ?? 0}', 'Leave', AppColors.leave, Iconsax.airplane),
      ('${r.holidays.length}', 'Holidays', AppColors.holiday, Iconsax.gift),
    ];
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Company overview', style: AppTextStyles.caption.copyWith(color: Colors.white70)),
          Text(
            '${Fmt.minutes(t['total_worked_minutes'] ?? 0)} worked',
            style: AppTextStyles.heading.copyWith(color: Colors.white),
          ),
          Text(
            '${t['employees'] ?? 0} employees · ${Fmt.minutes(t['total_late_minutes'] ?? 0)} late · '
            '${Fmt.minutes(t['total_overtime_minutes'] ?? 0)} overtime',
            style: AppTextStyles.caption.copyWith(color: Colors.white70),
          ),
          AppSpacing.md.vGap,
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.6,
            children: [
              for (final (v, l, _, icon) in tiles)
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 14, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(v, style: AppTextStyles.title.copyWith(color: Colors.white, height: 1.1)),
                        ],
                      ),
                      Text(l, style: AppTextStyles.caption.copyWith(color: Colors.white70, fontSize: 10.5)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _exportCard() {
    return AppCard(
      onTap: _exporting ? null : _export,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: const Icon(Iconsax.document_text, color: AppColors.success),
          ),
          12.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Download Excel report', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                Text(
                  'Summary · Daily register · Late arrivals · Holidays',
                  style: AppTextStyles.caption.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
          _exporting
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Iconsax.export_1, size: 20, color: AppColors.primary),
        ],
      ),
    );
  }

  Widget _sortChips() {
    const labels = {
      _Sort.name: 'Name',
      _Sort.late: 'Most late',
      _Sort.absent: 'Most absent',
      _Sort.hours: 'Most hours',
      _Sort.percent: 'Attendance %',
    };
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final e in labels.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(e.value),
                selected: _sort == e.key,
                showCheckmark: false,
                labelStyle: AppTextStyles.caption.copyWith(
                  color: _sort == e.key ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
                selectedColor: AppColors.primary,
                backgroundColor: AppColors.surface,
                side: BorderSide(color: _sort == e.key ? AppColors.primary : AppColors.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                onSelected: (_) => setState(() => _sort = e.key),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmployeeReportCard extends StatelessWidget {
  const _EmployeeReportCard({required this.row, required this.onTap});
  final EmployeeReportRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = row.summary;
    final pct = s.attendancePercent;
    final pctColor = pct >= 90 ? AppColors.success : (pct >= 75 ? AppColors.warning : AppColors.error);
    Widget stat(String v, String l, Color c) => Expanded(
      child: Column(
        children: [
          Text(v, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700, color: c)),
          Text(l, style: AppTextStyles.caption.copyWith(fontSize: 10)),
        ],
      ),
    );
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              EmployeeAvatar(
                Employee(id: row.id, empCode: row.code, name: row.name),
                size: 40,
              ),
              12.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                    Text(
                      '${row.code} · ${Fmt.minutes(s.totalWorked)} worked · avg in ${Fmt.hhmm(s.avgPunchIn)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: pctColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  '${pct.toStringAsFixed(0)}%',
                  style: AppTextStyles.caption.copyWith(color: pctColor, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          AppSpacing.sm.vGap,
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (pct / 100).clamp(0, 1),
              minHeight: 5,
              backgroundColor: AppColors.background,
              color: pctColor,
            ),
          ),
          AppSpacing.sm.vGap,
          Row(
            children: [
              stat('${s.onTime}', 'On time', AppColors.onTime),
              stat('${s.late}', 'Late', AppColors.late),
              stat('${s.halfDay}', 'Half', AppColors.halfDay),
              stat('${s.absent}', 'Absent', AppColors.absent),
              stat('${s.leave}', 'Leave', AppColors.leave),
              stat(Fmt.minutes(s.overtime), 'OT', AppColors.primary),
            ],
          ),
        ],
      ),
    );
  }
}
