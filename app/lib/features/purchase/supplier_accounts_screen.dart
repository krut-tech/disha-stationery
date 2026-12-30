import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../data/bill_models.dart';
import '../../core/language.dart';
import '../../core/theme.dart';
import '../../data/repo.dart' show errText;

/// What the shop owes each supplier: bills typed in, less payments made.
class SupplierAccountsScreen extends StatefulWidget {
  const SupplierAccountsScreen({super.key});
  @override
  State<SupplierAccountsScreen> createState() => _SupplierAccountsState();
}

class _SupplierAccountsState extends State<SupplierAccountsScreen> with ShopWatch<SupplierAccountsScreen> {
  @override
  void refreshShop() { if (!_loading) _load(); }
  SupabaseClient get _db => Supabase.instance.client;
  List<Map<String, dynamic>> _suppliers = [], _rows = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final suppliers = await _db.from('suppliers').select('id,name,phone').eq('active', true).order('name', ascending: true);
      // Every row is needed for a correct balance, so read page by page.
      final rows = <Map<String, dynamic>>[];
      while (true) {
        final page = await _db.from('supplier_ledger').select().order('entry_on', ascending: false)
            .order('created_at', ascending: false).order('id').range(rows.length, rows.length + 999);
        rows.addAll(page);
        if (page.length < 1000) break;
      }
      if (!mounted) return;
      setState(() {
        _suppliers = suppliers;
        _rows = rows;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errText(e);
        _loading = false;
      });
    }
  }

  double _due(String id) => r2(_rows.where((r) => r['supplier'] == id).fold<double>(0,
      (sum, r) => sum + (r['kind'] == 'bill' ? 1 : -1) * (r['amount'] as num).toDouble()));

  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _add(String supplier, String kind) async {
    final amount = TextEditingController(), note = TextEditingController();
    var mode = 'cash';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, update) => AlertDialog(
      title: Text(tr(kind == 'bill' ? 'Add supplier bill' : 'Add payment')),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: amount, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Amount (₹)'))),
        if (kind == 'payment') Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, children: [
          for (final m in const ['cash', 'upi', 'bank'])
            ChoiceChip(label: Text(tr(m == 'cash' ? 'Cash' : m == 'upi' ? 'UPI' : 'Bank')), selected: mode == m,
                onSelected: (_) => update(() => mode = m)),
        ])),
        TextField(controller: note, maxLength: 200, decoration: InputDecoration(labelText: tr('Note (optional)'))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Save'))),
      ],
    )));
    if (ok != true || !mounted) return;
    final value = double.tryParse(amount.text.replaceAll(',', '').trim());
    if (value == null || !value.isFinite || value <= 0) {
      _message(tr('Enter a valid amount'));
      return;
    }
    try {
      await _db.from('supplier_ledger').insert({
        'supplier': supplier,
        'kind': kind,
        'amount': r2(value),
        if (kind == 'payment') 'mode': mode,
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
      });
      await _load();
    } catch (e) {
      if (mounted) _message(errText(e));
    }
  }

  Future<void> _remove(Map<String, dynamic> row) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('${tr('Delete')} ${money((row['amount'] as num).toDouble())}?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('No'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Yes'))),
      ],
    ));
    if (ok != true) return;
    try {
      final gone = await _db.from('supplier_ledger').delete().eq('id', row['id']).select('id');
      if (gone.isEmpty && mounted) _message(tr('Only the owner can delete this'));
      await _load();
    } catch (e) {
      if (mounted) _message(errText(e));
    }
  }

  Widget _supplier(Map<String, dynamic> s) {
    final id = s['id'] as String;
    final due = _due(id);
    return Card(child: ExpansionTile(
      key: PageStorageKey(id),
      title: Text(s['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text('${tr(due < 0 ? 'Advance paid' : 'To pay')}: ${money(due.abs())}',
          style: TextStyle(color: due > 0 ? kRed : null)),
      children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Wrap(spacing: 8, children: [
          OutlinedButton.icon(onPressed: () => _add(id, 'bill'), icon: const Icon(Icons.receipt_long_outlined), label: Text(tr('Add supplier bill'))),
          FilledButton.icon(onPressed: () => _add(id, 'payment'), icon: const Icon(Icons.payments_outlined), label: Text(tr('Add payment'))),
        ])),
        for (final r in _rows.where((r) => r['supplier'] == id).take(30))
          ListTile(
            dense: true,
            title: Text('${tr(r['kind'] == 'bill' ? 'Bill' : 'Payment')} · ${money((r['amount'] as num).toDouble())}'),
            subtitle: Text([fmtDate(DateTime.parse(r['entry_on'] as String)), r['mode'], r['note']]
                .whereType<String>().join(' · ')),
            trailing: IconButton(tooltip: tr('Delete'), icon: const Icon(Icons.delete_outline), onPressed: () => _remove(r)),
          ),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final total = r2(_suppliers.fold<double>(0, (sum, s) => sum + _due(s['id'] as String)));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Supplier accounts'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: TextButton(onPressed: _load, child: Text('${tr('Try again')} · $_error')))
              : Center(child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 700),
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Text('${tr('Total to pay')}: ${money(total)}', style: Theme.of(context).textTheme.titleLarge),
                    Text(tr('Add the bills you still have to pay, then record each payment.')),
                    const SizedBox(height: 10),
                    if (_suppliers.isEmpty) Text(tr('No suppliers yet. Add one from Stock entries.')),
                    for (final s in _suppliers) _supplier(s),
                  ]))),
    );
  }
}
