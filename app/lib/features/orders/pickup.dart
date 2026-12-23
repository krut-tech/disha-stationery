import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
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

class _PickupFormState extends State<PickupForm>{
  final name=TextEditingController(),phone=TextEditingController(),note=TextEditingController();
  final cart=<Product,int>{};
  bool bulk=false,busy=false,loading=false;
  DateTime day=DateTime.now();
  List<Product> products=Repo.cachedCatalog?.$1??[];
  String search='',error='';
  double get total=>r2(cart.entries.fold<double>(0,(sum,e)=>sum+e.value*pickupRate(e.key,bulk)));
  @override
  void initState(){super.initState();if(products.isEmpty)load();}
  Future<void> load()async{
    setState((){loading=true;error='';});
    try{products=(await Repo.catalog()).$1;}catch(e){error=errText(e);}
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
          trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>setState(()=>cart.remove(p))))),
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

Future<String?> collectPickup(BuildContext context,OrderRow o,bool taxed)async{
  final db=Supabase.instance.client;
  final ticket=await db.rpc('pickup_checkout',params:{'p_order':o.id,'p_action':'start'}) as String;
  var sent=false;
  try{
    if(!context.mounted)return null;
    String mode='cash';
    bool gst=taxed;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
      title:Text('#${o.id} · ${money(o.total)}'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('${o.custName} · ${o.custPhone}'),
        SwitchListTile(title:Text(gst?tr('GST bill'):tr('Non-GST bill')),value:gst,onChanged:taxed?null:(v)=>update(()=>gst=v)),
        Wrap(spacing:6,children:[for(final m in ['cash','upi','credit'])ChoiceChip(
          label:Text(m=='upi'?'UPI':tr(m=='cash'?'Cash':'Udhar')),selected:m==mode,onSelected:(_)=>update(()=>mode=m))]),
        if(mode=='upi')OutlinedButton.icon(onPressed:()=>showUpi(ctx,o.total,note:'Order ${o.id}'),icon:const Icon(Icons.qr_code),label:const Text('UPI QR')),
        Text(tr('Checkout reserved for 5 minutes')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Confirm pickup')))])));
    if(ok!=true||!context.mounted)return null;
    if(mode=='upi'&&!await verifyUpi(context,o.total))return null;
    String? customer;
    if(mode=='credit'&&context.mounted){
      final c=await pickCustomer(context);
      if(c==null)return null;
      if(!(c.phone??'').replaceAll(RegExp(r'\D'),'').endsWith(o.custPhone!))throw StateError(tr('Select the customer with this phone'));
      customer=c.id;
    }
    if(!context.mounted)return null;
    final id=await db.rpc('pickup_checkout',params:{'p_order':o.id,'p_action':'bill','p_ticket':ticket,
      'p_gst':gst,'p_customer':customer,'p_mode':mode}) as String;
    sent=true;
    Repo.clearCatalog();ShopSync.changed();
    return id;
  }finally{
    if(!sent){
      try{await db.rpc('pickup_checkout',params:{'p_order':o.id,'p_action':'release','p_ticket':ticket});}catch(_){}
    }
  }
}
