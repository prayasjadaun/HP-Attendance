import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../providers/auth_provider.dart';
import '../providers/dashboard_provider.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/common.dart';
import '../widgets/home_app_bar.dart';
import 'company_screen.dart';
import 'employee_import_screen.dart';
import 'employees_screen.dart';
import 'essl_import_screen.dart';
import 'holidays_screen.dart';
import 'integrations_screen.dart';
import 'subscription_screen.dart';
import 'leave_types_screen.dart';
import 'server_sheet.dart';
import '../widgets/pickers.dart';
import '../widgets/refresh_indicator_wrapper.dart';
import '../widgets/app_action_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _api = ApiService.instance;
  OfficeSettings? _s;
  Subscription? _sub;
  String? _error;

  static const _days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadSubscription() async {
    try {
      final sub = await _api.subscription();
      if (mounted) setState(() => _sub = sub);
    } on ApiException {
      // Not important enough to show an error here.
    }
  }

  String? get _planValue {
    final s = _sub;
    if (s == null) return null;
    if (!s.isUsable) return 'Expired';
    if (s.isTrial) return s.daysLeft == null ? 'Trial' : 'Trial  ${s.daysLeft}d';
    return s.plan?.name ?? 'Active';
  }

  void _open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  Future<void> _openImport(Widget screen) async {
    final done = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => screen));
    if (done == true && mounted) context.read<DashboardProvider>().load();
  }

  Future<void> _load() async {
    _loadSubscription();
    try {
      final s = await _api.settings();
      if (mounted) {
        setState(() {
          _s = s;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save(Map<String, dynamic> body) async {
    try {
      final s = await _api.saveSettings(body);
      if (!mounted) return;
      setState(() => _s = s);
      context.showSnack('Saved');
      context.read<DashboardProvider>().load();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
  }

  TimeOfDay _tod(String hms) {
    final p = hms.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  Future<void> _pickTime(String key, String current, String label) async {
    final t = await context.pickTime(
      title: label,
      initial: _tod(current),
      confirmLabel: 'Save',
    );
    if (t != null) _save({key: Fmt.tod24(t)});
  }

  Future<void> _pickHalfDay() async {
    final v = await showAppActionSheet<double>(
      context,
      title: 'Half day rule',
      message: 'Mark half day if worked less than',
      options: [
        for (final h in [3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0])
          SheetOption(
            label: '${Fmt.days(h)} hours',
            value: h,
            selected: _s?.halfDayHours == h,
          ),
      ],
    );
    if (v != null) _save({'half_day_hours': v.toString()});
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final s = _s;
    return RefreshIndicatorWrapper(
      onRefresh: _load,
      extraOffset: HomeAppBar.barHeight,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          const HomeAppBar(scrolledSubtitle: 'Settings'),
          SliverList.list(
            children: [
              const PageHeader(
                safeTop: false,
                subtitle: 'Admin',
                title: 'Settings',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.ink,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: const Icon(
                              Iconsax.shield_tick_copy,
                              color: Colors.white,
                            ),
                          ),
                          14.hGap,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  auth.adminName.isEmpty
                                      ? 'Admin'
                                      : auth.adminName,
                                  style: AppTextStyles.title.copyWith(
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  [
                                    roleLabel(auth.role),
                                    if (auth.companyName.isNotEmpty) auth.companyName,
                                  ].join('  |  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SectionLabel('Company'),
                    GroupedList(
                      children: [
                        GroupedTile(
                          icon: Iconsax.building_4_copy,
                          title: 'Company profile',
                          subtitle: auth.companyName.isEmpty ? 'Name, address, GSTIN' : auth.companyName,
                          onTap: () => _open(const CompanyScreen()),
                        ),
                        GroupedTile(
                          icon: Iconsax.crown_1_copy,
                          iconColor: _sub != null && !_sub!.isUsable ? AppColors.error : AppColors.warning,
                          title: 'Subscription',
                          subtitle: 'Plan, days left, employee limit',
                          value: _planValue,
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const SubscriptionScreen()),
                            );
                            _loadSubscription();
                          },
                        ),
                        GroupedTile(
                          icon: Iconsax.finger_scan_copy,
                          iconColor: AppColors.success,
                          title: 'Biometric devices',
                          subtitle: 'Fingerprint / face punches, automatically',
                          onTap: () => _open(const IntegrationsScreen()),
                        ),
                      ],
                    ),
                    const SectionLabel('Import'),
                    GroupedList(
                      children: [
                        GroupedTile(
                          icon: Iconsax.document_upload_copy,
                          iconColor: AppColors.primary,
                          title: 'Import employees',
                          subtitle: 'Add many at once from Excel',
                          onTap: () => _openImport(const EmployeeImportScreen()),
                        ),
                        GroupedTile(
                          icon: Iconsax.finger_cricle_copy,
                          iconColor: AppColors.success,
                          title: 'Import eSSL attendance',
                          subtitle: 'In, break, out from eSSL file, with preview',
                          onTap: () => _openImport(const EsslImportScreen()),
                        ),
                      ],
                    ),
                    const SectionLabel('Team & leave'),
                    GroupedList(
                      children: [
                        GroupedTile(
                          icon: Iconsax.people_copy,
                          title: 'Employees',
                          subtitle: 'Add, edit, deactivate, restore',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const EmployeesScreen(),
                            ),
                          ),
                        ),
                        GroupedTile(
                          icon: Iconsax.category_copy,
                          iconColor: AppColors.leave,
                          title: 'Leave types',
                          subtitle: 'CL, SL, EL... and yearly quota',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const LeaveTypesScreen(),
                            ),
                          ),
                        ),
                        GroupedTile(
                          icon: Iconsax.gift_copy,
                          iconColor: AppColors.holiday,
                          title: 'Holidays',
                          subtitle: 'Not counted as absent',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const HolidaysScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SectionLabel('Office timing'),
                    if (_error != null && s == null)
                      EmptyState(
                        icon: Iconsax.wifi_square_copy,
                        title: 'Could not load settings',
                        message: _error,
                      )
                    else if (s == null)
                      const LoadingBlock(height: 150)
                    else ...[
                      GroupedList(
                        children: [
                          GroupedTile(
                            icon: Iconsax.sun_1_copy,
                            iconColor: AppColors.warning,
                            title: 'Office starts',
                            value: Fmt.hhmm(s.short(s.officeStart)),
                            onTap: () => _pickTime(
                              'office_start',
                              s.officeStart,
                              'Office starts at',
                            ),
                          ),
                          GroupedTile(
                            icon: Iconsax.timer_start_copy,
                            iconColor: AppColors.error,
                            title: 'Late after',
                            subtitle: 'Grace period ends',
                            value: Fmt.hhmm(s.short(s.graceUntil)),
                            onTap: () => _pickTime(
                              'grace_until',
                              s.graceUntil,
                              'Late after',
                            ),
                          ),
                          GroupedTile(
                            icon: Iconsax.moon_copy,
                            iconColor: AppColors.primary,
                            title: 'Office ends',
                            value: Fmt.hhmm(s.short(s.officeEnd)),
                            onTap: () => _pickTime(
                              'office_end',
                              s.officeEnd,
                              'Office ends at',
                            ),
                          ),
                          GroupedTile(
                            icon: Iconsax.clock_copy,
                            iconColor: AppColors.halfDay,
                            title: 'Half day below',
                            value: '${Fmt.days(s.halfDayHours)} h',
                            onTap: _pickHalfDay,
                          ),
                        ],
                      ),
                      const SectionLabel('Weekly off'),
                      AppCard(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (var i = 0; i < 7; i++)
                                  GestureDetector(
                                    onTap: () {
                                      final next = {...s.weeklyOffs};
                                      next.contains(i)
                                          ? next.remove(i)
                                          : next.add(i);
                                      _save({
                                        'weekly_offs': (next.toList()..sort())
                                            .join(','),
                                      });
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 160,
                                      ),
                                      width: 40,
                                      height: 40,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: s.weeklyOffs.contains(i)
                                            ? AppColors.ink
                                            : AppColors.background,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        _days[i],
                                        style: AppTextStyles.body.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: s.weeklyOffs.contains(i)
                                              ? Colors.white
                                              : AppColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            10.vGap,
                            Text(
                              s.weeklyOffs.isEmpty
                                  ? 'No weekly off'
                                  : 'Off on ${(s.weeklyOffs.toList()..sort()).map((d) => _dayNames[d]).join(', ')}',
                              style: AppTextStyles.caption,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SectionLabel('App'),
                    GroupedList(
                      children: [
                        GroupedTile(
                          icon: Iconsax.global_copy,
                          iconColor: AppColors.textSecondary,
                          title: 'Server',
                          subtitle: ApiConfig.baseUrl,
                          onTap: () async {
                            await ServerSheet.show(context);
                            if (mounted) setState(() {});
                            _load();
                          },
                        ),
                        GroupedTile(
                          icon: Iconsax.logout_copy,
                          title: 'Log out',
                          destructive: true,
                          onTap: () async {
                            final ok = await context.confirm(
                              'Log out?',
                              'You will need to sign in again.',
                              ok: 'Log out',
                              destructive: true,
                            );
                            if (ok && context.mounted) {
                              context.read<AuthProvider>().logout();
                            }
                          },
                        ),
                      ],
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
}
