import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../core/ui.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_logo.dart';
import 'server_sheet.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _obscure = true;
  bool _loading = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      await context.read<AuthProvider>().login(_user.text.trim(), _pass.text);
    } on ApiException catch (e) {
      if (mounted) context.showSnack(e.message, isError: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(AppSpacing.lg, top + AppSpacing.xl, AppSpacing.lg, AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const AppLogo(size: 56),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => ServerSheet.show(context).then((_) => setState(() {})),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.inkRaised,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Row(
                            children: [
                              const Icon(Iconsax.global_copy, size: 14, color: AppColors.inkMuted),
                              const SizedBox(width: 6),
                              Text('Server', style: AppTextStyles.caption.copyWith(color: AppColors.inkMuted)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.xl.vGap,
                  Text('Mark the\nteam in.', style: AppTextStyles.largeTitle.copyWith(color: Colors.white, fontSize: 40, height: 1.05)),
                  AppSpacing.sm.vGap,
                  Text(
                    'HP Presence  |  Admin console',
                    style: AppTextStyles.body.copyWith(color: AppColors.inkMuted),
                  ),
                ],
              ),
            ),
            Container(
              constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height * 0.6),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: const BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              ),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppSpacing.sm.vGap,
                    Text('Sign in', style: AppTextStyles.heading),
                    Text('Admin accounts only', style: AppTextStyles.caption),
                    AppSpacing.lg.vGap,
                    TextFormField(
                      controller: _user,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      decoration: const InputDecoration(hintText: 'Username', prefixIcon: Icon(Iconsax.user_copy, size: 20)),
                      validator: (v) => v == null || v.trim().isEmpty ? 'Enter username' : null,
                    ),
                    12.vGap,
                    TextFormField(
                      controller: _pass,
                      obscureText: _obscure,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: 'Password',
                        prefixIcon: const Icon(Iconsax.lock_copy, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Iconsax.eye_copy : Iconsax.eye_slash_copy, size: 20),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => v == null || v.isEmpty ? 'Enter password' : null,
                    ),
                    AppSpacing.lg.vGap,
                    ElevatedButton(
                      onPressed: _loading ? null : _submit,
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                      child: _loading
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Continue'),
                    ),
                    AppSpacing.lg.vGap,
                    Center(
                      child: Text(
                        'Connected to ${ApiConfig.baseUrl}',
                        style: AppTextStyles.caption.copyWith(fontSize: 11),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
