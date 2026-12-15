import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/refresh_indicator_wrapper.dart';
import 'integration_detail_screen.dart';
import 'integration_form_screen.dart';

/// The company's biometric / face device connections.
class IntegrationsScreen extends StatefulWidget {
  const IntegrationsScreen({super.key});

  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> {
  final _api = ApiService.instance;
  List<Integration> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _items = await _api.integrations();
      _error = null;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    final saved = await Navigator.push<Integration>(
      context,
      MaterialPageRoute(builder: (_) => const IntegrationFormScreen()),
    );
    if (saved == null || !mounted) return;
    await _load();
    if (mounted) _open(saved);
  }

  Future<void> _open(Integration i) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => IntegrationDetailScreen(integrationId: i.id)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final active = _items.where((i) => i.isActive).toList();
    final off = _items.where((i) => !i.isActive).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Biometric devices'),
        actions: [IconButton(onPressed: _add, icon: const Icon(Iconsax.add_copy))],
      ),
      body: RefreshIndicatorWrapper(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            _intro(),
            if (_loading && _items.isEmpty)
              const LoadingBlock()
            else if (_error != null)
              EmptyState(
                icon: Iconsax.wifi_square_copy,
                title: 'Could not load',
                message: _error,
                action: OutlinedButton(onPressed: _load, child: const Text('Retry')),
              )
            else if (_items.isEmpty)
              EmptyState(
                icon: Iconsax.finger_scan_copy,
                title: 'No device connected',
                message: 'Connect your fingerprint / face attendance system and '
                    'punches will appear here automatically.',
                action: ElevatedButton(onPressed: _add, child: const Text('Connect a device')),
              )
            else ...[
              if (active.isNotEmpty) ...[
                const SectionLabel('Connected'),
                for (final i in active) ...[_tile(i), AppSpacing.sm.vGap],
              ],
              if (off.isNotEmpty) ...[
                const SectionLabel('Switched off'),
                for (final i in off) ...[_tile(i), AppSpacing.sm.vGap],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _intro() => Container(
    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.lg)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Iconsax.info_circle_copy, size: 18, color: AppColors.primary),
        10.hGap,
        Expanded(
          child: Text(
            'Punch in, breaks and punch out from your device vendor are added to '
            'attendance automatically. Days you edit in the app are never overwritten.',
            style: AppTextStyles.caption.copyWith(color: AppColors.textPrimary),
          ),
        ),
      ],
    ),
  );

  Widget _tile(Integration i) {
    final (color, label) = integrationStatus(i);
    return AppCard(
      onTap: () => _open(i),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
            child: Icon(Iconsax.finger_scan_copy, color: color, size: 22),
          ),
          14.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i.title, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                2.vGap,
                Text(
                  [
                    if (i.name.isNotEmpty) i.providerLabel,
                    i.lastSuccessAt == null ? 'Not synced yet' : 'Synced ${_ago(i.lastSuccessAt!)}',
                  ].join('  |  '),
                  style: AppTextStyles.caption.copyWith(fontSize: 11.5),
                ),
                if (i.unmappedCount > 0) ...[
                  4.vGap,
                  Text(
                    '${i.unmappedCount} device ID${i.unmappedCount == 1 ? '' : 's'} not linked',
                    style: AppTextStyles.caption.copyWith(fontSize: 11.5, color: AppColors.warning, fontWeight: FontWeight.w700),
                  ),
                ],
              ],
            ),
          ),
          Tag(label, color: color),
          4.hGap,
          const Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.weeklyOff),
        ],
      ),
    );
  }
}

/// Colour + short label for an integration's state.
(Color, String) integrationStatus(Integration i) {
  if (!i.isActive) return (AppColors.weeklyOff, 'Off');
  return switch (i.lastStatus) {
    'ok' => (AppColors.success, 'Working'),
    'error' => (AppColors.error, 'Error'),
    _ => (AppColors.warning, 'Waiting'),
  };
}

String _ago(DateTime t) => timeAgo(t);

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  return Fmt.shortDay(t);
}
