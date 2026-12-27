import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/config/supabase_config.dart';
import 'core/constants/app_constants.dart';
import 'core/localization/locale_provider.dart';
import 'core/theme/app_theme.dart';
import 'features/admin/presentation/screens/admin_web_shell.dart';
import 'l10n/app_localizations.dart';

/// Entry point for the KaajLagbe Flutter Web Admin Portal.
/// Run with: `flutter run -d chrome -t lib/admin_main.dart`
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeSupabase();
  final sharedPreferences = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sharedPreferences),
      ],
      child: const KaajLagbeAdminApp(),
    ),
  );
}

class KaajLagbeAdminApp extends ConsumerWidget {
  const KaajLagbeAdminApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);

    return MaterialApp(
      title: '${AppConstants.appName} Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const AdminAuthGate(),
    );
  }
}
