import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Small card that proves the app can reach Supabase.
class ConnectionCheck extends StatefulWidget {
  const ConnectionCheck({super.key});
  @override
  State<ConnectionCheck> createState() => _ConnectionCheckState();
}

class _ConnectionCheckState extends State<ConnectionCheck> {
  String status = 'Not checked';

  Future<void> check() async {
    setState(() => status = 'Checking...');
    try {
      final rows = await Supabase.instance.client.from('categories').select('id').limit(1);
      setState(() => status = 'Connected. categories readable (${rows.length} row(s) returned).');
    } catch (e) {
      setState(() => status = 'Failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Supabase connection', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 8),
            Text(status),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: check, child: const Text('Test connection')),
          ]),
        ),
      );
}
