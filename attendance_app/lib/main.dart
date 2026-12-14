import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'providers/auth_provider.dart';
import 'providers/dashboard_provider.dart';
import 'theme/app_theme.dart';
import 'views/login_screen.dart';
import 'widgets/app_logo.dart';
import 'views/shell_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

class AttendanceApp extends StatelessWidget {
  const AttendanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AuthProvider>().state;
    return MaterialApp(
      title: 'HP Presence',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: switch (state) {
        // Matches the iOS launch screen: logo on white.
        AuthState.unknown => const Scaffold(
          backgroundColor: Colors.white,
          body: Center(child: AppLogo(size: 140)),
        ),
        AuthState.loggedOut => const LoginScreen(),
        AuthState.loggedIn => const ShellScreen(),
      },
    );
  }
}
