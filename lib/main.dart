import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/navigation_provider.dart';
import 'services/permissions_service.dart';
import 'ui/screens/main_navigation_screen.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/theme/app_theme.dart';

void main() {
  runApp(const HyperMapsApp());
}

class HyperMapsApp extends StatelessWidget {
  /// Controls whether the animated launch splash screen is shown before
  /// entering [MainNavigationScreen]. Defaults to `true` at runtime and
  /// `false` during headless widget tests unless explicitly requested.
  final bool? enableSplash;

  const HyperMapsApp({super.key, this.enableSplash});

  @override
  Widget build(BuildContext context) {
    final showSplash = enableSplash ?? !PermissionsService().isTestEnvironment;

    return ChangeNotifierProvider(
      create: (_) => NavigationProvider(),
      child: Consumer<NavigationProvider>(
        builder: (context, navProvider, _) {
          return MaterialApp(
            title: 'HyperMaps - Global Navigation, Live Traffic & Transit',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode:
                navProvider.isLightMapStyle ? ThemeMode.light : ThemeMode.dark,
            home: showSplash
                ? const SplashScreen()
                : const MainNavigationScreen(),
          );
        },
      ),
    );
  }
}
