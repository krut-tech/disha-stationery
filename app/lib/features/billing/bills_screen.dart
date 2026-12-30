import '../../core/ui.dart';
import '../../data/bill_queue.dart';
import '../more/sync_screen.dart';
import '../../core/outline_icon.dart';
import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;
import 'bill_preview_screen.dart';
import 'bill_groups.dart';

/// All bills, or one row per name that opens that person's bills.
class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});
  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> with ShopWatch<BillsScreen> {
  @override
  void refreshShop() { _reload(); }

  late Future<List<BillRow>> _f = BillRepo.allBills();
  String _query = '', _filter = 'all';
  bool _byName = false;

  Future<void> _reload() async {
    final next = BillRepo.allBills();
    setState(() => _f = next);
    try { await next; } catch (_) { /* Shown by the list. */ }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Bills'))),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                decoration: InputDecoration(prefixIcon: OutlineIcon(Icons.search), hintText: tr('Bill number, name or phone'), isDense: true),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(width: double.infinity, child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(tr('All bills'))),
                  ButtonSegment(value: true, label: Text(tr('By name'))),
                ],
                selected: {_byName},
                onSelectionChanged: (s) => setState(() => _byName = s.first),
              )),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                for (final f in const [('all', 'All'), ('due', 'Udhar baaki'), ('today', 'Today'), ('month', 'This month'), ('gst', 'GST bill'), ('nongst', 'Non-GST bill')])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(label: Text(tr(f.$2)), showCheckmark: false,
                      selected: _filter == f.$1, onSelected: (_) => setState(() => _filter = f.$1)),
                  ),
              ]),
            ),
            FutureBuilder<Map<String,Map<String,dynamic>>>(
              future: BillQueue.pending(),
              builder: (context, snap) {
                final waiting = snap.data?.length ?? 0;
                if (waiting == 0) return const SizedBox.shrink();
                return ListTile(
                  leading: const Icon(Icons.cloud_upload_outlined),
                  title: Text('$waiting ${tr('entries waiting to sync')}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()));
                    if (mounted) _reload();
                  },
                );
              },
            ),
            Expanded(
              child: FutureBuilder<List<BillRow>>(
                future: _f,
                builder: (context, snap) {
                  if (!snap.hasData && snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                  if (snap.hasError) return Center(child: Text(errText(snap.error!), style: TextStyle(color: context.danger)));
                  final now = DateTime.now();
                  final list = snap.data!.where((b) => billMatches(b, _filter, _query, now)).toList();
                  if (list.isEmpty) return EmptyState(tr('No bills found'), icon: Icons.receipt_long_outlined);
                  final groups = _byName ? groupBills(list) : const <BillGroup>[];
                  return RefreshIndicator(onRefresh: _reload, child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: _byName ? groups.length : list.length,
                    itemBuilder: (_, i) => _byName ? _nameCard(groups[i]) : BillCard(list[i]),
                  ));
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _nameCard(BillGroup g) {
    final name = g.name.isEmpty ? tr('Walk-in') : g.name;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Initials(name),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text([if (g.phone.isNotEmpty) g.phone, '${g.bills.length} ${tr('Bills')}'].join(' · ')),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(money(g.total), style: heading(16)),
          if (g.due > 0) Text('${tr('Balance due')} ${money(g.due)}', style: TextStyle(color: context.danger, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NameBillsScreen(groupKey: g.key, title: name))),
      ),
    );
  }
}

class BillCard extends StatelessWidget {
  const BillCard(this.b, {super.key});
  final BillRow b;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      title: Text('${b.billNo}  ·  ${b.customerName ?? tr('Walk-in')}', style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${fmtDateTime(b.createdAt)} · ${b.isGst ? 'GST' : 'Non-GST'}\n${tr('Received')} ${money(b.collected)} · ${tr('Balance due')} ${money(b.due)}'),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(money(b.total), style: heading(16)),
        const SizedBox(height: 4),
        Pill(tr(b.status), color: b.due <= 0 ? sea : b.collected > 0 ? kAmber : kRed),
      ]),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillPreviewScreen(billId: b.id))),
    ),
  );
}

/// Everything billed to one name.
class NameBillsScreen extends StatefulWidget {
  const NameBillsScreen({super.key, required this.groupKey, required this.title});
  final String groupKey, title;
  @override
  State<NameBillsScreen> createState() => _NameBillsScreenState();
}

class _NameBillsScreenState extends State<NameBillsScreen> with ShopWatch<NameBillsScreen> {
  @override
  void refreshShop() { _reload(); }

  late Future<List<BillRow>> _f = BillRepo.allBills();

  Future<void> _reload() async {
    final next = BillRepo.allBills();
    setState(() => _f = next);
    try { await next; } catch (_) { /* Shown by the list. */ }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Align(alignment: Alignment.topCenter, child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: FutureBuilder<List<BillRow>>(
        future: _f,
        builder: (context, snap) {
          if (!snap.hasData && snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return Center(child: Text(errText(snap.error!), style: TextStyle(color: context.danger)));
          final bills = snap.data!.where((b) => billKey(b) == widget.groupKey).toList();
          if (bills.isEmpty) return EmptyState(tr('No bills found'), icon: Icons.receipt_long_outlined);
          final g = BillGroup(widget.groupKey, bills);
          return RefreshIndicator(onRefresh: _reload, child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              SummaryCard(
                margin: const EdgeInsets.only(bottom: 12),
                label: [if (g.phone.isNotEmpty) g.phone, '${g.bills.length} ${tr('Bills')}'].join(' · '),
                value: money(g.total),
                note: '${tr('Received')} ${money(g.received)} · ${tr('Balance due')} ${money(g.due)}',
                color: g.due > 0 ? kAmber : kBlue,
              ),
              for (final b in g.bills) BillCard(b),
            ],
          ));
        },
      ),
    )),
  );
}
