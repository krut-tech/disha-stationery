import 'package:flutter/services.dart';
import '../../data/bill_queue.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../udhar/customer_picker.dart';
import 'bill_draft.dart';
import 'bill_review_screen.dart';

const _orange = Color(0xFFFF7A1A);
const _navy = Color(0xFF14142B);
const _palette = [Color(0xFF7C5CFF), Color(0xFF2E9E6B), Color(0xFF2F7DE1), Color(0xFFE0568A), Color(0xFFE09B2D), Color(0xFF16A0A8)];

/// New bill, step 1: pick items fast (category rail + product grid). "Review bill" opens the bill; the rest happens there.
class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});
  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  final _byBarcode = <String, Product>{};
  String _syncMessage = '';

  Future<void> _sync() async {
    try {
      final message = await BillQueue.sync();
      if (!mounted || message == null) return;
      if (message != _syncMessage) setState(() => _syncMessage = message);
      if (message.contains('synced')) await _load();
    } catch (_) {
      if (mounted) setState(() => _syncMessage = 'Device storage check karein. Sync unavailable.');
    }
  }

  final BillDraft _d = BillDraft();
  List<Product> _prods = [];
  List<Category> _cats = [];
  String? _catId; // null = all, '_none' = products without a category
  bool _loading = true;
  String? _err;
  String _q = '';
  final _search = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    final cache = Repo.cachedCatalog;
    if (cache != null) {
      _prods = cache.$1.where((p) => p.active).toList();
      _cats = cache.$2;
      for (final item in _prods) {
        if (item.barcode != null) _byBarcode[item.barcode!] = item;
      }
    }
    _d.addListener(_rebuild);
    _sync();

    _load();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {

    _d.removeListener(_rebuild);
    _d.dispose();
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final (p, cats) = await Repo.catalog();
      if (!mounted) return;
      setState(() {
        _prods = p.where((x) => x.active).toList();
        _cats = cats;
        _byBarcode.clear();
        for (final item in _prods) {
          if (item.barcode != null) _byBarcode[item.barcode!] = item;
        }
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

  void _msg(String? t) {
    if (t == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 2)));
  }

  void _onSearchSubmit(String v) {
    final code = v.trim();
    if (code.isEmpty) return;
    final hit = _byBarcode[code];
    if (hit != null) {
      if (!_d.gst && hit.gstRate > 0) {
        _msg('Pehle GST bill select karo');
        return;
      }
      _msg(_d.add(hit));
      _search.clear();
      setState(() => _q = '');
    }
  }

  Future<void> _pickCustomer() async {
    final c = await pickCustomer(context);
    if (c == null || !mounted) return;
    _msg(_d.setCustomer(c));
  }

  Future<void> _editQty(Product p) async {
    final v = await askNumber(context, '${p.name} - qty', '${_d.qtyOf(p.id)}');
    if (v == null || !mounted) return;
    final q = v.round();
    final i = _d.cart.indexWhere((l) => l.product.id == p.id);
    if (i >= 0) {
      _msg(_d.setQty(_d.cart[i], q));
    } else if (q > 0) {
      _msg(_d.add(p));
      final j = _d.cart.indexWhere((l) => l.product.id == p.id);
      if (j >= 0 && q > 1) _msg(_d.setQty(_d.cart[j], q));
    }
  }

  Future<void> _review() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillReviewScreen(draft: _d)));
    if (mounted) {
      _sync();
      _load();
    }
  }

  Future<void> _confirmClear() async {
    if (_d.cart.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Saare items hata dein?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Nahi')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Haan, hata do')),
        ],
      ),
    );
    if (ok == true) _d.clearCart();
  }

  (List<Product>,String?,bool,String)? _lastFilter;
  List<Product> _filtered = [];
  List<Product> get _results {
    final q = _q.trim().toLowerCase();
    final key = (_prods,_catId,_d.gst,q);
    if (key == _lastFilter) return _filtered;
    _lastFilter = key;
    return _filtered = _prods.where((p) {
      if (!_d.gst && p.gstRate > 0) return false;
      if (_catId == '_none') {
        if (p.categoryId != null) return false;
      } else if (_catId != null && p.categoryId != _catId) {
        return false;
      }
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) || (p.brand ?? '').toLowerCase().contains(q) || (p.barcode ?? '').contains(q);
    }).toList();
  }

  String _initials(String n) {
    final t = n.trim();
    if (t.isEmpty) return '?';
    return t.length == 1 ? t.toUpperCase() : '${t[0].toUpperCase()}${t[1].toLowerCase()}';
  }

  Widget _railItem(String label, String? id, Color color) {
    final sel = _catId == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _catId = id),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: sel ? _navy : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: sel ? _navy : const Color(0xFFE6E2DA)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
              child: Text(_initials(label), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            const SizedBox(height: 6),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: sel ? Colors.white : _navy)),
          ]),
        ),
      ),
    );
  }

  Widget _rail() {
    final hasNone = _prods.any((p) => p.categoryId == null);
    return SizedBox(
      width: 84,
      child: ListView(padding: const EdgeInsets.fromLTRB(8, 0, 4, 8), children: [
        _railItem('All', null, const Color(0xFF7A7A8C)),
        for (var i = 0; i < _cats.length; i++) _railItem(_cats[i].name, _cats[i].id, _palette[i % _palette.length]),
        if (hasNone) _railItem('Other', '_none', const Color(0xFF7A7A8C)),
      ]),
    );
  }

  Widget _productCard(Product p) {
    final q = _d.qtyOf(p.id);
    final sel = q > 0;
    final out = p.stock <= 0;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _msg(_d.add(p)),
      onLongPress: out ? null : () => _editQty(p),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: out ? const Color(0xFFEFEDE8) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: sel ? _orange : const Color(0xFFE6E2DA), width: sel ? 2 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: out ? Colors.black45 : _navy)),
          const SizedBox(height: 2),
          Text(out ? 'Stock khatam' : 'Stock ${p.stock}${_d.gst && p.gstRate > 0 ? ' · GST ${p.gstRate.toStringAsFixed(0)}%' : ''}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: out ? kRed : const Color(0xFF7A7A8C))),
          const Spacer(),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown, child: Text(money(_d.rateFor(p)), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _navy)))),
            if (sel)
              GestureDetector(
                onTap: () => _d.dec(p),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: _orange, borderRadius: BorderRadius.circular(14)),
                  child: Text('× $q', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
          ]),
        ]),
      ),
    );
  }

  Widget _grid() {
    if (_loading && _prods.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_err != null && _prods.isEmpty) return Padding(padding: const EdgeInsets.all(12), child: Text(_err!, style: const TextStyle(color: kRed)));
    final r = _results;
    if (r.isEmpty) return const Center(child: Text('Koi item nahi mila'));
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(4, 0, 12, 12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 210, mainAxisExtent: 118, crossAxisSpacing: 10, mainAxisSpacing: 10),
      itemCount: r.length,
      itemBuilder: (_, i) => _productCard(r[i]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = _d.cart.length;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): _focus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f4): _pickCustomer,
        const SingleActivator(LogicalKeyboardKey.f8): () { if (n > 0) _review(); },
        const SingleActivator(LogicalKeyboardKey.f9): _confirmClear,
      },
      child: Focus(autofocus: true, child: Column(children: [
      if (MediaQuery.sizeOf(context).width >= 760)
        const Text('F2 Search    F4 Customer    F8 Review    F9 Clear'),
      if (_syncMessage.isNotEmpty || _err != null)
        TextButton.icon(onPressed: () { _sync(); _load(); }, icon: const Icon(Icons.sync),
          label: Text([if (_err != null) 'Last loaded stock · Retry', _syncMessage].join(' '))),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _search,
              focusNode: _focus,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search item or scan barcode',
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0xFFE6E2DA))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0xFFE6E2DA))),
              ),
              onChanged: (v) => setState(() => _q = v),
              onSubmitted: _onSearchSubmit,
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: _navy,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                _focus.requestFocus();
                _msg('Barcode scanner se scan karo, ya number likh ke Enter dabao');
              },
              child: const SizedBox(width: 50, height: 50, child: Icon(Icons.qr_code_scanner, color: Colors.white)),
            ),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E2DA))),
          child: ListTile(
            dense: true,
            leading: const CircleAvatar(backgroundColor: Color(0xFFE8EEFF), child: Icon(Icons.person_outline, color: kBlue)),
            title: Text(_d.cust?.name ?? 'Walk-in', style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${_d.cust == null ? 'Bina party (cash)' : [if (_d.cust!.phone != null) _d.cust!.phone!, if (_d.cust!.wholesale) 'Wholesale'].join(' · ')} · ${_d.gst ? 'CGST + SGST' : 'Non-GST'}'),
            trailing: _d.cust == null
                ? const Icon(Icons.chevron_right)
                : IconButton(icon: const Icon(Icons.close), onPressed: () => _msg(_d.setCustomer(null))),
            onTap: _pickCustomer,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 4, 6),
        child: Row(children: [
          Expanded(
            child: SegmentedButton<bool>(
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: true, label: Text('GST bill')),
                ButtonSegment(value: false, label: Text('Non-GST bill')),
              ],
              selected: {_d.gst},
              onSelectionChanged: (s) => _msg(_d.setGst(s.first)),
            ),
          ),
          IconButton(tooltip: 'Stock refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
          IconButton(tooltip: 'Saare items hatao', onPressed: n == 0 ? null : _confirmClear, icon: const Icon(Icons.delete_sweep_outlined)),
        ]),
      ),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _rail(),
          Expanded(child: _grid()),
        ]),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE6E2DA)))),
        child: Row(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('$n item${n == 1 ? '' : 's'}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF7A7A8C))),
            Text(money(_d.total), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _navy)),
          ]),
          const Spacer(),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _navy, minimumSize: const Size(160, 54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))),
            onPressed: n == 0 ? null : _review,
            child: const Text('Review bill', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    ])));
  }
}
