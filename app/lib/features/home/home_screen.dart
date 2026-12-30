import '../../data/push.dart';
import 'dart:io' show Platform;
import '../../data/alerts.dart';
import '../../data/alert_rules.dart';
import '../more/approvals.dart';
import '../more/notification_settings.dart';
import '../../core/outline_icon.dart';
import 'package:flutter/services.dart';
import '../../core/language.dart';
import '../../data/shop_sync.dart';
import '../more/sync_screen.dart';
import '../reports/reports_screen.dart';
import '../billing/bills_screen.dart';
import '../udhar/udhar_screen.dart';
import '../expenses/expenses_screen.dart';
import '../users/users_screen.dart';
import '../auth/shop_security.dart';
import 'dart:async';
import '../../data/bill_queue.dart';
import "package:supabase_flutter/supabase_flutter.dart" show Supabase, RealtimeChannel, PostgresChangeEvent, RealtimeSubscribeStatus;
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/repo.dart';
import '../billing/billing_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../more/more_screen.dart';
import '../orders/orders_screen.dart';
import '../stock/stock_screen.dart';
import 'settings_screen.dart';

/// App shell: phone = bottom tabs, tablet = icon rail, laptop = full side menu.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.pinOn, required this.onLockNow, required this.onPinChanged});
  final bool pinOn;
  final VoidCallback onLockNow;
  final VoidCallback onPinChanged;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  final _visited = <int>{0};
  Timer? _retry, _fresh;
  final _changes = ShopSync();
  late final AppLifecycleListener _life;
  RealtimeChannel? _alerts;
  Timer? _alertBurst;
  Timer? _fallback;
  bool _connected = false;
  void _hint() {
    if (!mounted || _retry == null || _alertBurst != null) return;
    _alertBurst = Timer(const Duration(milliseconds:150), () {
      _alertBurst = null;
      if (mounted && _retry != null) unawaited(ShopAlerts.poll());
    });
  }

  void _stopAlerts() {
    ShopSync.version.removeListener(_hint);
    _fallback?.cancel();
    _alertBurst?.cancel();
    _alertBurst = null;
    final channel = _alerts;
    _alerts = null;
    _connected = false;
    if (channel != null) unawaited(Supabase.instance.client.removeChannel(channel));
  }

  void _startAlerts() {
    if (!ShopAlerts.supported) return;
    ShopSync.version.addListener(_hint);
    _fallback = Timer.periodic(const Duration(seconds:8), (_) {
      // A minimised Windows counter keeps checking; Android has push for that.
      if (!_connected && (Platform.isWindows ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)) _hint();
    });
    try {
      final channel = Supabase.instance.client.channel('disha-alerts-v1');
      _alerts = channel;
      channel.onPostgresChanges(event:PostgresChangeEvent.insert,
          schema:'public',table:'disha_alert_ticks',callback:(_)=>_hint())
        .subscribe((status,error) {
          if (!mounted || _alerts != channel) return;
          _connected = status == RealtimeSubscribeStatus.subscribed;
          if (_connected) _hint();
        });
    } catch (_) {
      _connected = false;
    }
  }

  void _resume() {
    if (_retry == null) return;
    ShopSync.changed();
    _sync();
  }

  bool _can(String feature) => _profile?['role'] == 'owner' ||
      ((_profile?['features'] as List?) ?? []).contains(feature);

  @override
  void dispose() {
    ShopAlerts.tap.removeListener(_alertTap);
    _fresh?.cancel();
    _retry?.cancel();
    _stopAlerts();
    _life.dispose();
    super.dispose();
  }

  void _alertTap() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _loading || _profile == null || _profile!['challenge'] != null) return;
      final payload = ShopAlerts.tap.value;
      if (payload == null) return;
      ShopAlerts.tap.value = null;
      final parts = payload.split('/');
      if(parts.length != 2 || parts.first != ShopAlerts.user) return;
      final id=parts.last;
      if(id!='test'&&!visibleAlert(id,_profile!))return;
      switch(id) {
        case 'orders': case 'low': case 'stock':
          // Leave unsaved forms intact above the selected tab.
          if(id=='orders'){_openOrders();}else{_goTab(2);}break;
        case 'sale': _open(const BillsScreen());break;
        case 'login': _open(const ShopSecurity());break;
        case 'approval': _open(const Approvals());break;
        case 'summary': _open(const ReportsScreen());break;
        case 'payment': case 'due': _open(UdharScreen(dueOnly:id=='due'));break;
        case 'sync': _open(const SyncScreen());break;
        default: _open(const NotificationSettings());
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _sync({bool ask=false}) async {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(_changes.check());
      unawaited(ShopAlerts.poll(ask:ask).then((_)=>ShopPush.register()));
    }
    try {
      final result = await BillQueue.sync();
      if(mounted && result!=null && WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed){
        final pending=result.startsWith('Pending');
        if(ask || _pending!=pending || result.contains('synced') || pending) {
          unawaited(ShopAlerts.poll(pending:pending));
        }
      }
      if (mounted && result != null) setState(() => _pending = result.startsWith("Pending"));
      if (mounted && result != null && result.contains('synced') && _tab == 0) {
        setState(() => _dashVer++);
      }
    } catch (_) {
      // A manual retry and storage errors are visible under More > Sync.
    }
  }
  int _dashVer = 0;
  Map<String, dynamic>? _profile;
  bool _loading = true;
  String? _err;

  static const _dests = [
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.receipt_long_outlined, Icons.receipt_long, 'Billing'),
    (Icons.inventory_2_outlined, Icons.inventory_2, 'Stock'),
    (Icons.menu_book_outlined, Icons.menu_book, 'Udhar'),
    (Icons.grid_view_outlined, Icons.grid_view, 'More'),
  ];

  @override
  void initState() {
    super.initState();
    ShopAlerts.tap.addListener(_alertTap);
    _life = AppLifecycleListener(onResume: _resume);
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final p = await Repo.myProfile();
      if (!mounted) return;
      setState(() {
        _profile = p;
        _retry?.cancel();
        _fresh?.cancel();
        _retry = null;
        _stopAlerts();
        if (p != null && p['challenge'] == null) {
          _alertTap();
          _retry = Timer.periodic(const Duration(seconds: 30), (_) => _sync());
          // A small "has anything changed?" check, so lists update soon after another device saves.
          _fresh = Timer.periodic(const Duration(seconds: 10), (_) => _changes.check());
          _startAlerts();
          _sync(ask:true);
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = errText(e);
        _loading = false;
      });
    }
  }


  // Visiting Home again reloads the dashboard numbers (new key = fresh load).
  void _goTab(int i) => setState(() {
        if (i == 0 && _tab != 0) _dashVer++;
        if (_tab != i && _visited.contains(i)) ShopSync.changed();
        _visited.add(i);
        _tab = i;
      });

  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(owner:_profile?['role']=='owner',can:_can,onPinChanged: widget.onPinChanged)));
  }

  Widget _pages() {
    const requirements = ['', 'billing', 'stock', 'credit', ''];
    final pages = <Widget>[
      if (_tab == 0) DashboardScreen(key: ValueKey(_dashVer), onGoTab: _goTab,
        onOrders: _can('orders') ? _openOrders : null, canPurchase: _can('stock'),
        canBill: _can('billing'), canCredit: _can('credit')) else const SizedBox.shrink(),
      BillingScreen(canCreate:_can('stock')),
      const StockScreen(),
      const UdharScreen(embedded: true),
      MoreScreen(can:_can,owner:_profile?['role']=='owner',stock:_can('stock'),onGoTab: _goTab, onOrders: _openOrders, onPinChanged: widget.onPinChanged),
    ];
    return IndexedStack(index: _tab, children: [
      for (var i = 0; i < pages.length; i++)
        if (!_visited.contains(i)) const SizedBox.shrink()
        else if (requirements[i].isNotEmpty && !_can(requirements[i]))
          Center(child: Text(tr('Ask the owner for access to this feature.')))
        else TickerMode(enabled: i == _tab, child: ExcludeFocus(excluding: i != _tab, child: pages[i])),
    ]);
  }

  bool _compact=false;
  bool _pending=false;
  String get _hello {
    final name=(_profile?['name']??_profile?['full_name'])?.toString().trim()??'';
    return name.isEmpty?tr('Namaste'):'${tr('Namaste')}, $name';
  }
  void _openOrders() => _open(Scaffold(appBar:AppBar(title:Text(tr('Orders'))),
    body:_can('orders')?const OrdersScreen():Center(child:Text(tr('Ask the owner for access to this feature.')))));
  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder:(_)=>screen));
  List<(IconData,String,VoidCallback)> get _links => [
    if (_can('billing')) (Icons.history_rounded,'Bills',()=>_open(const BillsScreen())),
    if (_can('orders')) (Icons.shopping_cart_outlined,'Orders',_openOrders),
    if (_can('reports')) (Icons.insights,'Reports & GST',()=>_open(const ReportsScreen())),
    if (_can('expenses')) (Icons.wallet_outlined,'Expenses',()=>_open(const ExpensesScreen())),
    if (_profile?['role']=='owner') (Icons.group_outlined,'Staff',()=>_open(const UsersScreen())),
  ];

  Future<void> _search() async {
    final actions=<(IconData,String,VoidCallback)>[
      for(var i=0;i<_dests.length;i++) (_dests[i].$1,_dests[i].$3,()=>_goTab(i)),
      ..._links,
      (Icons.settings_outlined,'Settings',_openSettings),
      (Icons.lock_outline,'Security',()=>_open(const ShopSecurity())),
      (Icons.sync,'Sync',()=>_open(const SyncScreen())),
    ];
    var q='';
    final selected=await showDialog<VoidCallback>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(_,update)=>AlertDialog(
        title:TextField(autofocus:true,decoration:const InputDecoration(prefixIcon:OutlineIcon(Icons.search),hintText:'Find a screen'),
          onChanged:(s)=>update(()=>q=s.trim().toLowerCase())),
        content:SizedBox(width:420,height:320,child:ListView(children:[
          for (final a in actions)
            if (a.$2.toLowerCase().contains(q)||tr(a.$2).toLowerCase().contains(q))
              ListTile(leading:OutlineIcon(a.$1),title:Text(tr(a.$2)),onTap:()=>Navigator.pop(ctx,a.$3)),
        ])),
      )));
    if(mounted) selected?.call();
  }

  Widget _side(bool rail) {
    Widget entry(IconData icon,String name,VoidCallback tap,[bool selected=false]) => Padding(
      padding:const EdgeInsets.only(bottom:5),
      child:Tooltip(message:rail?name:'',child:Material(
        color:selected?const Color(0xff1956AF):Colors.transparent,borderRadius:BorderRadius.circular(12),
        child:InkWell(onTap:tap,borderRadius:BorderRadius.circular(12),child:SizedBox(height:46,child:Row(
          mainAxisAlignment:rail?MainAxisAlignment.center:MainAxisAlignment.start,children:[
            if(!rail) const SizedBox(width:14),
            OutlineIcon(icon,color:selected?Colors.white:const Color(0xffB4C8E9),size:21),
            if(!rail)...[const SizedBox(width:12),Expanded(child:Text(tr(name),style:TextStyle(fontWeight:selected?FontWeight.w700:FontWeight.w500,color:Colors.white)))],
          ]))))));
    return Container(width:rail?76:212,color:ink,child:ListView(padding:const EdgeInsets.all(12),children:[
      const SizedBox(height:8),
      Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        const DishaLogo(size:40,light:true),
        if(!rail) const Expanded(child:Padding(padding:EdgeInsets.only(left:10),
          child:Text('Disha\nStationery',style:TextStyle(color:Colors.white,fontSize:17,height:1.1,fontWeight:FontWeight.w800)))),
      ]),
      const SizedBox(height:26),
      for (var i=0;i<_dests.length;i++) entry(_tab==i?_dests[i].$2:_dests[i].$1,_dests[i].$3,()=>_goTab(i),_tab==i),
      const Divider(color:Colors.white24,height:32),
      for(final link in _links)entry(link.$1,link.$2,link.$3),
      entry(Icons.settings_outlined,'Settings',_openSettings),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if (_err!=null) return Scaffold(body:Center(child:TextButton.icon(onPressed:_loadProfile,
      icon:const Icon(Icons.refresh),label:Text('Retry · $_err'))));
    if (_profile?['challenge']!=null) return ShopSecurity(factor:_profile!['challenge'],onVerified:_loadProfile);
    if (_profile==null) return Scaffold(body:_AccessPending(onReload:_loadProfile));
    Localizations.localeOf(context);
    final width=MediaQuery.sizeOf(context).width;
    final phone=width<740;
    return CallbackShortcuts(bindings:{
      for(var i=0;i<5;i++) SingleActivator([LogicalKeyboardKey.digit1,LogicalKeyboardKey.digit2,LogicalKeyboardKey.digit3,LogicalKeyboardKey.digit4,LogicalKeyboardKey.digit5][i],control:true):()=>_goTab(i),
      const SingleActivator(LogicalKeyboardKey.keyK,control:true):_search,
      const SingleActivator(LogicalKeyboardKey.comma,control:true):_openSettings,
      if(widget.pinOn)const SingleActivator(LogicalKeyboardKey.keyL,control:true):widget.onLockNow,
    },child:Focus(autofocus:true,child:Scaffold(
      body:SafeArea(child:Row(children:[
        if(!phone) _side(_compact||width<1120),
        Expanded(child:Column(children:[
          Container(height:64,padding:const EdgeInsets.symmetric(horizontal:14),
            child:Row(children:[
              if(phone&&_tab==0) const DishaLogo(size:38)
              else if(width>=1120) IconButton(tooltip:'Toggle sidebar',onPressed:()=>setState(()=>_compact=!_compact),icon:const Icon(Icons.menu)),
              const SizedBox(width:8),
              Expanded(child:phone&&_tab==0
                ? Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(_hello,maxLines:1,overflow:TextOverflow.ellipsis,
                      style:TextStyle(fontSize:12,fontWeight:FontWeight.w500,color:context.hint)),
                    FittedBox(fit:BoxFit.scaleDown,child:Text('Disha Stationery',style:heading(19,color:context.accent))),
                  ])
                : Text(tr(_dests[_tab].$3),maxLines:1,overflow:TextOverflow.ellipsis,style:heading(22))),
              if(width>=960) IconButton(tooltip:'Keyboard shortcuts',icon:const Icon(Icons.keyboard_alt_outlined),
                onPressed:()=>showDialog<void>(context:context,builder:(ctx)=>const AlertDialog(
                  title:Text('Keyboard shortcuts'),content:Text('Ctrl + 1–5    Home to More\nCtrl + K    Search screens\nCtrl + ,    Settings\nCtrl + L    Lock (PIN enabled)\n\nBilling\nF2    Search product\nF4    Customer\nF8    Review bill\nF9    Clear cart')))),
              if(width>=900) TextButton.icon(onPressed:_search,icon:const OutlineIcon(Icons.search),label:Text(tr('Find a screen')))
              else IconButton(tooltip:'Find a screen',onPressed:_search,icon:const OutlineIcon(Icons.search)),
              ValueListenableBuilder<bool?>(valueListenable:ShopSync.online,builder:(_,online,child)=>
                IconButton(tooltip:_pending?'Pending entries':online==true?'Connected':online==false?'Offline / sync unavailable':'Checking connection',
                  onPressed:()=>_open(const SyncScreen()),icon:Badge(isLabelVisible:_pending,
                    child:Icon(online==false?Icons.cloud_off_outlined:Icons.cloud_sync_outlined,
                      color:online==true?sea:online==false?kRed:null)))),
              if(!phone) IconButton(tooltip:'Switch theme',onPressed:()=>setNight(!context.night),
                icon:Icon(context.night?Icons.light_mode_outlined:Icons.dark_mode_outlined)),
              if(widget.pinOn) IconButton(tooltip:'Lock',onPressed:widget.onLockNow,icon:const OutlineIcon(Icons.lock_outline)),

            ])),
          Expanded(child:_pages()),
        ])),
      ])),
      bottomNavigationBar:phone?DecoratedBox(position:DecorationPosition.foreground,
        decoration:BoxDecoration(border:Border(top:BorderSide(color:context.line))),child:NavigationBar(selectedIndex:_tab,onDestinationSelected:_goTab,
        destinations:[for(final d in _dests) NavigationDestination(icon:OutlineIcon(d.$1,color:context.hint),selectedIcon:OutlineIcon(d.$2,color:context.accent),label:tr(d.$3))])):null,
    )));
  }
}

class _AccessPending extends StatelessWidget {
  const _AccessPending({required this.onReload});
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Shop access pending'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                tr('Request access from the shop owner, then check again.'),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: onReload, child: Text(tr('Check again'))),
              TextButton(onPressed: () => Supabase.instance.client.auth.signOut(), child: const Text("Sign out")),
            ]),
          ),
        ),
      ),
    );
  }
}
