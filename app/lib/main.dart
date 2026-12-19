import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_gate.dart';
import 'core/supabase_config.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.loadWindowsConfig();
  if (SupabaseConfig.isSet) {
    await Supabase.initialize(url: SupabaseConfig.url, anonKey: SupabaseConfig.anonKey);
  }
  runApp(const DishaApp());
}

class DishaApp extends StatelessWidget {
  const DishaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Disha Stationery',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: SupabaseConfig.isSet ? const AppGate() : const _MissingConfig(),
      );
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Supabase keys missing. Windows: place dart_defines.json next to disha_app.exe and reopen. For local builds use --dart-define-from-file=dart_defines.json',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
}
