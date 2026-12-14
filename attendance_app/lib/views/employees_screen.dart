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

/// Full employee list including inactive ones (restore lives here).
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
    if (mounted) setState(() => _loading = false);
    if (mounted) context.read<DashboardProvider>().load();
  }

  Future<void> _form([Employee? e]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => EmployeeFormScreen(employee: e)),
    );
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
        .where((e) => q.isEmpty || e.name.toLowerCase().contains(q) || e.empCode.toLowerCase().contains(q))
        .toList();
    final active = list.where((e) => e.isActive).toList();
    final inactive = list.where((e) => !e.isActive).toList();

    return Scaffold(
      appBar: AppBar(title: Text('Employees (${_all.where((e) => e.isActive).length})')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'emp-add',
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: () => _form(),
        child: const Icon(Iconsax.user_add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  TextField(
                    onChanged: (v) => setState(() => _q = v),
                    decoration: const InputDecoration(
                      hintText: 'Search employees',
                      prefixIcon: Icon(Iconsax.search_normal_1, size: 20),
                    ),
                  ),
                  AppSpacing.md.vGap,
                  if (list.isEmpty) const EmptyState(icon: Iconsax.people, title: 'No employees'),
                  for (final e in active) _tile(e),
                  if (inactive.isNotEmpty) ...[
                    AppSpacing.md.vGap,
                    const SectionTitle('Inactive'),
                    for (final e in inactive) _tile(e),
                  ],
                  const SizedBox(height: 80),
                ],
              ),
            ),
    );
  }

  Widget _tile(Employee e) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Opacity(
        opacity: e.isActive ? 1 : 0.6,
        child: AppCard(
          padding: const EdgeInsets.all(12),
          onTap: e.isActive
              ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => EmployeeDetailScreen(employee: e)))
                  .then((_) => _load())
              : null,
          child: Row(
            children: [
              EmployeeAvatar(e, size: 40),
              12.hGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
                    Text(
                      [e.empCode, if (e.designation.isNotEmpty) e.designation, if (e.department.isNotEmpty) e.department]
                          .join(' · '),
                      style: AppTextStyles.caption.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (e.isActive)
                IconButton(onPressed: () => _form(e), icon: const Icon(Iconsax.edit_2, size: 18))
              else
                TextButton(onPressed: () => _restore(e), child: const Text('Restore')),
            ],
          ),
        ),
      ),
    );
  }
}
