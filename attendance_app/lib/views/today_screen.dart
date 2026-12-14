import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../models/models.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import 'employee_detail_screen.dart';
import 'employee_form_screen.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<DashboardProvider>().load());
  }

  Future<void> _pickDate(DashboardProvider p) async {
    final d = await showDatePicker(
      context: context,
      initialDate: p.date,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (d != null) p.load(day: d);
  }

  Future<void> _open(Employee e) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => EmployeeDetailScreen(employee: e)),
    );
    if (mounted) context.read<DashboardProvider>().load();
  }

  Future<void> _addEmployee() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const EmployeeFormScreen()),
    );
    if (saved == true && mounted) context.read<DashboardProvider>().load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DashboardProvider>();
    final data = p.data;
    final items = p.visible;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-emp',
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: _addEmployee,
        icon: const Icon(Iconsax.user_add, size: 20),
        label: Text('Employee', style: AppTextStyles.body.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => p.load(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _Header(provider: p, onPickDate: () => _pickDate(p))),
            if (data != null && (data.holiday != null || data.isWeeklyOff))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
                  child: _Banner(
                    icon: data.holiday != null ? Iconsax.gift : Iconsax.coffee,
                    color: data.holiday != null ? AppColors.holiday : AppColors.textSecondary,
                    text: data.holiday != null
                        ? 'Holiday: ${data.holiday}. Anyone punched in today is counted as extra work.'
                        : 'Weekly off today.',
                  ),
                ),
              ),
            if (data != null) SliverToBoxAdapter(child: _Filters(provider: p)),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
                child: TextField(
                  onChanged: p.setQuery,
                  decoration: const InputDecoration(
                    hintText: 'Search by name, code or department',
                    prefixIcon: Icon(Iconsax.search_normal_1, size: 20),
                  ),
                ),
              ),
            ),
            if (p.loading && data == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (p.error != null && data == null)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Iconsax.wifi_square,
                  title: 'Could not load',
                  message: p.error,
                  action: OutlinedButton(onPressed: () => p.load(), child: const Text('Retry')),
                ),
              )
            else if (items.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Iconsax.people,
                  title: (data?.items.isEmpty ?? true) ? 'No employees yet' : 'Nobody here',
                  message: (data?.items.isEmpty ?? true)
                      ? 'Add your team to start marking attendance.'
                      : 'No employee matches this filter.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, 96),
                sliver: SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => AppSpacing.sm.vGap,
                  itemBuilder: (_, i) => _EmployeeTile(
                    item: items[i],
                    isToday: data!.isToday,
                    onTap: () => _open(items[i].employee),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.provider, required this.onPickDate});
  final DashboardProvider provider;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    final data = provider.data;
    final stats = data?.stats ?? const {};
    final total = stats['total'] ?? 0;
    final present = stats['present'] ?? 0;
    final admin = context.watch<AuthProvider>().adminName;
    final isToday = DateUtils.isSameDay(provider.date, DateTime.now());

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.primaryDark],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        MediaQuery.of(context).padding.top + AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${Fmt.greeting()}${admin.isEmpty ? '' : ', $admin'}',
                      style: AppTextStyles.caption.copyWith(color: Colors.white70),
                    ),
                    Text('Attendance', style: AppTextStyles.heading.copyWith(color: Colors.white)),
                  ],
                ),
              ),
              const _LiveClock(),
            ],
          ),
          AppSpacing.md.vGap,
          Row(
            children: [
              _HeaderChip(
                icon: Iconsax.calendar_1,
                label: isToday ? 'Today · ${Fmt.shortDay(provider.date)}' : Fmt.day(provider.date),
                onTap: onPickDate,
                trailing: Iconsax.arrow_down_1,
              ),
              AppSpacing.sm.hGap,
              if (data != null)
                Flexible(
                  child: _HeaderChip(
                    icon: Iconsax.clock,
                    label:
                        '${Fmt.hhmm(data.office.short(data.office.officeStart))} – ${Fmt.hhmm(data.office.short(data.office.officeEnd))}',
                  ),
                ),
            ],
          ),
          AppSpacing.lg.vGap,
          Row(
            children: [
              SizedBox(
                width: 72,
                height: 72,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: total == 0 ? 0 : present / total,
                      strokeWidth: 7,
                      strokeCap: StrokeCap.round,
                      backgroundColor: Colors.white.withValues(alpha: 0.18),
                      color: Colors.white,
                    ),
                    Center(
                      child: Text(
                        total == 0 ? '0%' : '${(present * 100 / total).round()}%',
                        style: AppTextStyles.title.copyWith(color: Colors.white, fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.md.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$present of $total present',
                      style: AppTextStyles.title.copyWith(color: Colors.white),
                    ),
                    if (data != null)
                      Text(
                        'Late after ${Fmt.hhmm(data.office.short(data.office.graceUntil))} · '
                        '${stats['late'] ?? 0} late · ${stats['not_marked'] ?? 0} not marked',
                        style: AppTextStyles.caption.copyWith(color: Colors.white70),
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
}

class _HeaderChip extends StatelessWidget {
  const _HeaderChip({required this.icon, required this.label, this.onTap, this.trailing});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: Colors.white),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w500),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 4),
              Icon(trailing, size: 12, color: Colors.white),
            ],
          ],
        ),
      ),
    );
  }
}

class _LiveClock extends StatefulWidget {
  const _LiveClock();

  @override
  State<_LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<_LiveClock> {
  late final Timer _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        children: [
          Text(
            Fmt.time(now),
            style: AppTextStyles.body.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          Text(
            '${now.second.toString().padLeft(2, '0')}s',
            style: AppTextStyles.caption.copyWith(color: Colors.white70, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          AppSpacing.sm.hGap,
          Expanded(child: Text(text, style: AppTextStyles.caption.copyWith(color: color))),
        ],
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({required this.provider});
  final DashboardProvider provider;

  @override
  Widget build(BuildContext context) {
    final s = provider.data!.stats;
    Widget tile(EmployeeFilter f, String value, String label, Color color, IconData icon) => Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: StatTile(
        value: value,
        label: label,
        color: color,
        icon: icon,
        selected: provider.filter == f,
        onTap: () => provider.setFilter(provider.filter == f ? EmployeeFilter.all : f),
      ),
    );
    return SizedBox(
      height: 76,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
        children: [
          tile(EmployeeFilter.all, '${s['total'] ?? 0}', 'All', AppColors.primary, Iconsax.people),
          tile(EmployeeFilter.inOffice, '${s['in_office'] ?? 0}', 'In office', AppColors.success, Iconsax.building),
          tile(EmployeeFilter.late, '${s['late'] ?? 0}', 'Late', AppColors.late, Iconsax.timer_1),
          tile(EmployeeFilter.notMarked, '${s['not_marked'] ?? 0}', 'Not marked', AppColors.textSecondary,
              Iconsax.minus_cirlce),
          tile(EmployeeFilter.punchedOut, '${s['punched_out'] ?? 0}', 'Punched out', AppColors.primaryDark,
              Iconsax.logout),
          tile(EmployeeFilter.away, '${(s['leave'] ?? 0) + (s['absent'] ?? 0)}', 'Leave / Absent', AppColors.error,
              Iconsax.airplane),
        ],
      ),
    );
  }
}

class _EmployeeTile extends StatelessWidget {
  const _EmployeeTile({required this.item, required this.isToday, required this.onTap});
  final DashboardItem item;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = item.employee;
    final a = item.attendance;
    final String statusKey;
    String? subtitle;
    if (a == null) {
      statusKey = 'not_marked';
      subtitle = isToday ? 'Tap to punch in' : 'No record';
    } else if (a.isPresent && a.isInOffice && isToday) {
      statusKey = a.isLate ? 'late' : 'in_office';
      subtitle = 'In ${Fmt.time(a.punchIn)}${a.isLate ? ' · late ${Fmt.minutes(a.lateMinutes)}' : ''}';
    } else if (a.isPresent) {
      statusKey = a.status;
      subtitle = '${Fmt.time(a.punchIn)} – ${Fmt.time(a.punchOut)} · ${Fmt.minutes(a.workedMinutes)}';
    } else {
      statusKey = a.status;
      subtitle = a.note.isEmpty ? null : a.note;
    }
    final color = StatusStyle.of(statusKey).color;

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          EmployeeAvatar(e, ring: a == null ? null : color),
          12.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  [e.empCode, if (e.designation.isNotEmpty) e.designation].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption,
                ),
                if (subtitle != null) ...[
                  2.vGap,
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(fontSize: 11, color: AppColors.textPrimary),
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.sm.hGap,
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              StatusPill(statusKey, labelOverride: statusKey == 'late' && a!.isInOffice && isToday ? 'Late · In' : null),
              AppSpacing.sm.vGap,
              const Icon(Iconsax.arrow_right_3, size: 16, color: AppColors.textSecondary),
            ],
          ),
        ],
      ),
    );
  }
}
