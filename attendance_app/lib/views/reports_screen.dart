import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../core/formatters.dart';
import '../core/periods.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/pdf_report_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/common.dart';
import '../widgets/home_app_bar.dart';
import '../widgets/period_picker.dart';
import 'employee_detail_screen.dart';
import 'pdf_preview_screen.dart';
import '../widgets/refresh_indicator_wrapper.dart';
import '../widgets/app_action_sheet.dart';

enum _Sort { name, late, absent, leave, hours, percent }

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _api = ApiService.instance;
  Period _period = Period.thisMonth;
  DateTimeRange _range = Period.thisMonth.range!;
  RangeReport? _report;
  bool _loading = true;
  bool _exportingExcel = false;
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
      _report = await _api.report(_range);
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pdf() async {
    final detailed = await showAppActionSheet<bool>(
      context,
      title: 'PDF report',
      message: Fmt.range(_range),
      options: const [
        SheetOption(
          label: 'Summary only',
          value: false,
          subtitle: 'Totals, late arrivals, leaves and holidays',
          icon: Iconsax.document_text_copy,
        ),
        SheetOption(
          label: 'Summary + employee pages',
          value: true,
          subtitle: 'Adds a day-by-day page for every employee',
          icon: Iconsax.document_copy_copy,
          color: AppColors.leave,
        ),
      ],
    );
    if (detailed == null || !mounted) return;
    final range = _range;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          title: 'Attendance report',
          fileName: PdfReportService.fileName(
            detailed ? 'Attendance_Detailed' : 'Attendance_Summary',
            Fmt.range(range),
          ),
          build: () async => PdfReportService.company(
            await _api.report(range, days: true),
            includeEmployeePages: detailed,
          ),
        ),
      ),
    );
  }

  Future<void> _excel() async {
    setState(() => _exportingExcel = true);
    final box = context.findRenderObject() as RenderBox?;
    try {
      final file = await _api.downloadExcel(_range);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: 'Attendance ${Fmt.range(_range)}',
          sharePositionOrigin: box == null
              ? null
              : Rect.fromLTWH(0, 0, box.size.width, 100),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    } catch (e) {
      if (mounted) context.showSnack('Could not export: $e', isError: true);
    }
    if (mounted) setState(() => _exportingExcel = false);
  }

  List<EmployeeReportRow> get _rows {
    final rows = [...?_report?.rows];
    int Function(EmployeeReportRow, EmployeeReportRow) by(
      num Function(ReportSummary) f,
    ) =>
        (a, b) => f(b.summary).compareTo(f(a.summary));
    switch (_sort) {
      case _Sort.name:
        rows.sort((a, b) => a.name.compareTo(b.name));
      case _Sort.late:
        rows.sort(by((s) => s.late));
      case _Sort.absent:
        rows.sort(by((s) => s.absent));
      case _Sort.leave:
        rows.sort(by((s) => s.leaveDays));
      case _Sort.hours:
        rows.sort(by((s) => s.totalWorked));
      case _Sort.percent:
        rows.sort(by((s) => s.attendancePercent));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return RefreshIndicatorWrapper(
      onRefresh: _load,
      extraOffset: HomeAppBar.barHeight,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          HomeAppBar(scrolledSubtitle: 'Reports  |  ${Fmt.range(_range)}'),
          SliverList.list(
            children: [
              const PageHeader(
                safeTop: false,
                subtitle: 'Any period',
                title: 'Reports',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PeriodPicker(
                      period: _period,
                      range: _range,
                      periods: const [
                        Period.thisMonth,
                        Period.lastMonth,
                        Period.today,
                        Period.thisWeek,
                        Period.last3Months,
                        Period.thisYear,
                        Period.custom,
                      ],
                      onChanged: (p, range) {
                        setState(() {
                          _period = p;
                          _range = range;
                        });
                        _load();
                      },
                    ),
                    AppSpacing.md.vGap,
                    if (_loading && r == null)
                      const LoadingBlock()
                    else if (_error != null && r == null)
                      EmptyState(
                        icon: Iconsax.wifi_square_copy,
                        title: 'Could not load report',
                        message: _error,
                        action: OutlinedButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      )
                    else if (r != null)
                      AnimatedOpacity(
                        opacity: _loading ? 0.45 : 1,
                        duration: const Duration(milliseconds: 180),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _overview(r),
                            12.vGap,
                            Row(
                              children: [
                                Expanded(
                                  child: _exportTile(
                                    Iconsax.document_text_copy,
                                    'PDF',
                                    'Preview & share',
                                    AppColors.error,
                                    _pdf,
                                    false,
                                  ),
                                ),
                                8.hGap,
                                Expanded(
                                  child: _exportTile(
                                    Iconsax.document_download_copy,
                                    'Excel',
                                    '4 sheets',
                                    AppColors.success,
                                    _excel,
                                    _exportingExcel,
                                  ),
                                ),
                              ],
                            ),
                            SectionLabel('Employees  |  ${r.rows.length}'),
                            _sortChips(),
                            10.vGap,
                            if (r.rows.isEmpty)
                              const EmptyState(
                                icon: Iconsax.people_copy,
                                title: 'No employees in this period',
                              )
                            else
                              GroupedList(
                                indent: 0,
                                children: [
                                  for (final row in _rows)
                                    _EmployeeReportRow(
                                      row: row,
                                      onTap: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => EmployeeDetailScreen(
                                            employee: Employee(
                                              id: row.id,
                                              empCode: row.code,
                                              name: row.name,
                                              designation: row.designation,
                                            ),
                                            initialTab: DetailTab.history,
                                            initialPeriod: _period,
                                            initialRange: _range,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    SizedBox(height: AppBottomNav.contentInset(context)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _overview(RangeReport r) {
    final tiles = [
      ('${r.total('on_time')}', 'On time', AppColors.onTime),
      ('${r.total('late')}', 'Late', AppColors.late),
      ('${r.total('half_day')}', 'Half day', AppColors.halfDay),
      ('${r.total('absent')}', 'Absent', AppColors.absent),
      (Fmt.days(r.totals['leave_days'] ?? 0), 'Leave days', AppColors.leave),
      ('${r.holidays.length}', 'Holidays', AppColors.holiday),
    ];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TOTAL WORKED',
            style: AppTextStyles.overline.copyWith(color: AppColors.inkMuted),
          ),
          Text(
            Fmt.minutes(r.total('total_worked_minutes')),
            style: AppTextStyles.largeTitle.copyWith(
              color: Colors.white,
              fontSize: 34,
            ),
          ),
          Text(
            '${r.total('employees')} employees  |  ${r.total('present')} present days  |  ${Fmt.minutes(r.total('total_late_minutes'))} late  |  ${Fmt.minutes(r.total('total_overtime_minutes'))} OT',
            style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
          ),
          16.vGap,
          GridView.count(
            padding: EdgeInsets.zero,
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.7,
            children: [
              for (final (v, l, c) in tiles)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.inkRaised,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        width: 14,
                        height: 3,
                        decoration: BoxDecoration(
                          color: c,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Text(
                        v,
                        style: AppTextStyles.title.copyWith(
                          color: Colors.white,
                          height: 1,
                        ),
                      ),
                      Text(
                        l,
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.inkMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _exportTile(
    IconData icon,
    String title,
    String sub,
    Color color,
    VoidCallback onTap,
    bool busy,
  ) => AppCard(
    onTap: busy ? null : onTap,
    padding: const EdgeInsets.all(12),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: busy
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: color,
                  ),
                )
              : Icon(icon, color: color, size: 19),
        ),
        10.hGap,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(sub, style: AppTextStyles.caption.copyWith(fontSize: 11)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _sortChips() {
    const labels = {
      _Sort.name: 'A-Z',
      _Sort.late: 'Most late',
      _Sort.absent: 'Most absent',
      _Sort.leave: 'Most leave',
      _Sort.hours: 'Most hours',
      _Sort.percent: 'Best %',
    };
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final e in labels.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => setState(() => _sort = e.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _sort == e.key
                        ? AppColors.primary
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(
                      color: _sort == e.key
                          ? AppColors.primary
                          : AppColors.border,
                    ),
                  ),
                  child: Text(
                    e.value,
                    style: AppTextStyles.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: _sort == e.key
                          ? Colors.white
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmployeeReportRow extends StatelessWidget {
  const _EmployeeReportRow({required this.row, required this.onTap});
  final EmployeeReportRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = row.summary;
    final pct = s.attendancePercent;
    final pctColor = pct >= 90
        ? AppColors.success
        : (pct >= 75 ? AppColors.warning : AppColors.error);
    Widget stat(String v, String l, Color c) => Expanded(
      child: Column(
        children: [
          Text(
            v,
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.w800,
              color: c,
              fontSize: 13,
            ),
          ),
          Text(l, style: AppTextStyles.caption.copyWith(fontSize: 9.5)),
        ],
      ),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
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
                      Text(
                        row.name,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${Fmt.minutes(s.totalWorked)} worked  |  avg in ${Fmt.hhmm(s.avgPunchIn)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 42,
                  height: 42,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: (pct / 100).clamp(0, 1),
                        strokeWidth: 4,
                        strokeCap: StrokeCap.round,
                        backgroundColor: AppColors.background,
                        color: pctColor,
                      ),
                      Center(
                        child: Text(
                          pct.toStringAsFixed(0),
                          style: AppTextStyles.caption.copyWith(
                            fontWeight: FontWeight.w800,
                            color: pctColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            12.vGap,
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                children: [
                  stat('${s.onTime}', 'On time', AppColors.onTime),
                  stat('${s.late}', 'Late', AppColors.late),
                  stat('${s.halfDay}', 'Half', AppColors.halfDay),
                  stat('${s.absent}', 'Absent', AppColors.absent),
                  stat(Fmt.days(s.leaveDays), 'Leave', AppColors.leave),
                  stat(Fmt.minutes(s.overtime), 'OT', AppColors.primary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
