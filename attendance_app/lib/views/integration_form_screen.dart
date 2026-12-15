import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/ui.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_action_sheet.dart';
import '../widgets/common.dart';

/// Connect a device vendor, or edit an existing connection.
/// Pops the saved [Integration].
class IntegrationFormScreen extends StatefulWidget {
  const IntegrationFormScreen({super.key, this.integration});
  final Integration? integration;

  @override
  State<IntegrationFormScreen> createState() => _IntegrationFormScreenState();
}

class _IntegrationFormScreenState extends State<IntegrationFormScreen> {
  final _api = ApiService.instance;
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.integration?.name);
  final Map<String, TextEditingController> _config = {};
  final Map<String, bool> _flags = {};
  final Map<String, bool> _reveal = {};
  List<ProviderInfo> _providers = [];
  ProviderInfo? _provider;
  late int _interval = widget.integration?.syncIntervalMinutes ?? 5;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.integration != null;

  bool _isFlag(ProviderField f) => f.isSwitch;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _config.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await _api.providers();
      if (!mounted) return;
      setState(() {
        _providers = list;
        _error = null;
        final current = widget.integration?.provider;
        if (current != null) {
          _provider = list.where((p) => p.key == current).firstOrNull;
        } else if (list.length == 1) {
          _provider = list.first;
        }
        _prepareFields();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _prepareFields() {
    final p = _provider;
    if (p == null) return;
    final existing = widget.integration?.config ?? {};
    for (final f in p.fields) {
      if (_isFlag(f)) {
        _flags.putIfAbsent(f.name, () => existing[f.name] == true);
      } else {
        _config.putIfAbsent(f.name, () => TextEditingController(text: existing[f.name]?.toString() ?? ''));
      }
    }
  }

  Future<void> _chooseProvider() async {
    if (_isEdit) return; // a connection's vendor cannot change
    final p = await showAppActionSheet<ProviderInfo>(
      context,
      title: 'Device vendor',
      message: 'Choose the company that makes your attendance system',
      options: [
        for (final p in _providers)
          SheetOption(
            label: p.label,
            subtitle: p.description.isEmpty ? null : p.description,
            value: p,
            icon: Iconsax.finger_scan_copy,
            selected: _provider?.key == p.key,
          ),
      ],
    );
    if (p != null) {
      setState(() {
        _provider = p;
        _prepareFields();
      });
    }
  }

  Future<void> _chooseInterval() async {
    final v = await showAppActionSheet<int>(
      context,
      title: 'Check for new punches every',
      options: [
        for (final m in [1, 2, 5, 10, 15, 30, 60])
          SheetOption(label: m == 60 ? '1 hour' : '$m minute${m == 1 ? '' : 's'}', value: m, selected: _interval == m),
      ],
    );
    if (v != null) setState(() => _interval = v);
  }

  Future<void> _save() async {
    final p = _provider;
    if (p == null) {
      context.showSnack('Choose a device vendor first', isError: true);
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final saved = await _api.saveIntegration({
        if (!_isEdit) 'provider': p.key,
        'name': _name.text.trim(),
        'sync_interval_minutes': _interval,
        'config': {
          for (final f in p.fields)
            f.name: _isFlag(f) ? (_flags[f.name] ?? false) : _config[f.name]!.text.trim(),
        },
      }, id: widget.integration?.id);
      if (!mounted) return;
      context.showSnack(_isEdit ? 'Saved' : 'Device connected');
      Navigator.pop(context, saved);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit connection' : 'Connect device')),
      body: _loading
          ? const LoadingBlock()
          : _error != null
          ? EmptyState(
              icon: Iconsax.wifi_square_copy,
              title: 'Could not load vendors',
              message: _error,
              action: OutlinedButton(onPressed: _load, child: const Text('Retry')),
            )
          : _providers.isEmpty && !_isEdit
          ? const EmptyState(
              icon: Iconsax.finger_scan_copy,
              title: 'No vendors available yet',
              message: 'Your device vendor is being added. You will be able to connect it here soon.',
            )
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  const SectionLabel('Vendor'),
                  GroupedList(
                    children: [
                      GroupedTile(
                        icon: Iconsax.finger_scan_copy,
                        title: _provider?.label ?? 'Choose vendor',
                        subtitle: _provider?.description.isNotEmpty == true ? _provider!.description : null,
                        onTap: _isEdit ? null : _chooseProvider,
                      ),
                    ],
                  ),
                  if (_provider != null) ...[
                    const SectionLabel('Details'),
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Name (optional)',
                        hintText: 'e.g. Main gate device',
                        prefixIcon: Icon(Iconsax.tag_copy, size: 20),
                      ),
                    ),
                    AppSpacing.md.vGap,
                    for (final f in _provider!.fields) _configField(f),
                    if (_provider!.supportsPull) ...[
                      const SectionLabel('Sync'),
                      GroupedList(
                        children: [
                          GroupedTile(
                            icon: Iconsax.refresh_copy,
                            iconColor: AppColors.success,
                            title: 'Check every',
                            value: _interval == 60 ? '1 hour' : '$_interval min',
                            onTap: _chooseInterval,
                          ),
                        ],
                      ),
                    ],
                    if (_provider!.supportsWebhook) ...[
                      AppSpacing.md.vGap,
                      _note(
                        'This vendor can also send punches to us instantly. '
                        'After saving, copy the webhook link from the next screen into the vendor\'s portal.',
                      ),
                    ],
                    AppSpacing.xl.vGap,
                    ElevatedButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Text(_isEdit ? 'Save changes' : 'Connect'),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _configField(ProviderField f) {
    if (_isFlag(f)) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: AppCard(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(f.label, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
            subtitle: f.help.isEmpty ? null : Text(f.help, style: AppTextStyles.caption),
            value: _flags[f.name] ?? false,
            activeTrackColor: AppColors.primary,
            onChanged: (v) => setState(() => _flags[f.name] = v),
          ),
        ),
      );
    }
    final hidden = f.secret && !(_reveal[f.name] ?? false);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextFormField(
        controller: _config[f.name],
        obscureText: hidden,
        autocorrect: false,
        enableSuggestions: !f.secret,
        keyboardType: switch (f.kind) {
          'url' => TextInputType.url,
          'number' => TextInputType.number,
          _ => TextInputType.text,
        },
        decoration: InputDecoration(
          labelText: f.required ? '${f.label} *' : f.label,
          helperText: f.help.isEmpty ? null : f.help,
          prefixIcon: Icon(
            f.secret ? Iconsax.key_copy : (f.kind == 'url' ? Iconsax.link_copy : Iconsax.setting_4_copy),
            size: 20,
          ),
          suffixIcon: f.secret
              ? IconButton(
                  onPressed: () => setState(() => _reveal[f.name] = !(_reveal[f.name] ?? false)),
                  icon: Icon(hidden ? Iconsax.eye_copy : Iconsax.eye_slash_copy, size: 20),
                )
              : null,
        ),
        validator: f.required ? (v) => v == null || v.trim().isEmpty ? '${f.label} is required' : null : null,
      ),
    );
  }

  Widget _note(String text) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.md)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Iconsax.flash_1_copy, size: 16, color: AppColors.primary),
        8.hGap,
        Expanded(child: Text(text, style: AppTextStyles.caption.copyWith(color: AppColors.textPrimary))),
      ],
    ),
  );
}
