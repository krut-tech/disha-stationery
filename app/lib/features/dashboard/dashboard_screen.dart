import '../../core/outline_icon.dart';
import '../../core/language.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../billing/bills_screen.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../data/bill_models.dart' show money,fmtDateTime;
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

class _DashboardScreenState extends State<DashboardScreen> with ShopWatch<DashboardScreen> {
  @override
  void refreshShop() { _reload(); }

  late Future<DashData> _f = Repo.dashboard();

  bool refreshing = false;
  int? notified;
  void _alert(DashData data){
    if(notified==data.lowStock || !mounted)return;
    notified=data.lowStock;
    if(data.lowStock>0 && ModalRoute.isCurrentOf(context)==true){
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('${data.lowStock} products need restocking'),
        action:SnackBarAction(label:'Stock',onPressed:(){if(mounted)widget.onGoTab(2);})));
    }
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
      if (!snap.hasData) return ListView(padding:const EdgeInsets.all(18),children:[
        const LinearProgressIndicator(),for(final h in [170.0,110.0,200.0])
          Container(height:h,margin:const EdgeInsets.only(top:16),decoration:BoxDecoration(
            color:context.line,borderRadius:BorderRadius.circular(20))),
      ]);
      if(notified!=snap.data!.lowStock) WidgetsBinding.instance.addPostFrameCallback((_){_alert(snap.data!);});
      return Overview(data:snap.data!,go:widget.onGoTab,credit:_openUdhar,reload:_reload);
    }));
}

class Overview extends StatefulWidget {
  const Overview({super.key,required this.data,required this.go,required this.credit,required this.reload});
  final DashData data;
  final ValueChanged<int> go;
  final VoidCallback credit,reload;

  @override
  State<Overview> createState()=>_OverviewState();
}

class _OverviewState extends State<Overview>{
  DashData get data=>widget.data;
  ValueChanged<int> get go=>widget.go;
  VoidCallback get credit=>widget.credit;
  VoidCallback get reload=>widget.reload;
  static const groups=['Sales','Tasks','Insights','Last 7 days','Shortcuts'];
  static const store=FlutterSecureStorage();
  Set<String> hidden={};
  @override
  void initState(){
    super.initState();
    store.read(key:'dashboard.hidden').then((v){
      if(mounted&&v!=null)setState(()=>hidden=v.split('|').toSet());
    }).catchError((Object _){});
  }
  Future<void> customize()async{
    await showModalBottomSheet<void>(context:context,builder:(ctx)=>StatefulBuilder(builder:(_,update)=>
      SafeArea(child:ListView(shrinkWrap:true,children:[
        for(final g in groups)CheckboxListTile(title:Text(tr(g)),value:!hidden.contains(g),onChanged:(yes){
          setState((){if(yes==true){hidden.remove(g);}else{hidden.add(g);}});
          update((){});
        }),
      ]))));
    await store.write(key:'dashboard.hidden',value:hidden.join('|'));
  }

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
          Expanded(child:Align(alignment:Alignment.centerLeft,child:FittedBox(
            fit:BoxFit.scaleDown,child:Text(tr('Today’s sales'),style:TextStyle(color:Colors.white,fontWeight:FontWeight.w600))))),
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
              Text(tr(p.$1),style:const TextStyle(color:Colors.white70,fontSize:12)),
              FittedBox(child:Text(money(p.$2),style:const TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.bold))),
            ])),
        ]),
      ]),
    ]));

  Widget _tasks(BuildContext context) => Card(margin:EdgeInsets.zero,child:Column(children:[
    for (final item in <(IconData,String,String,Color,VoidCallback)>[
      (Icons.shopping_cart_outlined,'New orders','${data.pendingOrders}',kBlue,()=>go(3)),
      (Icons.inventory_2_outlined,'Low stock','${data.lowStock}',const Color(0xffAD5700),()=>go(2)),
      (Icons.account_balance_wallet_outlined,'Udhar due',money(data.totalDue),kRed,credit),
    ]) ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:14),minVerticalPadding:10,
      leading:CircleAvatar(backgroundColor:Color.alphaBlend(item.$4.withAlpha(26),Colors.white),
        child:OutlineIcon(item.$1,color:item.$4,size:20)),
      title:Text(tr(item.$2),style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),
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
          Expanded(child:Align(alignment:Alignment.centerLeft,child:FittedBox(fit:BoxFit.scaleDown,
            child:Text(tr('Last 7 days'),style:TextStyle(fontWeight:FontWeight.w800,fontSize:18))))),
          TextButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const ReportsScreen())),
            child:const Text('Reports  →')),
        ]),
        Wrap(spacing:16,runSpacing:6,children:[
          for(final s in series) Row(mainAxisSize:MainAxisSize.min,children:[
            Icon(Icons.circle,size:10,color:s.$3),const SizedBox(width:5),Text(tr(s.$2),style:const TextStyle(fontSize:12)),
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
        Text('Gross profit uses known costs before returns. Updates automatically.',
          style:TextStyle(fontSize:12,color:context.hint)),
      ])));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder:(context,c) {
    Localizations.localeOf(context);
    final wide=c.maxWidth>=810;
    return ListView(physics:const AlwaysScrollableScrollPhysics(),padding:EdgeInsets.all(wide?26:14),children:[
      Row(children:[
        Expanded(child:Align(alignment:Alignment.centerLeft,child:FittedBox(fit:BoxFit.scaleDown,
          child:Text(tr('Overview'),style:TextStyle(fontSize:24,fontWeight:FontWeight.w800,letterSpacing:-.7))))),
        IconButton(tooltip:'Widgets',onPressed:customize,icon:const Icon(Icons.dashboard_customize_outlined)),
        IconButton(tooltip:'Refresh',onPressed:reload,icon:const Icon(Icons.refresh_rounded)),
        FilledButton.icon(onPressed:()=>go(1),icon:const Icon(Icons.add),label:Text(tr('New bill'))),
      ]),
      const SizedBox(height:16),
      if (wide&&!hidden.contains("Sales")&&!hidden.contains("Tasks")) Row(children:[
        Expanded(flex:6,child:_sales(context)),const SizedBox(width:18),
        Expanded(flex:5,child:_tasks(context)),
      ]) else ...[if(!hidden.contains('Sales'))_sales(context),const SizedBox(height:14),if(!hidden.contains('Tasks'))_tasks(context)],
      const SizedBox(height:18),
      if(!hidden.contains('Insights')&&data.extra.isNotEmpty)_Insights(data.extra),
      if(!hidden.contains('Last 7 days')&&data.chart.isNotEmpty) _chart(context),
      const SizedBox(height:18),
      if(!hidden.contains('Shortcuts'))_QuickLinks(go,credit),
    ]);
  });
}

class _QuickLinks extends StatefulWidget{
  const _QuickLinks(this.go,this.credit);
  final ValueChanged<int> go;
  final VoidCallback credit;
  @override
  State<_QuickLinks> createState()=>_QuickState();
}
class _QuickState extends State<_QuickLinks>{
  static const storage=FlutterSecureStorage();
  Set<String> hidden={};
  @override
  void initState(){
    super.initState();
    storage.read(key:'quickLinks').then((v){if(mounted&&v!=null)setState(()=>hidden=v.split('|').toSet());}).catchError((Object _){});
  }
  @override
  Widget build(BuildContext context){
    final links=<(IconData,String,VoidCallback)>[
      (Icons.receipt_outlined,'Bills',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const BillsScreen()))),
      (Icons.inventory_2_outlined,'Stock',()=>widget.go(2)),
      (Icons.menu_book_outlined,'Udhar',widget.credit),
      (Icons.local_shipping_outlined,'Orders',()=>widget.go(3)),
      (Icons.grid_view,'More',()=>widget.go(4)),
    ];
    return Wrap(spacing:8,children:[
      for(final item in links) if(!hidden.contains(item.$2))OutlinedButton.icon(onPressed:item.$3,icon:OutlineIcon(item.$1,size:19,color:Theme.of(context).colorScheme.onSurface),label:Text(tr(item.$2))),
      IconButton(tooltip:'Choose shortcuts',icon:const Icon(Icons.tune),onPressed:()async{
        await showModalBottomSheet<void>(context:context,builder:(ctx)=>StatefulBuilder(builder:(_,update)=>SafeArea(
          child:ListView(shrinkWrap:true,children:[
            for(final item in links)CheckboxListTile(title:Text(tr(item.$2)),value:!hidden.contains(item.$2),
              onChanged:(v)=>update((){if(v==true){hidden.remove(item.$2);}else{hidden.add(item.$2);}}))
          ]))));
        if(mounted)setState((){});
        try{await storage.write(key:'quickLinks',value:hidden.join('|'));}catch(_){}
      }),
    ]);
  }
}

class _Insights extends StatelessWidget {
  const _Insights(this.data);
  final Map data;
  @override
  Widget build(BuildContext context){
    final m=data['metrics'] as Map?;
    final speed=data['velocity'] as Map?;
    final recent=data['recent'] as List? ?? [];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(m!=null)Card(margin:const EdgeInsets.only(bottom:14),child:Padding(padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(tr('Today · net profit'),style:TextStyle(fontWeight:FontWeight.w700)),
          Text(m['profit']==null?'Cost / exchange review needed':money(numD(m['profit'])),
            style:TextStyle(fontSize:22,fontWeight:FontWeight.bold,color:numD(m['profit'])<0?kRed:context.accent)),
          const Text('After recorded expenses, refunds and stock losses',style:TextStyle(fontSize:12)),
          const Divider(height:24),
          for(final row in [('Today','today','yesterday'),('Week','week','last_week'),('Month','month','last_month')])
            Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[
              Expanded(child:Text(tr(row.$1))),Flexible(child:FittedBox(child:Text(money(numD(m[row.$2])),style:const TextStyle(fontWeight:FontWeight.bold)))),
              const SizedBox(width:12),Flexible(child:FittedBox(child:Text('Prev ${money(numD(m[row.$3]))}'))),
            ])),
          Text('Net sales vs previous full period',style:TextStyle(fontSize:12,color:context.hint)),
        ]))),
      if(recent.isNotEmpty)Card(margin:const EdgeInsets.only(bottom:14),child:ExpansionTile(
        title:Text(tr('Recent bills')),children:[for(final b in recent) ListTile(
          title:Text(b['bill_no']),subtitle:Text(fmtDateTime(DateTime.parse(b['created_at']))),trailing:Text(money(numD(b['total']))))])),
      if(speed!=null)for(final type in ['fast','slow'])Card(margin:const EdgeInsets.only(bottom:12),child:ExpansionTile(
        title:Text(type=='fast'?'Top sellers · 30 days':'Slow sellers · 30 days'),
        children:[for(final item in speed[type]??[]) ListTile(title:Text(item['name']),trailing:Text('${item["units"]} sold'))])),
    ]);
  }
}
