import '../../core/ui.dart';
import '../../core/language.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../data/repo.dart';
import '../../data/shop_sync.dart';

class Approvals extends StatefulWidget{
  const Approvals({super.key});
  @override
  State<Approvals> createState()=>_ApprovalsState();
}
class _ApprovalsState extends State<Approvals> with ShopWatch<Approvals>{
  @override
  void refreshShop(){if(!busy)setState((){pending=load();});}
  final db=Supabase.instance.client;
  bool busy=false,owner=false;
  Future<List<Map<String,dynamic>>> load()async{
    owner=(await Repo.myProfile())?['role']=='owner';
    return await db.from('product_reviews').select().isFilter('accepted',null).order('created_at');
  }
  late var pending=load();
  Future<void> decide(String id,bool yes)async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      await db.rpc('decide_product',params:{'p_id':id,'p_accept':yes});
      ShopSync.changed();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(errText(e))));
    }finally{
      if(mounted)setState((){busy=false;pending=load();});
    }
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(tr('Approvals')),actions:[IconButton(tooltip:tr('Refresh'),icon:const Icon(Icons.refresh),onPressed:()=>setState((){pending=load();}))]),
    body:FutureBuilder<List<Map<String,dynamic>>>(future:pending,builder:(_,snap){
      if(snap.hasError)return Center(child:Text(errText(snap.error!)));
      if(!snap.hasData)return Center(child:CircularProgressIndicator());
      if(snap.data!.isEmpty)return EmptyState(tr('No pending edits'), icon: Icons.fact_check_outlined);
      return ListView(padding:const EdgeInsets.all(16),children:[
        for(final r in snap.data!)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(r['label'],style:Theme.of(context).textTheme.titleLarge),
            Text(DateTime.parse(r['created_at']).toLocal().toString()),
            for(final k in (r['proposed'] as Map).keys)Text('$k  ·  ${r["before_values"][k]??"—"} → ${r["proposed"][k]??"—"}'),
            if(owner)Wrap(children:[
              TextButton(onPressed:busy?null:()=>decide(r['id'],false),child:Text(tr('Reject'))),
              FilledButton(onPressed:busy?null:()=>decide(r['id'],true),child:Text(tr('Approve'))),
            ]),
          ]))),
      ]);
    }));
}
