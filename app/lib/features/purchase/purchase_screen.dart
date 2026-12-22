import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/ops_repo.dart';
import '../../data/repo.dart';

bool _isPcs(String u) => const ['pcs', 'pc', 'piece', 'pieces', 'nos'].contains(u.trim().toLowerCase());

String _rs(double v) => '\u20B9${v.toStringAsFixed(2)}';

class _Line {
  _Line(this.p, this.qty, this.pack, this.price);
  final Product p;
  int qty;
  String pack;
  double price; // per pack

  int get factor => _isPcs(p.unit) ? (pack == 'Dozen' ? 12 : 1) : 1;
  double get amount => qty * price;

  Map<String, dynamic> toMap() => {
        'id': p.id,
        'name': p.name,
        'stock': p.stock,
        'oldCost': p.purchasePrice,
        'unit': p.unit,
        'pack': pack,
        'quantity': qty,
        'factor': factor,
        'price': double.parse(price.toStringAsFixed(2)),
      };
}

/// Supplier purchase bill for existing products. Stock and purchase price update on the server.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key});
  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  final _supplier = TextEditingController();
  final _invoice = TextEditingController();
  DateTime _day = DateTime.now();
  final List<_Line> _lines = [];
  List<Product> _products = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _supplier.dispose();
    _invoice.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    try {
      final p = await Repo.products();
      if (!mounted) return;
      setState(() => _products = p.where((e) => e.active).toList());
    } catch (e) {
      _msg('Products load nahi hue: ${errText(e)}');
    }
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  double get _total => _lines.fold(0.0, (a, l) => a + l.amount);

  Future<Product?> _pick() async {
    final q = TextEditingController();
    return showDialog<Product>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final s = q.text.trim().toLowerCase();
        final list = _products.where((p) => s.isEmpty || p.name.toLowerCase().contains(s) || (p.barcode ?? '').contains(s)).take(60).toList();
        return AlertDialog(
          title: const Text('Item chuno'),
          content: SizedBox(
            width: 420,
            height: 420,
            child: Column(children: [
              TextField(
                controller: q,
                autofocus: true,
                onChanged: (_) => set(() {}),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Naam ya barcode', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('Kuch nahi mila'))
                    : ListView(children: [
                        for (final p in list)
                          ListTile(
                            dense: true,
                            title: Text(p.name),
                            subtitle: Text('Stock ${p.stock} ${p.unit}'),
                            onTap: () => Navigator.of(ctx).pop(p),
                          ),
                      ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Band'))],
        );
      }),
    );
  }

  Future<_Line?> _lineDialog(Product p, {_Line? old}) {
    final qty = TextEditingController(text: '${old?.qty ?? 1}');
    final price = TextEditingController(
        text: old != null ? '${old.price}' : (p.purchasePrice > 0 ? '${p.purchasePrice}' : ''));
    var pack = old?.pack ?? (_isPcs(p.unit) ? 'Piece' : p.unit);
    return showDialog<_Line>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(p.name),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_isPcs(p.unit))
              Wrap(spacing: 8, children: [
                for (final k in const ['Piece', 'Dozen'])
                  ChoiceChip(label: Text(k), selected: pack == k, onSelected: (_) => set(() => pack = k)),
              ])
            else
              Text('Unit: ${p.unit}'),
            const SizedBox(height: 10),
            TextField(controller: qty, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Kitne $pack', border: const OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 10),
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Kharid rate (1 $pack ka)', prefixText: '\u20B9 ', border: const OutlineInputBorder(), isDense: true)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final q = int.tryParse(qty.text.trim());
                final pr = double.tryParse(price.text.trim());
                if (q == null || q < 1 || pr == null || pr <= 0) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Quantity aur rate sahi likho')));
                  return;
                }
                Navigator.of(ctx).pop(_Line(p, q, pack, pr));
              },
              child: const Text('Theek hai'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _add() async {
    final p = await _pick();
    if (p == null) return;
    if (_lines.any((l) => l.p.id == p.id)) {
      _msg('Ye item pehle se list me hai. Usko tap karke badlo.');
      return;
    }
    final l = await _lineDialog(p);
    if (l != null) setState(() => _lines.add(l));
  }

  Future<void> _edit(int i) async {
    final l = await _lineDialog(_lines[i].p, old: _lines[i]);
    if (l != null) setState(() => _lines[i] = l);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)));
    if (d != null) setState(() => _day = d);
  }

  Future<void> _save() async {
    if (_supplier.text.trim().isEmpty || _invoice.text.trim().isEmpty) {
      _msg('Supplier ka naam aur bill number likho');
      return;
    }
    if (_lines.isEmpty) {
      _msg('Kam se kam ek item jodo');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stock me jodein?'),
        content: Text('${_lines.length} item, kul ${_rs(_total)}.\nStock badh jayega aur kharid rate update hoga. Ye wapas nahi hota.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Nahi')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Haan, jodo')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _saving = true);
    try {
      await OpsRepo.receiveInvoice(supplier: _supplier.text, invoice: _invoice.text, day: _day, items: [for (final l in _lines) l.toMap()]);
      if (!mounted) return;
      _msg('Stock jud gaya');
      Navigator.of(context).pop();
    } catch (e) {
      _msg('Nahi hua: ${errText(e)}');
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kharidi (Purchase)')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        TextField(controller: _supplier, decoration: const InputDecoration(labelText: 'Supplier ka naam', border: OutlineInputBorder(), isDense: true)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: _invoice, decoration: const InputDecoration(labelText: 'Supplier bill no.', border: OutlineInputBorder(), isDense: true))),
          const SizedBox(width: 10),
          OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event, size: 18), label: Text('${_day.day}/${_day.month}/${_day.year}')),
        ]),
        const SizedBox(height: 14),
        for (var i = 0; i < _lines.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              onTap: () => _edit(i),
              title: Text(_lines[i].p.name, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${_lines[i].qty} ${_lines[i].pack} \u00D7 ${_rs(_lines[i].price)} = ${_rs(_lines[i].amount)}'),
              trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _lines.removeAt(i))),
            ),
          ),
        OutlinedButton.icon(onPressed: _products.isEmpty ? null : _add, icon: const Icon(Icons.add), label: const Text('Item jodo')),
        const SizedBox(height: 14),
        Text('Kul: ${_rs(_total)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kRed, minimumSize: const Size.fromHeight(48)),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Ruko...' : 'Stock me jodo'),
        ),
        const SizedBox(height: 8),
        const Text('Naya item abhi Stock screen se banao, phir yahan chuno.', style: TextStyle(fontSize: 12, color: Color(0xFF6B7688))),
      ]),
    );
  }
}
