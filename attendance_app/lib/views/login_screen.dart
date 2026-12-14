import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../core/haptics.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'server_sheet.dart';

/// Admin sign in. Same indigo look as the launch / splash screen, so the
/// app flows from splash straight into it.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _passFocus = FocusNode();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await context.read<AuthProvider>().login(_user.text.trim(), _pass.text);
    } on ApiException catch (e) {
      AppHaptics.error();
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _server() async {
    await ServerSheet.show(context);
    if (mounted) setState(() {});
  }

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Stack(
          children: [
            // Same depth gradient as the splash.
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF6366F1), AppColors.primary, Color(0xFF3730A3)],
                    stops: [0, 0.35, 0.7],
                  ),
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, c) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: c.maxHeight),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _hero(top),
                        Expanded(child: _sheet(bottom)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────── hero

  Widget _hero(double top) {
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, top + 12, AppSpacing.lg, 36),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _ServerPill(onTap: _server),
          ),
          4.vGap,
          SizedBox(
            width: 220,
            height: 196,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // Soft light + quiet rings, like the splash ripples at rest.
                Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Colors.white.withValues(alpha: 0.2), Colors.white.withValues(alpha: 0)]),
                  ),
                ),
                for (final (side, alpha) in const [(150.0, 0.16), (190.0, 0.08)])
                  Container(
                    width: side,
                    height: side,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(side * 0.26),
                      border: Border.all(color: Colors.white.withValues(alpha: alpha), width: 1.2),
                    ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(color: const Color(0xFF1E1B4B).withValues(alpha: 0.45), blurRadius: 30, offset: const Offset(0, 14)),
                    ],
                  ),
                  child: const Image(
                    image: AssetImage('assets/logo/launch_logo.png'),
                    width: 104,
                    height: 104,
                    filterQuality: FilterQuality.high,
                  ),
                ),
              ],
            ),
          ),
          6.vGap,
          Text(
            'HP Presence',
            style: AppTextStyles.heading.copyWith(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.4),
          ),
          8.vGap,
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Iconsax.shield_tick_copy, size: 13, color: Colors.white.withValues(alpha: 0.9)),
                6.hGap,
                Text(
                  'Admin console',
                  style: AppTextStyles.caption.copyWith(color: Colors.white.withValues(alpha: 0.9), fontWeight: FontWeight.w600, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────── form sheet

  Widget _sheet(double bottom) {
    return Container(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 28, AppSpacing.lg, bottom + AppSpacing.lg),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Welcome back', style: AppTextStyles.heading.copyWith(fontSize: 24)),
            4.vGap,
            Text(
              'Sign in to mark and manage your team\'s attendance.',
              style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
            ),
            24.vGap,
            _label('Username'),
            TextFormField(
              controller: _user,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.username],
              onChanged: (_) => _clearError(),
              onFieldSubmitted: (_) => _passFocus.requestFocus(),
              decoration: const InputDecoration(
                hintText: 'e.g. admin',
                prefixIcon: Icon(Iconsax.user_copy, size: 20),
              ),
              validator: (v) => v == null || v.trim().isEmpty ? 'Enter your username' : null,
            ),
            16.vGap,
            _label('Password'),
            TextFormField(
              controller: _pass,
              focusNode: _passFocus,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              onChanged: (_) => _clearError(),
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'Your password',
                prefixIcon: const Icon(Iconsax.lock_copy, size: 20),
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Iconsax.eye_copy : Iconsax.eye_slash_copy, size: 20),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) => v == null || v.isEmpty ? 'Enter your password' : null,
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: _error == null ? const SizedBox(width: double.infinity) : _errorBanner(_error!),
            ),
            24.vGap,
            SizedBox(
              height: 54,
              child: ElevatedButton(
                onPressed: _loading ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                ),
                child: _loading
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Sign in', style: AppTextStyles.body.copyWith(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                          8.hGap,
                          const Icon(Iconsax.arrow_right_1_copy, size: 18, color: Colors.white),
                        ],
                      ),
              ),
            ),
            const Spacer(),
            24.vGap,
            _footer(),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8),
    child: Text(text, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700, fontSize: 13.5)),
  );

  Widget _errorBanner(String message) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          const Icon(Iconsax.danger_copy, size: 18, color: AppColors.error),
          10.hGap,
          Expanded(
            child: Text(message, style: AppTextStyles.caption.copyWith(color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    ),
  );

  Widget _footer() {
    final host = Uri.tryParse(ApiConfig.baseUrl)?.authority ?? ApiConfig.baseUrl;
    return Column(
      children: [
        InkWell(
          onTap: _server,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 7, height: 7, decoration: const BoxDecoration(color: AppColors.success, shape: BoxShape.circle)),
                8.hGap,
                Text('Server  ', style: AppTextStyles.caption.copyWith(fontSize: 11.5)),
                Text(host, style: AppTextStyles.caption.copyWith(fontSize: 11.5, color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
        6.vGap,
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Iconsax.lock_1_copy, size: 12, color: AppColors.textSecondary),
            5.hGap,
            Text('Admin accounts only', style: AppTextStyles.caption.copyWith(fontSize: 11)),
          ],
        ),
      ],
    );
  }
}

class _ServerPill extends StatelessWidget {
  const _ServerPill({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Iconsax.setting_4_copy, size: 14, color: Colors.white),
            6.hGap,
            Text('Server', style: AppTextStyles.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
