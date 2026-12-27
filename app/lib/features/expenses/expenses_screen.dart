import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/ops_repo.dart';
import '../../data/repo.dart' show errText;

const _cats = ['Rent', 'Bijli', 'Salary', 'Chai-nashta', 'Transport', 'Repair', 'Packing', 'Other'];

/// Daily kharcha, month by month. Staff can add; only the owner can delete.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> with ShopWatch<ExpensesScreen> {
  @override
  void refreshShop() { if (!_loading) _load(); }

  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<Expense> _rows = [];
  bool _loading = true;
  String? _err;

  static const _mn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  double get _total => _rows.fold<double>(0, (s, e) => s + e.amount);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final r = await OpsRepo.expenses(_month, DateTime(_month.year, _month.month + 1));
      if (!mounted) return;
      setState(() {
        _rows = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = errText(e);
        _loading = false;
      });
    }
  }

  void _shift(int d) {
    setState(() => _month = DateTime(_month.year, _month.month + d));
    _load();
  }

  Future<void> _add() async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _AddExpense(),
    );
    if (done == true) _load();
    if (done == false && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Expense pending. Check More > Sync.')));
    }
  }

  Future<void> _delete(Expense e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${tr('Delete')} ${tr(e.category)} ${money(e.amount)}?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('No'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Yes'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await OpsRepo.deleteExpense(e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('Only the owner can delete expenses')}: ${errText(err)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Expenses'))),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: Text(tr('Add expense'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(children: [
            IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(child: Center(child: Text('${_mn[_month.month - 1]} ${_month.year}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)))),
            IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
          ]),
        ),
        Card(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Text(tr('Monthly expenses'), style: TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(money(_total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: kRed)),
            ]),
          ),
        ),
        Expanded(
          child: () {
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (_err != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: const TextStyle(color: kRed))));
            if (_rows.isEmpty) return Center(child: Text(tr('No expenses this month')));
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
              itemCount: _rows.length,
              itemBuilder: (_, i) {
                final e = _rows[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onLongPress: () => _delete(e),
                    title: Text(tr(e.category), style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('${fmtDate(e.spentOn)}${e.note != null ? ' · ${e.note}' : ''}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(money(e.amount), style: const TextStyle(fontWeight: FontWeight.w800)),
                      IconButton(tooltip: tr('Delete'), icon: const Icon(Icons.delete_outline), onPressed: () => _delete(e)),
                    ]),
                  ),
                );
              },
            );
          }(),
        ),
      ]),
    );
  }
}

class _AddExpense extends StatefulWidget {
  const _AddExpense();
  @override
  State<_AddExpense> createState() => _AddExpenseState();
}

class _AddExpenseState extends State<_AddExpense> {
  String _cat = _cats.first;
  DateTime _date = DateTime.now();
  final _amt = TextEditingController();
  final _note = TextEditingController();
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _amt.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2024), lastDate: DateTime.now());
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    final a = double.tryParse(_amt.text.trim());
    if (a == null || a <= 0) {
      setState(() => _err = tr('Enter a valid amount'));
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final confirmed = await OpsRepo.addExpense(date: _date, category: _cat, amount: r2(a), note: _note.text);
      if (mounted) Navigator.of(context).pop(confirmed);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _err = errText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('New expense'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final c in _cats) ChoiceChip(label: Text(tr(c)), selected: _cat == c, onSelected: (_) => setState(() => _cat = c)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _amt, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Amount (₹)'), border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _note, decoration: InputDecoration(labelText: tr('Note (optional)'), border: OutlineInputBorder())),
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.calendar_today), label: Text('${tr('Date')}: ${fmtDate(_date)}')),
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: const TextStyle(color: kRed))),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? tr('Saving…') : tr('Save')),
          ),
        ]),
      ),
    );
  }
}
