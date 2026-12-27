import '../../core/counter_preferences.dart';
import '../../core/outline_icon.dart';
import '../../core/language.dart';
import '../../core/packs.dart';
import 'dart:convert';
import '../../data/bill_repo.dart';
import '../../data/shop_sync.dart';
import 'dart:io' show Platform;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:flutter/services.dart';
import '../../data/bill_queue.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../udhar/customer_picker.dart';
import 'bill_draft.dart';
import 'bill_preview_screen.dart';
import '../stock/product_form_screen.dart';
import 'bill_review_screen.dart';

const _orange = Color(0xFFFF7A1A);
const _navy = Color(0xFF14142B);
const _palette = [Color(0xFF7C5CFF), Color(0xFF2E9E6B), Color(0xFF2F7DE1), Color(0xFFE0568A), Color(0xFFE09B2D), Color(0xFF16A0A8)];

/// New bill, step 1: pick items fast (category rail + product grid). "Review bill" opens the bill; the rest happens there.
class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key,this.canCreate=false});
  final bool canCreate;
  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> with ShopWatch<BillingScreen> {
  @override
  void refreshShop() { if (!_loading) _load(); }

  final _byBarcode = <String, Product>{};
  String _syncMessage = '';

  Future<void> _sync() async {
    try {
      final message = await BillQueue.sync();
      if (!mounted || message == null) return;
      if (message != _syncMessage) setState(() => _syncMessage = message);
      if (message.contains('synced')) await _load();
    } catch (_) {
      if (mounted) setState(() => _syncMessage = tr('Sync unavailable. Check device storage.'));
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
    counterPrefs.addListener(_preferencesChanged);
    final cache = Repo.cachedCatalog;
    if (cache != null) {
      _prods = cache.$1.where((p) => p.active).toList();
      _cats = cache.$2;
      for (final item in _prods) {
        if (item.barcode != null) _byBarcode[item.barcode!] = item;
      }
    }
    _d.beforeSubmit=_beforeSubmit;
    for(final c in [_d.paidCtl,_d.walkInCtl,_d.upiCtl]){c.addListener(_persist);}
    _d.addListener(_rebuild);
    _sync();

    _load();
  }

  void _rebuild() {
    _persist();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {

    _d.removeListener(_rebuild);
    _d.dispose();
    _search.dispose();
    _focus.dispose();
    counterPrefs.removeListener(_preferencesChanged);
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
      if(!recovered&&_d.cart.isEmpty)await _hold(automatic:true);
    } catch (e) {
      if (!mounted) return;
      if(!recovered&&_prods.isNotEmpty)await _hold(automatic:true);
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
        _msg(tr('Select GST billing first'));
        return;
      }
      final error=_d.add(hit);
      if(error==null){
        if(counterPrefs.enabled(Opt.scanSound))SystemSound.play(SystemSoundType.click);
        if(counterPrefs.enabled(Opt.vibration))HapticFeedback.selectionClick();
      }
      _msg(error);
      _search.clear();
      setState(() => _q = '');
      // Keep the box ready for the next USB scan.
      _focus.requestFocus();
    } else if (RegExp(r'^\d{6,}$').hasMatch(code)) {
      _msg('${tr('Barcode not found')}: $code');
      _focus.requestFocus();
      _search.selection = TextSelection(baseOffset: 0, extentOffset: _search.text.length);
    }
  }

  Future<void> _scan() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      _focus.requestFocus();
      _msg('Scan with a USB scanner or enter the barcode and press Enter.');
      return;
    }
    var read = false;
    final code = await Navigator.of(context).push<String>(MaterialPageRoute(builder:(ctx)=>Scaffold(
      appBar:AppBar(title:Text(tr('Scan product barcode'))),
      body:MobileScanner(onDetect:(capture){
        if (read || capture.barcodes.isEmpty || !ctx.mounted || ModalRoute.of(ctx)?.isCurrent!=true) return;
        final value=capture.barcodes.first.rawValue?.trim();
        if (value==null || value.isEmpty) return;
        read=true;
        Navigator.pop(ctx,value);
      }),
    )));
    if (code==null || !mounted) return;
    if (!_byBarcode.containsKey(code)) {
      _msg(tr('Barcode not found. Check stock.'));
      return;
    }
    _onSearchSubmit(code);
  }

  Future<void> _quick(String action)async{
    try{
      if(action=='last'){
        final bills=await BillRepo.recentBills();
        if(!mounted)return;
        if(bills.isEmpty){_msg(tr('No matches'));return;}
        await Navigator.push(context,MaterialPageRoute(builder:(_)=>BillPreviewScreen(billId:bills.first.id)));
        return;
      }
      if(action=='new'){
        final saved=await Navigator.push<Product>(context,MaterialPageRoute(builder:(_)=>ProductFormScreen(categories:_cats,forSale:true)));
        if(saved!=null&&mounted){
          if(saved.gstRate>0&&!_d.gst){_d.setGst(true);_msg(tr('GST bill'));}
          _msg(_d.add(saved));
          await _load();
        }
        return;
      }
      final price=int.tryParse(action);
      final Map<String,int> sold={};
      if(price==null){
        final rows=await BillRepo.topItems();
        if(!mounted)return;
        for(final row in rows){sold[row['id']]=row['units'];}
      }
      final matches=_prods.where((p)=>p.stock>0&&(_d.gst||p.gstRate==0)&&
        (price==null?sold.containsKey(p.id):_d.rateFor(p)==price)).toList()
        ..sort((a,b)=>(sold[b.id]??0).compareTo(sold[a.id]??0));
      if(matches.isEmpty){_msg(tr('No matches'));return;}
      final selected=await showModalBottomSheet<Product>(context:context,showDragHandle:true,
        builder:(ctx)=>SafeArea(child:ListView.builder(shrinkWrap:true,itemCount:matches.length,itemBuilder:(_,i){
          final p=matches[i];
          return ListTile(title:Text(p.name),subtitle:Text('${p.stock} ${p.unit}'),
            trailing:Text(money(_d.rateFor(p))),onTap:()=>Navigator.pop(ctx,p));
        })));
      if(selected!=null&&mounted)_msg(_d.add(selected));
    }catch(e){if(mounted)_msg(errText(e));}
  }

  Future<void> _pickCustomer() async {
    final c = await pickCustomer(context);
    if (c == null || !mounted) return;
    _msg(_d.setCustomer(c));
  }

  Future<void> _editQty(Product p) async {
    String? pack;
    if(p.packs.length>1){
      pack=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(title:Text(p.name),children:[
        for(final e in p.packs.entries)SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,e.key),
          child:Text('${e.key} × ${e.value} ${p.unit}')),
      ]));
      if(pack==null||!mounted)return;
    }
    final factor=p.packs[pack]??1;
    final v = await askNumber(context,'${pack??p.unit} × $factor',factor==1?'${_d.qtyOf(p.id)}':'1');
    if (v == null || !mounted) return;
    if(!v.isFinite||v<0||v!=v.round()||v*factor>p.stock){_msg(tr('Check quantity and available stock'));return;}
    final q = v.round()*factor;
    final i = _d.cart.indexWhere((l) => l.product.id == p.id);
    if (i >= 0) {
      _msg(_d.setQty(_d.cart[i], q));
    } else if (q > 0) {
      _msg(_d.add(p));
      final j = _d.cart.indexWhere((l) => l.product.id == p.id);
      if (j >= 0 && q > 1) _msg(_d.setQty(_d.cart[j], q));
    }
  }

  Future<void> _quickPay()async{
    final id=await showModalBottomSheet<String>(context:context,useSafeArea:true,isScrollControlled:true,
      enableDrag:false,isDismissible:false,builder:(_)=>BillReviewScreen(draft:_d,quick:true));
    if(!mounted||id==null)return;
    _search.clear();
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(
      content:Text(tr(id=='pending'?'Bill pending. Do not recreate it. Check Bills after sync.':'Bill saved')),
      action:id=='pending'?null:SnackBarAction(label:tr('View bill'),onPressed:(){
        if(mounted)Navigator.push(context,MaterialPageRoute(builder:(_)=>BillPreviewScreen(billId:id)));
      })));
    _load();
  }

  Future<void> _review() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillReviewScreen(draft: _d)));
    if (mounted) {
      _sync();
      _load();
    }
  }

  late final String _key='draft_${BillQueue.prefix}';
  bool recovered=false;
  Future<void> writes=Future.value();
  void _persist(){
    if(!recovered||_d.submitting)return;
    final encoded=_d.cart.isEmpty?null:_d.snapshot();
    final key=_key;
    writes=writes.then((_)=>encoded==null?BillQueue.storage.delete(key:key):
      BillQueue.storage.write(key:key,value:encoded)).catchError((Object e){
        if(mounted)_msg('Draft storage unavailable');
      });
  }
  Future<void> _beforeSubmit()async{
    await writes;
    // The durable queue takes ownership before the draft is removed.
  }

  bool holding=false;
  Future<void> _hold({bool automatic=false}) async {
    if(holding)return;
    setState(()=>holding=true);
    try{
      final prefix='hold_${BillQueue.prefix}';
      var key=automatic?_key:'${prefix}${DateTime.now().microsecondsSinceEpoch}';
      if(!automatic && _d.cart.isEmpty){
        final held=(await BillQueue.storage.readAll()).entries.where((e)=>e.key.startsWith(prefix)).toList()
          ..sort((a,b)=>b.key.compareTo(a.key));
        if(!mounted)return;
        if(held.isEmpty){_msg(tr('No held bill'));return;}
        final chosen=await showModalBottomSheet<String>(context:context,showDragHandle:true,
          builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,children:[
            for(final entry in held)Builder(builder:(_){
              final data=jsonDecode(entry.value);
              final items=data['items'] as List;
              final p=_prods.where((p)=>p.id==items.first[0]).firstOrNull;
              return ListTile(title:Text(data['customerName']??(data['name']==''?tr('Walk-in'):data['name'])),
                subtitle:Text('${p?.name??"—"} · ${items.length} · ${data["time"]??""}'),
                trailing:Row(mainAxisSize:MainAxisSize.min,children:[
                  Text(money(data['sum']??0)),
                  IconButton(tooltip:tr('Delete'),icon:const Icon(Icons.delete_outline),
                    onPressed:()=>Navigator.pop(ctx,'delete:${entry.key}')),
                ]),onTap:()=>Navigator.pop(ctx,entry.key));
            }),
          ])));
        if(chosen==null||!mounted)return;
        if(chosen.startsWith('delete:')){
          final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
            title:Text(tr('Delete held bill?')),actions:[
              TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
              FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Delete')))]));
          if(yes==true)await BillQueue.storage.delete(key:chosen.substring(7));
          return;
        }
        key=chosen;
      }
      final saved=await BillQueue.storage.read(key:key);
      if(!mounted)return;
      if(_d.cart.isNotEmpty){
        if(automatic||saved!=null)return;
        await BillQueue.storage.write(key:key,value:jsonEncode({...jsonDecode(_d.snapshot()) as Map,'customerName':_d.cust?.name,'sum':_d.total,'time':fmtDateTime(DateTime.now())}));
        if(mounted){_d.reset();_msg(tr('Bill held. Tap Resume on an empty cart.'));}
      }else{
        if(saved==null){if(!automatic)_msg(tr('No held bill'));return;}
        final data=jsonDecode(saved);
        final customer=data['customer']==null?null:await BillRepo.customer(data['customer']);
        if(!mounted)return;
        _d.restore(data,_prods,customer);
        if(!automatic){await writes;if(await BillQueue.storage.read(key:_key)==_d.snapshot())await BillQueue.storage.delete(key:key);}
        if(mounted)_msg(tr('Draft restored. Check stock and rates before saving.'));
      }
    }catch(e){if(mounted)_msg(errText(e));}finally{if(automatic)recovered=true;if(mounted)setState(()=>holding=false);}
  }

  /// With items in the cart, they are held first so nothing is lost.
  Future<void> _showHeld() async {
    if(_d.cart.isNotEmpty)await _hold();
    if(mounted&&_d.cart.isEmpty)await _hold();
  }

  Future<void> _confirmClear() async {
    if (_d.cart.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Remove all items?')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('No'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Remove'))),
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
            color: sel ? kBlue : context.panel,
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
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: sel ? Colors.white : context.hint)),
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
          color: out ? Theme.of(context).colorScheme.surfaceContainerHighest : context.panel,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: sel ? context.accent : context.line, width: sel ? 2 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children:[
            Expanded(child:Center(child:productImage(p,48))),
            if(p.packs.length>1)IconButton(tooltip:tr('Pack / quantity'),icon:const OutlineIcon(Icons.inventory_2_outlined),
              onPressed:out?null:()=>_editQty(p)),
          ]),
          Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: out ? context.hint : Theme.of(context).colorScheme.onSurface)),
          const SizedBox(height: 2),
          Text(out ? tr('Out of stock') : '${tr('Stock')} ${p.stock}${_d.gst && p.gstRate > 0 ? ' · GST ${p.gstRate.toStringAsFixed(0)}%' : ''}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: out ? kRed : const Color(0xFF7A7A8C))),
          const Spacer(),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown, child: Text(money(_d.rateFor(p)), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: context.accent)))),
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

  bool list=counterPrefs[Opt.billingView]=='List';
  String _view=counterPrefs[Opt.billingView];
  void _preferencesChanged(){
    setState((){
      if(_view!=counterPrefs[Opt.billingView]){
        _view=counterPrefs[Opt.billingView];
        list=_view=='List';
      }
    });
  }

  Widget _grid() {
    if (_loading && _prods.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_err != null && _prods.isEmpty) return Padding(padding: const EdgeInsets.all(12), child: Text(_err!, style: const TextStyle(color: kRed)));
    final r = _results;
    if (r.isEmpty) return Center(child: Text(tr('No items found')));
    if(list)return ListView.builder(itemCount:r.length,itemBuilder:(_,i){
      final p=r[i];
      return ListTile(leading:productImage(p,44),title:Text(p.name),subtitle:Text('${money(_d.rateFor(p))} · ${p.stock} ${p.unit}'),
        onTap:()=>_msg(_d.add(p)),onLongPress:()=>_editQty(p),
        trailing:TextButton(onPressed:()=>_editQty(p),child:Text('Qty ${_d.qtyOf(p.id)}')));
    });
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(4, 0, 12, 12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 210, mainAxisExtent: 206, crossAxisSpacing: 10, mainAxisSpacing: 10),
      itemCount: r.length,
      itemBuilder: (_, i) => _productCard(r[i]),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder:(ctx,box) {
    Localizations.localeOf(ctx);
    final wide = box.maxWidth >= 930;
    return Row(children:[
      Expanded(child:_picker(wide)),
      if(wide) SizedBox(width:(box.maxWidth*.30).clamp(308.0,420.0).toDouble(),
        child:CartPanel(draft:_d,review:_review,clear:_confirmClear)),
    ]);
  });

  Widget _picker(bool wide) {
    final n = _d.cart.length;
    if(holding||(!recovered&&_loading))return Center(child:CircularProgressIndicator());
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
              autofocus: wide,
              decoration: InputDecoration(
                prefixIcon: const OutlineIcon(Icons.search),
                suffixIcon:IconButton(onPressed:()=>setState(()=>list=!list),icon:OutlineIcon(list?Icons.grid_view:Icons.view_list),tooltip:tr('Grid / list')),
                hintText: tr('Search item or scan barcode'),
                filled: true,
                fillColor: context.panel,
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
          PopupMenuButton<String>(tooltip:tr('Quick sale'),icon:const Icon(Icons.bolt_outlined),
            onSelected:_quick,itemBuilder:(_)=>[
              for(final price in [5,10,20,50])PopupMenuItem(value:'$price',child:Text('₹$price · ${tr("Select product")}')),
              PopupMenuItem(value:'fast',child:Text(tr('Fast sellers'))),
              PopupMenuItem(value:'last',child:Text(tr('Last bill / reprint'))),
              if(widget.canCreate) PopupMenuItem(value:'new',child:Text(tr('Naya product'))),
            ]),
          FloatingActionButton.small(
            heroTag:null,tooltip:tr('Scan barcode'),onPressed:_scan,backgroundColor:kBlue,
            foregroundColor:Colors.white,child:const OutlineIcon(Icons.qr_code_scanner)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E2DA))),
          child: ListTile(
            dense: true,
            leading: const CircleAvatar(backgroundColor: Color(0xFFE8EEFF), child: OutlineIcon(Icons.person_outline, color: kBlue)),
            title: Text(_d.cust?.name ?? tr('Walk-in'), style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${_d.cust == null ? tr('Cash sale') : [if (_d.cust!.phone != null) _d.cust!.phone!, if (_d.cust!.wholesale) tr('Wholesale')].join(' · ')} · ${_d.gst ? 'CGST + SGST' : 'Non-GST'}'),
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
              segments: [
                ButtonSegment(value: true, label: Text(tr('GST bill'))),
                ButtonSegment(value: false, label: Text(tr('Non-GST bill'))),
              ],
              selected: {_d.gst},
              onSelectionChanged: (s) => _msg(_d.setGst(s.first)),
            ),
          ),
          IconButton(tooltip:n==0?tr('Resume held bill'):tr('Hold bill'),onPressed:holding?null:_hold,
            icon:Icon(n==0?Icons.play_circle_outline:Icons.pause_circle_outline)),
          if(n>0)IconButton(tooltip:tr('Held bills'),onPressed:holding?null:_showHeld,icon:const Icon(Icons.playlist_play)),
          IconButton(tooltip: tr('Remove all items'), onPressed: n == 0 ? null : _confirmClear, icon: const Icon(Icons.delete_sweep_outlined)),
        ]),
      ),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _rail(),
          Expanded(child: _grid()),
        ]),
      ),
      if(!wide&&counterPrefs.enabled(Opt.quickSale)&&_d.quickEligible)
        Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:SizedBox(width:double.infinity,height:48,
          child:FilledButton.tonalIcon(onPressed:_quickPay,icon:const Icon(Icons.bolt_outlined),
            label:Text('${tr("Quick checkout")} · ${money(_d.total)}')))),
      if(!wide) Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(color: context.panel, border: Border(top: BorderSide(color: context.line))),
        child: Row(children: [
          Expanded(child:Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('$n item${n == 1 ? '' : 's'}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF7A7A8C))),
            FittedBox(child:Text(money(_d.total), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: context.accent))),
          ])),
          const SizedBox(width:6),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _navy, minimumSize: const Size(120, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))),
            onPressed: n == 0 ? null : _review,
            child: Text(tr('Review bill'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    ])));
  }
}

class CartPanel extends StatelessWidget {
  const CartPanel({super.key,required this.draft,required this.review,required this.clear});
  final BillDraft draft;
  final VoidCallback review,clear;

  @override
  Widget build(BuildContext context) => Container(
    padding:const EdgeInsets.all(18),
    decoration:BoxDecoration(color:context.panel,border:Border(left:BorderSide(color:context.line))),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        const OutlineIcon(Icons.shopping_bag_outlined),
        const SizedBox(width:10),
        Expanded(child:Text(tr('Current bill'),style:TextStyle(fontSize:19,fontWeight:FontWeight.w800))),
        IconButton(tooltip:tr('Clear cart'),onPressed:draft.cart.isEmpty?null:clear,icon:const Icon(Icons.delete_outline)),
      ]),
      Text("${draft.cust?.name ?? tr('Walk-in')}  ·  ${draft.wsale?tr('Wholesale'):tr('Retail')}  ·  ${draft.gst?'GST':'Non-GST'}",
        style:TextStyle(color:context.hint),maxLines:2,overflow:TextOverflow.ellipsis),
      const Divider(height:28),
      Expanded(child:draft.cart.isEmpty?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Icon(Icons.add_shopping_cart_rounded,color:context.accent,size:38),
        const SizedBox(height:14),Text(tr('Select an item or scan a barcode'),textAlign:TextAlign.center),
      ])):ListView.separated(
        itemCount:draft.cart.length,separatorBuilder:(_,i)=>const Divider(),
        itemBuilder:(_,i) {
          final item=draft.cart[i];
          return Column(children:[
            Row(children:[
              Expanded(child:Text(item.product.name,style:const TextStyle(fontWeight:FontWeight.w700))),
              Text(money(item.amount),style:const TextStyle(fontWeight:FontWeight.w800)),
            ]),
            Row(children:[
              Expanded(child:Text(money(item.rate),style:TextStyle(color:context.hint))),
              IconButton(onPressed:()=>draft.dec(item.product),icon:const Icon(Icons.remove_circle_outline)),
              TextButton(onPressed:()async{
                final v=await askNumber(context,'${item.product.name} - ${tr('Quantity')}','${item.qty}');
                if(v==null||!context.mounted||v<0||v>2147483647||v!=v.roundToDouble())return;
                final msg=draft.setQty(item,v.toInt());
                if(msg!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(msg)));
              },child:Text('${item.qty}')),
              IconButton(onPressed:item.qty>=item.product.stock?null:()=>draft.add(item.product),icon:const Icon(Icons.add_circle_outline)),
            ]),
          ]);
        })),
      const Divider(),
      Row(children:[
        Text(tr('Total'),style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),SizedBox(width:14),
        Expanded(child:FittedBox(alignment:Alignment.centerRight,fit:BoxFit.scaleDown,
          child:Text(money(draft.total),style:TextStyle(color:context.accent,fontSize:26,fontWeight:FontWeight.w800)))),
      ]),
      const SizedBox(height:14),
      SizedBox(width:double.infinity,height:52,child:FilledButton.icon(
        onPressed:draft.cart.isEmpty?null:review,icon:const Icon(Icons.arrow_forward),label:Text(tr('Review bill  ·  F8')))),
    ]));
}
