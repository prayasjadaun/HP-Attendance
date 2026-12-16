import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../models/models.dart';
import '../providers/dashboard_provider.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/common.dart';
import '../widgets/home_app_bar.dart';
import '../widgets/leave_widgets.dart';
import 'apply_leave_screen.dart';
import '../widgets/refresh_indicator_wrapper.dart';
import '../widgets/app_action_sheet.dart';

/// today: running today (incl. multi-day leaves that started earlier).
enum _View { today, upcoming, past, cancelled }

class LeavesScreen extends StatefulWidget {
  const LeavesScreen({super.key});

  @override
  State<LeavesScreen> createState() => _LeavesScreenState();
}

class _LeavesScreenState extends State<LeavesScreen> {
  final _api = ApiService.instance;
  int _year = DateTime.now().year;
  List<Leave> _all = [];
  bool _loading = true;
  String? _error;
  _View? _view; // null until first load: today if anyone is on leave
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _all = await _api.leaves(year: _year);
      _error = null;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    final wfh = await showAppActionSheet<bool>(
      context,
      title: 'What do you want to add?',
      options: const [
        SheetOption(
          label: 'Leave',
          subtitle: 'CL, SL, EL... taken from the balance',
          value: false,
          icon: Iconsax.airplane_copy,
          color: AppColors.leave,
        ),
        SheetOption(
          label: 'Work from home',
          subtitle: 'Counted as present, no punching',
          value: true,
          icon: Iconsax.home_wifi_copy,
          color: AppColors.wfh,
        ),
      ],
    );
    if (wfh == null || !mounted) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ApplyLeaveScreen(wfh: wfh)),
    );
    if (saved == true && mounted) {
      _load();
      context.read<DashboardProvider>().load();
    }
  }

  Future<void> _open(Leave l) async {
    if (await showLeaveDetail(context, l)) {
      _load();
      if (mounted) context.read<DashboardProvider>().load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final active = _all.where((l) => !l.isCancelled).toList();
    final onLeaveToday = active
        .where((l) => !l.start.isAfter(today) && !l.end.isBefore(today))
        .toList();
    final upcoming = active.where((l) => l.start.isAfter(today)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final past = active.where((l) => l.end.isBefore(today)).toList();
    final cancelled = _all.where((l) => l.isCancelled).toList();
    // Work from home is not leave: keep it out of the leave-day totals.
    final leavesOnly = active.where((l) => !l.isWfh);
    final daysThisYear = leavesOnly.fold<double>(0, (s, l) => s + l.days);
    final thisMonth = leavesOnly
        .where(
          (l) => l.start.month == today.month && l.start.year == today.year,
        )
        .fold<double>(0, (s, l) => s + l.days);

    final view = _view ?? (onLeaveToday.isNotEmpty ? _View.today : _View.upcoming);
    var list = switch (view) {
      _View.today => onLeaveToday,
      _View.upcoming => upcoming,
      _View.past => past,
      _View.cancelled => cancelled,
    };
    final q = _q.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where(
            (l) =>
                l.employeeName.toLowerCase().contains(q) ||
                l.typeCode.toLowerCase().contains(q),
          )
          .toList();
    }

    // group by month
    final groups = <String, List<Leave>>{};
    for (final l in list) {
      groups
          .putIfAbsent(DateFormat('MMMM yyyy').format(l.start), () => [])
          .add(l);
    }

    return RefreshIndicatorWrapper(
      onRefresh: _load,
      extraOffset: HomeAppBar.barHeight,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          HomeAppBar(
            scrolledSubtitle: 'Leaves  |  $_year',
            actions: [
              CircleAction(
                icon: Iconsax.calendar_1_copy,
                badge: '$_year',
                onTap: () async {
                  final now = DateTime.now().year;
                  final y = await showAppActionSheet<int>(
                    context,
                    title: 'Show leaves for',
                    options: [
                      for (final y in [now + 1, now, now - 1, now - 2])
                        SheetOption(
                          label: '$y',
                          value: y,
                          subtitle: y == now
                              ? 'This year'
                              : (y == now + 1 ? 'Next year' : null),
                          selected: y == _year,
                        ),
                    ],
                  );
                  if (y != null) {
                    setState(() => _year = y);
                    _load();
                  }
                },
              ),
              CircleAction(icon: Iconsax.add_copy, onTap: _add, dark: true),
            ],
          ),
          SliverList.list(
            children: [
              const PageHeader(
                safeTop: false,
                subtitle: 'Leave management',
                title: 'Leaves',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _hero(
                      onLeaveToday,
                      upcoming.length,
                      thisMonth,
                      daysThisYear,
                    ),
                    AppSpacing.md.vGap,
                    CupertinoSlidingSegmentedControl<_View>(
                      groupValue: view,
                      thumbColor: AppColors.surface,
                      backgroundColor: AppColors.border,
                      padding: const EdgeInsets.all(3),
                      children: {
                        for (final (v, label, n) in [
                          (_View.today, 'Today', onLeaveToday.length),
                          (_View.upcoming, 'Upcoming', upcoming.length),
                          (_View.past, 'Past', past.length),
                          (_View.cancelled, 'Cancelled', cancelled.length),
                        ])
                          v: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: Text(
                              '$label $n',
                              maxLines: 1,
                              style: AppTextStyles.body.copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      },
                      onValueChanged: (v) =>
                          setState(() => _view = v ?? view),
                    ),
                    12.vGap,
                    TextField(
                      onChanged: (v) => setState(() => _q = v),
                      decoration: const InputDecoration(
                        hintText: 'Search employee or type (CL, SL, WFH...)',
                        prefixIcon: Icon(
                          Iconsax.search_normal_1_copy,
                          size: 19,
                        ),
                        contentPadding: EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                    if (_loading && _all.isEmpty)
                      const LoadingBlock()
                    else if (_error != null && _all.isEmpty)
                      EmptyState(
                        icon: Iconsax.wifi_square_copy,
                        title: 'Could not load',
                        message: _error,
                      )
                    else if (list.isEmpty)
                      EmptyState(
                        icon: Iconsax.airplane_copy,
                        title: switch (view) {
                          _View.today => 'Nobody is on leave today',
                          _View.upcoming => 'No upcoming leaves',
                          _View.past => 'No past leaves in $_year',
                          _View.cancelled => 'Nothing cancelled',
                        },
                        message: switch (view) {
                          _View.today || _View.upcoming => 'Tap + to add a leave for someone.',
                          _View.past => 'Only leaves added in the app show here. Days marked absent are in the Calendar tab.',
                          _View.cancelled => null,
                        },
                      )
                    else
                      for (final g in groups.entries) ...[
                        SectionLabel(
                          g.key,
                          trailing: Text(
                            '${Fmt.days(g.value.fold<double>(0, (s, l) => s + l.days))} days',
                            style: AppTextStyles.caption,
                          ),
                        ),
                        GroupedList(
                          indent: 74,
                          children: [
                            for (final l in g.value)
                              LeaveRow(leave: l, onTap: () => _open(l)),
                          ],
                        ),
                      ],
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

  Widget _hero(List<Leave> today, int upcoming, double month, double year) {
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
            'AWAY / WFH TODAY',
            style: AppTextStyles.overline.copyWith(color: AppColors.inkMuted),
          ),
          8.vGap,
          if (today.isEmpty)
            Text(
              'Everyone is available',
              style: AppTextStyles.title.copyWith(color: Colors.white),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final l in today)
                  Container(
                    padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
                    decoration: BoxDecoration(
                      color: AppColors.inkRaised,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EmployeeAvatar(
                          Employee(
                            id: l.employeeId,
                            empCode: l.employeeCode,
                            name: l.employeeName,
                          ),
                          size: 24,
                        ),
                        6.hGap,
                        Text(
                          l.employeeName.split(' ').first,
                          style: AppTextStyles.caption.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        5.hGap,
                        Text(
                          l.isHalfDay ? '${l.typeCode} 1/2' : l.typeCode,
                          style: AppTextStyles.caption.copyWith(
                            color: leaveColor(l.typeCode),
                            fontWeight: FontWeight.w800,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          16.vGap,
          Row(
            children: [
              _stat('$upcoming', 'Upcoming'),
              _stat(Fmt.days(month), 'Leave days this month'),
              _stat(Fmt.days(year), 'Leave days in $_year'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String v, String l) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(v, style: AppTextStyles.heading.copyWith(color: Colors.white)),
        Text(
          l,
          style: AppTextStyles.caption.copyWith(
            color: AppColors.inkMuted,
            fontSize: 11,
          ),
        ),
      ],
    ),
  );
}
