import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/language.dart';
import '../../data/models.dart';
import '../../data/bill_models.dart';
import '../../data/repo.dart';
import '../../data/shop_sync.dart';
import 'receipt_parser.dart';

class ReceiptReview extends StatefulWidget {
  const ReceiptReview(this.receipt,this.products,this.categories,{super.key});
  final ParsedReceipt receipt;
  final List<Product> products;
  final List<Category> categories;
  @override
  State<ReceiptReview> createState()=>_ReviewState();
}

class _ReviewState extends State<ReceiptReview>{
  ParsedReceipt get receipt=>widget.receipt;
  List<ReceiptLine> get items=>receipt.items;
  bool busy=false;
  bool checked=false;
  void message(String text)=>ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()..showSnackBar(SnackBar(content:Text(text)));

  Widget field(String label,String initial,ValueChanged<String> update,{bool number=false,Object? tag})=>
    Padding(padding:const EdgeInsets.symmetric(vertical:6),
      child:TextFormField(key:ValueKey((label,tag)),initialValue:initial,
        keyboardType:number?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
        decoration:InputDecoration(labelText:tr(label),isDense:true,border:const OutlineInputBorder()),
        onChanged:(v)=>setState(()=>update(v.trim()))));

  Future<void> choose(ReceiptLine item)async{
    var search='';
    final result=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(_,change)=>
      AlertDialog(title:TextField(autofocus:true,decoration:InputDecoration(hintText:tr('Search products')),
        onChanged:(v)=>change(()=>search=normalized(v))),
        content:SizedBox(width:420,height:360,child:ListView(children:[
          ListTile(leading:const Icon(Icons.add),title:Text(tr('Naya product')),onTap:()=>Navigator.pop(ctx,'new')),
          for(final p in widget.products)
            if(p.active&&normalized('${p.brand} ${p.name} ${p.barcode}').contains(search))
              ListTile(title:Text(p.name),subtitle:Text('${p.brand??''} · ${p.stock} ${p.unit} · ${money(p.purchasePrice)}'),
                onTap:()=>Navigator.pop(ctx,p.id)),
        ])))));
    if(!mounted||result==null)return;
    setState((){
      item.product=widget.products.where((p)=>p.id==result).firstOrNull;
      final chosen=item.product;
      if(chosen!=null){
        item.name=chosen.name;
        if(!chosen.packs.containsKey(item.pack))item.pack=chosen.packs.keys.first;
      }
      if(item.product?.pieces==false)item.pack=item.product!.unit;
      if(item.product==null&&!receiptUnits.contains(item.pack))item.pack='Piece';
    });
  }

  Widget line(ReceiptLine item,int index){
    final p=item.product;
    final packs=p==null?receiptUnits:p.packs.keys.toList();
    final category=widget.categories.where((c)=>p==null?
      normalized(c.name)==normalized(item.category):c.id==p.categoryId).firstOrNull;
    final similar=p==null&&item.name.length>=3?widget.products.where((x)=>
      normalized(x.name).contains(normalized(item.name))||normalized(item.name).contains(normalized(x.name))).take(2):<Product>[];
    return Card(key:ObjectKey(item),margin:const EdgeInsets.only(bottom:14),child:Padding(
      padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Text('#${index+1} · ${tr(p==null?'Naya product':'Matched product')}',
            style:TextStyle(fontWeight:FontWeight.bold,color:Theme.of(context).colorScheme.primary))),
          IconButton(tooltip:tr('Remove'),icon:const Icon(Icons.close),onPressed:()=>setState(()=>items.remove(item))),
        ]),
        if(item.source.isNotEmpty)Text(item.source,style:Theme.of(context).textTheme.bodySmall),
        if(p!=null)Text('${p.name} · ${category?.name??p.unit}',style:Theme.of(context).textTheme.titleMedium),
        if(similar.isNotEmpty)Text('${tr('Check similar products')} · ${similar.map((e)=>e.name).join(', ')}'),
        Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>choose(item),
          icon:const Icon(Icons.search),label:Text(tr('Select product')))),
        if(p==null)...[
          field('Barcode',item.barcode,(v)=>item.barcode=v),
          field('Product',item.name,(v)=>item.name=v),
          field('Category',item.category,(v)=>item.category=v,tag:categoryRevision[item]),
          if(category==null&&item.category.isNotEmpty)Text('+ ${tr('New category')} · ${item.category}'),
          if(widget.categories.isNotEmpty)Wrap(spacing:6,children:[
            for(final c in widget.categories.where((c)=>item.category.isEmpty||c.name.toLowerCase().contains(item.category.toLowerCase())).take(5))
              ActionChip(label:Text(c.name),onPressed:()=>setState((){item.category=c.name;categoryRevision[item]=c.name;})),
          ]),
          Row(children:[Expanded(child:field('Brand',item.brand,(v)=>item.brand=v)),const SizedBox(width:10),
            Expanded(child:field('HSN',item.hsn,(v)=>item.hsn=v))]),
        ],
        Row(children:[
          Expanded(child:field('Quantity',item.quantity,(v)=>item.quantity=v,number:true)),
          const SizedBox(width:12),
          Expanded(child:DropdownButton<String>(isExpanded:true,value:packs.contains(item.pack)?item.pack:null,
            hint:Text(tr('Unit')),items:[for(final pack in packs)DropdownMenuItem(value:pack,child:Text(tr(pack)))],
            onChanged:(v)=>setState(()=>item.pack=v!))),
        ]),
        if(p==null&&['Box','Packet'].contains(item.pack))
          field(item.pack=='Box'?'Pieces / box':'Pieces / packet',item.factor,(v)=>item.factor=v,number:true),
        if(p!=null&&item.multiplier==null)
          Text(tr('Check pack size'),style:TextStyle(color:Theme.of(context).colorScheme.error)),
        field('Price per selected unit',item.price,(v)=>item.price=v,number:true),
        if(p==null)Row(children:[
          Expanded(flex:2,child:field(looseUnits.contains(item.pack)?'Retail price':'Retail per piece',item.retail,(v)=>item.retail=v,number:true)),
          const SizedBox(width:10),Expanded(child:field('GST %',item.tax,(v)=>item.tax=v,number:true)),
        ]),
        if(item.units>0&&item.cost.isFinite&&item.cost>0)...[
          Text('${tr('Stock')} · ${p?.stock??0} → ${(p?.stock??0)+item.units} ${p?.unit??(looseUnits.contains(item.pack)?item.pack:'pcs')}   (+${item.units})',
            style:const TextStyle(fontWeight:FontWeight.bold)),
          Text('${tr('Unit cost')} · ${p==null?'':'${money(p.purchasePrice)} → '}${money(r2(item.cost))}'),
        ],
        if(!item.valid)Text(tr('Check highlighted row'),style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ])));
  }
  final categoryRevision=<ReceiptLine,String>{};

  Future<void> confirm()async{
    if(busy)return;
    if(receipt.skipped.isNotEmpty&&!checked){message(tr('Check unmatched lines'));return;}
    final date=DateTime.tryParse(receipt.date);
    if(receipt.supplier.trim().isEmpty||receipt.invoice.trim().isEmpty||date==null||
        date.toIso8601String().split('T').first!=receipt.date||items.isEmpty||items.any((i)=>!i.valid)){
      message(tr('Check receipt details'));return;
    }
    final keys=<String>{};
    for(final i in items){
      if(!keys.add(i.product?.id??normalized(i.name))){
        message(tr('Combine duplicate lines'));return;
      }
    }
    final rows=items.map((i)=>i.payload()).toList();
    final total=items.fold<double>(0,(v,i)=>v+int.parse(i.quantity)*double.parse(i.price));
    final yes=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>AlertDialog(
      title:Text(tr('Confirm stock update')),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${receipt.supplier} · ${receipt.invoice}\n${receipt.date}'),
        const Divider(),
        for(final i in items)Text('${i.product?.name??i.name}  +${i.units} ${i.product?.unit??'pcs'} · ${money(r2(i.cost))}'),
        const Divider(),
        Text('${tr('Items subtotal')} · ${money(r2(total))}',style:const TextStyle(fontWeight:FontWeight.bold)),
        Text(tr('Review confirmation')),
        if(receipt.skipped.isNotEmpty)Text('${tr('Unmatched lines')} · ${receipt.skipped.length}',style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('Back'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Confirm and update stock')))]));
    if(yes!=true||!mounted||busy)return;
    setState(()=>busy=true);
    try{
      await Supabase.instance.client.rpc('receive_invoice',params:{
        'p_supplier':receipt.supplier.trim(),'p_invoice':receipt.invoice.trim(),
        'p_day':receipt.date,'p_items':rows,'p_confirm':true});
      Repo.clearCatalog();
      ShopSync.changed();
      if(mounted)Navigator.pop(context,true);
    }on PostgrestException catch(e){
      if(mounted)message(tr(errText(e)));
    }catch(_){
      if(mounted)message(tr('Check entries before retrying'));
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:Scaffold(
    appBar:AppBar(title:Text(tr('Review items'))),
    body:AbsorbPointer(absorbing:busy,child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:700),
      child:ListView(padding:const EdgeInsets.all(16),children:[
        if(items.isEmpty)Padding(padding:const EdgeInsets.only(bottom:14),
          child:Text(tr('No clear product rows. Go back and rotate the photo, or add items manually.'),
            style:TextStyle(color:Theme.of(context).colorScheme.error))),
        field('Supplier',receipt.supplier,(v)=>receipt.supplier=v),
        field('Invoice number',receipt.invoice,(v)=>receipt.invoice=v),
        field('Invoice date (YYYY-MM-DD)',receipt.date,(v)=>receipt.date=v),
        if(receipt.skipped.isNotEmpty)ExpansionTile(title:Text('${tr('Unmatched lines')} · ${receipt.skipped.length}'),
          children:[SelectableText(receipt.skipped.join('\n'))]),
        const SizedBox(height:12),
        if(receipt.skipped.isNotEmpty)CheckboxListTile(value:checked,onChanged:(v)=>setState(()=>checked=v==true),title:Text(tr('Check unmatched lines'))),
        for(var i=0;i<items.length;i++)line(items[i],i),
        if(items.length<150)OutlinedButton.icon(onPressed:()=>setState(()=>items.add(ReceiptLine(''))),
          icon:const Icon(Icons.add),label:Text(tr('Add row'))),
      ])))),
    bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(12),
      child:FilledButton(onPressed:busy||items.isEmpty?null:confirm,child:Text(tr(busy?'Saving…':'Review stock changes'))))),
  ));
}
