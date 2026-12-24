import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_sync_service.dart';
import 'screens.dart';
import 'public_order_tracking.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: ['https://', 'iqnuyborrlyodclhvtws', '.supabase.co'].join(),
    publishableKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImlxbnV5Ym9ycmx5b2RjbGh2dHdzIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTM1NTY4ODksImV4cCI6MjEwOTEzMjg4OX0.fO1V0K__q9dqw0XEb6AMU4KF_s7pQWaXR-0PbYjN00M',
  );
  await OfflineSyncService.initialize();
  final prefs = await SharedPreferences.getInstance();
  final sysCode = PlatformDispatcher.instance.locale.languageCode;
  final autoLang = ['ar', 'tr', 'en', 'fr'].contains(sysCode) ? sysCode : 'tr';
  final activeLang = prefs.getString('app_lang') ?? autoLang;
  runApp(WashGoApp(activeLang: activeLang));
}

class WashGoApp extends StatefulWidget {
  final String activeLang;
  const WashGoApp({super.key, required this.activeLang});

  @override
  State<WashGoApp> createState() => _WashGoAppState();
}

class _WashGoAppState extends State<WashGoApp> {
  late String activeLang;

  @override
  void initState() {
    super.initState();
    activeLang = widget.activeLang;
  }

  void _updateLanguage(String lang) {
    setState(() => activeLang = lang);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'WashGo',
      locale: Locale(activeLang),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [
        Locale('ar'),
        Locale('tr'),
        Locale('en'),
        Locale('fr'),
      ],
      builder: (context, child) => Directionality(
        textDirection: activeLang == 'ar'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: child!,
      ),
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F2C59),
          primary: const Color(0xFF0F2C59),
          secondary: const Color(0xFF00A8E8),
          surface: const Color(0xFFF4F7FA),
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F7FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0F2C59),
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
        ),
        tabBarTheme: const TabBarThemeData(
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Color(0xFF00A8E8),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00A8E8),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          ),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      home: (Uri.base.queryParameters['track'] ?? '').isNotEmpty
          ? PublicOrderTrackingView(orderId: Uri.base.queryParameters['track']!)
          : RoleScreen(lang: activeLang, onLanguageChanged: _updateLanguage),
    );
  }
}
