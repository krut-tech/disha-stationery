import '../../data/shop_sync.dart';
import '../../core/ui.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/language.dart';
import '../../data/bill_models.dart';
import '../../data/bill_queue.dart';
import '../../data/repo.dart';

double expectedCash(Map data,num opening,num expenses,num refunds)=>
  r2((opening+(data['Cash deposits']??0)-(data['Cash deposits refunded']??0)+data['Cash sales']+data['Cash collected']-expenses-refunds).toDouble());

class CounterTools extends StatefulWidget{
  const CounterTools({super.key,this.drawer=false});
  final bool drawer;
  @override
  State<CounterTools> createState()=>_Tools();
}

class _Tools extends State<CounterTools> with ShopWatch<CounterTools>{
  @override
  void refreshShop(){if(!busy)reload();}
  final db=Supabase.instance.client;
  final inputs=[for(var i=0;i<5;i++)TextEditingController()];
  late Future<dynamic> task=load();
  bool busy=false;
  String filter='Reorder',search='';
  List history=[];
  Future<dynamic> load()async{
    if(!widget.drawer)return await db.rpc('shelf_review');
    if((await BillQueue.pending()).isNotEmpty)throw StateError(tr('Finish sync first'));
    history=await db.from('cash_counts').select().order('id',ascending:false).limit(30);
    return await db.rpc('drawer_summary');
  }
  void reload(){
    final next = load();
    setState(() {
      task = next;
    });
  }
  @override
  void dispose(){for(final c in inputs){c.dispose();}super.dispose();}
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(tr(widget.drawer?'Day closing':'Stock planning')),actions:[
      IconButton(tooltip:tr('Refresh'),onPressed:busy?null:reload,icon:const Icon(Icons.refresh))]),
    body:SafeArea(child:FutureBuilder<dynamic>(future:task,builder:(_,s){
      if(!s.hasData&&s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(s.hasError)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(errText(s.error!))));
      return widget.drawer?drawer(s.data as Map):stock(s.data as List);
    })));
  Widget stock(List data){
    final rows=data.where((p)=>p['name'].toString().toLowerCase().contains(search)&&switch(filter){
      'Reorder'=>p['order']>0,'Fast sellers'=>p['sold']>0,'No sales · 90 days'=>p['slow']==true,
      'Price increases'=>(p['prices'] as List).any((q)=>q['previous']!=null&&q['cost']>q['previous']),
      _=>(p['prices'] as List).isNotEmpty,
    }).toList();
    return Column(children:[
      Padding(padding:const EdgeInsets.all(14),child:TextField(decoration:InputDecoration(
        prefixIcon:const Icon(Icons.search),labelText:tr('Search products')),onChanged:(v)=>setState(()=>search=v.trim().toLowerCase()))),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        for(final f in ['Reorder','Fast sellers','No sales · 90 days','Supplier prices','Price increases'])
          Padding(padding:const EdgeInsets.only(left:8),child:ChoiceChip(label:Text(tr(f)),selected:filter==f,onSelected:(_)=>setState(()=>filter=f))),
      ])),
      if(filter=='Reorder')Padding(padding:const EdgeInsets.all(14),child:Text(tr('Minimum plus 7 days of sales less stock'))),
      Expanded(child:rows.isEmpty?EmptyState(tr('No matches')):ListView.builder(
        itemCount:rows.length,itemBuilder:(_,i){
          final p=rows[i];
          return Card(margin:const EdgeInsets.symmetric(horizontal:14,vertical:5),child:Padding(
            padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(p['name'],style:Theme.of(context).textTheme.titleMedium),
              Text('${tr("Stock")} ${p["stock"]} ${p["unit"]}   ·   ${tr("Sold in 30 days")} ${p["sold"]}'),
              if(p['order']>0)Text('${tr("Reorder")}  ${p["order"]} ${p["unit"]}',style:TextStyle(color:Theme.of(context).colorScheme.primary)),
              for(final q in p['prices'])Text('${q["supplier"]} · ${q["previous"]==null?"":money(q["previous"])+" → "}${money(q["cost"])} / ${p["unit"]}'),
            ])));
        })),
    ]);
  }
  Future<void> save(Map data,List<double> amounts,double diff)async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(tr('Save count?')),content:Text('${tr("Actual cash")} ${money(amounts[1])}\n${tr("Difference")} ${money(diff)}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Confirm')))]));
    if(!mounted||ok!=true)return;
    setState(()=>busy=true);
    try{
      if((await BillQueue.pending()).isNotEmpty)throw StateError(tr('Finish sync first'));
      await db.rpc('record_drawer',params:{'p_summary':data,'p_open':amounts[0],'p_count':amounts[1],
        'p_expense':amounts[2],'p_refund':amounts[3],'p_note':inputs[4].text.trim()});
      if(!mounted)return;
      for(final c in inputs){c.clear();}
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Count saved'))));
      reload();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(errText(e))));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget drawer(Map data){
    const labels=['Opening cash','Actual cash','Cash expenses','Cash refunds','Reason for difference'];
    final a=[for(var i=0;i<4;i++)double.tryParse(inputs[i].text.trim())??(i>=2?0.0:-1.0)];
    final valid=a.every((v)=>v.isFinite&&v>=0&&v<1e11&&v==r2(v))&&a[2]<=data['Expenses']&&a[3]<=data['Refunds']&&
        inputs.take(4).every((c)=>c.text.isEmpty||double.tryParse(c.text.trim())!=null);
    final expected=valid?expectedCash(data,a[0],a[2],a[3]):0.0;
    final diff=valid?r2(a[1]-expected):0.0;
    Widget row(String label,num amount)=>ListTile(dense:true,title:Text(tr(label)),trailing:Text(money(amount),style:const TextStyle(fontWeight:FontWeight.w700)));
    return AbsorbPointer(absorbing:busy,child:ListView(padding:const EdgeInsets.all(16),children:[
      Text('${data["day"]} · IST',style:Theme.of(context).textTheme.titleLarge),
      for(final k in ['Cash sales','UPI sales','Cash deposits','UPI deposits','Cash deposits refunded','UPI deposits refunded','Other payments','New credit','Cash collected','Expenses','Return credit','Refunds'])row(k,data[k]??0),
      Text(tr('Enter only the cash part of expenses and refunds. Blank means zero.')),
      for(var i=0;i<labels.length;i++)Padding(padding:const EdgeInsets.only(top:14),child:TextField(
        controller:inputs[i],keyboardType:i==4?TextInputType.text:const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(labelText:tr(labels[i])),onChanged:(_)=>setState((){}))),
      if(valid)...[row('Expected cash',expected),row('Difference',diff)]else Text(tr('Check cash amounts')),
      FilledButton(onPressed:valid&&(diff==0||inputs[4].text.trim().isNotEmpty)?()=>save(data,a,diff):null,child:Text(tr('Save count'))),
      for(final h in history)ListTile(title:Text(fmtDateTime(DateTime.parse(h['counted_at']))),
        subtitle:Text('${tr("Expected cash")} ${money(h["expected"])} · ${tr("Actual cash")} ${money(h["counted"])}\n${h["note"]}'),
        trailing:Text(money(h['counted']-h['expected']))),
    ]));
  }
}
