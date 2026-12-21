import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_lock.dart';
import 'core/reminders.dart';
import 'core/strings.dart';
import 'core/theme_settings.dart';
import 'features/auth/auth_screen.dart';
import 'features/dashboard/dashboard_screen.dart';

const appName = String.fromEnvironment('APP_NAME', defaultValue: 'MIZAN');
const navy = Color(0xFF0B1F3A);
const emerald = Color(0xFF0F8A66);
const gold = Color(0xFFC9A55C);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeSettings.load();
  await Reminders.load();
  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    anonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
  );
  runApp(const MizanApp());
}

ThemeData _theme(Brightness b, Color seed) {
  final light = b == Brightness.light;
  final isDefault = seed.toARGB32() == ThemeSettings.defaultAccent;
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: seed,
      brightness: b,
      // The default navy is too dark to read on the dark theme.
      primary: isDefault ? (light ? navy : const Color(0xFFA9C4EB)) : null,
      secondary: emerald,
      tertiary: gold,
      surface: light ? Colors.white : const Color(0xFF15171A),
    ),
    inputDecorationTheme:
        const InputDecorationTheme(border: OutlineInputBorder()),
  );
}

class MizanApp extends StatelessWidget {
  const MizanApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(
            [appLocale, ThemeSettings.mode, ThemeSettings.accent]),
        builder: (_, __) => MaterialApp(
          title: appName,
          theme: _theme(Brightness.light, Color(ThemeSettings.accent.value)),
          darkTheme: _theme(Brightness.dark, Color(ThemeSettings.accent.value)),
          themeMode: ThemeSettings.mode.value,
          locale: appLocale.value,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: StreamBuilder<AuthState>(
            stream: Supabase.instance.client.auth.onAuthStateChange,
            builder: (_, snap) {
              if (snap.data?.event == AuthChangeEvent.passwordRecovery) {
                return const AuthScreen(recovery: true);
              }
              final session = Supabase.instance.client.auth.currentSession;
              return session == null
                  ? const AuthScreen()
                  : LockGate(
                      key: ValueKey(session.user.id),
                      child: const DashboardScreen());
            },
          ),
        ),
      );
}
