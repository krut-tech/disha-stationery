import '../../data/shop_sync.dart';
import 'dart:io' show Platform;
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/language.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repo.dart';

/// Asks before typed changes are thrown away.
Future<bool> confirmDiscard(BuildContext context) async =>
    await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(tr('Close without saving?')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Keep editing'))),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Discard'))),
              ],
            )) ==
    true;

class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key, this.product, required this.categories,this.forSale=false});
  final bool forSale;
  final Product? product;
  final List<Category> categories;
  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

String _n(num? v) {
  if (v == null) return '';
  final d = v.toDouble();
  return d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toString();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.product?.name ?? '');
  late final _packet=TextEditingController(text:_n(widget.product?.packetSize));
  late final _box=TextEditingController(text:_n(widget.product?.boxSize));
  String? _pack(String? v) {
    if(v==null||v.trim().isEmpty)return null;
    final n=int.tryParse(v.trim())??0;
    return n>0&&n<=1000000?null:'Enter 1 to 1000000';
  }
  late final _image = TextEditingController(text:widget.product?.imageUrl ?? '');
  late final _brand = TextEditingController(text: widget.product?.brand ?? '');
  late final _barcode = TextEditingController(text: widget.product?.barcode ?? '');
  late final _hsn = TextEditingController(text: widget.product?.hsn ?? '');
  late final _purchase = TextEditingController(text: _n(widget.product?.purchasePrice));
  late final _mrp = TextEditingController(text: _n(widget.product?.mrp));
  late final _retail = TextEditingController(text: _n(widget.product?.retailPrice));
  late final _wholesale = TextEditingController(text: _n(widget.product?.wholesalePrice));
  late final _stock = TextEditingController(text: widget.product == null ? (widget.forSale?'1':'0') : '${widget.product!.stock}');
  late final _minStock = TextEditingController(text: '${widget.product?.minStock ?? 0}');
  late final _unit = TextEditingController(text: widget.product?.unit ?? 'pcs');
  late String? _cat = widget.product?.categoryId;
  late double _gst = widget.product?.gstRate ?? 0;
  late bool _web = widget.product?.visibleOnWeb ?? !widget.forSale;
  late bool _active = widget.product?.active ?? true;
  bool _saving = false;
  String? _err;

  static const _decimal = TextInputType.numberWithOptions(decimal: true);
  // A rate saved elsewhere must still be selectable here.
  late final _gstRates = {...gstRates, widget.product?.gstRate ?? 0}.toList()..sort();
  bool _dirty = false;
  List<String> _brands = [];

  @override
  void initState() {
    super.initState();
    _loadBrands();
  }

  Future<void> _loadBrands() async {
    try {
      final products = (await Repo.catalog()).$1;
      final names = {for (final p in products) if ((p.brand ?? '').trim().isNotEmpty) p.brand!.trim()}.toList()..sort();
      if (mounted) setState(() => _brands = names);
    } catch (_) { /* Brand can still be typed. */ }
  }

  Future<void> _scanBarcode() async {
    var done = false;
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (ctx) => Scaffold(
      appBar: AppBar(title: Text(tr('Scan barcode'))),
      body: MobileScanner(onDetect: (capture) {
        final value = capture.barcodes.firstOrNull?.rawValue;
        if (value != null && !done && ctx.mounted) {
          done = true;
          Navigator.pop(ctx, value);
        }
      }),
    )));
    if (code != null && mounted) {
      setState(() {
        _barcode.text = code;
        _dirty = true;
      });
    }
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        child: Text(tr(title), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: context.accent)),
      );

  @override
  void dispose() {
    for (final c in [_packet,_box,_name, _image, _brand, _barcode, _hsn, _purchase, _mrp, _retail, _wholesale, _stock, _minStock, _unit]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _nz(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  double? _num(TextEditingController c) => double.tryParse(c.text.trim());

  String? _optNum(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final n = double.tryParse(v.trim());
    return n == null || !n.isFinite || n < 0 ? tr('Enter a number') : null;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _err = null;
    });
    final data = <String, dynamic>{
      'name': _name.text.trim(),
      'category_id': _cat,
      'packet_size':int.tryParse(_packet.text.trim()),'box_size':int.tryParse(_box.text.trim()),
      'image_url':_nz(_image),
      'brand': _nz(_brand),
      'barcode': _nz(_barcode),
      'hsn': _nz(_hsn),
      'gst_rate': _gst,
      'purchase_price': _num(_purchase) ?? 0,
      'mrp': _num(_mrp),
      'retail_price': _num(_retail),
      'wholesale_price': _num(_wholesale),
      'min_stock': int.tryParse(_minStock.text.trim()) ?? 0,
      'unit': _unit.text.trim().isEmpty ? 'pcs' : _unit.text.trim(),
      'visible_on_web': _web,
      'active': _active,
    };
    if (widget.product == null) data['stock'] = int.tryParse(_stock.text.trim()) ?? 0;
    try {
      if(widget.forSale&&widget.product==null){
        final item=await Repo.createForSale(data);
        ShopSync.changed();
        if(mounted)Navigator.of(context).pop(item);
        return;
      }
      final applied=await Repo.saveProduct(data, id: widget.product?.id);
      if(mounted&&!applied) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Edit pending. Check More > Approvals.')));
      Repo.clearCatalog();
      ShopSync.changed();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = errText(e);
          _saving = false;
        });
      }
    }
  }

  Widget _field(String label, TextEditingController c, {TextInputType? kb, String? Function(String?)? v, String? hint, Widget? suffix}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: c,
          keyboardType: kb,
          validator: v,
          decoration: InputDecoration(labelText: tr(label), hintText: hint, suffixIcon: suffix, border: const OutlineInputBorder(), filled: true, fillColor: context.panel),
        ),
      );

  Widget _dd<T>(String label, T value, List<DropdownMenuItem<T>> items, void Function(T?) onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: InputDecorator(
          decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder(), filled: true, fillColor: context.panel),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(value: value, isExpanded: true, items: items, onChanged: onChanged),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isNew = widget.product == null;
    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        final nav = Navigator.of(context);
        if (await confirmDiscard(context) && mounted) nav.pop();
      },
      child: Scaffold(
      appBar: AppBar(title: Text(tr(isNew ? 'Naya product' : 'Product edit'))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_err != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_err!, style: TextStyle(color: context.danger))),
            SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(tr('Save'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
      ),
      body: Form(
        key: _form,
        onChanged: () {
          if (!_dirty) setState(() => _dirty = true);
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              _section('Basic details'),
              _field('Product ka naam *', _name, v: (v) => (v == null || v.trim().isEmpty) ? tr('Name is required') : null),
              _field('Product image URL (optional)',_image,v:(v) {
                if (v==null || v.trim().isEmpty) return null;
                final uri=Uri.tryParse(v.trim());
                return uri!=null && uri.scheme=='https' && uri.host.isNotEmpty ? null : 'Use an HTTPS image link';
              }),
              _dd<String?>(
                'Category',
                _cat,
                [
                  DropdownMenuItem<String?>(value: null, child: Text(tr('None'))),
                  for (final c in widget.categories) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
                ],
                (v) => setState(() {
                  _cat = v;
                  _dirty = true;
                }),
              ),
              Row(children: [
                Expanded(child: _field('Brand', _brand, suffix: _brands.isEmpty ? null : PopupMenuButton<String>(
                  icon: const Icon(Icons.arrow_drop_down),
                  onSelected: (v) => setState(() {
                    _brand.text = v;
                    _dirty = true;
                  }),
                  itemBuilder: (_) => [for (final v in _brands) PopupMenuItem(value: v, child: Text(v))],
                ))),
                const SizedBox(width: 12),
                Expanded(child: _field('Barcode', _barcode, suffix: !Platform.isAndroid ? null : IconButton(
                  tooltip: tr('Scan barcode'), icon: const Icon(Icons.qr_code_scanner), onPressed: _scanBarcode))),
              ]),
              _section('Price and GST'),
              Row(children: [
                Expanded(child: _field('HSN code', _hsn, kb: TextInputType.number)),
                const SizedBox(width: 12),
                Expanded(
                  child: _dd<double>(
                    'GST %',
                    _gst,
                    [for (final g in _gstRates) DropdownMenuItem(value: g, child: Text('${g.toStringAsFixed(0)}%'))],
                    (v) => setState(() {
                      _gst = v ?? 0;
                      _dirty = true;
                    }),
                  ),
                ),
              ]),
              if (_gst == 0)
                Padding(
                  padding: EdgeInsets.only(bottom: 14),
                  child: Text(tr('Items with 0% GST appear on the bill of supply.'), style: TextStyle(color: context.hint, fontSize: 12)),
                ),
              Row(children: [
                Expanded(child: _field('Kharid rate', _purchase, kb: _decimal, v: _optNum)),
                const SizedBox(width: 12),
                Expanded(child: _field('MRP', _mrp, kb: _decimal, v: _optNum)),
              ]),
              Row(children: [
                Expanded(
                  child: _field('Retail rate *', _retail, kb: _decimal, v: (v) {
                    final n = double.tryParse((v ?? '').trim());
                    return (n == null || !n.isFinite || n <= 0) ? tr('Enter a price') : null;
                  }),
                ),
                const SizedBox(width: 12),
                Expanded(child: _field('Wholesale rate', _wholesale, kb: _decimal, v: _optNum)),
              ]),
              _section('Stock and packing'),
              Row(children: [
                if (isNew)
                  Expanded(
                    child: _field('Shuru ka stock', _stock, kb: TextInputType.number, v: (v) {
                      final n = int.tryParse((v ?? '').trim());
                      return (n == null || n < 0) ? tr('Enter a whole number') : null;
                    }),
                  ),
                if (isNew) const SizedBox(width: 12),
                Expanded(
                  child: _field('Min stock (alert)', _minStock, kb: TextInputType.number, v: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    return (n == null || n < 0) ? tr('Enter a whole number') : null;
                  }),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dd<String>(
                    'Unit',
                    _unit.text,
                    [
                      for (final u in {'pcs','packet','box','dozen','ream','set','roll','sheet','bundle','pair',_unit.text})
                        DropdownMenuItem(value: u, child: Text(u))
                    ],
                    (v) => setState(() {
                      _unit.text = v ?? 'pcs';
                      _dirty = true;
                    }),
                  ),
                ),
              ]),
              const Text('For piece stock use pcs. Rates and opening stock are per piece. A dozen is 12 pieces.'),
              const SizedBox(height:12),
              Row(children:[
                Expanded(child:_field('Pieces / packet',_packet,kb:TextInputType.number,v:_pack)),
                const SizedBox(width:12),
                Expanded(child:_field('Pieces / box',_box,kb:TextInputType.number,v:_pack)),
              ]),
              if (!isNew)
                Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(tr('Tap the quantity in the stock list to record an adjustment.'), style: TextStyle(color: context.hint, fontSize: 12)),
                ),
              _section('Website'),
              SwitchListTile(value: _web, onChanged: (v) => setState(() {
                _web = v;
                _dirty = true;
              }), title: Text(tr('Website par dikhao'))),
              SwitchListTile(value: _active, onChanged: (v) => setState(() {
                _active = v;
                _dirty = true;
              }), title: Text(tr('Product chalu hai'))),
            ]),
          ),
        ),
      ),
    ));
  }
}
