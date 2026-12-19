import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../data/bill_queue.dart';
import '../../core/theme.dart';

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
      title: const Text('Discard pending entry?'),
      content: const Text('This requires a connection. A completed entry will remain in history.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Back')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Discard')),
      ],
    ));
    if (ok==true && mounted) await _refresh(key:key);
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Sync & conflicts')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      if (busy) const LinearProgressIndicator(),
      Card(child:Padding(padding:const EdgeInsets.all(22),child:Column(children:[
        Icon(rows.isEmpty?Icons.cloud_done_outlined:Icons.cloud_upload_outlined,size:40,color:context.accent),
        const SizedBox(height:8),
        Text(busy?'Checking…':'${rows.length} pending',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:21)),
        if(message.isNotEmpty) Text(message),
      ]))),
      FilledButton(onPressed:busy?null:()=>_refresh(retry:true),child:const Text('Retry pending entries')),
      for (final row in rows.entries)
        Card(child:ListTile(
          title:Text("${row.value['p_kind'] ?? 'Bill'} · ${row.value['p_request'].toString().substring(0,6)}"),
          subtitle:Text("${row.value['p_body'] ?? row.value['p_items']}\n${BillQueue.conflicts[row.key] ?? 'Awaiting confirmation'}"),
          trailing:IconButton(tooltip:'Discard',onPressed:busy?null:()=>_discard(row.key),icon:const Icon(Icons.delete_outline)),
        )),
    ]),
  );
}
