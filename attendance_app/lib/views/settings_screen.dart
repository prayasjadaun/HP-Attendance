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
import '../widgets/common.dart';
import 'employees_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _api = ApiService.instance;
  OfficeSettings? _s;
  String? _error;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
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
      context.showSnack('Settings saved');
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
    final t = await showTimePicker(context: context, initialTime: _tod(current), helpText: label);
    if (t == null) return;
    _save({key: '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}'});
  }

  Future<void> _pickHalfDay() async {
    final values = [3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0];
    final v = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text('Half day if worked less than', style: AppTextStyles.title),
            ),
            for (final h in values)
              ListTile(
                title: Text('$h hours'),
                trailing: _s?.halfDayHours == h ? const Icon(Iconsax.tick_circle, color: AppColors.primary) : null,
                onTap: () => Navigator.pop(ctx, h),
              ),
          ],
        ),
      ),
    );
    if (v != null) _save({'half_day_hours': v.toString()});
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final s = _s;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            AppCard(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                    child: const Icon(Iconsax.shield_tick, color: AppColors.primary),
                  ),
                  12.hGap,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(auth.adminName.isEmpty ? 'Admin' : auth.adminName, style: AppTextStyles.title),
                        Text('Administrator', style: AppTextStyles.caption),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            AppSpacing.lg.vGap,
            const SectionTitle('Team'),
            _NavTile(
              icon: Iconsax.people,
              title: 'Manage employees',
              subtitle: 'Add, edit, deactivate, restore',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EmployeesScreen())),
            ),
            AppSpacing.lg.vGap,
            const SectionTitle('Office timing'),
            if (_error != null && s == null)
              EmptyState(icon: Iconsax.wifi_square, title: 'Could not load settings', message: _error)
            else if (s == null)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else ...[
              _NavTile(
                icon: Iconsax.sun_1,
                title: 'Office starts',
                value: Fmt.hhmm(s.short(s.officeStart)),
                onTap: () => _pickTime('office_start', s.officeStart, 'Office start time'),
              ),
              _NavTile(
                icon: Iconsax.timer_start,
                title: 'Grace (late after)',
                subtitle: 'Punch in after this is marked late',
                value: Fmt.hhmm(s.short(s.graceUntil)),
                onTap: () => _pickTime('grace_until', s.graceUntil, 'Late after'),
              ),
              _NavTile(
                icon: Iconsax.moon,
                title: 'Office ends',
                value: Fmt.hhmm(s.short(s.officeEnd)),
                onTap: () => _pickTime('office_end', s.officeEnd, 'Office end time'),
              ),
              _NavTile(
                icon: Iconsax.clock,
                title: 'Half day below',
                value: '${s.halfDayHours} h',
                onTap: _pickHalfDay,
              ),
              AppSpacing.sm.vGap,
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Weekly off', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                    Text('Not counted as absent', style: AppTextStyles.caption),
                    AppSpacing.sm.vGap,
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < 7; i++)
                          FilterChip(
                            label: Text(_days[i]),
                            selected: s.weeklyOffs.contains(i),
                            showCheckmark: false,
                            selectedColor: AppColors.primary,
                            labelStyle: AppTextStyles.caption.copyWith(
                              color: s.weeklyOffs.contains(i) ? Colors.white : AppColors.textPrimary,
                            ),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                            onSelected: (on) {
                              final next = {...s.weeklyOffs};
                              on ? next.add(i) : next.remove(i);
                              _save({'weekly_offs': (next.toList()..sort()).join(',')});
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            AppSpacing.lg.vGap,
            const SectionTitle('About'),
            _NavTile(icon: Iconsax.global, title: 'Server', subtitle: ApiConfig.baseUrl),
            AppSpacing.md.vGap,
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: const BorderSide(color: AppColors.error),
              ),
              onPressed: () async {
                final ok = await context.confirm('Log out?', 'You will need to sign in again.', ok: 'Log out', destructive: true);
                if (ok && context.mounted) context.read<AuthProvider>().logout();
              },
              icon: const Icon(Iconsax.logout),
              label: const Text('Log out'),
            ),
            AppSpacing.xl.vGap,
          ],
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.icon, required this.title, this.subtitle, this.value, this.onTap});
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.primary),
            12.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w500)),
                  if (subtitle != null) Text(subtitle!, style: AppTextStyles.caption.copyWith(fontSize: 11)),
                ],
              ),
            ),
            if (value != null)
              Text(value!, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600, color: AppColors.primary)),
            if (onTap != null) ...[
              AppSpacing.xs.hGap,
              const Icon(Iconsax.arrow_right_3, size: 16, color: AppColors.textSecondary),
            ],
          ],
        ),
      ),
    );
  }
}
