import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/bill_models.dart' show money;
import '../reports/reports_screen.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../udhar/udhar_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onGoTab});
  final void Function(int tab) onGoTab;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<DashData> _f = Repo.dashboard();

  Timer? timer;
  bool refreshing = false;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (ModalRoute.of(context)?.isCurrent == true && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _reload();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    if (refreshing) return;
    refreshing = true;
    final f = Repo.dashboard();
    setState(() { _f = f; });
    try {
      await f;
    } catch (_) {} finally { refreshing = false; }
  }

  Future<void> _openUdhar() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UdharScreen()));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(onRefresh:_reload,
    child:FutureBuilder<DashData>(future:_f,builder:(context,snap) {
      if (snap.hasError) return Center(child:TextButton.icon(icon:const Icon(Icons.refresh),
        onPressed:_reload,label:Text('Retry · ${errText(snap.error!)}')));
      if (!snap.hasData) return const Center(child:CircularProgressIndicator());
      return Overview(data:snap.data!,go:widget.onGoTab,credit:_openUdhar,reload:_reload);
    }));
}

class Overview extends StatelessWidget {
  const Overview({super.key,required this.data,required this.go,required this.credit,required this.reload});
  final DashData data;
  final ValueChanged<int> go;
  final VoidCallback credit,reload;

  Widget _sales(BuildContext context) => Container(
    padding:const EdgeInsets.all(22),
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),
      gradient:const LinearGradient(colors:[Color(0xff082757),Color(0xff0958C6)],end:Alignment.bottomRight)),
    child:Stack(children:[
      for (final r in [170.0,220.0,270.0])
        Positioned(top:-r*.57,right:-r*.35,child:Container(width:r,height:r,
          decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(width:12,color:Colors.white.withAlpha(13))))),
      Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          const Expanded(child:Align(alignment:Alignment.centerLeft,child:FittedBox(
            fit:BoxFit.scaleDown,child:Text("Today's sales",style:TextStyle(color:Colors.white,fontWeight:FontWeight.w600))))),
          const SizedBox(width:8),
          DecoratedBox(decoration:BoxDecoration(color:Colors.white.withAlpha(35),borderRadius:BorderRadius.circular(20)),
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:5),
              child:Text('${data.bills} bills',style:const TextStyle(color:Colors.white,fontSize:12)))),
        ]),
        FittedBox(child:Text(money(data.sale),style:const TextStyle(color:Colors.white,fontSize:36,fontWeight:FontWeight.w800,letterSpacing:-1))),
        const Divider(color:Colors.white30,height:26),
        Row(children:[
          for (final p in [('Cash',data.cash),('Online',data.online),('Credit',data.udhar)])
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(p.$1,style:const TextStyle(color:Colors.white70,fontSize:12)),
              FittedBox(child:Text(money(p.$2),style:const TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.bold))),
            ])),
        ]),
      ]),
    ]));

  Widget _tasks(BuildContext context) => Card(margin:EdgeInsets.zero,child:Column(children:[
    for (final item in <(IconData,String,String,Color,VoidCallback)>[
      (Icons.local_shipping_outlined,'New orders','${data.pendingOrders}',kBlue,()=>go(3)),
      (Icons.inventory_2_outlined,'Low stock','${data.lowStock}',const Color(0xffAD5700),()=>go(2)),
      (Icons.account_balance_wallet_outlined,'Udhar due',money(data.totalDue),kRed,credit),
    ]) ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:14),minVerticalPadding:10,
      leading:CircleAvatar(backgroundColor:Color.alphaBlend(item.$4.withAlpha(26),Colors.white),
        child:Icon(item.$1,color:item.$4,size:20)),
      title:Text(item.$2,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),
      subtitle:item.$2=='Udhar due'?Text('${data.overdue} overdue · ${data.dueCustomers} accounts',style:const TextStyle(fontSize:11)):null,
      trailing:ConstrainedBox(constraints:const BoxConstraints(maxWidth:96),
        child:FittedBox(fit:BoxFit.scaleDown,child:Text(item.$3,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:17)))),
      onTap:item.$5),
  ]));

  Widget _chart(BuildContext context) {
    final series = [('sale','Sales',context.night?const Color(0xff7FB5FF):kBlue),
      ('profit','Gross profit',context.night?const Color(0xff4AD8BD):sea),
      ('expense','Expenses',const Color(0xffEE5361))];
    final peak=[1.0,for (final day in data.chart) for (final s in series) numD(day[s.$1]).abs()]
        .reduce((a,b)=>a>b?a:b);
    final loss=data.chart.any((d)=>numD(d['profit'])<0);
    return Card(margin:EdgeInsets.zero,child:Padding(padding:const EdgeInsets.all(18),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          const Expanded(child:Align(alignment:Alignment.centerLeft,child:FittedBox(fit:BoxFit.scaleDown,
            child:Text('Last 7 days',style:TextStyle(fontWeight:FontWeight.w800,fontSize:18))))),
          TextButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const ReportsScreen())),
            child:const Text('Reports  →')),
        ]),
        Wrap(spacing:16,runSpacing:6,children:[
          for(final s in series) Row(mainAxisSize:MainAxisSize.min,children:[
            Icon(Icons.circle,size:10,color:s.$3),const SizedBox(width:5),Text(s.$2,style:const TextStyle(fontSize:12)),
          ]),
        ]),
        const SizedBox(height:18),
        SizedBox(height:loss?246:140,child:Stack(children:[
          for(final y in [0.0,52.0,104.0]) Positioned(left:0,right:0,top:y,child:Divider(height:1,color:context.line)),
          Row(children:[
            for (final day in data.chart) Expanded(child:Tooltip(
              message:[day['day'],for(final s in series) '${s.$2}  ${money(numD(day[s.$1]))}'].join('\n'),
              triggerMode:TooltipTriggerMode.tap,
              child:Column(children:[
                SizedBox(height:loss?210:105,child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                  for(final s in series) Flexible(child:Container(
                    constraints:const BoxConstraints(maxWidth:17),margin:const EdgeInsets.symmetric(horizontal:1),
                    child:Stack(children:[
                      Positioned(left:0,right:0,top:104.0-(numD(day[s.$1])>0?104*numD(day[s.$1])/peak:0),
                        height:104*numD(day[s.$1]).abs()/peak,
                        child:DecoratedBox(decoration:BoxDecoration(color:s.$3,borderRadius:BorderRadius.circular(4)))),
                    ]))),
                ])),
                const SizedBox(height:8),
                FittedBox(child:Text(day['day'].toString().substring(5).split('-').reversed.join('/'),
                  style:TextStyle(fontSize:11,color:context.hint))),
              ]))),
          ]),
        ])),
        Text('Estimated profit includes items with known costs. Refreshes every minute.',
          style:TextStyle(fontSize:12,color:context.hint)),
      ])));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder:(context,c) {
    final wide=c.maxWidth>=810;
    return ListView(physics:const AlwaysScrollableScrollPhysics(),padding:EdgeInsets.all(wide?26:14),children:[
      Row(children:[
        const Expanded(child:Align(alignment:Alignment.centerLeft,child:FittedBox(fit:BoxFit.scaleDown,
          child:Text('Overview',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800,letterSpacing:-.7))))),
        IconButton(tooltip:'Refresh',onPressed:reload,icon:const Icon(Icons.refresh_rounded)),
        FilledButton.icon(onPressed:()=>go(1),icon:const Icon(Icons.add),label:const Text('New bill')),
      ]),
      const SizedBox(height:16),
      if (wide) Row(children:[
        Expanded(flex:6,child:_sales(context)),const SizedBox(width:18),
        Expanded(flex:5,child:_tasks(context)),
      ]) else ...[_sales(context),const SizedBox(height:14),_tasks(context)],
      const SizedBox(height:18),
      if(data.chart.isNotEmpty) _chart(context),
      const SizedBox(height:18),
      Wrap(spacing:10,runSpacing:10,children:[
        for (final item in <(IconData,String,VoidCallback)>[
          (Icons.qr_code_scanner,'Scan item',()=>go(1)),
          (Icons.inventory_2_outlined,'Stock',()=>go(2)),
          (Icons.menu_book_outlined,'Udhar',credit),
          (Icons.local_shipping_outlined,'Orders',()=>go(3)),
        ]) OutlinedButton.icon(onPressed:item.$3,icon:Icon(item.$1,size:18),label:Text(item.$2)),
      ]),
    ]);
  });
}
