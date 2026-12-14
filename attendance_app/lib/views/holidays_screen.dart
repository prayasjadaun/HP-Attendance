import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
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
        title: Text(DateFormat('EEE, dd MMM yyyy').format(date), style: AppTextStyles.title),
        content: TextField(
          controller: name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Holiday name, e.g. Diwali'),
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
      _year = date.year;
      _load();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
  }

  Future<void> _delete(Holiday h) async {
    final ok = await context.confirm('Remove ${h.name}?', 'This date becomes a working day again.', ok: 'Remove', destructive: true);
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
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(onPressed: () => {setState(() => _year--), _load()}, icon: const Icon(Iconsax.arrow_left_2_copy, size: 18)),
            Text('Holidays $_year'),
            IconButton(onPressed: () => {setState(() => _year++), _load()}, icon: const Icon(Iconsax.arrow_right_3_copy, size: 18)),
          ],
        ),
        actions: [IconButton(onPressed: _add, icon: const Icon(Iconsax.add_copy))],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            if (_loading && _items.isEmpty)
              const LoadingBlock()
            else if (_error != null)
              EmptyState(icon: Iconsax.wifi_square_copy, title: 'Could not load', message: _error)
            else if (_items.isEmpty)
              EmptyState(
                icon: Iconsax.gift_copy,
                title: 'No holidays in $_year',
                message: 'Holidays are skipped in leave counts and not marked absent.',
                action: ElevatedButton(onPressed: _add, child: const Text('Add holiday')),
              )
            else ...[
              if (upcoming.isNotEmpty) ...[const SectionLabel('Upcoming'), _group(upcoming, false)],
              if (past.isNotEmpty) ...[const SectionLabel('Past'), _group(past, true)],
            ],
          ],
        ),
      ),
    );
  }

  Widget _group(List<Holiday> list, bool past) => GroupedList(
    indent: 74,
    children: [
      for (final h in list)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          child: Row(
            children: [
              Container(
                width: 46,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: (past ? AppColors.weeklyOff : AppColors.holiday).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text('${h.date.day}', style: AppTextStyles.title.copyWith(color: past ? AppColors.weeklyOff : AppColors.holiday, height: 1.1)),
                    Text(DateFormat('MMM').format(h.date).toUpperCase(), style: AppTextStyles.overline.copyWith(fontSize: 9)),
                  ],
                ),
              ),
              14.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(h.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                    Text(DateFormat('EEEE').format(h.date), style: AppTextStyles.caption),
                  ],
                ),
              ),
              IconButton(onPressed: () => _delete(h), icon: const Icon(Iconsax.trash_copy, size: 18, color: AppColors.error)),
            ],
          ),
        ),
    ],
  );
}
