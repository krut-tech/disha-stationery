import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_gate.dart';
import 'features/auth/splash_screen.dart';
import 'core/supabase_config.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(debugShowCheckedModeBanner:false,home:SplashScreen(animate:true)));
  // Run configuration and the short reveal together, without delaying slow boots.
  final reveal = WidgetsBinding.instance.endOfFrame.then((_) =>
      Future<void>.delayed(const Duration(milliseconds: 550)));
  await SupabaseConfig.loadWindowsConfig();
  if (SupabaseConfig.isSet) {
    await Supabase.initialize(url: SupabaseConfig.url, anonKey: SupabaseConfig.anonKey);
  }
  await reveal;
  runApp(const DishaApp());
  try {
    if (await const FlutterSecureStorage().read(key:'night') == '1') appearance.value = ThemeMode.dark;
  } catch (_) {}
}

class DishaApp extends StatelessWidget {
  const DishaApp({super.key});

  @override
  Widget build(BuildContext context)  => ValueListenableBuilder<ThemeMode>(
    valueListenable: appearance,
    builder: (_, mode, child) => MaterialApp(
        themeMode: mode, darkTheme:buildTheme(true),
        title: 'Disha Stationery',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: SupabaseConfig.isSet ? const AppGate() : const _MissingConfig(),
      ));
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(mainAxisSize:MainAxisSize.min,children:[
              DishaLogo(size:90),SizedBox(height:16),
              Text('Disha Stationery',style:TextStyle(fontWeight:FontWeight.bold,fontSize:26)),
              SizedBox(height:12),Text(
              'Supabase keys missing. Windows: place dart_defines.json next to disha_app.exe and reopen. For local builds use --dart-define-from-file=dart_defines.json',
              textAlign: TextAlign.center,
            )]),
          ),
        ),
      );
}
