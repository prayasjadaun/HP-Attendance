import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../core/haptics.dart';
import '../core/native_glass.dart';
import '../theme/app_colors.dart';
import '../widgets/app_bottom_nav.dart';
import 'calendar_screen.dart';
import 'leaves_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'today_screen.dart';

/// Tabs host. Same nav as Housy Inspect: iOS 26+ gets the system's
/// Liquid Glass tab bar, older iOS the floating frosted-glass pill.
class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key, this.initialIndex = 0});
  final int initialIndex;

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  late int _index = widget.initialIndex;

  static const _items = [
    AppBottomNavItem(icon: Iconsax.finger_scan_copy, selectedIcon: Iconsax.finger_scan, label: 'Attendance', nativeIconAsset: 'assets/nav/attendance.png'),
    AppBottomNavItem(icon: Iconsax.clipboard_text_copy, selectedIcon: Iconsax.clipboard_text, label: 'Leaves', nativeIconAsset: 'assets/nav/leaves.png'),
    AppBottomNavItem(icon: Iconsax.calendar_2_copy, selectedIcon: Iconsax.calendar_2, label: 'Calendar', nativeIconAsset: 'assets/nav/calendar.png'),
    AppBottomNavItem(icon: Iconsax.chart_2_copy, selectedIcon: Iconsax.chart_2, label: 'Reports', nativeIconAsset: 'assets/nav/reports.png'),
    AppBottomNavItem(icon: Iconsax.setting_2_copy, selectedIcon: Iconsax.setting_2, label: 'Settings', nativeIconAsset: 'assets/nav/settings.png'),
  ];

  static final _nativeDestinations = [
    for (final item in _items) AdaptiveNavigationDestination(icon: AssetImage(item.nativeIconAsset), label: item.label),
  ];

  static const _pages = [TodayScreen(), LeavesScreen(), CalendarScreen(), ReportsScreen(), SettingsScreen()];

  /// Height of the native tab bar above the home indicator.
  static const double _nativeTabBarHeight = 50;

  /// The native tab bar floats over the body without touching its insets, so
  /// report its height as bottom padding (like `extendBody` does for the pill).
  Widget _withNativeTabBarInset(BuildContext context, Widget body) {
    final media = MediaQuery.of(context);
    final bottom = media.viewPadding.bottom + _nativeTabBarHeight;
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(bottom: bottom),
        viewPadding: media.viewPadding.copyWith(bottom: bottom),
      ),
      child: body,
    );
  }

  void _select(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    // Each tab gets its own Scaffold: Material ancestor for text fields and a
    // home for snackbars (the native AdaptiveScaffold isn't a Material one).
    final body = IndexedStack(
      index: _index,
      children: [for (final p in _pages) Scaffold(backgroundColor: AppColors.background, body: p)],
    );

    if (useNativeGlass) {
      return AdaptiveScaffold(
        minimizeBehavior: TabBarMinimizeBehavior.never,
        body: _withNativeTabBarInset(context, body),
        bottomNavigationBar: AdaptiveBottomNavigationBar(
          useNativeBottomBar: true,
          items: _nativeDestinations,
          selectedIndex: _index,
          selectedItemColor: AppColors.primary,
          onTap: (i) {
            AppHaptics.selection();
            _select(i);
          },
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: body,
      bottomNavigationBar: AppBottomNav(items: _items, selectedIndex: _index, onTap: _select),
    );
  }
}
