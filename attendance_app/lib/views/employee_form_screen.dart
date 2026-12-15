import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/formatters.dart';
import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/pickers.dart';

/// Add / edit an employee. Pops `true` when saved.
class EmployeeFormScreen extends StatefulWidget {
  const EmployeeFormScreen({super.key, this.employee});
  final Employee? employee;

  @override
  State<EmployeeFormScreen> createState() => _EmployeeFormScreenState();
}

class _EmployeeFormScreenState extends State<EmployeeFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.employee?.empCode);
  late final _name = TextEditingController(text: widget.employee?.name);
  late final _designation = TextEditingController(text: widget.employee?.designation);
  late final _department = TextEditingController(text: widget.employee?.department);
  late final _phone = TextEditingController(text: widget.employee?.phone);
  late final _email = TextEditingController(text: widget.employee?.email);
  late final _biometric = TextEditingController(text: widget.employee?.biometricId);
  late DateTime? _joining = widget.employee?.joiningDate;
  bool _saving = false;

  bool get _isEdit => widget.employee != null;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ApiService.instance.saveEmployee({
        'emp_code': _code.text.trim(),
        'name': _name.text.trim(),
        'designation': _designation.text.trim(),
        'department': _department.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'biometric_id': _biometric.text.trim(),
        'joining_date': _joining == null ? null : Fmt.apiDate(_joining!),
      }, id: widget.employee?.id);
      if (!mounted) return;
      context.showSnack(_isEdit ? 'Employee updated' : 'Employee added');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _field(TextEditingController c, String hint, IconData icon,
      {bool required = false, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextFormField(
        controller: c,
        keyboardType: type,
        textCapitalization: type == null ? TextCapitalization.words : TextCapitalization.none,
        decoration: InputDecoration(
          labelText: required ? '$hint *' : hint,
          prefixIcon: Icon(icon, size: 20),
        ),
        validator: required ? (v) => v == null || v.trim().isEmpty ? '$hint is required' : null : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit employee' : 'Add employee')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            _field(_name, 'Full name', Iconsax.user_copy, required: true),
            _field(_code, 'Employee code', Iconsax.personalcard_copy, required: true),
            _field(_designation, 'Designation', Iconsax.briefcase_copy),
            _field(_department, 'Department', Iconsax.building_copy),
            _field(_phone, 'Phone', Iconsax.call_copy, type: TextInputType.phone),
            _field(_email, 'Email', Iconsax.sms_copy, type: TextInputType.emailAddress),
            InkWell(
              onTap: () async {
                final d = await context.pickDate(
                  title: 'Joining date',
                  initial: _joining ?? DateTime.now(),
                  first: DateTime(2000),
                  last: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _joining = d);
              },
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Joining date',
                  prefixIcon: Icon(Iconsax.calendar_1_copy, size: 20),
                ),
                child: Text(_joining == null ? 'Not set' : Fmt.day(_joining!)),
              ),
            ),
            AppSpacing.xs.vGap,
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text('Days before this are not counted as absent. Blank = from today.', style: AppTextStyles.caption.copyWith(fontSize: 11)),
            ),
            AppSpacing.lg.vGap,
            TextFormField(
              controller: _biometric,
              autocorrect: false,
              textCapitalization: TextCapitalization.none,
              decoration: const InputDecoration(
                labelText: 'Biometric / device ID',
                prefixIcon: Icon(Iconsax.finger_scan_copy, size: 20),
              ),
            ),
            AppSpacing.xs.vGap,
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                'The ID this person has on the fingerprint / face machine. '
                'Blank = the machine uses the employee code.',
                style: AppTextStyles.caption.copyWith(fontSize: 11),
              ),
            ),
            AppSpacing.xl.vGap,
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(_isEdit ? 'Save changes' : 'Add employee'),
            ),
          ],
        ),
      ),
    );
  }
}
