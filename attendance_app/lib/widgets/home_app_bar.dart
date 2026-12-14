import 'dart:ui';

import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'app_logo.dart';

/// Pinned top bar for every tab: logo, app name and a line of context,
/// with actions on the right. Turns into frosted glass with a hairline once
/// content scrolls under it, and swaps its subtitle for [scrolledSubtitle].
class HomeAppBar extends StatelessWidget {
  const HomeAppBar({
    super.key,
    this.subtitle,
    required this.scrolledSubtitle,
    this.actions = const [],
  });

  /// Defaults to a greeting with the admin's name.
  final String? subtitle;
  final String scrolledSubtitle;
  final List<Widget> actions;

  static const double barHeight = 60;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final admin = context.select<AuthProvider, String>((a) => a.adminName);
    return SliverPersistentHeader(
      pinned: true,
      delegate: _Delegate(
        top: top,
        subtitle: subtitle ?? (admin.isEmpty ? 'Admin console' : 'Hi, $admin'),
        scrolledSubtitle: scrolledSubtitle,
        actions: actions,
      ),
    );
  }
}

class _Delegate extends SliverPersistentHeaderDelegate {
  _Delegate({required this.top, required this.subtitle, required this.scrolledSubtitle, required this.actions});

  final double top;
  final String subtitle;
  final String scrolledSubtitle;
  final List<Widget> actions;

  @override
  double get minExtent => top + HomeAppBar.barHeight;

  @override
  double get maxExtent => minExtent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final scrolled = overlapsContent || shrinkOffset > 0;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: scrolled ? 18 : 0, sigmaY: scrolled ? 18 : 0),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: EdgeInsets.only(top: top, left: 16, right: 12),
          decoration: BoxDecoration(
            color: scrolled ? AppColors.background.withValues(alpha: 0.82) : AppColors.background,
            border: Border(
              bottom: BorderSide(color: scrolled ? AppColors.border : Colors.transparent, width: 0.8),
            ),
          ),
          child: Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(color: AppColors.primary.withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 4)),
                  ],
                ),
                child: const AppLogo(size: 36),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'HP Presence',
                      maxLines: 1,
                      style: AppTextStyles.title.copyWith(fontSize: 16, fontWeight: FontWeight.w800, height: 1.15),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(a),
                          child: child,
                        ),
                      ),
                      child: Text(
                        scrolled ? scrolledSubtitle : subtitle,
                        key: ValueKey(scrolled),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: scrolled ? AppColors.primary : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                actions[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_Delegate old) =>
      old.top != top || old.subtitle != subtitle || old.scrolledSubtitle != scrolledSubtitle || old.actions != actions;
}
