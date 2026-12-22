import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/offline.dart';

/// Yellow strip on top of the app: offline data in use and/or bills waiting to be sent.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: OfflineQueue.count,
      builder: (context, n, _) => ValueListenableBuilder<bool>(
        valueListenable: LocalCache.fromCache,
        builder: (context, cached, _) {
          if (n == 0 && !cached) return const SizedBox.shrink();
          final text = [
            if (cached) 'Net nahi: saved data se chal raha hai',
            if (n > 0) '$n bill bhejna baaki',
          ].join(' \u00B7 ');
          return Material(
            color: const Color(0xFFFFF3CD),
            child: InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PendingBillsScreen())),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  const Icon(Icons.cloud_off, size: 18, color: Color(0xFF8A6D00)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF5C4800)))),
                  const Icon(Icons.chevron_right, size: 18, color: Color(0xFF8A6D00)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Bills saved on this phone while offline. They are sent automatically when internet is back.
class PendingBillsScreen extends StatefulWidget {
  const PendingBillsScreen({super.key});
  @override
  State<PendingBillsScreen> createState() => _PendingBillsScreenState();
}

class _PendingBillsScreenState extends State<PendingBillsScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await OfflineQueue.all();
    if (!mounted) return;
    setState(() => _rows = r);
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    final r = await SyncService.run(retryFailed: true);
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
    if (r.offline) {
      _msg('Abhi bhi net/server nahi mil raha. Baad me apne aap try hoga.');
    } else if (r.failed > 0) {
      _msg('${r.done} bill ban gaye, ${r.failed} me dikkat hai (neeche dekho)');
    } else if (r.done > 0) {
      _msg('${r.done} bill ban gaye');
    } else {
      _msg('Kuch bhejne ko nahi tha');
    }
  }

  Future<void> _discard(Map<String, dynamic> e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ye bill hata dein?'),
        content: const Text('Ye bill kabhi nahi banega. Sirf tab hatao jab customer ko diya hi nahi ya baad me alag se bana liya.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Nahi')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Haan, hata do')),
        ],
      ),
    );
    if (ok != true) return;
    await OfflineQueue.remove(e['rid'] as String);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Offline bills')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
          'Net na ho to bill phone me save hota hai aur net aate hi apne aap server par jata hai. Bill number tab milta hai. Stock aur udhar ki jaanch bhi tabhi hoti hai.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7688)),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: (_busy || _rows.isEmpty) ? null : _sync,
          icon: const Icon(Icons.sync),
          label: Text(_busy ? 'Ruko...' : 'Abhi bhejo'),
        ),
        const SizedBox(height: 12),
        if (_rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Koi pending bill nahi'))),
        for (final e in _rows)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(e['error'] != null ? Icons.error_outline : Icons.schedule, color: e['error'] != null ? kRed : kBlue),
              title: Text('${e['who'] ?? 'Walk-in'} \u00B7 ${money((e['total'] as num?) ?? 0)}', style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text([
                fmtDateTime(DateTime.tryParse('${e['at']}') ?? DateTime.now()),
                if (e['error'] != null) 'Nahi bana: ${e['error']}' else 'Bhejna baaki',
              ].join('\n')),
              isThreeLine: e['error'] != null,
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _discard(e)),
            ),
          ),
      ]),
    );
  }
}
