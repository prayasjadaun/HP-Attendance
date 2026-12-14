import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:provider/provider.dart';

import '../core/ui.dart';
import '../models/models.dart';
import '../providers/dashboard_provider.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';
import 'employee_detail_screen.dart';
import 'employee_form_screen.dart';
import '../widgets/refresh_indicator_wrapper.dart';

/// Every employee including inactive ones (restore lives here).
class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key});

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  final _api = ApiService.instance;
  List<Employee> _all = [];
  bool _loading = true;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _all = await _api.employees(activeOnly: false);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (!mounted) return;
    setState(() => _loading = false);
    context.read<DashboardProvider>().load();
  }

  Future<void> _form([Employee? e]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => EmployeeFormScreen(employee: e)));
    if (saved == true) _load();
  }

  Future<void> _restore(Employee e) async {
    try {
      await _api.saveEmployee({'is_active': true}, id: e.id);
      if (mounted) context.showSnack('${e.name} restored');
      _load();
    } on ApiException catch (err) {
      if (mounted) context.showSnack(err.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final list = _all
        .where((e) => q.isEmpty || e.name.toLowerCase().contains(q) || e.empCode.toLowerCase().contains(q) || e.department.toLowerCase().contains(q))
        .toList();
    final active = list.where((e) => e.isActive).toList();
    final inactive = list.where((e) => !e.isActive).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('Employees (${_all.where((e) => e.isActive).length})'),
        actions: [IconButton(onPressed: () => _form(), icon: const Icon(Iconsax.user_add_copy))],
      ),
      body: _loading
          ? const LoadingBlock()
          : RefreshIndicatorWrapper(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  TextField(
                    onChanged: (v) => setState(() => _q = v),
                    decoration: const InputDecoration(hintText: 'Search employees', prefixIcon: Icon(Iconsax.search_normal_1_copy, size: 19)),
                  ),
                  if (list.isEmpty) const EmptyState(icon: Iconsax.people_copy, title: 'No employees'),
                  if (active.isNotEmpty) ...[
                    const SectionLabel('Active'),
                    GroupedList(children: [for (final e in active) _row(e)]),
                  ],
                  if (inactive.isNotEmpty) ...[
                    const SectionLabel('Inactive'),
                    GroupedList(children: [for (final e in inactive) _row(e)]),
                  ],
                  AppSpacing.xl.vGap,
                ],
              ),
            ),
    );
  }

  Widget _row(Employee e) => InkWell(
    onTap: e.isActive
        ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => EmployeeDetailScreen(employee: e))).then((_) => _load())
        : null,
    child: Opacity(
      opacity: e.isActive ? 1 : 0.55,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          children: [
            EmployeeAvatar(e, size: 40),
            12.hGap,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)),
                  Text(
                    [e.empCode, if (e.designation.isNotEmpty) e.designation, if (e.department.isNotEmpty) e.department].join('  |  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(fontSize: 11),
                  ),
                ],
              ),
            ),
            if (e.isActive)
              IconButton(onPressed: () => _form(e), icon: const Icon(Iconsax.edit_2_copy, size: 18, color: AppColors.textSecondary))
            else
              TextButton(onPressed: () => _restore(e), child: const Text('Restore')),
          ],
        ),
      ),
    ),
  );
}
