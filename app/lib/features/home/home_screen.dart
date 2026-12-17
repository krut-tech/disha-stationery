import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/connection_check.dart';
import '../../core/theme.dart';
import 'settings_screen.dart';

/// Placeholder home. Dashboard, billing and stock screens come in the next steps.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.pinOn, required this.onLockNow, required this.onPinChanged});
  final bool pinOn;
  final VoidCallback onLockNow;
  final VoidCallback onPinChanged;

  @override
  Widget build(BuildContext context) {
    final email = Supabase.instance.client.auth.currentUser?.email ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          DishaLogo(size: 34),
          SizedBox(width: 10),
          Text('Disha Stationery', style: TextStyle(color: kBlue, fontWeight: FontWeight.w800)),
        ]),
        actions: [
          if (pinOn) IconButton(tooltip: 'Lock', icon: const Icon(Icons.lock_outline), onPressed: onLockNow),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => SettingsScreen(onPinChanged: onPinChanged)),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Namaste', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(email, style: const TextStyle(color: Color(0xFF6B7688))),
                  const SizedBox(height: 12),
                  const Text('Dashboard, billing aur stock screens agle steps me aayengi.'),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            const ConnectionCheck(),
          ]),
        ),
      ),
    );
  }
}
