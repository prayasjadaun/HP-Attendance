import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';

class AppBottomNavItem {
  const AppBottomNavItem({required this.icon, required this.selectedIcon, required this.label, required this.nativeIconAsset});

  /// Linear icon; [selectedIcon] is the bold one for the active tab.
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// [icon] pre-rendered as a PNG for the native iOS 26+ Liquid Glass tab bar,
  /// which can't draw icon fonts (see tool/render_nav_icons_test.dart).
  final String nativeIconAsset;
}

/// Floating frosted-glass pill nav (from Housy Inspect). The selected tab
/// gets a filled white pill with icon + label; content scrolls behind it.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({super.key, required this.items, required this.selectedIndex, required this.onTap});

  final List<AppBottomNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onTap;

  /// Bottom padding a tab's scroll view needs so its last item clears the nav.
  /// Both navs report their height as MediaQuery bottom padding (extendBody /
  /// the shell's native inset), so this works for either.
  static double contentInset(BuildContext context) => MediaQuery.paddingOf(context).bottom + 24;

  @override
  Widget build(BuildContext context) {
    // iOS bars already sit above the home indicator.
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewPaddingOf(context).bottom > 0 ? 24 : 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(color: AppColors.textPrimary.withValues(alpha: 0.08)),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, 8))],
            ),
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < items.length; i++)
                  Flexible(
                    flex: i == selectedIndex ? 1 : 0,
                    child: _NavTab(
                      item: items[i],
                      selected: i == selectedIndex,
                      onTap: () {
                        AppHaptics.selection();
                        onTap(i);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  const _NavTab({required this.item, required this.selected, required this.onTap});
  final AppBottomNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inactive = AppColors.textPrimary.withValues(alpha: 0.55);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        padding: EdgeInsets.symmetric(horizontal: selected ? 16 : 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? Colors.white : null,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          boxShadow: selected
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 10, spreadRadius: 1, offset: const Offset(0, 3))]
              : [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? item.selectedIcon : item.icon, size: 22, color: selected ? AppColors.primary : inactive),
            if (selected) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
