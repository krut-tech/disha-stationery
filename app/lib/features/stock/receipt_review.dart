import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/language.dart';
import '../../data/models.dart';
import '../../data/bill_models.dart';
import '../../data/repo.dart';
import '../../data/shop_sync.dart';
import 'product_form_screen.dart';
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
    setState(()=>assign(item,widget.products.where((p)=>p.id==result).firstOrNull));
  }

  void assign(ReceiptLine item,Product? chosen){
      item.product=chosen;
      if(chosen!=null){
        item.name=chosen.name;
        if(!chosen.packs.containsKey(item.pack))item.pack=chosen.packs.keys.first;
      }
      if(item.product?.pieces==false)item.pack=item.product!.unit;
      if(item.product==null&&!receiptUnits.contains(item.pack))item.pack='Piece';
  }

  // Supplier wording → the product picked for it last time, kept on this device.
  static const memory=FlutterSecureStorage();
  static const memoryKey='scan_names';
  final scanned=<ReceiptLine,String>{};

  Future<Map<String,dynamic>> remembered()async{
    try{
      return jsonDecode(await memory.read(key:memoryKey)??'{}') as Map<String,dynamic>;
    }catch(_){return {};}
  }

  Future<void> recall()async{
    for(final item in items){
      if(item.name.trim().isNotEmpty)scanned[item]=normalized(item.name);
    }
    final known=await remembered();
    if(!mounted||known.isEmpty)return;
    setState((){
      for(final item in items){
        if(item.product!=null)continue;
        final id=known[scanned[item]];
        final match=widget.products.where((p)=>p.id==id&&p.active).firstOrNull;
        if(match!=null)assign(item,match);
      }
    });
  }

  Future<void> remember()async{
    final known=await remembered();
    for(final item in items){
      final words=scanned[item],p=item.product;
      if(words!=null&&p!=null&&words!=normalized(p.name))known[words]=p.id;
    }
    try{
      await memory.write(key:memoryKey,value:jsonEncode(known));
    }catch(_){ /* Matching again next time is enough. */ }
  }

  /// The sale price no longer covers this bill's cost with GST.
  bool lowMargin(ReceiptLine item){
    final p=item.product;
    final cost=item.cost;
    return p!=null&&cost.isFinite&&cost>0&&p.retailPrice<=cost*(1+p.gstRate/100);
  }

  /// The old markup applied to the new cost, both with GST.
  double? suggested(ReceiptLine item,Product p){
    final old=p.purchasePrice*(1+p.gstRate/100);
    if(old<=0||p.retailPrice<=old)return null;
    return (p.retailPrice/old*item.cost*(1+p.gstRate/100)).ceilToDouble();
  }

  /// Opens the normal product screen, then reads the product again.
  Future<void> editProduct(Product product)async{
    final saved=await Navigator.push<bool>(context,MaterialPageRoute(
      builder:(_)=>ProductFormScreen(product:product,categories:widget.categories)));
    if(!mounted||saved!=true)return;
    setState(()=>busy=true);
    try{
      Repo.clearCatalog();
      final fresh=(await Repo.catalog()).$1;
      if(!mounted)return;
      setState((){
        // Updated in place so the scan screen behind sees the same products.
        widget.products..clear()..addAll(fresh);
        for(final item in items){
          final old=item.product;
          if(old==null)continue;
          final now=fresh.where((p)=>p.id==old.id&&p.active).firstOrNull;
          item.product=now;
          if(now!=null){
            item.name=now.name;
            if(!now.packs.containsKey(item.pack))item.pack=now.packs.keys.first;
          }else if(!receiptUnits.contains(item.pack)){
            item.pack='Piece';
          }
        }
      });
      ShopSync.changed();
    }catch(_){
      if(mounted)message(tr('Could not reload the product. Go back and scan again.'));
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }

  /// What the shop has on record for a matched product.
  Widget details(ReceiptLine item,Product p){
    String price(double? v)=>v==null?'—':money(v);
    return Container(
      margin:const EdgeInsets.only(bottom:6),padding:const EdgeInsets.all(12),
      decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius:BorderRadius.circular(12)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${tr('Stock')}: ${p.stock} ${p.unit} · ${tr('Kharid rate')}: ${price(p.purchasePrice)}'),
        Text('${tr('Retail rate')}: ${price(p.retailPrice)} · ${tr('Wholesale rate')}: ${price(p.wholesalePrice)}'),
        Text('${tr('MRP')}: ${price(p.mrp)} · ${tr('GST %')}: ${p.gstRate.toStringAsFixed(0)}'),
        if((p.barcode??'').isNotEmpty)Text('${tr('Barcode')}: ${p.barcode}'),
        if(lowMargin(item))Text(tr('Retail price is not above cost with GST'),
          style:TextStyle(color:warn,fontWeight:FontWeight.w600)),
        if(lowMargin(item)&&suggested(item,p)!=null)Text('${tr('Suggested retail rate')}: ${money(suggested(item,p)!)}'),
        Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(
          onPressed:()=>editProduct(p),icon:const Icon(Icons.edit_outlined),label:Text(tr('Product edit')))),
      ]));
  }

  final opened=<ReceiptLine>{};
  final anchors=<ReceiptLine,GlobalKey>{};

  Color get good=>Theme.of(context).brightness==Brightness.dark?const Color(0xFF6FD39B):const Color(0xFF0F7B4F);
  Color get warn=>Theme.of(context).brightness==Brightness.dark?const Color(0xFFFFC266):const Color(0xFF8A5200);

  /// One line that says what will happen: 72 pcs × ₹39.69.
  String summary(ReceiptLine item){
    final p=item.product;
    final unit=p?.unit??(looseUnits.contains(item.pack)?item.pack:'pcs');
    if(item.units<=0)return '${tr('Quantity')} ?';
    final cost=item.cost;
    return cost.isFinite&&cost>0?'${item.units} $unit × ${money(r2(cost))} = ${money(r2(cost*item.units))}':'${item.units} $unit';
  }

  Widget line(ReceiptLine item,int index){
    final p=item.product;
    final need=item.missing;
    final ready=item.valid;
    final state=ready?tr(item.doubtful?'Check with bill':'Ready')
        :'${tr('Fill in')}: ${need.isEmpty?tr('Check highlighted row'):need.map(tr).join(', ')}';
    final color=ready&&!item.doubtful?good:warn;
    return Card(key:anchors.putIfAbsent(item,GlobalKey.new),margin:const EdgeInsets.only(bottom:10),
      clipBehavior:Clip.antiAlias,
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        InkWell(onTap:()=>setState(()=>opened.contains(item)?opened.remove(item):opened.add(item)),
          child:Padding(padding:const EdgeInsets.all(14),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Icon(ready&&!item.doubtful?Icons.check_circle:Icons.error_outline,color:color,size:22),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(item.name.isEmpty?tr('Naya product'):item.name,
                style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w700)),
              const SizedBox(height:2),
              Text(summary(item),style:Theme.of(context).textTheme.bodyLarge),
              if(item.free>0)Text('${tr('Free goods included')}: ${item.free}'),
              const SizedBox(height:2),
              Text('${tr(p==null?'Naya product':'Matched product')} · $state',
                style:TextStyle(color:color,fontWeight:FontWeight.w600)),
              if(lowMargin(item))Text(tr('Retail price is not above cost with GST'),style:TextStyle(color:warn)),
            ])),
            Icon(opened.contains(item)?Icons.expand_less:Icons.expand_more),
          ]))),
        if(opened.contains(item))Padding(padding:const EdgeInsets.fromLTRB(14,0,14,14),child:editor(item)),
      ]));
  }

  Widget editor(ReceiptLine item){
    final p=item.product;
    final packs=p==null?receiptUnits:p.packs.keys.toList();
    final category=widget.categories.where((c)=>p==null?
      normalized(c.name)==normalized(item.category):c.id==p.categoryId).firstOrNull;
    final similar=p==null&&item.name.length>=3?widget.products.where((x)=>
      normalized(x.name).contains(normalized(item.name))||normalized(item.name).contains(normalized(x.name))).take(2):<Product>[];
    return Column(key:ObjectKey(item),crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Divider(),
      if(item.source.isNotEmpty)Text(item.source,style:Theme.of(context).textTheme.bodySmall),
      if(p!=null)Text('${p.name} · ${category?.name??p.unit}',style:Theme.of(context).textTheme.titleMedium),
      if(p!=null)details(item,p),
      if(similar.isNotEmpty)Text('${tr('Check similar products')} · ${similar.map((e)=>e.name).join(', ')}'),
      Wrap(children:[
        TextButton.icon(onPressed:()=>choose(item),icon:const Icon(Icons.search),label:Text(tr('Select product'))),
        TextButton.icon(onPressed:()=>setState((){items.remove(item);opened.remove(item);}),
          icon:const Icon(Icons.close),label:Text(tr('Remove'))),
      ]),
      if(p==null)...[
        field('Product',item.name,(v){
          final auto=item.category.isEmpty||item.category==pickCategory(item.name,widget.products,widget.categories);
          item.name=v;
          if(auto){
            item.category=pickCategory(v,widget.products,widget.categories);
            categoryRevision[item]=item.category;
          }
        }),
        field('Category',item.category,(v)=>item.category=v,tag:categoryRevision[item]),
        if(category==null&&item.category.isNotEmpty)Text('+ ${tr('New category')} · ${item.category}'),
        if(widget.categories.isNotEmpty)Wrap(spacing:6,children:[
          for(final c in widget.categories.where((c)=>item.category.isEmpty||c.name.toLowerCase().contains(item.category.toLowerCase())).take(5))
            ActionChip(label:Text(c.name),onPressed:()=>setState((){
              // Also fill the other new items of the same series that have none.
              final series=item.name.trim().split(' ').first.toLowerCase();
              for(final i in items){
                if(i==item||(series.length>=2&&i.product==null&&i.category.trim().isEmpty&&
                    i.name.trim().split(' ').first.toLowerCase()==series)){
                  i.category=c.name;categoryRevision[i]=c.name;
                }
              }
            })),
        ]),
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
        const SizedBox(width:10),Expanded(child:taxPicker(item)),
      ]),
      if(p==null)...[
        Row(children:[Expanded(child:field('Brand',item.brand,(v)=>item.brand=v)),const SizedBox(width:10),
          Expanded(child:field('HSN',item.hsn,(v)=>item.hsn=v))]),
        field('Barcode',item.barcode,(v)=>item.barcode=v),
      ],
      if(item.units>0&&item.cost.isFinite&&item.cost>0)...[
        Text('${tr('Stock')} · ${p?.stock??0} → ${(p?.stock??0)+item.units} ${p?.unit??(looseUnits.contains(item.pack)?item.pack:'pcs')}   (+${item.units})',
          style:const TextStyle(fontWeight:FontWeight.bold)),
        Text('${tr('Unit cost')} · ${p==null?'':'${money(p.purchasePrice)} → '}${money(r2(item.cost))}'),
      ],
    ]);
  }

  /// Totals at the top, so a wrong reading is noticed before saving.
  Widget overview(){
    final total=items.fold<double>(0,(sum,i)=>sum+(i.amount??
        (i.units>0&&i.cost.isFinite&&i.free==0?i.cost*i.units:0)));
    final units=items.fold<int>(0,(sum,i)=>sum+i.units);
    final bill=receipt.billTaxable;
    final matches=bill!=null&&(bill-total).abs()<=1;
    return Card(margin:const EdgeInsets.only(bottom:12),child:Padding(padding:const EdgeInsets.all(14),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${tr('Items')}: ${items.length} · ${tr('Quantity')}: $units',
          style:Theme.of(context).textTheme.titleMedium),
        Text('${tr('Items subtotal')} · ${money(r2(total))}'),
        if(bill!=null)Text(matches?'✓ ${tr('Matches bill total')}'
            :'${tr('Items total differs from bill total')} · ${money(r2(bill))}',
          style:TextStyle(color:matches?good:warn,fontWeight:FontWeight.w600)),
      ])));
  }

  /// One tap fills the category of every new item that has none.
  Widget bulkCategory(){
    final empty=items.where((i)=>i.product==null&&i.category.trim().isEmpty).toList();
    if(empty.length<2||widget.categories.isEmpty)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.only(bottom:12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('${tr('Category for new items')} (${empty.length})'),
      Wrap(spacing:6,children:[
        for(final c in widget.categories)
          ActionChip(label:Text(c.name),onPressed:()=>setState((){
            for(final i in empty){i.category=c.name;categoryRevision[i]=c.name;}
          })),
      ]),
    ]));
  }

  void showFirstInvalid(){
    final item=items.where((i)=>!i.valid).firstOrNull;
    if(item==null)return;
    setState(()=>opened.add(item));
    WidgetsBinding.instance.addPostFrameCallback((_){
      final target=anchors[item]?.currentContext;
      if(target!=null)Scrollable.ensureVisible(target,duration:const Duration(milliseconds:250));
    });
  }

  final categoryRevision=<ReceiptLine,String>{};

  @override
  void initState(){
    super.initState();
    for(final i in items){
      if(i.product==null)i.category=pickCategory(i.name,widget.products,widget.categories);
    }
    loadSuppliers();
    recall();
  }

  List<String> suppliers=[];
  int supplierPick=0;

  Future<void> loadSuppliers()async{
    try{
      final rows=await Supabase.instance.client.from('suppliers').select('name').eq('active',true).order('name',ascending:true);
      if(mounted)setState(()=>suppliers=[for(final r in rows)r['name'] as String]);
    }catch(_){ /* The name can still be typed. */ }
  }

  Widget supplierField()=>Row(children:[
    Expanded(child:field('Supplier',receipt.supplier,(v)=>receipt.supplier=v,tag:supplierPick)),
    if(suppliers.isNotEmpty)PopupMenuButton<String>(
      tooltip:tr('Saved suppliers'),icon:const Icon(Icons.arrow_drop_down_circle_outlined),
      onSelected:(v)=>setState((){receipt.supplier=v;supplierPick++;}),
      itemBuilder:(_)=>[for(final v in suppliers)PopupMenuItem(value:v,child:Text(v))]),
  ]);

  Widget taxPicker(ReceiptLine item){
    final now=double.tryParse(item.tax);
    final rates={...gstRates,if(now!=null)now}.toList()..sort();
    return Padding(padding:const EdgeInsets.symmetric(vertical:6),
      child:InputDecorator(decoration:InputDecoration(labelText:tr('GST %')),isEmpty:now==null,
        child:DropdownButtonHideUnderline(child:DropdownButton<double>(
          value:now,isExpanded:true,isDense:true,
          items:[for(final g in rates)DropdownMenuItem(value:g,child:Text('${g.toStringAsFixed(g%1==0?0:2)}%'))],
          onChanged:(v)=>setState(()=>item.tax=v==null?'':v.toStringAsFixed(v%1==0?0:2))))));
  }

  Widget datePicker()=>Padding(padding:const EdgeInsets.symmetric(vertical:6),
    child:InkWell(
      onTap:()async{
        final now=DateTime.now();
        final old=DateTime.tryParse(receipt.date);
        final first=DateTime(2000);
        final picked=await showDatePicker(context:context,firstDate:first,lastDate:now,
          initialDate:old==null||old.isBefore(first)||old.isAfter(now)?now:old);
        if(picked!=null&&mounted)setState(()=>receipt.date=picked.toIso8601String().split('T').first);
      },
      child:InputDecorator(
        decoration:InputDecoration(labelText:tr('Invoice date'),suffixIcon:const Icon(Icons.calendar_today,size:18)),
        isEmpty:receipt.date.isEmpty,
        child:Text(receipt.date))));

  Future<void> confirm()async{
    if(busy)return;
    if(receipt.skipped.isNotEmpty&&!checked){message(tr('Check unmatched lines'));return;}
    final date=DateTime.tryParse(receipt.date);
    if(receipt.supplier.trim().isEmpty||receipt.invoice.trim().isEmpty||date==null||
        date.toIso8601String().split('T').first!=receipt.date||items.isEmpty||items.any((i)=>!i.valid)){
      message(tr('Check receipt details'));showFirstInvalid();return;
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
      await remember();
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
  Widget build(BuildContext context){
    final waiting=items.where((i)=>!i.valid).length;
    return PopScope(canPop:!busy&&items.isEmpty,
      onPopInvokedWithResult:(didPop,_)async{
        if(didPop||busy)return;
        final nav=Navigator.of(context);
        if(await confirmDiscard(context)&&mounted)nav.pop();
      },child:Scaffold(
    appBar:AppBar(title:Text(tr('Review items'))),
    body:AbsorbPointer(absorbing:busy,child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:700),
      child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(items.isEmpty)Padding(padding:const EdgeInsets.only(bottom:14),
          child:Text(tr('No clear product rows. Go back and rotate the photo, or add items manually.'),
            style:TextStyle(color:Theme.of(context).colorScheme.error))),
        supplierField(),
        Row(children:[
          Expanded(child:field('Invoice number',receipt.invoice,(v)=>receipt.invoice=v)),
          const SizedBox(width:10),
          Expanded(child:datePicker()),
        ]),
        const SizedBox(height:6),
        if(items.isNotEmpty)overview(),
        bulkCategory(),
        for(var i=0;i<items.length;i++)line(items[i],i),
        if(items.length<150)OutlinedButton.icon(onPressed:()=>setState((){
            final item=ReceiptLine('');items.add(item);opened.add(item);}),
          icon:const Icon(Icons.add),label:Text(tr('Add row'))),
        if(receipt.skipped.isNotEmpty)...[
          ExpansionTile(title:Text('${tr('Unmatched lines')} · ${receipt.skipped.length}'),
            children:[SelectableText(receipt.skipped.join('\n'))]),
          CheckboxListTile(value:checked,onChanged:(v)=>setState(()=>checked=v==true),title:Text(tr('Check unmatched lines'))),
        ],
      ]))))),
    bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(12),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(waiting>0)Padding(padding:const EdgeInsets.only(bottom:6),
          child:Text('${tr('Items needing details')}: $waiting',textAlign:TextAlign.center,
            style:TextStyle(color:warn,fontWeight:FontWeight.w600))),
        FilledButton(onPressed:busy||items.isEmpty?null:confirm,child:Text(tr(busy?'Saving…':'Review stock changes'))),
      ]))),
  ));
  }
}
