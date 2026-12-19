import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/fmt.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../udhar/udhar_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onGoTab});
  final void Function(int tab) onGoTab;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<DashData> _f = Repo.dashboard();

  Timer? timer;
  bool refreshing = false;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (ModalRoute.of(context)?.isCurrent == true && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _reload();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    if (refreshing) return;
    refreshing = true;
    final f = Repo.dashboard();
    setState(() => _f = f);
    try {
      await f;
    } catch (_) {} finally { refreshing = false; }
  }

  Widget _stat(String label, String value, Color bg) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 11)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
          ]),
        ),
      );

  Widget _qa(IconData icon, String label, Color color, VoidCallback onTap) => Expanded(
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: Colors.white),
                ),
                const SizedBox(height: 8),
                Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      );

  Widget _chart(List days) {
    const colors = {'sale': kBlue,'profit': Color(0xff16836b),'expense': kRed};
    final peak = [1.0, for (final day in days) for (final key in colors.keys) numD(day[key]).abs()]
        .reduce((a,b) => a>b?a:b);
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      const Text('7 days · refresh every minute'),
      const Text('Sales / estimated gross profit (known costs) / expenses'),
      for (final day in days)
        Row(children: [
          SizedBox(width: 50,child: Text(day['day'].toString().substring(5))),
          for (final key in colors.keys)
            Expanded(child: Padding(padding: const EdgeInsets.all(3),child: Column(children: [
              FittedBox(child: Text(inr(numD(day[key])),style: TextStyle(color: colors[key]))),
              LinearProgressIndicator(value: numD(day[key]).abs()/peak,color: colors[key]),
            ]))),
        ]),
    ])));
  }

  void _soon() => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ye feature agle step me aayega')));

  Future<void> _openUdhar() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UdharScreen()));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _reload,
      child: FutureBuilder<DashData>(
        future: _f,
        builder: (context, snap) {
          if (!snap.hasData && snap.connectionState != ConnectionState.done) {
            return ListView(children: const [SizedBox(height: 200), Center(child: CircularProgressIndicator())]);
          }
          if (snap.hasError) {
            return ListView(padding: const EdgeInsets.all(24), children: [
              Text('Data load nahi hua:\n${errText(snap.error!)}', style: const TextStyle(color: kRed)),
              const SizedBox(height: 12),
              FilledButton(onPressed: _reload, child: const Text('Dobara try karo')),
            ]);
          }
          final d = snap.data!;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: kBlue, borderRadius: BorderRadius.circular(22)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Aaj ki sale · ${d.bills} bills', style: const TextStyle(color: Color(0xDDFFFFFF), fontSize: 13)),
                const SizedBox(height: 6),
                Text(inr(d.sale), style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                Row(children: [
                  _stat('Rokda', inr(d.cash), const Color(0x24FFFFFF)),
                  const SizedBox(width: 8),
                  _stat('Online', inr(d.online), const Color(0x24FFFFFF)),
                  const SizedBox(width: 8),
                  _stat('Udhar', inr(d.udhar), kRed),
                ]),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              _qa(Icons.receipt_long, 'New Bill', kRed, () => widget.onGoTab(1)),
              _qa(Icons.document_scanner_outlined, 'Scan Bill', kBlue, _soon),
              _qa(Icons.inventory_2_outlined, 'Stock', kBlue, () => widget.onGoTab(2)),
              _qa(Icons.menu_book_outlined, 'Udhar', kBlue, _openUdhar),
            ]),
            const SizedBox(height: 16),
            if (d.chart.isNotEmpty) _chart(d.chart),
            if (d.overdue > 0) ListTile(title: Text('${d.overdue} overdue accounts'),onTap: _openUdhar),
            const Text('Alerts', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Card(
              child: Column(children: [
                if (d.lowStock > 0)
                  ListTile(
                    leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFE08A00)),
                    title: const Text('Low stock'),
                    subtitle: Text('${d.lowStock} products reorder level par ya usse kam'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => widget.onGoTab(2),
                  ),
                if (d.pendingOrders > 0)
                  ListTile(
                    leading: const Icon(Icons.shopping_cart_outlined, color: kRed),
                    title: const Text('Naye online orders'),
                    subtitle: Text('${d.pendingOrders} order process hone baaki'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => widget.onGoTab(3),
                  ),
                if (d.lowStock == 0 && d.pendingOrders == 0)
                  const ListTile(leading: Icon(Icons.check_circle_outline, color: Color(0xFF16A34A)), title: Text('Sab theek hai, koi alert nahi')),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Pending orders', style: TextStyle(color: Color(0xFF6B7688), fontSize: 13)),
                      const SizedBox(height: 4),
                      Text('${d.pendingOrders}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
              ),
              Expanded(
                child: Card(
                  child: InkWell(
                    onTap: _openUdhar,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Total udhar baaki', style: TextStyle(color: Color(0xFF6B7688), fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(inr(d.totalDue), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kRed)),
                        Text('${d.dueCustomers} customers', style: const TextStyle(color: Color(0xFF6B7688), fontSize: 12)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ]);
        },
      ),
    );
  }
}
