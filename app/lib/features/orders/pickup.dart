import '../../core/counter_preferences.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase,PostgrestException;
import '../../core/language.dart';
import '../../data/bill_models.dart';
import '../../data/bill_queue.dart';
import '../../data/models.dart';
import '../../data/ops_repo.dart';
import '../../data/repo.dart';
import '../../data/shop_sync.dart';
import '../billing/upi.dart';
import '../udhar/customer_picker.dart';

double pickupRate(Product p,bool bulk)=>bulk?p.wholesalePrice??p.retailPrice:p.retailPrice;

class PickupForm extends StatefulWidget {
  const PickupForm({super.key});
  @override
  State<PickupForm> createState()=>_PickupFormState();
}

class _PickupFormState extends State<PickupForm> with ShopWatch<PickupForm>{
  /// New stock and rates, keeping what is already in this order.
  @override
  void refreshShop()async{
    if(busy||loading)return;
    try{
      final fresh=(await Repo.catalog()).$1;
      if(!mounted||busy)return;
      final byId={for(final p in fresh)p.id:p};
      setState((){
        final kept={for(final e in cart.entries)byId[e.key.id]??e.key:e.value};
        cart..clear()..addAll(kept);
        products=fresh;
        offline=false;
      });
    }catch(_){/* Keep the list that is already shown. */}
  }
  final name=TextEditingController(),phone=TextEditingController(),note=TextEditingController();
  final cart=<Product,int>{};
  bool bulk=false,busy=false,loading=false,offline=false;
  DateTime day=counterPrefs.pickupDay(DateTime.now());
  List<Product> products=Repo.cachedCatalog?.$1??[];
  String search='',error='';
  double get total=>r2(cart.entries.fold<double>(0,(sum,e)=>sum+e.value*pickupRate(e.key,bulk)));
  @override
  void initState(){super.initState();if(products.isEmpty)load();}
  Future<void> load()async{
    setState((){loading=true;error='';});
    try{
      products=(await Repo.catalog().timeout(const Duration(seconds:7))).$1;
      offline=false;
    }catch(e){
      final reason=e is ParallelWaitError?(e.errors as dynamic).$1?.error:e;
      if(reason is TimeoutException||reason is IOException||reason.toString().contains('ClientException')){
        try{products=await Repo.offlineOrders();}catch(_){products=[];}
        offline=true;
      }
      if(products.isEmpty)error=tr('Connect once to load products');
      if(!offline)error=errText(e);
    }
    if(mounted)setState(()=>loading=false);
  }
  @override
  void dispose(){name.dispose();phone.dispose();note.dispose();super.dispose();}

  Future<void> quantity(Product p)async{
    var n=cart[p]??1;
    final value=await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(p.name),content:TextFormField(initialValue:'$n',autofocus:true,
        keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
        onChanged:(v)=>n=int.tryParse(v)??0,decoration:InputDecoration(labelText:'${tr("Qty")} · ${p.unit}',helperText:'${tr("Stock")} · ${p.stock}')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,n),child:Text(tr('Confirm')))]));
    if(value==null||!mounted)return;
    if(value<1||value>100000){setState(()=>error='1 – 100000');return;}
    setState((){cart[p]=value;error='';});
  }

  Future<void> submit()async{
    if(busy)return;
    if(name.text.trim().isEmpty||phone.text.length!=10||cart.isEmpty||total<=0){
      setState(()=>error=tr('Check name, phone and items'));return;
    }
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(tr('Save counter order?')),
      content:Text('${name.text} · ${phone.text}\n${fmtDate(day)} · ${money(total)}\n${tr("Stock is reserved when packed.")}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Confirm')))]));
    if(confirm!=true||!mounted)return;
    setState(()=>busy=true);
    try{
      final result=await BillQueue.submit({'p_kind':'pickup','p_body':{
        'name':name.text.trim(),'phone':phone.text,'pickup':ymd(day),'bulk':bulk,'note':note.text.trim(),
        'items':[for(final e in cart.entries){'product_id':e.key.id,'qty':e.value,'rate':pickupRate(e.key,bulk)}]
      }});
      if(mounted)Navigator.pop(context,result??'pending');
    }catch(e){if(mounted)setState((){busy=false;error=errText(e);});}
  }

  @override
  Widget build(BuildContext context){
    final matches=products.where((p)=>p.active&&('${p.name} ${p.brand??""} ${p.barcode??""}').toLowerCase().contains(search));
    return PopScope(canPop:!busy,child:Scaffold(
      appBar:AppBar(title:Text(tr('Counter order'))),
      bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(error.isNotEmpty)Text(error,maxLines:3,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        SizedBox(width:double.infinity,height:52,child:FilledButton(onPressed:busy||cart.isEmpty?null:submit,
          child:Text('${tr("Save order")} · ${money(total)}'))),
      ]))),
      body:AbsorbPointer(absorbing:busy,child:ListView(padding:const EdgeInsets.all(16),children:[
        if(offline||ShopSync.online.value==false)Text(tr('Offline · prices will be checked during sync')),
        TextField(controller:name,maxLength:90,decoration:InputDecoration(labelText:tr('Customer'),counterText:'',
          suffixIcon:IconButton(icon:const Icon(Icons.person_search_outlined),tooltip:tr('Select customer'),onPressed:()async{
            final c=await pickCustomer(context);
            if(c!=null&&mounted)setState((){
              name.text=c.name;final digits=(c.phone??'').replaceAll(RegExp(r'\D'),'');
              phone.text=digits.length>10?digits.substring(digits.length-10):digits;bulk=c.wholesale;
            });
          }))),
        const SizedBox(height:10),
        TextField(controller:phone,maxLength:10,inputFormatters:[FilteringTextInputFormatter.digitsOnly],keyboardType:TextInputType.phone,
          decoration:InputDecoration(labelText:tr('Phone'),prefixText:'+91 ',counterText:'')),
        ListTile(leading:const Icon(Icons.event_outlined),title:Text(tr('Pickup date')),trailing:Text(fmtDate(day)),onTap:()async{
          final now=DateTime.now();
          final result=await showDatePicker(context:context,firstDate:now,lastDate:now.add(const Duration(days:730)),initialDate:day.isBefore(now)?now:day);
          if(result!=null&&mounted)setState(()=>day=result);
        }),
        TextField(controller:note,maxLength:300,decoration:InputDecoration(labelText:tr('Order notes'),counterText:'')),
        SwitchListTile(title:Text(tr('Wholesale')),value:bulk,onChanged:(v)=>setState(()=>bulk=v)),
        for(final p in cart.keys)Card(child:ListTile(onTap:()=>quantity(p),title:Text(p.name),
          subtitle:Text('${cart[p]} × ${money(pickupRate(p,bulk))} · ${money(cart[p]!*pickupRate(p,bulk))}${cart[p]!>p.stock?" · ${tr('Short')} ${cart[p]!-p.stock}":""}'),
          trailing:IconButton(tooltip:tr('Remove'),icon:const Icon(Icons.delete_outline),onPressed:()=>setState(()=>cart.remove(p))))),
        const SizedBox(height:12),
        TextField(onChanged:(v)=>setState(()=>search=v.trim().toLowerCase()),decoration:InputDecoration(
          prefixIcon:const Icon(Icons.search),labelText:tr('Select product'))),
        if(loading)const LinearProgressIndicator() else if(products.isEmpty)TextButton(onPressed:load,child:Text(tr('Retry')))
        else if(matches.isEmpty)Text(tr('No results')),
        for(final p in matches.take(30))ListTile(title:Text(p.name),subtitle:Text('${tr("Stock")} ${p.stock} · ${money(pickupRate(p,bulk))} / ${p.unit}'),
          trailing:Icon(cart.containsKey(p)?Icons.edit_outlined:Icons.add_circle_outline),onTap:()=>quantity(p)),
      ]))));
  }
}

Future<String?> collectPickup(BuildContext context,OrderRow o,bool taxed,double deposit,{bool advance=false})async{
  final db=Supabase.instance.client;
  Future<String> request(String action,{String? ticket,String? mode,String? customer,double? taken,bool gst=true})async=>
    await db.rpc('pickup_payment',params:{'p_order':o.id,'p_action':action,'p_ticket':ticket,
      'p_gst':gst,'p_customer':customer,'p_mode':mode,'p_taken':taken,'p_expected':deposit}) as String;
  final remaining=r2(o.total-deposit);
  String ticket;
  try{
    ticket=await request(advance?'start_advance':'start');
  }on PostgrestException catch(e){
    if(e.message!='Review expired checkout'||!context.mounted)rethrow;
    final clear=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(tr('Checkout expired')),content:Text(tr('Owner: check cash, bank and bill history before unlocking. Record any money received only once.')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Back'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Checked · unlock')))]));
    if(clear==true)await request('review');
    return null;
  }
  var release=true;
  final timer=Stopwatch()..start();
  try{
    if(!context.mounted)return null;
    String mode='cash';
    var raw=advance?'':remaining.toStringAsFixed(2);
    double? amount()=>mode=='credit'?0.0:parsePickupAmount(raw,remaining,advance);
    bool gst=taxed;
    var qrOpen=false;
    final ok=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
      title:Text('#${o.id} · ${money(remaining)}'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('${o.custName} · ${o.custPhone}'),
        if(deposit>0)Text('${tr("Advance")} · ${money(deposit)}'),
        if(!advance)SwitchListTile(title:Text(gst?tr('GST bill'):tr('Non-GST bill')),value:gst,onChanged:taxed?null:(v)=>update(()=>gst=v)),
        if(remaining>0)...[
          Wrap(spacing:6,children:[for(final m in ['cash','upi',if(!advance)'credit'])ChoiceChip(
            label:Text(m=='upi'?'UPI':tr(m=='cash'?'Cash':'Udhar')),selected:m==mode,onSelected:(_)=>update(()=>mode=m))]),
          if(mode!='credit')TextFormField(initialValue:raw,keyboardType:const TextInputType.numberWithOptions(decimal:true),
            decoration:InputDecoration(labelText:tr(advance?'Advance':'Amount received (₹)'),errorText:amount()==null?tr('Check payment amount'):null),
            onChanged:(v)=>update(()=>raw=v)),
          if(amount()!=null)Text('${tr("Balance due")} · ${money(r2(remaining-amount()!))}'),
          if(mode=='upi'&&amount()!=null)OutlinedButton.icon(onPressed:qrOpen?null:()async{
            if(timer.elapsed.inSeconds>=270){Navigator.pop(ctx);return;}
            update(()=>qrOpen=true);
            await showUpi(ctx,amount()!,note:'Order ${o.id}');
            if(ctx.mounted)update(()=>qrOpen=false);
          },icon:const Icon(Icons.qr_code),label:Text('UPI QR · ${money(amount()!)}')),
        ],
        Text(tr('Checkout reserved for 5 minutes')),
      ])),
      actions:[TextButton(onPressed:qrOpen?null:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
        FilledButton(onPressed:amount()==null||qrOpen?null:()=>Navigator.pop(ctx,true),child:Text(tr(advance?'Save advance':'Confirm pickup')))])));
    if(ok!=true||!context.mounted)return null;
    final taken=amount()!;
    String? customer;
    if(!advance&&taken<remaining&&context.mounted){
      final c=await pickCustomer(context);
      if(c==null)return null;
      if(!(c.phone??'').replaceAll(RegExp(r'\D'),'').endsWith(o.custPhone!))throw StateError(tr('Select the customer with this phone'));
      customer=c.id;
    }
    if(mode=='upi'&&(!context.mounted||!await verifyUpi(context,taken)))return null;
    if(!context.mounted)return null;
    release=false;
    final id=await request(advance?'advance':'bill',ticket:ticket,mode:mode,customer:customer,gst:gst,taken:taken);
    Repo.clearCatalog();ShopSync.changed();
    return id;
  }finally{
    if(release){
      try{await request('release',ticket:ticket);}catch(_){}
    }
  }
}

double? parsePickupAmount(String text,double remaining,bool advance){
  if(!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text.trim()))return null;
  final n=double.tryParse(text.trim());
  if(n==null||!n.isFinite||n>remaining||(n==0&&(advance||remaining>0)))return null;
  return n;
}
