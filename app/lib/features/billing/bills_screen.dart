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

/// Paged bills, searchable by bill number.
class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});
  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> with ShopWatch<BillsScreen> {
  @override
  void refreshShop() { _search(_query, _offset); }

  late Future<List<BillRow>> _f = BillRepo.recentBills();

  int _offset = 0;
  String _query = '';

  void _search(String q, [int offset = 0]) => setState(() {
    _query = q;
    _offset = offset;
    _f = BillRepo.recentBills(search: q, offset: offset);
  });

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
              padding: const EdgeInsets.all(16),
              child: TextField(
                decoration: InputDecoration(prefixIcon: OutlineIcon(Icons.search), hintText: tr('Bill number, name or phone'), border: OutlineInputBorder(), isDense: true),
                onSubmitted: _search,
              ),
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
                    if (mounted) _search(_query, _offset);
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
                  final list = snap.data!;
                  if (list.isEmpty && _offset == 0) return EmptyState(tr('No bills found'), icon: Icons.receipt_long_outlined);
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: (list.length > 50 ? 50 : list.length) + 1,
                    itemBuilder: (_, i) {
                      if (i == 50 || i == list.length) {
                        return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          TextButton(onPressed: _offset == 0 ? null : () => _search(_query, _offset - 50), child: Text(tr('Previous'))),
                          Text('Page ${_offset ~/ 50 + 1}'),
                          TextButton(onPressed: list.length <= 50 ? null : () => _search(_query, _offset + 50), child: Text(tr('Next'))),
                        ]);
                      }
                      final b = list[i];
                      return Card(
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
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
