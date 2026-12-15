import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'providers/auth_provider.dart';
import 'providers/dashboard_provider.dart';
import 'theme/app_theme.dart';
import 'views/login_screen.dart';
import 'views/shell_screen.dart';
import 'views/splash_screen.dart';
import 'widgets/keyboard_dismisser.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // Keep the native launch screen up until SplashScreen has its logo
  // decoded; it then releases the first frame (see SplashScreen).
  binding.deferFirstFrame();
  await initializeDateFormatting('en');
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()..bootstrap()),
        ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ],
      child: const AttendanceApp(),
    ),
  );
}

class AttendanceApp extends StatefulWidget {
  const AttendanceApp({super.key});

  @override
  State<AttendanceApp> createState() => _AttendanceAppState();
}

class _AttendanceAppState extends State<AttendanceApp> {
  bool _splashDone = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AuthProvider>().state;
    final Widget home;
    if (!_splashDone) {
      home = SplashScreen(
        key: const ValueKey('splash'),
        ready: state != AuthState.unknown,
        onDone: () => setState(() => _splashDone = true),
      );
    } else {
      // Status bar icons: dark on the light app, light on the ink login.
      home = switch (state) {
        AuthState.loggedIn => const AnnotatedRegion<SystemUiOverlayStyle>(
          key: ValueKey('shell'),
          value: SystemUiOverlayStyle.dark,
          child: ShellScreen(),
        ),
        _ => const AnnotatedRegion<SystemUiOverlayStyle>(
          key: ValueKey('login'),
          value: SystemUiOverlayStyle.light,
          child: LoginScreen(),
        ),
      };
    }
    return MaterialApp(
      title: 'HP Presence',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: (context, child) =>
          KeyboardDismisser(child: child ?? const SizedBox.shrink()),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        // Every page fills the screen (the splash must match the launch
        // screen exactly, centred on the full screen).
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 0.985, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: home,
      ),
    );
  }
}
