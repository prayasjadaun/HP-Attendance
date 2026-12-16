import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import '../widgets/leave_widgets.dart';

class LeaveTypesScreen extends StatefulWidget {
  const LeaveTypesScreen({super.key});

  @override
  State<LeaveTypesScreen> createState() => _LeaveTypesScreenState();
}

class _LeaveTypesScreenState extends State<LeaveTypesScreen> {
  final _api = ApiService.instance;
  List<LeaveType> _types = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _types = await _api.leaveTypes();
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _edit([LeaveType? t]) async {
    final name = TextEditingController(text: t?.name);
    final code = TextEditingController(text: t?.code);
    final quota = TextEditingController(text: t?.quota == null ? '' : Fmt.days(t!.quota!));
    var paid = t?.isPaid ?? true;
    var active = t?.isActive ?? true;
    var wfh = t?.isWfh ?? false;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.lg),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetGrabber(),
                AppSpacing.md.vGap,
                Text(t == null ? 'New leave type' : 'Edit ${t.code}', style: AppTextStyles.heading.copyWith(fontSize: 20)),
                AppSpacing.md.vGap,
                TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name, e.g. Casual Leave')),
                10.vGap,
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: code,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 8,
                        decoration: const InputDecoration(labelText: 'Code', counterText: ''),
                      ),
                    ),
                    10.hGap,
                    Expanded(
                      child: TextField(
                        controller: quota,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Days / year', hintText: 'Blank = no limit'),
                      ),
                    ),
                  ],
                ),
                10.vGap,
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: Column(
                    children: [
                      Row(children: [
                        Expanded(child: Text('Paid leave', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600))),
                        CupertinoSwitch(value: paid, activeTrackColor: AppColors.primary, onChanged: (v) => setSheet(() => paid = v)),
                      ]),
                      const Divider(),
                      Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Work from home', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                              Text('Days count as present, not leave', style: AppTextStyles.caption.copyWith(fontSize: 11)),
                            ],
                          ),
                        ),
                        CupertinoSwitch(value: wfh, activeTrackColor: AppColors.wfh, onChanged: (v) => setSheet(() => wfh = v)),
                      ]),
                      const Divider(),
                      Row(children: [
                        Expanded(child: Text('Active', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600))),
                        CupertinoSwitch(value: active, activeTrackColor: AppColors.primary, onChanged: (v) => setSheet(() => active = v)),
                      ]),
                    ],
                  ),
                ),
                AppSpacing.md.vGap,
                ElevatedButton(
                  onPressed: () async {
                    if (name.text.trim().isEmpty || code.text.trim().isEmpty) {
                      ctx.showSnack('Name and code are required', isError: true);
                      return;
                    }
                    final q = quota.text.trim();
                    try {
                      await _api.saveLeaveType({
                        'name': name.text.trim(),
                        'code': code.text.trim(),
                        'annual_quota': q.isEmpty ? null : q,
                        'is_paid': paid,
                        'is_wfh': wfh,
                        'is_active': active,
                      }, id: t?.id);
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } on ApiException catch (e) {
                      if (ctx.mounted) ctx.showSnack(e.message, isError: true);
                    }
                  },
                  child: const Text('Save'),
                ),
                if (t != null)
                  TextButton(
                    onPressed: () async {
                      final ok = await ctx.confirm(
                        'Delete ${t.code}?',
                        'Every leave given as ${t.code} is deleted too, and those days are cleared. Days with punches stay. This cannot be undone.',
                        ok: 'Delete',
                        destructive: true,
                      );
                      if (!ok) return;
                      try {
                        await _api.deleteLeaveType(t.id);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } on ApiException catch (e) {
                        if (ctx.mounted) ctx.showSnack(e.message, isError: true);
                      }
                    },
                    child: Text('Delete', style: AppTextStyles.body.copyWith(color: AppColors.error, fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Leave types'), actions: [IconButton(onPressed: () => _edit(), icon: const Icon(Iconsax.add_copy))]),
      body: _loading
          ? const LoadingBlock()
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                Text('Yearly quota per employee. Balance resets every January.', style: AppTextStyles.caption),
                12.vGap,
                GroupedList(
                  indent: 66,
                  children: [
                    for (final t in _types)
                      Opacity(
                        opacity: t.isActive ? 1 : 0.5,
                        child: GroupedTile(
                          icon: Iconsax.airplane_copy,
                          iconColor: leaveColor(t.code),
                          title: '${t.name}  (${t.code})',
                          subtitle: [if (t.isWfh) 'Work from home' else (t.isPaid ? 'Paid' : 'Unpaid'), if (!t.isActive) 'Disabled'].join('  |  '),
                          value: t.quota == null ? 'No limit' : '${Fmt.days(t.quota!)} / yr',
                          onTap: () => _edit(t),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
