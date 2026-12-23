import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../data/bill_queue.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart' show money;

String pendingSummary(Map<String,dynamic> row){
  final b=row['p_body'] as Map? ?? const {};
  String amount(Object? n)=>n is num && n.isFinite ? money(n):'—';
  switch(row['p_kind']){
    case 'pickup':return "${tr('Counter order')} · ${b['name']} · ${b['pickup']}";
    case 'payment':return "${tr('Payment')} · ${amount(b['amount'])} · ${b['mode'] ?? ''}";
    case 'expense':return "${b['category']} · ${amount(b['amount'])} · ${b['spent_on']}";
    case 'stock':
      final before=b['expected'], change=b['delta'];
      if(before is num && change is num)return "${b['name']} · $before → ${before+change}";
      return tr('Stock');
    case 'order':return "#${b['order']} · ${b['previous']} → ${b['status']}";
    default:
      final items=row['p_items'] as List? ?? const [];
      final count=items.whereType<Map>().fold<num>(0,(n,i)=>n+(i['qty'] is num?i['qty'] as num:0));
      return "${tr('Qty')} $count · ${tr('Paid')} ${amount(row['p_paid'])}";
  }
}

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});
  @override
  State<SyncScreen> createState()=>_SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> with ShopWatch<SyncScreen> {
  @override
  void refreshShop() { _refresh(); }

  Map<String,Map<String,dynamic>> rows = {};
  String message = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh({String? key,bool retry=false}) async {
    if (busy) return;
    setState(()=>busy=true);
    try {
      if (key!=null) {
        final result = await BillQueue.discard(key);
        message = result=='discarded' ? 'Discarded' : 'Already processed. Check history.';
      } else if (retry) {
        message = await BillQueue.sync(manual:true) ?? 'Sync in progress';
      }
      rows = await BillQueue.pending();
    } catch (e) {
      message = 'Cannot confirm. Check connection before retrying.';
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  Future<void> _discard(String key) async {
    final ok = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title: Text(tr('Discard pending entry?')),
      content: Text(tr('This requires a connection. A completed entry will remain in history.')),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Back'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Discard'))),
      ],
    ));
    if (ok==true && mounted) await _refresh(key:key);
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(tr('Sync & conflicts'))),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      if (busy) const LinearProgressIndicator(),
      Card(child:Padding(padding:const EdgeInsets.all(22),child:Column(children:[
        Icon(rows.isEmpty?Icons.cloud_done_outlined:Icons.cloud_upload_outlined,size:40,color:context.accent),
        const SizedBox(height:8),
        Text(busy?tr('Checking…'):'${rows.length} ${tr('Pending')}',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:21)),
        if(message.isNotEmpty) Text(message),
      ]))),
      FilledButton(onPressed:busy?null:()=>_refresh(retry:true),child:Text(tr('Retry pending entries'))),
      for (final row in rows.entries)
        Card(child:ListTile(
          title:Text("${row.value['p_kind'] ?? tr('Bill')} · ${(row.value['p_request']??'').toString().split('').take(6).join()}"),
          subtitle:Text("${pendingSummary(row.value)}\n${localizeServerMessage(BillQueue.conflicts[row.key] ?? tr('Awaiting confirmation'))}"),
          trailing:IconButton(tooltip:tr('Discard'),onPressed:busy?null:()=>_discard(row.key),icon:const Icon(Icons.delete_outline)),
        )),
    ]),
  );
}
