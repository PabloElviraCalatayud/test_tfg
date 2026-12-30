// lib/main.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'core/theme/app_shad_theme.dart';
import 'router.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait; landscape unlocks per-widget when needed
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));

  runApp(
    const ProviderScope(
      child: GaitApp(),
    ),
  );
}

class GaitApp extends StatelessWidget {
  const GaitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ShadApp.router(
      title: 'GAIT',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: AppShadTheme.dark,
      routerConfig: router,
    );
  }
}