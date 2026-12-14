import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../config/api_config.dart';
import '../core/ui.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Lets the admin point the app at the Django server (needed on a real iPhone).
class ServerSheet {
  static Future<void> show(BuildContext context) async {
    final c = TextEditingController(text: ApiConfig.baseUrl);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.lg),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetGrabber(),
              AppSpacing.md.vGap,
              Text('Server address', style: AppTextStyles.heading.copyWith(fontSize: 20)),
              Text(
                'Simulator: leave default. iPhone: use your Mac\'s Wi-Fi IP, e.g. 192.168.1.20',
                style: AppTextStyles.caption,
              ),
              AppSpacing.md.vGap,
              TextField(
                controller: c,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(prefixIcon: Icon(Iconsax.global_copy, size: 20)),
              ),
              AppSpacing.md.vGap,
              ElevatedButton(
                onPressed: () async {
                  final v = await ApiConfig.save(c.text);
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ctx.showSnack('Server set to $v');
                  }
                },
                child: const Text('Save'),
              ),
              TextButton(
                onPressed: () async {
                  await ApiConfig.save('');
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Reset to default'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
