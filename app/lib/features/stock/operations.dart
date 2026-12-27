import '../purchase/supplier_accounts_screen.dart';
import '../../core/packs.dart';
import '../../core/language.dart';
import '../billing/bill_preview_screen.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../data/bill_models.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/shop_sync.dart';


SupabaseClient get _db => Supabase.instance.client;

class ShopOperations extends StatefulWidget {
  const ShopOperations({super.key,this.bill,this.activity=false});
  final BillFull? bill;
  final bool activity;
  @override
  State<ShopOperations> createState()=>_ShopOperationsState();
}

class _ShopOperationsState extends State<ShopOperations> with ShopWatch<ShopOperations> {
  late String kind=widget.bill==null?'Purchase':'Return';
  String? product, vendor, line;
  String? pack;
  final qty=TextEditingController(text:'1'), rate=TextEditingController(), note=TextEditingController();
  bool busy=false;
  List<Product> products=[];
  List<Map<String,dynamic>> suppliers=[],history=[];
  String? error;
  bool loading=true;
  String? lastPayload, request;
  bool get buying=>kind=='Purchase'||kind=='Supplier return';
  bool get afterSale=>widget.bill!=null;
  @override
  void dispose(){qty.dispose();rate.dispose();note.dispose();super.dispose();}
  @override
  void initState(){super.initState();_load();}
  @override
  void refreshShop(){if(!busy&&!loading) _load();}

  Future<void> _load() async {
    try{
      if(afterSale && !await _db.rpc('is_owner')) throw StateError('Owner access required');
      if(widget.activity){
        if(!await _db.rpc('is_owner')) throw StateError('Owner access required');
        history=await _db.from('counter_activity').select().order('id',ascending:false).limit(200);
      }else{
        products=await Repo.products();
        if(!afterSale) suppliers=await _db.from('suppliers').select().eq('active',true).order('name',ascending:true);
        var query=_db.from('shop_entries').select();
        if(afterSale) query=query.inFilter('line',widget.bill!.items.map((i)=>i.id!).toList());
        history=await query.order('created_at',ascending:false).limit(100);
      }
      error=null;
    }catch(e){error=errText(e);}
    if(mounted)setState((){loading=false;});
  }
  void message(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> _vendor([Map? old])async{
    final name=TextEditingController(text:old?['name']), phone=TextEditingController(text:old?['phone']);
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Supplier'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Name')),
        TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Phone')),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save'))]));
    if(ok!=true || name.text.trim().isEmpty || !mounted)return;
    try{
      final data={'name':name.text.trim(),'phone':phone.text.trim()};
      final row=old==null?await _db.from('suppliers').insert(data).select().single():
        await _db.from('suppliers').update(data).eq('id',old['id']).select().single();
      vendor=row['id']; await _load();
    }catch(e){message(errText(e));}
  }

  Future<void> _cancelSale()async{
    final b=widget.bill!.bill;
    final why=note.text.trim();
    if(why.length<3||why.length>180){message(tr('Enter a reason below'));return;}
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('${tr("Cancel invoice")} ${b.billNo}?'),
      content:Text('$why\n${tr("Return credit")} ${money(b.due)}\n${tr("Refund separately")} ${money(b.collected)}\n${tr("All items go back to stock")}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Back'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Confirm')))]));
    if(yes!=true||!mounted||busy)return;
    setState(()=>busy=true);
    try{
      await _db.rpc('cancel_sale',params:{'p_id':b.id,'p_due':b.due,'p_reason':why});
      ShopSync.changed();
      if(mounted)Navigator.pop(context);
    }catch(e){if(mounted){setState(()=>busy=false);message(errText(e));}}
  }

  Future<void> _submit()async{
    if(busy)return;
    final factor=afterSale?1:products.where((p)=>p.id==product).firstOrNull?.packs[pack]??1;
    final count=(int.tryParse(qty.text)??0)*factor, cost=double.tryParse(rate.text);
    if(count<1||(buying&&(vendor==null||cost==null||!cost.isFinite||cost<0))||
       (kind!='Return'&&product==null)||(afterSale&&line==null)){
      message('Select details and check quantity / rate');return;
    }
    final item=products.where((p)=>p.id==product).firstOrNull;
    final old=widget.bill?.items.where((i)=>i.id==line).firstOrNull;
    final due=widget.bill?.bill.due??0.0;
    final value=r2((old?.rate??0.0)*count);
    final offset=value<due?value:due;
    final rebill=kind=='Exchange'&&item!=null&&old!=null&&(old.rate!=item.retailPrice||old.gstRate!=item.gstRate);
    if(rebill&&due>0){message(tr('Return against credit first. Bill the replacement separately.'));return;}
    final difference=r2((item?.retailPrice??0.0)*count-value);
    final body={if(rebill)...{'new_rate':item.retailPrice,'new_gst':item.gstRate,'expected_due':0},if(kind=='Return')'expected_due':due,'qty':count,'note':note.text.trim(),if(buying)'supplier':vendor,if(buying)'rate':cost,
      if(!afterSale)'product':product,if(afterSale)'line':line,if(kind=='Exchange')'replacement':product};
    final summary=[
      if(old!=null)old.name,if(item!=null&&kind!='Return')item.name,'Qty $count',
      if(buying)'${money(cost!*count)}',
      if(kind=='Purchase')'Updates purchase rate',
      if(kind=='Return')'${tr("Return credit")} ${money(offset)} · ${tr("Refund separately")} ${money(r2(value-offset))}',
      if(rebill)'${tr("New cash invoice")} ${money(r2(item.retailPrice*count))} · ${tr(difference<0?"Refund separately":"Collect cash")} ${money(difference.abs())}',
      if(afterSale)tr('All items go back to stock'),
    ].join(' · ');
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text('Confirm $kind'),
      content:Text(summary),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm'))]));
    if(yes!=true||!mounted)return;
    setState(()=>busy=true);
    try{
      if(lastPayload!='$kind$body'){
        request=List.generate(24,(_)=>Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();
        lastPayload='$kind$body';
      }
      if(rebill){
        final id=await _db.rpc('exchange_sale',params:{'p_request':request,'p_body':body}) as String;
        ShopSync.changed();
        if(mounted)Navigator.pushReplacement(context,MaterialPageRoute(builder:(_)=>BillPreviewScreen(billId:id)));
        return;
      }
      await _db.rpc('shop_entry',params:{'p_request':request,'p_kind':kind,'p_body':body});
      lastPayload=null;
      ShopSync.changed();
      if(!mounted)return;
      if(afterSale){Navigator.pop(context);return;}
      message('$kind saved');
      product=null;line=null;note.clear();qty.text='1';rate.clear();
      await _load();
    }catch(e){message(errText(e));}finally{if(mounted)setState(()=>busy=false);}
  }

  Widget choose(String label,String? value,Map<String,String> values,ValueChanged<String> change)=>
    ListTile(contentPadding:EdgeInsets.zero,title:Text(label),subtitle:Text(values[value]??'Choose'),
      trailing:const Icon(Icons.chevron_right),onTap:()async{
        var q='';
        final id=await showModalBottomSheet<String>(context:context,isScrollControlled:true,useSafeArea:true,
          builder:(ctx)=>StatefulBuilder(builder:(_,update)=>FractionallySizedBox(heightFactor:.82,child:Scaffold(
            appBar:AppBar(title:Text(label)),body:Column(children:[
              Padding(padding:const EdgeInsets.all(12),child:TextField(decoration:const InputDecoration(hintText:'Search'),
                onChanged:(v)=>update(()=>q=v.toLowerCase()))),
              Expanded(child:ListView(children:[for(final e in values.entries)
                if(e.value.toLowerCase().contains(q)) ListTile(title:Text(e.value),onTap:()=>Navigator.pop(ctx,e.key))])),
            ])))));
        if(id!=null&&mounted)setState(()=>change(id));
      });

  @override
  Widget build(BuildContext context){
    final names={for(final p in products)p.id:p.name};
    final vendors={for(final v in suppliers)v['id'] as String:'${v["name"]} ${v["phone"]??""}'};
    return Scaffold(appBar:AppBar(title:Text(widget.activity?'Staff activity':widget.bill?.bill.billNo??'Stock entries'),actions:[
        if(!widget.activity&&widget.bill==null)TextButton.icon(
          onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const SupplierAccountsScreen())),
          icon:const Icon(Icons.account_balance_wallet_outlined),label:Text(tr('Supplier accounts'))),
      ]),
      body:loading?const Center(child:CircularProgressIndicator()):error!=null?
        Center(child:TextButton(onPressed:_load,child:Text('Retry · $error'))):
        AbsorbPointer(absorbing:busy,child:ListView(padding:const EdgeInsets.all(16),children:[
        if(!widget.activity&&widget.bill?.bill.cancelReason==null)...[
          Wrap(spacing:6,children:[for(final k in afterSale?['Return','Exchange']:['Purchase','Supplier return','Damaged','Lost'])
            ChoiceChip(label:Text(k),selected:k==kind,onSelected:(_)=>setState((){kind=k;product=null;rate.clear();}))]),
          if(afterSale)...[
            Text(tr('Different price or GST creates a new cash invoice.')),
            OutlinedButton.icon(onPressed:_cancelSale,icon:const Icon(Icons.cancel_outlined),label:Text(tr('Cancel invoice'))),
            choose('Original item',line,{for(final i in widget.bill!.items)i.id!:'${i.name} · ${i.qty} × ${money(i.rate)}'},(id)=>line=id),
          ],
          if(buying)...[
            choose('Supplier',vendor,vendors,(id)=>vendor=id),
            Wrap(children:[TextButton.icon(onPressed:()=>_vendor(),icon:const Icon(Icons.add),label:const Text('Supplier')),
              if(vendors.containsKey(vendor))TextButton(onPressed:()=>_vendor(suppliers.firstWhere((s)=>s['id']==vendor)),child:const Text('Edit supplier'))]),
          ],
          if(kind!='Return')choose(afterSale?'Replacement':'Product',product,
            {for(final p in products)if(p.active)p.id:'${p.name} · stock ${p.stock} · ${money(p.retailPrice)}'},(id){
              pack=null;product=id;rate.text=products.firstWhere((p)=>p.id==id).purchasePrice.toString();
            }),
          if(!afterSale)for(final p in products)if(p.id==product)PackPicker(p,pack,(v)=>setState(()=>pack=v)),
          Row(children:[Expanded(child:TextField(controller:qty,keyboardType:TextInputType.number,onChanged:(_)=>setState((){}),decoration:InputDecoration(labelText:tr('Quantity')))),
            if(buying)...[const SizedBox(width:10),Expanded(child:TextField(controller:rate,keyboardType:const TextInputType.numberWithOptions(decimal:true),
              onChanged:(_)=>setState((){}),decoration:InputDecoration(labelText:tr('Cost per piece ₹'))))] ]),
          if(buying)Padding(padding:const EdgeInsets.only(top:6),child:Builder(builder:(_){
            final factor=products.where((p)=>p.id==product).firstOrNull?.packs[pack]??1;
            final count=(int.tryParse(qty.text)??0)*factor;
            final cost=double.tryParse(rate.text)??0;
            return Text('$count ${tr('pieces')} × ${money(cost)} = ${money(r2(count*cost))}');
          })),
          const SizedBox(height:10),TextField(controller:note,maxLength:200,decoration:InputDecoration(labelText:tr('Reference / reason'))),
          FilledButton(onPressed:_submit,child:Text(busy?'Saving...':'Record $kind')),
        ],
        const SizedBox(height:20),Text(widget.activity?'Last 200 changes':'Recent entries',style:Theme.of(context).textTheme.titleMedium),
        for(final h in history)Card(child:ListTile(
          title:Text(widget.activity?'${h["staff"]} · ${h["action"]} ${h["entity"]}':
            '${h["kind"]} · ${names[h["product"]]??""} × ${h["units"]}'),
          subtitle:Text([fmtDateTime(DateTime.parse(h[widget.activity?'at_time':'created_at'])),
            if(widget.activity)h['record_id']??'',if(vendors.containsKey(h['supplier']))vendors[h['supplier']],
            if(h['replacement']!=null)'→ ${names[h["replacement"]]}',h['note']??''].join('  ')),
          trailing:widget.activity?null:Text(money(h['line_total']??h['units']*h['rate'])))),
      ])));
  }
}

Future<void> barcodeLabel(BuildContext context,Product p)async{
  try{
    var code=p.barcode??'';
    if(code.isEmpty){
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:Text('Generate barcode for ${p.name}?'),
        content:const Text('This will save a new code to the product and print labels for it.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Generate'))]));
      if(ok!=true||!context.mounted)return;
      code='DS${p.id.replaceAll("-","").substring(0,12).toUpperCase()}';
      final row=await _db.from('products').update({'barcode':code}).eq('id',p.id)
          .or('barcode.is.null,barcode.eq.""').select('barcode').single();
      code=row['barcode'];ShopSync.changed();
    }
    if(!context.mounted)return;
    final copies=await showDialog<int>(context:context,builder:(ctx)=>SimpleDialog(
      title:Text(tr('How many labels?')),children:[for(final n in const [1,6,12,24,48])
        SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,n),child:Text('$n'))]));
    if(copies==null)return;
    final doc=pw.Document();
    doc.addPage(pw.MultiPage(build:(_)=>[pw.Wrap(spacing:12,runSpacing:12,children:[
      for(var i=0;i<copies;i++)pw.Column(mainAxisSize:pw.MainAxisSize.min,children:[
        pw.Text(p.name,maxLines:1),pw.BarcodeWidget(barcode:pw.Barcode.code128(),data:code,width:200,height:48),
        pw.Text('Rs. ${p.retailPrice.toStringAsFixed(2)}'),
      ]),
    ])]));
    final bytes=await doc.save();
    if(context.mounted)await Printing.layoutPdf(onLayout:(_)async=>bytes);
  }catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(errText(e))));}
}
