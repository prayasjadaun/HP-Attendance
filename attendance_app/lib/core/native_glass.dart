import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';

/// Whether to use the system's own iOS 26+ Liquid Glass controls (tab bar).
/// Older iOS keeps the app's frosted pill [AppBottomNav].
final bool useNativeGlass = PlatformInfo.isIOS26OrHigher();
