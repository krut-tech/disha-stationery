import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../udhar/customer_picker.dart';
import 'bill_preview_screen.dart';

/// New bill. Stock, GST rule, udhar and credit limit are enforced again on the server.
class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});
  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  bool _gst = false;
  bool _wsale = false; // false = retail rate, true = wholesale rate
  Customer? _cust;
  final List<CartLine> _cart = [];
  List<Product> _prods = [];
  List<Category> _cats = [];
  String? _catId; // null = all, '_none' = products without a category
  bool _loading = true;
  String? _err;
  String _q = '';
  final _search = TextEditingController();
  final _paidCtl = TextEditingController();
  bool _full = true;
  String _mode = 'cash';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _paidCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final p = await Repo.products();
      final cats = await Repo.categories();
      if (!mounted) return;
      setState(() {
        _prods = p.where((x) => x.active).toList();
        _cats = cats;
        if (_catId != null && _catId != '_none' && !cats.any((c) => c.id == _catId)) _catId = null;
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

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  double get _total => r2(_cart.fold<double>(0, (s, l) => s + l.amount));
  double get _paid => _full ? _total : r2(double.tryParse(_paidCtl.text.trim()) ?? 0);
  double get _due => r2(_total - _paid);

  double _rateFor(Product p) => _wsale && p.wholesalePrice != null ? p.wholesalePrice! : p.retailPrice;

  void _repriceCart() {
    for (final l in _cart) {
      l.rate = _rateFor(l.product);
    }
  }

  void _setWsale(bool v) {
    if (v == _wsale) return;
    setState(() {
      _wsale = v;
      _repriceCart();
    });
    if (_cart.isNotEmpty) _msg(v ? 'Wholesale rate lag gaye' : 'Retail rate lag gaye');
  }

  void _add(Product p) {
    if (p.stock <= 0) {
      _msg('${p.name}: stock khatam');
      return;
    }
    final i = _cart.indexWhere((l) => l.product.id == p.id);
    setState(() {
      if (i >= 0) {
        if (_cart[i].qty >= p.stock) {
          _msg('${p.name}: sirf ${p.stock} stock hai');
        } else {
          _cart[i].qty++;
        }
      } else {
        _cart.add(CartLine(p, 1, _rateFor(p)));
      }
    });
  }

  void _onSearchSubmit(String v) {
    final code = v.trim();
    if (code.isEmpty) return;
    final hit = _prods.where((p) => p.barcode != null && p.barcode == code).toList();
    if (hit.length == 1) {
      _add(hit.first);
      _search.clear();
      setState(() => _q = '');
    }
  }

  Future<void> _pickCustomer() async {
    final c = await pickCustomer(context);
    if (c == null || !mounted) return;
    setState(() {
      _cust = c;
      _wsale = c.wholesale;
      _repriceCart();
    });
    if (_cart.isNotEmpty) _msg('${c.wholesale ? 'Wholesale' : 'Retail'} rate lag gaye');
  }

  void _setGst(bool v) {
    if (v == _gst) return;
    var removed = 0;
    setState(() {
      _gst = v;
      if (!v) {
        final before = _cart.length;
        _cart.removeWhere((l) => l.product.gstRate > 0);
        removed = before - _cart.length;
      }
    });
    if (removed > 0) _msg('Non-GST bill me taxed $removed item hata diye');
  }

  Future<double?> _askNumber(String title, String initial, {bool decimal = false}) {
    final c = TextEditingController(text: initial);
    return showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(double.tryParse(c.text.trim())), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _editQty(CartLine l) async {
    final v = await _askNumber('${l.product.name} - qty', '${l.qty}');
    if (v == null) return;
    final q = v.round();
    setState(() {
      if (q <= 0) {
        _cart.remove(l);
      } else if (q > l.product.stock) {
        l.qty = l.product.stock;
        _msg('Sirf ${l.product.stock} stock hai');
      } else {
        l.qty = q;
      }
    });
  }

  Future<void> _editRate(CartLine l) async {
    final v = await _askNumber('${l.product.name} - rate ₹', l.rate.toStringAsFixed(l.rate % 1 == 0 ? 0 : 2), decimal: true);
    if (v == null || v < 0) return;
    setState(() => l.rate = r2(v));
  }

  Future<void> _save() async {
    if (_cart.isEmpty) {
      _msg('Pehle item add karo');
      return;
    }
    if (_paid < 0 || _paid > _total) {
      _msg('Paid amount 0 se bill total ke beech hona chahiye');
      return;
    }
    if (_due > 0 && _cust == null) {
      _msg('Udhar ke liye customer chuno');
      return;
    }
    setState(() => _saving = true);
    try {
      final id = await BillRepo.createBill(
        customerId: _cust?.id,
        isGst: _gst,
        lines: _cart,
        paid: _paid,
        mode: _mode,
        priceType: _wsale ? 'wholesale' : 'retail',
      );
      if (!mounted) return;
      setState(() {
        _cart.clear();
        _paidCtl.clear();
        _full = true;
        _saving = false;
        _cust = null;
        _wsale = false;
      });
      _load();
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillPreviewScreen(billId: id)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Bill nahi bana'),
          content: Text(errText(e)),
          actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Theek hai'))],
        ),
      );
    }
  }

  List<Product> get _results {
    final q = _q.trim().toLowerCase();
    return _prods.where((p) {
      if (!_gst && p.gstRate > 0) return false;
      if (_catId == '_none') {
        if (p.categoryId != null) return false;
      } else if (_catId != null && p.categoryId != _catId) {
        return false;
      }
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          (p.brand ?? '').toLowerCase().contains(q) ||
          (p.barcode ?? '').contains(q);
    }).toList();
  }

  Widget _topControls() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('GST bill'), icon: Icon(Icons.receipt_long)),
            ButtonSegment(value: false, label: Text('Non-GST bill'), icon: Icon(Icons.receipt_outlined)),
          ],
          selected: {_gst},
          onSelectionChanged: (s) => _setGst(s.first),
        ),
        if (!_gst)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Non-GST bill me sirf 0% GST wale items aate hain.', style: TextStyle(fontSize: 12, color: Color(0xFF6B7688))),
          ),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Retail rate'), icon: Icon(Icons.storefront_outlined)),
            ButtonSegment(value: true, label: Text('Wholesale rate'), icon: Icon(Icons.inventory_2_outlined)),
          ],
          selected: {_wsale},
          onSelectionChanged: (s) => _setWsale(s.first),
        ),
        if (_wsale)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Jis item ka wholesale price set nahi, usme retail price lagega.', style: TextStyle(fontSize: 12, color: Color(0xFF6B7688))),
          ),
        const SizedBox(height: 10),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(_cust?.name ?? 'Walk-in customer'),
            subtitle: Text(_cust == null
                ? 'Udhar ya wholesale ke liye customer chuno'
                : [if (_cust!.phone != null) _cust!.phone!, if (_cust!.wholesale) 'Wholesale customer', if (_cust!.balance > 0) 'Baaki ${money(_cust!.balance)}'].join(' · ')),
            trailing: _cust == null
                ? const Icon(Icons.chevron_right)
                : IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      _cust = null;
                      _wsale = false;
                      _repriceCart();
                    }),
                  ),
            onTap: _pickCustomer,
          ),
        ),
      ]);

  Widget _searchBox() => Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Item ka naam ya barcode',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _q = v),
            onSubmitted: _onSearchSubmit,
          ),
        ),
        IconButton(tooltip: 'Stock refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
      ]);

  Widget _catChips() {
    final hasNone = _prods.any((p) => p.categoryId == null);
    Widget chip(String label, String? id) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(label: Text(label), selected: _catId == id, onSelected: (_) => setState(() => _catId = id)),
        );
    return SizedBox(
      height: 40,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        chip('Sab', null),
        for (final c in _cats) chip(c.name, c.id),
        if (hasNone) chip('Bina category', '_none'),
      ]),
    );
  }

  Widget _resultTile(Product p) => ListTile(
        dense: true,
        enabled: p.stock > 0,
        title: Text(p.name),
        subtitle: Text('Stock ${p.stock} ${p.unit}${_gst && p.gstRate > 0 ? ' · GST ${p.gstRate.toStringAsFixed(0)}%' : ''}'),
        trailing: Text(money(_rateFor(p)), style: const TextStyle(fontWeight: FontWeight.w700)),
        onTap: () => _add(p),
      );

  Widget _resultsView() {
    if (_loading) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    if (_err != null) return Padding(padding: const EdgeInsets.all(12), child: Text(_err!, style: const TextStyle(color: kRed)));
    final r = _results;
    if (r.isEmpty) return const Padding(padding: EdgeInsets.all(16), child: Text('Koi item nahi mila'));
    return ListView.builder(itemCount: r.length, itemBuilder: (_, i) => _resultTile(r[i]));
  }

  Widget _lineCard(CartLine l) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.product.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                InkWell(
                  onTap: () => _editRate(l),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text('${money(l.rate)} / ${l.product.unit}  ✎', style: const TextStyle(color: kBlue, fontSize: 13)),
                  ),
                ),
              ]),
            ),
            IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => setState(() {
                if (l.qty <= 1) {
                  _cart.remove(l);
                } else {
                  l.qty--;
                }
              }),
            ),
            InkWell(onTap: () => _editQty(l), child: Padding(padding: const EdgeInsets.all(6), child: Text('${l.qty}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)))),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () => setState(() {
                if (l.qty >= l.product.stock) {
                  _msg('Sirf ${l.product.stock} stock hai');
                } else {
                  l.qty++;
                }
              }),
            ),
            SizedBox(width: 72, child: Text(money(l.amount), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
          ]),
        ),
      );

  List<Widget> _cartWidgets() => [
        const Text('Bill ke items', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (_cart.isEmpty)
          const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Center(child: Text('Abhi koi item nahi. Upar list se item pe tap karo.')))
        else
          for (final l in _cart) _lineCard(l),
        const Divider(height: 24),
        Row(children: [
          const Text('Total', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const Spacer(),
          Text(money(_total), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kBlue)),
        ]),
        if (_gst) const Text('Rate GST samet hai', style: TextStyle(fontSize: 12, color: Color(0xFF6B7688))),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Poora mila')),
            ButtonSegment(value: false, label: Text('Udhar / kuch baaki')),
          ],
          selected: {_full},
          onSelectionChanged: (s) => setState(() => _full = s.first),
        ),
        if (!_full)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextField(
              controller: _paidCtl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Abhi kitna mila (₹)', border: OutlineInputBorder(), isDense: true),
              onChanged: (_) => setState(() {}),
            ),
          ),
        if (!_full && _due > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Udhar baaki: ${money(_due)}', style: const TextStyle(color: kRed, fontWeight: FontWeight.w700)),
          ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final m in const ['cash', 'upi', 'card', 'bank'])
            ChoiceChip(label: Text(m.toUpperCase()), selected: _mode == m, onSelected: (_) => setState(() => _mode = m)),
        ]),
        const SizedBox(height: 14),
        SizedBox(
          height: 50,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kRed),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Bill ban raha hai...' : 'Bill banao ${money(_total)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(height: 24),
      ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 860) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _topControls(),
                const SizedBox(height: 10),
                _searchBox(),
                const SizedBox(height: 6),
                _catChips(),
                const SizedBox(height: 6),
                Expanded(child: Card(margin: EdgeInsets.zero, child: _resultsView())),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(child: ListView(children: _cartWidgets())),
          ]),
        );
      }
      return ListView(padding: const EdgeInsets.all(16), children: [
        _topControls(),
        const SizedBox(height: 10),
        _searchBox(),
        const SizedBox(height: 6),
        _catChips(),
        const SizedBox(height: 6),
        SizedBox(height: 320, child: Card(margin: EdgeInsets.zero, child: _resultsView())),
        const SizedBox(height: 14),
        ..._cartWidgets(),
      ]);
    });
  }
}
