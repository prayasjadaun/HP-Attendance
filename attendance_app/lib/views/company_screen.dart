import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:provider/provider.dart';

import '../core/ui.dart';
import '../models/models.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';

/// Company profile: name, address, contact, GSTIN. Owners / admins can edit.
class CompanyScreen extends StatefulWidget {
  const CompanyScreen({super.key});

  @override
  State<CompanyScreen> createState() => _CompanyScreenState();
}

class _CompanyScreenState extends State<CompanyScreen> {
  final _api = ApiService.instance;
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _gstin = TextEditingController();
  Company? _company;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _address, _phone, _email, _gstin]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = await _api.company();
      if (!mounted) return;
      setState(() {
        _company = c;
        _error = null;
        _name.text = c.name;
        _address.text = c.address;
        _phone.text = c.phone;
        _email.text = c.email;
        _gstin.text = c.gstin;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final c = await _api.saveCompany({
        'name': _name.text.trim(),
        'address': _address.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'gstin': _gstin.text.trim().toUpperCase(),
      });
      if (!mounted) return;
      context.read<AuthProvider>().setCompanyName(c.name);
      setState(() => _company = c);
      context.showSnack('Company saved');
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _field(
    TextEditingController c,
    String label,
    IconData icon, {
    bool required = false,
    bool enabled = true,
    TextInputType? type,
    int maxLines = 1,
    TextCapitalization caps = TextCapitalization.words,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextFormField(
        controller: c,
        enabled: enabled,
        keyboardType: type,
        maxLines: maxLines,
        textCapitalization: caps,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          prefixIcon: Icon(icon, size: 20),
        ),
        validator: required ? (v) => v == null || v.trim().isEmpty ? '$label is required' : null : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canEdit = auth.canManageCompany;
    final c = _company;
    return Scaffold(
      appBar: AppBar(title: const Text('Company')),
      body: c == null
          ? (_error != null
                ? EmptyState(
                    icon: Iconsax.wifi_square_copy,
                    title: 'Could not load company',
                    message: _error,
                    action: OutlinedButton(onPressed: _load, child: const Text('Retry')),
                  )
                : const LoadingBlock())
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  _hero(c, auth),
                  AppSpacing.lg.vGap,
                  _field(_name, 'Company name', Iconsax.building_4_copy, required: true, enabled: canEdit),
                  _field(_address, 'Address', Iconsax.location_copy, enabled: canEdit, maxLines: 3,
                      caps: TextCapitalization.sentences),
                  _field(_phone, 'Phone', Iconsax.call_copy, enabled: canEdit, type: TextInputType.phone),
                  _field(_email, 'Email', Iconsax.sms_copy, enabled: canEdit, type: TextInputType.emailAddress,
                      caps: TextCapitalization.none),
                  _field(_gstin, 'GSTIN', Iconsax.receipt_text_copy, enabled: canEdit,
                      caps: TextCapitalization.characters),
                  if (canEdit) ...[
                    AppSpacing.sm.vGap,
                    ElevatedButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Save changes'),
                    ),
                  ] else
                    Text(
                      'Only the owner or an admin can edit company details.',
                      style: AppTextStyles.caption,
                      textAlign: TextAlign.center,
                    ),
                ],
              ),
            ),
    );
  }

  Widget _hero(Company c, AuthProvider auth) {
    final initials = c.name.trim().isEmpty
        ? '?'
        : c.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.xl)),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(18)),
            child: Text(initials, style: AppTextStyles.title.copyWith(color: Colors.white, fontSize: 20)),
          ),
          14.hGap,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.name, style: AppTextStyles.title.copyWith(color: Colors.white)),
                2.vGap,
                Text(
                  'You are ${roleLabel(auth.role).toLowerCase()} here',
                  style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String roleLabel(String role) => switch (role) {
  'owner' => 'Owner',
  'admin' => 'Admin',
  'manager' => 'Manager',
  _ => 'Member',
};
