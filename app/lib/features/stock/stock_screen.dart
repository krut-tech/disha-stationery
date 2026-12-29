import '../../core/counter_preferences.dart';
import 'receipt_scan.dart';
import '../../core/outline_icon.dart';
import '../../core/language.dart';
import '../../core/packs.dart';
import 'operations.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../data/bill_models.dart' show money;
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import 'product_form_screen.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> with ShopWatch<StockScreen> {
  @override
  void refreshShop() { if (!_loading) _load(); }

  List<Product> _all = [];
  List<Category> _cats = [];
  bool _loading = true;
  String? _err;
  String _q = '';
  String _initialFilter=counterPrefs.stockFilter;
  String _filter=counterPrefs.stockFilter;
  String? _category;
  @override
  void dispose(){
    counterPrefs.removeListener(_preferencesChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    counterPrefs.addListener(_preferencesChanged);
    final cached = Repo.cachedCatalog;
    if (cached != null) {
      _all = cached.$1;
      _cats = cached.$2;
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final (p, c) = await Repo.catalog();
      if (!mounted) return;
      setState(() {
        _all = p;
        _cats = c;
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

  List<Product> get _shown {
    final q = _q.trim().toLowerCase();
    return _all.where((p) {
      if (_category != null && p.categoryId != _category) return false;
      if (_filter == 'empty' && (!p.active || p.stock>0)) return false;
      if (_filter == 'low' && !p.isLow) return false;
      if (_filter == 'hidden' && (p.visibleOnWeb || !p.active)) return false;
      if (_filter == 'inactive' && p.active) return false;
      if (_filter == 'all' && !p.active) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          (p.brand ?? '').toLowerCase().contains(q) ||
          (p.barcode ?? '').toLowerCase().contains(q);
    }).toList();
  }

  String get _summary {
    final active = _all.where((p) => p.active);
    final value = active.fold<double>(0, (s, p) => s + (p.stock > 0 ? p.stock * p.purchasePrice : 0));
    return ['${active.length} ${tr('items')}', if (value > 0) '${tr('Stock value')} ${money(value)}'].join(' · ');
  }

  int _count(String filter) => _all.where((p) => p.active &&
      (filter == 'all' || (filter == 'low' ? p.isLow : p.stock <= 0))).length;

  /// Green = enough, amber = running low, red = finished.
  (Color, Color) _tone(Product p) => p.stock <= 0 ? context.tone(kRedSoft, kRedText)
      : p.isLow ? context.tone(kAmberSoft, kAmber) : context.tone(kGreenSoft, sea);

  String _catName(String? id) {
    for (final c in _cats) {
      if (c.id == id) return c.name;
    }
    return '';
  }

  Future<void> _openForm(Product? p) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductFormScreen(product: p, categories: _cats)),
    );
    if (saved == true) _load();
  }

  bool grid=counterPrefs[Opt.stockView]=='Grid';
  String _view=counterPrefs[Opt.stockView];
  void _preferencesChanged(){
    setState((){
      if(_view!=counterPrefs[Opt.stockView]){
        _view=counterPrefs[Opt.stockView];
        grid=_view=='Grid';
      }
      if(_initialFilter!=counterPrefs.stockFilter){
        _initialFilter=counterPrefs.stockFilter;
        _filter=_initialFilter;
      }
    });
  }

  Future<void> _adjust(Product p) async {
    String? pack; final qty = TextEditingController();
    var mode = 'add';
    var reason = 'Purchase';
    String? err;
    var busy = false;
    var confirmed = false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(p.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            PackPicker(p,pack,(v)=>setS(()=>pack=v)),
            Text('${tr('Current stock')}: ${p.stock} ${p.unit}', style: TextStyle(color: context.hint)),
            const SizedBox(height: 14),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value:'count',label:Text(tr('Count'))),
                ButtonSegment(value: 'add', label: Text(tr('Stock badhao'))),
                ButtonSegment(value: 'remove', label: Text(tr('Stock ghatao'))),
              ],
              selected: {mode},
              onSelectionChanged: (s) => setS((){
                mode = s.first;
                reason = mode=='remove' ? 'Damage' : 'Purchase';
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: qty,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('Quantity'), border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            if(mode!='count')InputDecorator(
              decoration: InputDecoration(labelText: tr('Wajah'), border: OutlineInputBorder()),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: reason,
                  isExpanded: true,
                  items: (mode=='remove'
                      ? const ['Damage', 'Lost', 'Return', 'Count correction', 'Other']
                      : const ['Purchase', 'Return', 'Count correction', 'Other'])
                      .map((r) => DropdownMenuItem(value: r, child: Text(tr(r))))
                      .toList(),
                  onChanged: (v) => setS(() => reason = v ?? reason),
                ),
              ),
            ),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: TextStyle(color: context.danger))),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final n = int.tryParse(qty.text.trim());
                      if (n == null || n < 0 || n>2147483647 || (n==0&&mode!='count')) {
                        setS(() => err = tr('Enter a valid quantity'));
                        return;
                      }
                      setS(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        final units=n*(p.packs[pack]??1);
                        final delta=mode=='count'?units-p.stock:mode=='add'?units:-units;
                        if(delta==0||p.stock+delta<0||p.stock+delta>2147483647){
                          setS((){busy=false;err=tr(delta==0?'No change':'Check quantity and available stock');});return;
                        }
                        final ok=await showDialog<bool>(context:ctx,builder:(dialog)=>AlertDialog(
                          title:Text(p.name),content:Text('${p.stock} → ${p.stock+delta} ${p.unit}'),
                          actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:Text(tr('Cancel'))),
                          FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:Text(tr('Confirm')))]));
                        if(!ctx.mounted)return;
                        if(ok!=true){setS(()=>busy=false);return;}
                        confirmed = await Repo.adjustStock(p,delta,'${mode=="count"?"Count correction":reason} · $n ${pack??p.unit}');
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if(!ctx.mounted)return;
                        setS(() {
                          err = errText(e);
                          busy = false;
                        });
                      }
                    },
              child: Text(tr('Save')),
            ),
          ]),
        ),
      ),
    );
    if (ok == true && mounted) {
      if (confirmed) {
        _load();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Stock pending. Check More > Sync.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final items = _shown;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(null),
        icon: const Icon(Icons.add),
        label: Text(tr('Product')),
      ),
      body: Column(children: [
        if (_err != null && _all.isNotEmpty) TextButton(onPressed:_load,child:const Text("Last loaded stock · Retry")),
        if (_all.isNotEmpty) Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
          child: Align(alignment: Alignment.centerLeft, child: Text(_summary,
            style: TextStyle(fontSize: 12.5, color: context.hint))),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: InputDecoration(
              suffixIcon:IconButton(icon:OutlineIcon(grid?Icons.view_list:Icons.grid_view),tooltip:tr('Grid / list'),onPressed:()=>setState(()=>grid=!grid)),
              hintText: tr('Naam, brand ya barcode search karo'),
              prefixIcon: const OutlineIcon(Icons.search),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            FilledButton.tonalIcon(
              icon:const OutlineIcon(Icons.qr_code_scanner),label:Text(tr('Scan purchase bill')),
              onPressed:_loading||_err!=null?null:()async{
                final saved=await Navigator.push<bool>(context,MaterialPageRoute(
                  builder:(_)=>ReceiptScan(_all,_cats)));
                if(!mounted||saved!=true)return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Stock updated'))));
                await _load();
              }),
            TextButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const ShopOperations())),
              icon:const Icon(Icons.move_to_inbox_outlined),label:Text(tr('Entries'))),
            if (_cats.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: tr('Category'),
                onSelected: (v) => setState(() => _category = v.isEmpty ? null : v),
                itemBuilder: (_) => [
                  PopupMenuItem(value: '', child: Text(tr('All categories'))),
                  for (final c in _cats) PopupMenuItem(value: c.id, child: Text(c.name)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Chip(
                    avatar: const Icon(Icons.filter_list, size: 18),
                    label: Text(_category == null ? tr('Category') : _catName(_category)),
                  ),
                ),
              ),
            for (final f in const [('all', 'Sab'), ('empty','Out of stock'), ('low', 'Low stock'), ('hidden', 'Website pe hidden'), ('inactive', 'Band')])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(const ['all','low','empty'].contains(f.$1) && _all.isNotEmpty ? '${tr(f.$2)}  ${_count(f.$1)}' : tr(f.$2)),
                  showCheckmark: false,
                  selected: _filter == f.$1,
                  onSelected: (_) => setState(() => _filter = f.$1),
                ),
              ),
          ]),
        ),
        Expanded(
          child: _loading && _all.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _err != null && _all.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text('${tr('Could not load stock')}:\n$_err', textAlign: TextAlign.center, style: TextStyle(color: context.danger)),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child: Text(tr('Try again'))),
                        ]),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: items.isEmpty
                          ? ListView(children: [
                              const SizedBox(height: 60),
                              EmptyState(tr('No products found. Tap + Product to add one.'), action: FilledButton.icon(
                                onPressed: () => _openForm(null), icon: const Icon(Icons.add), label: Text(tr('Naya product')))),
                            ])
                          : grid?GridView.builder(padding:const EdgeInsets.fromLTRB(10,8,10,90),
                              gridDelegate:SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:230,mainAxisExtent:context.tall(220)),
                              itemCount:items.length,itemBuilder:(_,i){
                                final p=items[i];
                                return Card(child:InkWell(onTap:()=>_openForm(p),child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[
                                  Expanded(child:productImage(p,80)),
                                  Text(p.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),
                                  Text(money(p.retailPrice)),
                                  Row(children:[IconButton(tooltip:tr('Generate / print barcode'),onPressed:()=>barcodeLabel(context,p),icon:const OutlineIcon(Icons.qr_code_2)),
                                    Expanded(child:TextButton(onPressed:()=>_adjust(p),child:FittedBox(child:Text('${p.stock} ${p.unit}'))))]),
                                ]))));
                              }):ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                              itemCount: items.length,
                              itemBuilder: (c, i) {
                                final p = items[i];
                                final cat = _catName(p.categoryId);
                                final sub = [if ((p.brand ?? '').isNotEmpty) p.brand!, if (cat.isNotEmpty) cat, money(p.retailPrice)].join(' · ');
                                final (soft, strong) = _tone(p);
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.only(left: 8, right: 12),
                                    onTap: () => _openForm(p),
                                    leading: IconButton(tooltip:tr('Generate / print barcode'),
                                      icon:(p.imageUrl??'').startsWith('https://')?Badge(
                                        label:const OutlineIcon(Icons.qr_code_2,size:12),backgroundColor:context.panel,
                                        child:productImage(p,32)):OutlineIcon(Icons.qr_code_2,color:context.hint),
                                      onPressed:()=>barcodeLabel(context,p)),
                                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                    subtitle: Text(p.isLow && p.active
                                      ? '$sub · Reorder ${p.minStock > 0 ? p.minStock * 2 - p.stock : 1} ${p.unit}'
                                      : '$sub · GST ${p.gstRate}%',
                                      style: TextStyle(fontSize: 12,
                                        color: p.stock <= 0 || p.isLow ? strong : context.hint)),
                                    trailing: InkWell(
                                      onTap: () => _adjust(p),
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        constraints: const BoxConstraints(minWidth: 58, minHeight: 48),
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
                                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                                          Text('${p.stock}', style: heading(17, color: strong)),
                                          Text(p.unit, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: strong)),
                                        ]),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
        ),
      ]),
    );
  }
}
