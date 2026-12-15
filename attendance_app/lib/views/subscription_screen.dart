import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/formatters.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/refresh_indicator_wrapper.dart';

/// Current plan, days left, employee usage and the plans on offer.
/// Payments are not in the app yet: upgrading goes through the provider.
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  final _api = ApiService.instance;
  Subscription? _sub;
  List<Plan> _plans = [];
  bool _loading = true;
  String? _error;

  static final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([_api.subscription(), _api.plans()]);
      _sub = results[0] as Subscription?;
      _plans = results[1] as List<Plan>;
      _error = null;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Subscription')),
      body: RefreshIndicatorWrapper(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            if (_loading && _sub == null && _plans.isEmpty)
              const LoadingBlock()
            else if (_error != null)
              EmptyState(
                icon: Iconsax.wifi_square_copy,
                title: 'Could not load subscription',
                message: _error,
                action: OutlinedButton(onPressed: _load, child: const Text('Retry')),
              )
            else ...[
              _hero(_sub),
              if (_sub != null) ...[const SectionLabel('Usage'), _usage(_sub!)],
              if (_plans.isNotEmpty) ...[
                const SectionLabel('Plans'),
                for (final p in _plans) ...[_planCard(p), AppSpacing.sm.vGap],
              ],
              AppSpacing.md.vGap,
              Text(
                'To upgrade or renew, contact your HP Attendance provider. '
                'Online payment is coming soon.',
                style: AppTextStyles.caption,
                textAlign: TextAlign.center,
              ),
              AppSpacing.xl.vGap,
            ],
          ],
        ),
      ),
    );
  }

  Color _statusColor(Subscription? s) {
    if (s == null) return AppColors.success;
    if (!s.isUsable) return AppColors.error;
    return switch (s.status) {
      'trial' => AppColors.leave,
      'active' => AppColors.success,
      'past_due' => AppColors.warning,
      _ => AppColors.error,
    };
  }

  Widget _hero(Subscription? s) {
    final color = _statusColor(s);
    final planName = s?.plan?.name ?? (s?.isTrial == true ? 'Free trial' : 'Full access');
    final String detail;
    if (s == null || s.endsAt == null) {
      detail = 'No end date  |  no limits';
    } else if (!s.isUsable) {
      detail = 'Ended on ${Fmt.day(s.endsAt!)}';
    } else {
      final left = s.daysLeft ?? 0;
      detail = '${s.isTrial ? 'Trial ends' : 'Renews'} ${Fmt.day(s.endsAt!)}  |  '
          '$left day${left == 1 ? '' : 's'} left';
    }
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
                child: Icon(Iconsax.crown_1_copy, color: color),
              ),
              14.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(planName, style: AppTextStyles.title.copyWith(color: Colors.white)),
                    Text(detail, style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted)),
                  ],
                ),
              ),
              Tag(s?.statusLabel.isNotEmpty == true ? s!.statusLabel : 'Active', color: color, filled: true),
            ],
          ),
          if (s != null && s.isTrial && s.daysLeft != null && s.isUsable) ...[
            16.vGap,
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: (s.daysLeft! / 14).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: AppColors.inkRaised,
                color: color,
              ),
            ),
          ],
          if (s != null && !s.isUsable) ...[
            14.vGap,
            Text(
              'Your plan has ended. Renew to keep marking attendance.',
              style: AppTextStyles.caption.copyWith(color: AppColors.error),
            ),
          ],
        ],
      ),
    );
  }

  Widget _usage(Subscription s) {
    final limit = s.maxEmployees;
    final used = s.activeEmployees;
    final ratio = limit == null || limit == 0 ? 0.0 : (used / limit).clamp(0.0, 1.0);
    final full = limit != null && used >= limit;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Iconsax.people_copy, size: 18, color: AppColors.primary),
              AppSpacing.sm.hGap,
              Expanded(child: Text('Active employees', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600))),
              Text(
                limit == null ? '$used  |  unlimited' : '$used / $limit',
                style: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.w800,
                  color: full ? AppColors.error : AppColors.textPrimary,
                ),
              ),
            ],
          ),
          if (limit != null) ...[
            12.vGap,
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: AppColors.background,
                color: full ? AppColors.error : (ratio > 0.8 ? AppColors.warning : AppColors.primary),
              ),
            ),
            if (full) ...[
              8.vGap,
              Text('Limit reached. Upgrade to add more employees.', style: AppTextStyles.caption.copyWith(color: AppColors.error)),
            ],
          ],
        ],
      ),
    );
  }

  Widget _planCard(Plan p) {
    final current = _sub?.plan?.id == p.id;
    return AppCard(
      color: current ? AppColors.primarySoft : AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(p.name, style: AppTextStyles.title)),
              if (current) const Tag('Current', filled: true),
            ],
          ),
          if (p.description.isNotEmpty) ...[4.vGap, Text(p.description, style: AppTextStyles.caption)],
          10.vGap,
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_money.format(p.priceMonthly), style: AppTextStyles.heading.copyWith(fontSize: 22)),
              Padding(
                padding: const EdgeInsets.only(bottom: 3, left: 4),
                child: Text('/ month', style: AppTextStyles.caption),
              ),
              const Spacer(),
              if (p.priceYearly != null)
                Text('${_money.format(p.priceYearly)} / year', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
          10.vGap,
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Tag(p.maxEmployees == null ? 'Unlimited employees' : 'Up to ${p.maxEmployees} employees',
                  color: AppColors.textSecondary),
              for (final f in p.features) Tag(_featureLabel(f), color: AppColors.success),
            ],
          ),
        ],
      ),
    );
  }

  String _featureLabel(String f) => switch (f) {
    'biometric' => 'Biometric devices',
    'multi_branch' => 'Multiple branches',
    'excel_export' => 'Excel export',
    'pdf_reports' => 'PDF reports',
    'leave_management' => 'Leave management',
    'priority_support' => 'Priority support',
    _ => f.replaceAll('_', ' '),
  };
}
