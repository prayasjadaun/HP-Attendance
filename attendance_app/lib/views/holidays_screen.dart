import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';

class HolidaysScreen extends StatefulWidget {
  const HolidaysScreen({super.key});

  @override
  State<HolidaysScreen> createState() => _HolidaysScreenState();
}

class _HolidaysScreenState extends State<HolidaysScreen> {
  final _api = ApiService.instance;
  int _year = DateTime.now().year;
  List<Holiday> _items = [];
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
      _items = await _api.holidays(_year);
      _error = null;
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(_year, DateTime.now().month, DateTime.now().day),
      firstDate: DateTime(_year - 1),
      lastDate: DateTime(_year + 1, 12, 31),
      helpText: 'Holiday date',
    );
    if (date == null || !mounted) return;
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Holiday on ${DateFormat('dd MMM yyyy').format(date)}', style: AppTextStyles.title),
        content: TextField(
          controller: name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'e.g. Diwali'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      await _api.addHoliday(date, name.text.trim());
      if (!mounted) return;
      context.showSnack('Holiday added');
      if (date.year != _year) _year = date.year;
      _load();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
  }

  Future<void> _delete(Holiday h) async {
    final ok = await context.confirm('Remove holiday?', '${h.name} will be removed.', ok: 'Remove', destructive: true);
    if (!ok) return;
    try {
      await _api.deleteHoliday(h.id);
      _load();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final upcoming = _items.where((h) => !h.date.isBefore(today)).toList();
    final past = _items.where((h) => h.date.isBefore(today)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Holidays')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-holiday',
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: _add,
        child: const Icon(Iconsax.add),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () {
                      setState(() => _year--);
                      _load();
                    },
                    icon: const Icon(Iconsax.arrow_left_2, size: 20),
                  ),
                  Expanded(
                    child: Text(
                      '$_year · ${_items.length} holidays',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.title.copyWith(fontSize: 15),
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      setState(() => _year++);
                      _load();
                    },
                    icon: const Icon(Iconsax.arrow_right_3, size: 20),
                  ),
                ],
              ),
            ),
            AppSpacing.md.vGap,
            if (_loading && _items.isEmpty)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              EmptyState(icon: Iconsax.wifi_square, title: 'Could not load', message: _error)
            else if (_items.isEmpty)
              const EmptyState(
                icon: Iconsax.gift,
                title: 'No holidays added',
                message: 'Holidays are not counted as absent in reports.',
              )
            else ...[
              if (upcoming.isNotEmpty) ...[
                const SectionTitle('Upcoming'),
                for (final h in upcoming) _tile(h, false),
              ],
              if (past.isNotEmpty) ...[
                AppSpacing.sm.vGap,
                const SectionTitle('Past'),
                for (final h in past) _tile(h, true),
              ],
            ],
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }

  Widget _tile(Holiday h, bool past) {
    final color = past ? AppColors.textSecondary : AppColors.holiday;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 50,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Column(
                children: [
                  Text('${h.date.day}', style: AppTextStyles.title.copyWith(color: color, height: 1.1)),
                  Text(DateFormat('MMM').format(h.date), style: AppTextStyles.caption.copyWith(fontSize: 10)),
                ],
              ),
            ),
            12.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                  Text(DateFormat('EEEE').format(h.date), style: AppTextStyles.caption),
                ],
              ),
            ),
            IconButton(
              onPressed: () => _delete(h),
              icon: const Icon(Iconsax.trash, size: 18, color: AppColors.error),
            ),
          ],
        ),
      ),
    );
  }
}
