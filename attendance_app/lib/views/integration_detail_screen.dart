import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_action_sheet.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';
import '../widgets/refresh_indicator_wrapper.dart';
import 'integration_form_screen.dart';
import 'integrations_screen.dart';

/// One device connection: status, sync / test, webhook link, device IDs that
/// still need an employee, and the raw punches of a day.
class IntegrationDetailScreen extends StatefulWidget {
  const IntegrationDetailScreen({super.key, required this.integrationId});
  final int integrationId;

  @override
  State<IntegrationDetailScreen> createState() => _IntegrationDetailScreenState();
}

class _IntegrationDetailScreenState extends State<IntegrationDetailScreen> {
  final _api = ApiService.instance;
  Integration? _i;
  List<UnmappedId> _unmapped = [];
  List<RawPunch> _punches = [];
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  String? _error;
  bool _syncing = false;
  bool _testing = false;
  bool _loadingPunches = false;

  int get _id => widget.integrationId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([_api.integration(_id), _api.unmappedIds(_id)]);
      if (!mounted) return;
      setState(() {
        _i = results[0] as Integration;
        _unmapped = results[1] as List<UnmappedId>;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    _loadPunches();
  }

  Future<void> _loadPunches() async {
    setState(() => _loadingPunches = true);
    try {
      final list = await _api.rawPunches(_id, date: _day);
      if (mounted) setState(() => _punches = list);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loadingPunches = false);
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    try {
      final r = await _api.syncIntegration(_id);
      if (mounted) context.showSnack(r.summary);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _syncing = false);
    _load();
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    try {
      final (ok, msg) = await _api.testIntegration(_id);
      if (mounted) context.showSnack(msg.isEmpty ? (ok ? 'Connection works' : 'Connection failed') : msg, isError: !ok);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _menu() async {
    final i = _i;
    if (i == null) return;
    final choice = await showAppActionSheet<String>(
      context,
      title: i.title,
      options: [
        const SheetOption(label: 'Edit settings', value: 'edit', icon: Iconsax.edit_2_copy),
        SheetOption(
          label: i.isActive ? 'Switch off' : 'Switch on',
          subtitle: i.isActive ? 'Stop getting punches; history is kept' : 'Start getting punches again',
          value: 'toggle',
          icon: i.isActive ? Iconsax.pause_circle_copy : Iconsax.play_circle_copy,
          color: i.isActive ? AppColors.warning : AppColors.success,
        ),
        const SheetOption(label: 'Remove', value: 'delete', icon: Iconsax.trash_copy, destructive: true),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'edit':
        final saved = await Navigator.push<Integration>(
          context,
          MaterialPageRoute(builder: (_) => IntegrationFormScreen(integration: i)),
        );
        if (saved != null) _load();
      case 'toggle':
        try {
          await _api.saveIntegration({'is_active': !i.isActive}, id: i.id);
          if (mounted) context.showSnack(i.isActive ? 'Switched off' : 'Switched on');
          _load();
        } on ApiException catch (e) {
          if (mounted) context.showSnack(e.message, isError: true);
        }
      case 'delete':
        final ok = await context.confirm(
          'Remove ${i.title}?',
          'New punches will stop coming in. Attendance already recorded stays.',
          ok: 'Remove',
          destructive: true,
        );
        if (!ok) return;
        try {
          await _api.deleteIntegration(i.id);
          if (mounted) Navigator.pop(context);
        } on ApiException catch (e) {
          if (mounted) context.showSnack(e.message, isError: true);
        }
    }
  }

  /// Link a device ID to an employee by setting their biometric ID.
  Future<void> _link(UnmappedId u) async {
    List<Employee> employees;
    try {
      employees = await _api.employees();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
      return;
    }
    if (!mounted) return;
    // Employees without a biometric ID first: they are the likely match.
    employees.sort((a, b) {
      final x = a.biometricId.isEmpty ? 0 : 1;
      final y = b.biometricId.isEmpty ? 0 : 1;
      return x != y ? x - y : a.name.compareTo(b.name);
    });
    final emp = await showAppActionSheet<Employee>(
      context,
      title: 'Who is device ID ${u.externalId}?',
      message: '${u.punches} punch${u.punches == 1 ? '' : 'es'} waiting. They will be added to this employee\'s attendance.',
      options: [
        for (final e in employees)
          SheetOption(
            label: e.name,
            subtitle: e.biometricId.isEmpty ? e.empCode : '${e.empCode}  |  device ID ${e.biometricId}',
            value: e,
            icon: Iconsax.user_copy,
          ),
      ],
    );
    if (emp == null || !mounted) return;
    if (emp.biometricId.isNotEmpty && emp.biometricId != u.externalId) {
      final ok = await context.confirm(
        'Replace device ID?',
        '${emp.name} is linked to device ID ${emp.biometricId}. Link to ${u.externalId} instead?',
        ok: 'Replace',
      );
      if (!ok) return;
    }
    try {
      await _api.saveEmployee({'biometric_id': u.externalId}, id: emp.id);
      if (mounted) context.showSnack('${u.externalId} linked to ${emp.name}');
      _load();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
  }

  Future<void> _pickDay() async {
    final d = await context.pickDate(
      title: 'Punches on',
      initial: _day,
      first: DateTime(2020),
      last: DateTime.now(),
    );
    if (d != null) {
      setState(() => _day = DateUtils.dateOnly(d));
      _loadPunches();
    }
  }

  void _shiftDay(int by) {
    final next = _day.add(Duration(days: by));
    if (next.isAfter(DateTime.now())) return;
    setState(() => _day = next);
    _loadPunches();
  }

  @override
  Widget build(BuildContext context) {
    final i = _i;
    return Scaffold(
      appBar: AppBar(
        title: Text(i?.title ?? 'Device'),
        actions: [if (i != null) IconButton(onPressed: _menu, icon: const Icon(Iconsax.more_copy))],
      ),
      body: i == null
          ? (_error != null
                ? EmptyState(
                    icon: Iconsax.wifi_square_copy,
                    title: 'Could not load',
                    message: _error,
                    action: OutlinedButton(onPressed: _load, child: const Text('Retry')),
                  )
                : const LoadingBlock())
          : RefreshIndicatorWrapper(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  _hero(i),
                  AppSpacing.md.vGap,
                  if (i.supportsPull) _actions(i),
                  if (i.supportsWebhook && i.webhookUrl != null) ...[const SectionLabel('Webhook link'), _webhook(i)],
                  if (_unmapped.isNotEmpty) ...[
                    SectionLabel('Not linked (${_unmapped.length})'),
                    _unmappedList(),
                  ],
                  const SectionLabel('Punches received'),
                  _dayBar(),
                  AppSpacing.sm.vGap,
                  _punchList(),
                  AppSpacing.xl.vGap,
                ],
              ),
            ),
    );
  }

  Widget _hero(Integration i) {
    final (color, label) = integrationStatus(i);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.xl)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(15)),
                child: Icon(Iconsax.finger_scan_copy, color: color),
              ),
              14.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.providerLabel, style: AppTextStyles.title.copyWith(color: Colors.white)),
                    Text(
                      i.isActive ? 'Checks every ${i.syncIntervalMinutes} min' : 'Switched off',
                      style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
              Tag(label, color: color, filled: true),
            ],
          ),
          16.vGap,
          Row(
            children: [
              _stat('Last sync', i.lastSuccessAt == null ? 'Never' : timeAgo(i.lastSuccessAt!)),
              _stat('Last punch', i.lastPunchAt == null ? '-' : '${Fmt.shortDay(i.lastPunchAt!)}  ${Fmt.time(i.lastPunchAt)}'),
            ],
          ),
          if (i.hasError && i.lastError.isNotEmpty) ...[
            14.vGap,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Text(i.lastError, style: AppTextStyles.caption.copyWith(color: const Color(0xFFFFB4C2))),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: AppTextStyles.body.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
        Text(label, style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted, fontSize: 11)),
      ],
    ),
  );

  Widget _actions(Integration i) => Row(
    children: [
      Expanded(
        child: ElevatedButton.icon(
          onPressed: _syncing || !i.isActive ? null : _sync,
          icon: _syncing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Iconsax.refresh_copy, size: 18),
          label: const Text('Sync now'),
        ),
      ),
      AppSpacing.sm.hGap,
      Expanded(
        child: OutlinedButton.icon(
          onPressed: _testing ? null : _test,
          icon: _testing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Iconsax.wifi_copy, size: 18),
          label: const Text('Test'),
        ),
      ),
    ],
  );

  Widget _webhook(Integration i) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Paste this link in the vendor\'s portal so punches arrive instantly. Keep it private.',
          style: AppTextStyles.caption,
        ),
        10.vGap,
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(AppRadius.sm)),
          child: Text(
            i.webhookUrl!,
            style: AppTextStyles.caption.copyWith(color: AppColors.textPrimary, fontFamily: 'Courier', fontSize: 11.5),
          ),
        ),
        8.vGap,
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: i.webhookUrl!));
              if (mounted) context.showSnack('Link copied');
            },
            icon: const Icon(Iconsax.copy_copy, size: 16),
            label: const Text('Copy link'),
          ),
        ),
      ],
    ),
  );

  Widget _unmappedList() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
        child: Text(
          'These device IDs sent punches but match no employee. Tap one to link it.',
          style: AppTextStyles.caption,
        ),
      ),
      GroupedList(
        children: [
          for (final u in _unmapped)
            GroupedTile(
              icon: Iconsax.user_search_copy,
              iconColor: AppColors.warning,
              title: 'Device ID ${u.externalId}',
              subtitle: [
                '${u.punches} punch${u.punches == 1 ? '' : 'es'}',
                if (u.lastPunchAt != null) 'last ${Fmt.shortDay(u.lastPunchAt!)} ${Fmt.time(u.lastPunchAt)}',
              ].join('  |  '),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: Text('Link', style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w800)),
              ),
              onTap: () => _link(u),
            ),
        ],
      ),
    ],
  );

  Widget _dayBar() {
    final isToday = DateUtils.isSameDay(_day, DateTime.now());
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(onPressed: () => _shiftDay(-1), icon: const Icon(Iconsax.arrow_left_2_copy, size: 18)),
          Expanded(
            child: InkWell(
              onTap: _pickDay,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  isToday ? 'Today' : Fmt.day(_day),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: isToday ? null : () => _shiftDay(1),
            icon: const Icon(Iconsax.arrow_right_3_copy, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _punchList() {
    if (_loadingPunches && _punches.isEmpty) return const LoadingBlock(height: 120);
    if (_punches.isEmpty) {
      return const EmptyState(icon: Iconsax.finger_scan_copy, title: 'No punches this day');
    }
    return GroupedList(
      indent: 70,
      children: [
        for (final p in _punches)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                SizedBox(
                  width: 42,
                  child: Text(Fmt.hm24(p.at), style: AppTextStyles.number.copyWith(fontSize: 14)),
                ),
                14.hGap,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.employeeName ?? 'Not linked',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: p.employeeName == null ? AppColors.warning : AppColors.textPrimary,
                        ),
                      ),
                      Text('Device ID ${p.externalId}', style: AppTextStyles.caption.copyWith(fontSize: 11)),
                    ],
                  ),
                ),
                Tag(p.typeLabel, color: _typeColor(p.type)),
              ],
            ),
          ),
      ],
    );
  }

  Color _typeColor(String t) => switch (t) {
    'in' => AppColors.success,
    'out' => AppColors.error,
    'break_out' || 'break_in' => AppColors.warning,
    _ => AppColors.textSecondary,
  };
}
