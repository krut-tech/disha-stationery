import 'pickup.dart';
import '../billing/upi.dart';
import '../billing/bill_preview_screen.dart';
import '../../data/repo.dart' show Repo;
import 'dart:io' show Platform;
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:flutter/services.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/ops_repo.dart';
import '../../data/repo.dart' show errText;

Color orderColor(String s) {
  switch (s) {
    case 'New':
      return const Color(0xFFE8730C);
    case 'Packed':
      return const Color(0xFF2F7DE1);
    case 'Shipped':
      return const Color(0xFF7C5CFF);
    case 'Delivered':
      return const Color(0xFF2E9E6B);
    case 'Return requested':
    case 'Returned':
      return kRed;
    default:
      return const Color(0xFF9AA5B8);
  }
}

Widget statusPill(String s) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: orderColor(s).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
      child: Text(tr(s), style: TextStyle(color: orderColor(s), fontWeight: FontWeight.w800, fontSize: 12)),
    );

/// Website orders. Tab on Home.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> with ShopWatch<OrdersScreen> {
  @override
  void refreshShop() { if (!_loading) _load(_offset); }

  static const _filters = ['New', 'Packed', 'Shipped', 'Delivered', 'Cancelled', 'Return requested', 'Returned'];
  String? _status = 'New'; // null = all
  List<OrderRow> _rows = [];
  bool _loading = true;
  String? _err;
  String _find = '';

  List<OrderRow> get _shown => _find.isEmpty ? _rows : _rows.where((o) =>
      '${o.id} ${o.custName ?? ''} ${o.custPhone ?? ''}'.toLowerCase().contains(_find)).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _offset = 0;
  int _request = 0;

  Future<void> _load([int offset = 0]) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final r = await OpsRepo.orders(status: _status, offset: offset);
      if (!mounted || request != _request) return;
      setState(() {
        _offset = offset;
        _rows = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _err = errText(e);
        _loading = false;
      });
    }
  }

  Future<void> _newPickup()async{
    final id=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>const PickupForm()));
    if(!mounted||id==null)return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(id=='pending'?tr('Order pending · More → Sync'):'${tr("Counter order")} #$id')));
    _status='New';_load();
  }

  Future<void> _scan()async{
    var done=false;
    final raw=await Navigator.push<String>(context,MaterialPageRoute(builder:(ctx)=>Scaffold(
      appBar:AppBar(title:Text(tr('Scan order'))),
      body:SafeArea(child:Column(children:[
        Padding(padding:const EdgeInsets.all(16),child:TextField(autofocus:!Platform.isAndroid,
          decoration:InputDecoration(labelText:tr('Order number')),onSubmitted:(s)=>Navigator.pop(ctx,s))),
        if(Platform.isAndroid)Expanded(child:MobileScanner(onDetect:(data){
          final code=data.barcodes.firstOrNull?.rawValue;
          if(code!=null&&!done&&ctx.mounted&&ModalRoute.of(ctx)?.isCurrent==true){done=true;Navigator.pop(ctx,code);}
        })),
      ])))));
    if(raw==null||!mounted)return;
    try{
      final id=int.tryParse(RegExp(r'^(?:ORD(?:ER)?[- #]*|#)?(\d+)$',caseSensitive:false).firstMatch(raw.trim())?[1]??'');
      if(id==null)throw FormatException();
      final row=await Supabase.instance.client.from('orders').select('*, customers(name,phone)').eq('id',id).maybeSingle();
      if(row==null)throw FormatException();
      if(mounted)await _open(OrderRow.fromMap(row));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e is FormatException?tr('Order not found'):errText(e))));}
  }

  Future<void> _open(OrderRow o) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => OrderDetailScreen(order: o)));
    if (changed == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Column(children: [
      Padding(padding:const EdgeInsets.fromLTRB(12,8,12,0),child:SizedBox(width:double.infinity,height:48,
        child:FilledButton.icon(onPressed:_newPickup,icon:const Icon(Icons.add),label:Text(tr('Counter order'))))),
      Padding(padding:const EdgeInsets.fromLTRB(12,8,12,0),child:TextField(
        decoration:InputDecoration(isDense:true,prefixIcon:const Icon(Icons.search),border:const OutlineInputBorder(),
          hintText:tr('Find in this list: order, name, phone')),
        onChanged:(v)=>setState(()=>_find=v.trim().toLowerCase()))),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
        child: Row(children: [
          Expanded(
            child: SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(tr('Sab')), selected: _status == null, onSelected: (_) {
                    setState(() => _status = null);
                    _load();
                  }),
                ),
                for (final f in _filters)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text(tr(f)), selected: _status == f, onSelected: (_) {
                      setState(() => _status = f);
                      _load();
                    }),
                  ),
              ]),
            ),
          ),
          IconButton(tooltip:tr('Scan order'),onPressed:_scan,icon:const Icon(Icons.qr_code_scanner)),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
        ]),
      ),
      Expanded(
        child: () {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_err != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: const TextStyle(color: kRed))));
          if (_rows.isEmpty && _offset == 0) return Center(child: Text(tr('Koi order nahi')));
          return RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              itemCount: (_shown.length > 50 ? 50 : _shown.length) + 1,
              itemBuilder: (_, i) {
                if (i == 50 || i == _shown.length) {
                  return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    TextButton(onPressed: _offset == 0 ? null : () => _load(_offset - 50), child: Text(tr('Previous'))),
                    Text('Page ${_offset ~/ 50 + 1}'),
                    TextButton(onPressed: _rows.length <= 50 ? null : () => _load(_offset + 50), child: Text(tr('Next'))),
                  ]);
                }
                final o = _shown[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onTap: () => _open(o),
                    title: Text('Order #${o.id} · ${o.custName ?? 'Customer'}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(o.pickup!=null?'${tr("Pickup")} · ${fmtDate(o.pickup!)}':'${fmtDateTime(o.createdAt)}${o.paymentMode != null ? ' · ${o.paymentMode}' : ''}'),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(money(o.total), style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      statusPill(o.status),
                    ]),
                  ),
                );
              },
            ),
          );
        }(),
      ),
    ]);
  }
}

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({super.key, required this.order});
  final OrderRow order;
  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> with ShopWatch<OrderDetailScreen> {
  @override
  void refreshShop() { if (!_loading && !_busy) _load(); }
  late String? _billId=widget.order.billId;
  double advance=0;
  String? advanceMode;
  bool refunded=false;
  Future<void> _checkout({bool depositOnly=false})async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final id=await collectPickup(context,widget.order,_items.any((i)=>i.gst>0),advance,advance:depositOnly);
      if(id==null||!mounted)return;
      if(depositOnly){
        _changed=true;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Advance recorded'))));
        return;
      }
      setState((){_changed=true;_billId=id;_status='Delivered';});
      await Navigator.push(context,MaterialPageRoute(builder:(_)=>BillPreviewScreen(billId:id)));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(errText(e))));}
    finally{if(mounted){setState(()=>_busy=false);_load();}}
  }
  late String _status = widget.order.status;
  List<OrderItem> _items = [];
  List _history = [];
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (r, history, current) = await (

        OpsRepo.orderItems(widget.order.id),
        Supabase.instance.client.from('order_history').select('status,changed_at').eq('order_id',widget.order.id).order('id').then((rows) => rows),
        Supabase.instance.client.from('orders').select('pickup_bill,status,advance,advance_mode,advance_refunded_at').eq('id',widget.order.id).single().then((row)=>row),
      ).wait;
      if (!mounted) return;
      setState(() {
        _items = r;
        _history = history;
        _status=current['status'];_billId=current['pickup_bill'];
        advance=(current['advance'] as num).toDouble();advanceMode=current['advance_mode'];
        refunded=current['advance_refunded_at']!=null;
        _err = null;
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

  List<String> get _next {
    if(widget.order.pickup!=null)return switch(_status){
      'New'=>['Packed','Cancelled'],'Packed'=>['Cancelled'],_=>[]
    };
    switch (_status) {
      case 'New':
        return ['Packed', 'Cancelled'];
      case 'Packed':
        return ['Shipped', 'Cancelled'];
      case 'Shipped':
        return ['Delivered'];
      case 'Delivered':
        // A billed order is returned from its bill.
        return _billId==null?['Return requested']:[];
      case 'Return requested':
        return ['Returned'];
      default:
        return [];
    }
  }

  /// Delivering a website order records the money and makes its bill.
  Future<void> _deliver() async {
    if(_busy)return;
    final total=widget.order.total;
    final mode=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(
      title:Text('${tr('Payment received')} · ${money(total)}'),
      children:[
        SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,'cash'),child:Text(tr('Cash'))),
        SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,'upi'),child:const Text('UPI')),
        SimpleDialogOption(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
      ]));
    if(mode==null||!mounted)return;
    if(mode=='upi'&&!await verifyUpi(context,total))return;
    if(!mounted)return;
    setState(()=>_busy=true);
    try{
      final id=await Supabase.instance.client.rpc('deliver_order',params:{'p_order':widget.order.id,'p_mode':mode}) as String;
      Repo.clearCatalog();
      ShopSync.changed();
      if(!mounted)return;
      setState((){_changed=true;_billId=id;_status='Delivered';});
      await Navigator.push(context,MaterialPageRoute(builder:(_)=>BillPreviewScreen(billId:id)));
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('${tr('Failed')}: ${errText(e)}')));
    }finally{
      if(mounted){setState(()=>_busy=false);_load();}
    }
  }

  Future<void> _set(String s) async {
    if(s=='Delivered'&&widget.order.pickup==null&&widget.order.source=='web')return _deliver();
    final refund=s=='Cancelled'&&widget.order.pickup!=null&&advance>0;
    if (s == 'Cancelled' || s == 'Returned') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s == 'Returned' ? tr('All items received back?') : tr('Cancel this order?')),
          content:refund?Text('${money(advance)} · ${advanceMode?.toUpperCase()}\n${tr("Owner: refund the advance first. Confirm only after the customer receives it.")}'): Text(tr(widget.order.pickup!=null&&_status=='New'?'No stock reserved':'Items will return to stock. Record refunds separately.')),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('No'))),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Confirm'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      final bool confirmed;
      if(refund){
        await Supabase.instance.client.rpc('pickup_payment',params:{'p_order':widget.order.id,'p_action':'refund','p_expected':advance});
        confirmed=true;ShopSync.changed();
      }else{
        confirmed=await OpsRepo.setOrderStatus(widget.order.id,_status,s);
      }
      if (!mounted) return;
      if(confirmed)Repo.clearCatalog();
      if (!confirmed) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Order update pending. Check More > Sync.')));
        return;
      }
      if (!mounted) return;
      setState(() {
        _status = s;
        _busy = false;
        _changed = true;
      });
      _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('Failed')}: ${errText(e)}')));
    }
  }

  String _slip() {
    final o = widget.order;
    final w = StringBuffer();
    w.writeln('Order #${o.id}');
    w.writeln('To: ${o.custName ?? ''}${o.custPhone != null ? ' (${o.custPhone})' : ''}');
    for (final l in o.addressLines) {
      w.writeln(l);
    }
    if(o.pickup!=null)w.writeln('${tr("Pickup")} · ${fmtDate(o.pickup!)}');
    for(final item in _items)w.writeln('${item.name} × ${item.qty} · ${money(item.amount)}');
    if(advance>0)w.writeln('${tr(refunded?"Advance refunded":"Advance")} · ${money(advance)}');
    if(advance>0&&!refunded&&_billId==null)w.writeln('${tr("Balance due")} · ${money(r2(o.total-advance))}');
    w.writeln('Amount: ${money(o.total)}${o.paymentMode != null ? ' (${o.paymentMode})' : ''}');
    return w.toString();
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final o = widget.order;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text('Order #${o.id}')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [statusPill(_status), const Spacer(), Text(fmtDateTime(o.createdAt), style: const TextStyle(color: Color(0xFF6B7688)))]),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Customer and address'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1, color: Color(0xFF6B7688))),
                const SizedBox(height: 6),
                Text(o.custName ?? 'Customer', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if (o.custPhone != null) Text(o.custPhone!),
                const SizedBox(height: 6),
                if(o.pickup!=null)Text('${tr("Pickup date")} · ${fmtDate(o.pickup!)}',style:const TextStyle(fontWeight:FontWeight.bold)),
                if (o.addressLines.isEmpty&&o.pickup==null) Text(tr('No address available')) else for (final l in o.addressLines) Text(l),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('ITEMS'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1, color: Color(0xFF6B7688))),
                const SizedBox(height: 6),
                if (_loading) const Center(child: CircularProgressIndicator()),
                if (_err != null) Text(_err!, style: const TextStyle(color: kRed)),
                for (final i in _items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Expanded(child: Text('${i.name}  × ${i.qty}${o.pickup!=null&&_status=="New"&&i.qty>i.stock?" · ${tr('Short')} ${i.qty-i.stock}":""}')),
                      Text(money(i.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
                const Divider(),
                Row(children: [
                  Text(tr('Total'), style: TextStyle(fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Text(money(o.total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: kBlue)),
                ]),
                if(advance>0)Text('${tr(refunded?"Advance refunded":"Advance")} · ${money(advance)} · ${advanceMode?.toUpperCase()}'),
                if(advance>0&&!refunded&&_billId==null)Text('${tr("Balance due")} · ${money(r2(o.total-advance))}'),
                if (o.paymentMode != null) Text('${tr('Payment')}: ${o.paymentMode}', style: const TextStyle(color: Color(0xFF6B7688))),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _slip()));
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Parcel slip copied'))));
            },
            icon: const Icon(Icons.copy),
            label: Text(tr('Copy parcel slip')),
          ),
          const SizedBox(height: 8),
          if (_history.isNotEmpty) Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(tr('Order timeline'),style:TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
              const SizedBox(height:14),
              for (final event in _history) Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Column(children:[
                  Icon(Icons.check_circle,color:orderColor(event['status']),size:20),
                  if (event!=_history.last) Container(height:38,width:2,color:context.line),
                ]),
                const SizedBox(width:12),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(event['status'],style:const TextStyle(fontWeight:FontWeight.bold)),
                  Text(fmtDateTime(DateTime.parse(event['changed_at'])),style:TextStyle(color:context.hint,fontSize:12)),
                ])),
              ]),
            ]))),
          const SizedBox(height:12),
          if(o.pickup!=null&&advance==0&&['New','Packed'].contains(_status))
            OutlinedButton.icon(onPressed:_busy||_loading||_err!=null?null:()=>_checkout(depositOnly:true),
              icon:const Icon(Icons.payments_outlined),label:Text(tr('Take advance'))),
          if(o.pickup!=null&&_status=='Packed')
            FilledButton.icon(onPressed:_busy||_loading||_items.isEmpty||_err!=null?null:_checkout,icon:const Icon(Icons.receipt_long_outlined),label:Text(tr('Collect & bill'))),
          if(_billId!=null)OutlinedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>BillPreviewScreen(billId:_billId!))),child:Text(tr('View bill'))),
          if (_next.isEmpty)
            Center(child: Text(_status == 'Returned' ? 'Items returned to stock' : _status, style: const TextStyle(color: Color(0xFF6B7688))))
          else
            for (final s in _next)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: s == 'Cancelled' ? kRed : kBlue),
                  onPressed: _busy||_loading||_err!=null ? null : () => _set(s),
                  child: Text(s == 'Cancelled' ? tr('Cancel order') : o.pickup!=null?tr('Pack & reserve stock'):'${tr('Mark as')} ${tr(s)}'),
                ),
              ),
        ]),
      ),
    );
  }
}
