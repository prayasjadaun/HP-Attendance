import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'holidays_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'today_screen.dart';

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;

  static const _pages = [TodayScreen(), ReportsScreen(), HolidaysScreen(), SettingsScreen()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, -4)),
          ],
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            labelTextStyle: WidgetStateProperty.resolveWith(
              (s) => AppTextStyles.caption.copyWith(
                fontSize: 11,
                fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w400,
                color: s.contains(WidgetState.selected) ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
          ),
          child: NavigationBar(
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            indicatorColor: AppColors.primary.withValues(alpha: 0.12),
            height: 68,
            selectedIndex: _index,
            onDestinationSelected: (i) {
              AppHaptics.selection();
              setState(() => _index = i);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Iconsax.finger_scan),
                selectedIcon: Icon(Iconsax.finger_scan, color: AppColors.primary),
                label: 'Attendance',
              ),
              NavigationDestination(
                icon: Icon(Iconsax.chart_2),
                selectedIcon: Icon(Iconsax.chart_2, color: AppColors.primary),
                label: 'Reports',
              ),
              NavigationDestination(
                icon: Icon(Iconsax.calendar_1),
                selectedIcon: Icon(Iconsax.calendar_1, color: AppColors.primary),
                label: 'Holidays',
              ),
              NavigationDestination(
                icon: Icon(Iconsax.setting_2),
                selectedIcon: Icon(Iconsax.setting_2, color: AppColors.primary),
                label: 'Settings',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
