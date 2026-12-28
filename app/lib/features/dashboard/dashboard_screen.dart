import '../../core/dashboard_settings.dart';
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
import '../purchase/purchase_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onGoTab, this.onOrders,
    this.canPurchase = false, this.canBill = true, this.canCredit = true});
  final void Function(int tab) onGoTab;
  final VoidCallback? onOrders;
  final bool canPurchase, canBill, canCredit;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with ShopWatch<DashboardScreen> {
  @override
  void refreshShop() { _reload(); }

  late Future<DashData> _f = Repo.dashboard();

  bool refreshing = false;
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
      return Overview(data:snap.data!,go:widget.onGoTab,credit:_openUdhar,reload:_reload,
        orders:widget.onOrders,canPurchase:widget.canPurchase,canBill:widget.canBill,canCredit:widget.canCredit);
    }));
}

class Overview extends StatefulWidget {
  const Overview({super.key,required this.data,required this.go,required this.credit,required this.reload,
    this.orders,this.canPurchase=false,this.canBill=true,this.canCredit=true});
  final VoidCallback? orders;
  final bool canPurchase,canBill,canCredit;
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
  Set<String> get hidden=>hiddenSections.value;
  void _updateSections()=>setState((){});
  @override
  void initState(){
    super.initState();
    hiddenSections.addListener(_updateSections);
  }
  @override
  void dispose(){
    hiddenSections.removeListener(_updateSections);
    super.dispose();
  }

  Widget _sales(BuildContext context) => Container(
    padding:const EdgeInsets.fromLTRB(20,18,20,18),
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),color:kBlue),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Expanded(child:Text(tr('Today’s sales'),style:const TextStyle(color:Color(0xD9FFFFFF),fontSize:13,fontWeight:FontWeight.w500))),
        const SizedBox(width:8),
        Text('${data.bills} bills',style:const TextStyle(color:Color(0xD9FFFFFF),fontSize:13)),
      ]),
      const SizedBox(height:4),
      FittedBox(fit:BoxFit.scaleDown,child:Text(money(data.sale),style:heading(40,color:Colors.white))),
      const SizedBox(height:14),
      Row(children:[
        for (final (i,p) in [('Cash',data.cash),('Online',data.online),('Credit',data.udhar)].indexed) ...[
          if(i>0) const SizedBox(width:8),
          Expanded(child:Container(
            padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),
            decoration:BoxDecoration(color:Colors.white.withAlpha(36),borderRadius:BorderRadius.circular(14)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(tr(p.$1),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Color(0xD9FFFFFF),fontSize:11)),
              FittedBox(fit:BoxFit.scaleDown,child:Text(money(p.$2),style:heading(16,color:Colors.white))),
            ]))),
        ],
      ]),
    ]));

  Widget _actions(BuildContext context) => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(widget.canBill) FilledButton.icon(
      style:FilledButton.styleFrom(backgroundColor:kRed,foregroundColor:Colors.white,
        minimumSize:const Size.fromHeight(56),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),
        textStyle:const TextStyle(fontFamily:'Inter',fontSize:17,fontWeight:FontWeight.w700)),
      onPressed:()=>go(1),icon:const Icon(Icons.add),label:Text(tr('New bill'))),
    if(widget.canCredit||widget.canPurchase) Padding(padding:const EdgeInsets.only(top:10),child:Row(children:[
      if(widget.canCredit) Expanded(child:OutlinedButton.icon(
        style:OutlinedButton.styleFrom(minimumSize:const Size.fromHeight(52)),
        onPressed:credit,icon:Icon(Icons.currency_rupee,size:18,color:context.accent),
        label:Text(tr('Payment lo'),maxLines:1,overflow:TextOverflow.ellipsis))),
      if(widget.canCredit&&widget.canPurchase) const SizedBox(width:10),
      if(widget.canPurchase) Expanded(child:OutlinedButton.icon(
        style:OutlinedButton.styleFrom(minimumSize:const Size.fromHeight(52)),
        onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PurchaseScreen())),
        icon:OutlineIcon(Icons.inventory_2_outlined,size:18,color:context.accent),
        label:Text(tr('Purchase invoice'),maxLines:1,overflow:TextOverflow.ellipsis))),
    ])),
  ]);

  Widget _tasks(BuildContext context) => Column(children:[
    for (final item in <(IconData,String,String,Color,Color,VoidCallback?)>[
      (Icons.inventory_2_outlined,'Low stock','${data.lowStock}',kAmberSoft,kAmber,()=>go(2)),
      (Icons.account_balance_wallet_outlined,'Udhar due',money(data.totalDue),kRedSoft,kRedText,credit),
      (Icons.shopping_cart_outlined,'New orders','${data.pendingOrders}',kBlueSoft,kBlue,widget.orders??()=>go(4)),
    ]) Card(margin:const EdgeInsets.only(bottom:8),child:ListTile(
      contentPadding:const EdgeInsets.symmetric(horizontal:14),minVerticalPadding:10,
      leading:Container(width:38,height:38,alignment:Alignment.center,
        decoration:BoxDecoration(color:context.tone(item.$4,item.$5).$1,borderRadius:BorderRadius.circular(12)),
        child:OutlineIcon(item.$1,color:context.tone(item.$4,item.$5).$2,size:20)),
      title:Text(tr(item.$2),style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),
      subtitle:item.$2=='Udhar due'?Text('${data.overdue} overdue · ${data.dueCustomers} accounts',style:TextStyle(fontSize:12,color:context.hint)):null,
      trailing:ConstrainedBox(constraints:const BoxConstraints(maxWidth:110),
        child:FittedBox(fit:BoxFit.scaleDown,child:Text(item.$3,style:heading(17)))),
      onTap:item.$6)),
  ]);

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
        Text(tr('Gross profit uses known costs before returns. Updates automatically.'),
          style:TextStyle(fontSize:12,color:context.hint)),
      ])));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder:(context,c) {
    Localizations.localeOf(context);
    final wide=c.maxWidth>=810;
    final sales=!hidden.contains('Sales'),tasks=!hidden.contains('Tasks');
    final today=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(sales)...[_sales(context),const SizedBox(height:12)],
      _actions(context),
    ]);
    final attention=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text(tr('Needs attention'),maxLines:1,overflow:TextOverflow.ellipsis,style:heading(17))),
        IconButton(tooltip:tr('Dashboard widgets'),onPressed:()=>editDashboard(context),icon:const Icon(Icons.dashboard_customize_outlined,size:20)),
        IconButton(tooltip:'Refresh',onPressed:reload,icon:const Icon(Icons.refresh_rounded,size:20)),
      ]),
      if(tasks)_tasks(context),
    ]);
    return ListView(physics:const AlwaysScrollableScrollPhysics(),padding:EdgeInsets.all(wide?26:16),children:[
      if(wide) Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(flex:6,child:today),const SizedBox(width:18),
        Expanded(flex:5,child:attention),
      ]) else ...[today,const SizedBox(height:8),attention],
      const SizedBox(height:12),
      if(!hidden.contains('Last 7 days')&&data.chart.isNotEmpty) _chart(context),
      const SizedBox(height:14),
      if(!hidden.contains('Insights')&&data.extra.isNotEmpty)_Insights(data.extra),
      if(!hidden.contains('Shortcuts'))_QuickLinks(go,credit,widget.orders),
    ]);
  });
}

class _QuickLinks extends StatefulWidget{
  const _QuickLinks(this.go,this.credit,this.orders);
  final VoidCallback? orders;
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
      if(widget.orders!=null)(Icons.local_shipping_outlined,'Orders',widget.orders!),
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
          Text(tr('After recorded expenses, refunds and stock losses'),style:TextStyle(fontSize:12)),
          const Divider(height:24),
          for(final row in [('Today','today','yesterday'),('Week','week','last_week'),('Month','month','last_month')])
            Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[
              Expanded(child:Text(tr(row.$1))),Flexible(child:FittedBox(child:Text(money(numD(m[row.$2])),style:const TextStyle(fontWeight:FontWeight.bold)))),
              const SizedBox(width:12),Flexible(child:FittedBox(child:Text('Prev ${money(numD(m[row.$3]))}'))),
            ])),
          Text(tr('Net sales vs previous full period'),style:TextStyle(fontSize:12,color:context.hint)),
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
