import 'data/push.dart';
import 'core/dashboard_settings.dart';
import 'core/counter_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/language.dart';
import 'data/background.dart';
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
      Future<void>.delayed(const Duration(milliseconds: 320)));
  const storage=FlutterSecureStorage();
  final prefs=Future.wait([storage.read(key:'night'),storage.read(key:'language')]).then((values){
    if(values.first=='1')appearance.value=ThemeMode.dark;
    if(languages.containsKey(values.last))language.value=values.last!;
  }).catchError((Object _){});
  await SupabaseConfig.loadWindowsConfig();
  if (SupabaseConfig.isSet) {
    await Supabase.initialize(url: SupabaseConfig.url, anonKey: SupabaseConfig.anonKey);
  }
  await Future.wait([reveal,loadDashboard().timeout(const Duration(milliseconds:300)).catchError((Object _){}),counterPrefs.load().timeout(const Duration(milliseconds:300)).catchError((Object _){}),prefs.timeout(const Duration(milliseconds:300),onTimeout:(){})]);
  runApp(const DishaApp());
  if(SupabaseConfig.isSet){scheduleSync();ShopPush.start();}

}

class DishaApp extends StatelessWidget {
  const DishaApp({super.key});

  @override
  Widget build(BuildContext context)  => ValueListenableBuilder<ThemeMode>(
    valueListenable: appearance,
    builder: (_, mode, child) => ValueListenableBuilder<String>(
      valueListenable:language,builder:(_,code,child)=>MaterialApp(
        locale:Locale(code),supportedLocales:languages.keys.map((e)=>Locale(e)),
        localizationsDelegates:GlobalMaterialLocalizations.delegates,
        themeMode: mode, darkTheme:buildTheme(true),
        title: 'Disha Stationery',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: SupabaseConfig.isSet ? const AppGate() : const _MissingConfig(),
      )));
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
