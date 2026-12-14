import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// App-wide pull to refresh: native iOS spinner (adaptive), brand colour,
/// and offset below the status bar for screens whose header scrolls.
class RefreshIndicatorWrapper extends StatelessWidget {
  final Widget child;
  final Future<void> Function() onRefresh;

  const RefreshIndicatorWrapper({super.key, required this.child, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      color: AppColors.primary,
      strokeWidth: 2.5,
      displacement: 50,
      // Tab screens draw under the status bar; without this offset the
      // spinner would hide behind it.
      edgeOffset: MediaQuery.paddingOf(context).top,
      child: child,
    );
  }
}
