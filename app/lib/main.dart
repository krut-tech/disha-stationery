import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B4AA8)), useMaterial3: true),
        home: const ConnectionCheck(),
      );
}

/// First screen: proves the app can talk to Supabase.
class ConnectionCheck extends StatefulWidget {
  const ConnectionCheck({super.key});
  @override
  State<ConnectionCheck> createState() => _ConnectionCheckState();
}

class _ConnectionCheckState extends State<ConnectionCheck> {
  String status = 'Not checked';

  Future<void> check() async {
    if (!SupabaseConfig.isSet) {
      setState(() => status = 'Supabase keys missing. Run with --dart-define-from-file=dart_defines.json');
      return;
    }
    setState(() => status = 'Checking...');
    try {
      final rows = await Supabase.instance.client.from('categories').select('id').limit(1);
      setState(() => status = 'Connected. categories readable (${rows.length} row(s) returned).');
    } catch (e) {
      setState(() => status = 'Failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Disha Stationery')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Supabase connection', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text(status),
            const SizedBox(height: 20),
            FilledButton(onPressed: check, child: const Text('Test connection')),
          ]),
        ),
      );
}
