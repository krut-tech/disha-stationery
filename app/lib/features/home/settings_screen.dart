import '../../core/counter_preferences.dart';
import '../../core/dashboard_settings.dart';
import '../../data/bill_queue.dart';
import '../more/notification_settings.dart';
import '../more/approvals.dart';
import '../more/shop_profile_screen.dart';
import '../more/counter_tools.dart';
import '../users/users_screen.dart';
import '../stock/operations.dart';
import '../../core/language.dart';
import 'dart:io' show Platform;
import '../../core/theme.dart';
import '../auth/shop_security.dart';
import '../more/sync_screen.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/pin_store.dart';
import '../auth/pin_screens.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.onPinChanged,this.owner=false,this.can});
  final bool owner;
  final bool Function(String)? can;
  final VoidCallback onPinChanged;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _pinOn = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
    counterPrefs.addListener(_refresh);
  }

  Future<void> _load() async {
    final on = await PinStore.isEnabled();
    if (!mounted) return;
    setState(() {
      _pinOn = on;
      _loaded = true;
    });
  }

  void _done() {
    widget.onPinChanged();
    _load();
  }

  Future<void> _logout() async {
    final nav = Navigator.of(context);
    try{
      await Supabase.instance.client.auth.signOut();
      if(nav.mounted)nav.popUntil((r)=>r.isFirst);
    }catch(_){_message('Could not sign out');}
  }

  void _turnOn() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => PinSetScreen(onDone: () {
        Navigator.of(ctx).pop();
        _done();
      }),
    ));
  }

  void _turnOff() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => PinLockScreen(
        title: tr('Enter PIN to disable the lock'),
        onUnlocked: () async {
          await PinStore.disable();
          if (ctx.mounted) Navigator.of(ctx).pop();
          _done();
        },
        onForgot: _logout,
      ),
    ));
  }

  void _bio(bool value){
    Navigator.push(context, MaterialPageRoute(builder:(ctx)=>PinLockScreen(
      title:tr('Confirm PIN'),onForgot:_logout,onUnlocked:()async{
        if(!ctx.mounted)return;
        Navigator.pop(ctx);
        if(value && !await PinStore.authenticateBio()){
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Biometrics unavailable or cancelled'))));
          return;
        }
        if(mounted){await PinStore.setBio(value);if(mounted)setState((){});}
      })));
  }

  void _change() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => PinLockScreen(
        title: tr('Enter current PIN'),
        onUnlocked: () {
          Navigator.of(ctx).pushReplacement(MaterialPageRoute(
            builder: (ctx2) => PinSetScreen(onDone: () {
              Navigator.of(ctx2).pop();
              _done();
            }),
          ));
        },
        onForgot: _logout,
      ),
    ));
  }

  final _search=TextEditingController();
  String query='';
  void _refresh()=>setState((){});
  @override
  void dispose(){
    counterPrefs.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _message(String key){
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr(key))));
  }

  Future<bool> _confirm(String title,String detail)async{
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(tr(title)),content:Text(detail),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr(title))),
      ]))??false;
  }

  Future<void> _confirmLogout()async{
    var detail=tr('Check pending entries before signing out.');
    try{
      final count=(await BillQueue.pending()).length;
      detail=count==0?tr('Sign out of this counter?'):'$detail\n${tr("Pending entries")}: $count';
    }catch(_){}
    if(mounted&&await _confirm('Logout',detail)&&mounted)await _logout();
  }

  Future<void> _save(Future<void> Function() action)async{
    try{await action();}catch(_){_message('Could not save settings');}
  }

  Future<void> _pick(String key,Map<String,String> choices,String selected,
      Future<void> Function(String) change)async{
    final value=await showModalBottomSheet<String>(context:context,isScrollControlled:true,
      builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.all(16),children:[
        Padding(padding:const EdgeInsets.all(12),child:Text(tr(key),style:Theme.of(ctx).textTheme.titleLarge)),
        for(final entry in choices.entries)ListTile(
          title:Text(entry.value),selected:entry.key==selected,
          trailing:entry.key==selected?const Icon(Icons.check):null,
          onTap:()=>Navigator.pop(ctx,entry.key)),
        TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
      ])));
    if(value==null||value==selected||!mounted)return;
    await _save(()=>change(value));
    if(mounted&&key=='Language')_clear();
  }

  void _clear(){
    _search.clear();
    setState(()=>query='');
  }

  @override
  Widget build(BuildContext context){
    Localizations.localeOf(context);
    final groups=<Widget>[];
    var group='',description='';
    final rows=<Widget>[];
    bool allowed(String permission)=>widget.owner||widget.can?.call(permission)==true;
    void finish(){
      if(rows.isEmpty)return;
      groups.addAll([
        Padding(padding:const EdgeInsets.fromLTRB(6,22,6,8),child:Text(tr(group),
          style:TextStyle(fontSize:15,fontWeight:FontWeight.w800,color:context.accent))),
        if(description.isNotEmpty)Padding(padding:const EdgeInsets.fromLTRB(6,0,6,10),child:Text(tr(description))),
        Card(margin:EdgeInsets.zero,clipBehavior:Clip.antiAlias,child:Column(children:[
          for(final row in rows)...[if(row!=rows.first)const Divider(height:1,indent:56),row],
        ])),
      ]);
      rows.clear();
    }
    void section(String key,[String hint='']){
      finish();
      group=key;
      description=hint;
    }
    void row(IconData icon,String title,VoidCallback? action,{String hint='',Widget? control,String terms=''}){
      if(![title,tr(title),group,tr(group),hint,terms].join(' ').toLowerCase().contains(query))return;
      rows.add(ListTile(
        contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:3),
        leading:Icon(icon,size:24,color:context.accent),title:Text(tr(title)),
        subtitle:hint.isEmpty?null:Text(hint),
        trailing:control??const Icon(Icons.chevron_right),onTap:action));
    }
    void link(IconData icon,String key,Widget screen,[String hint=''])=>
      row(icon,key,()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>screen)),hint:tr(hint));
    void option(IconData icon,String key,Opt pref){
      final value=counterPrefs[pref];
      row(icon,key,()=>_pick(key,{for(final v in pref.choices)v:tr(v)},value,
        (v)=>counterPrefs.set(pref,v)),hint:tr(value),terms:pref.choices.map(tr).join(' '));
    }
    void toggle(IconData icon,String title,bool value,ValueChanged<bool>? change,[String hint='']){
      row(icon,title,change==null?null:()=>change(!value),hint:tr(hint),
        control:Switch(value:value,onChanged:change));
    }
    void feedbackOption(IconData icon,String label,Opt pref)=>
      toggle(icon,label,counterPrefs.enabled(pref),(v)=>_save(()=>counterPrefs.set(pref,v?'On':'Off')));

    section('Appearance');
    row(Icons.language_outlined,'Language',()=>_pick('Language',languages,language.value,chooseLanguage),
      hint:languages[language.value]!,terms:languages.values.join(' '));
    toggle(Icons.dark_mode_outlined,'Dark mode',context.night,setNight);
    row(Icons.dashboard_customize_outlined,'Dashboard widgets',()=>editDashboard(context));

    if(widget.owner){
      section('Shop & invoices');
      link(Icons.storefront_outlined,'Shop info',const ShopProfileScreen(),'UPI QR, GSTIN, logo, colour and invoice footer');
      link(Icons.point_of_sale_outlined,'Day closing',const CounterTools(drawer:true));
    }
    if(allowed('billing')){
      section('Billing & printing','Defaults on this device');
      option(Icons.grid_view_outlined,'Billing view',Opt.billingView);
      feedbackOption(Icons.bolt_outlined,'Quick sale',Opt.quickSale);
      feedbackOption(Icons.volume_up_outlined,'Barcode sound',Opt.scanSound);
      feedbackOption(Icons.vibration,'Barcode vibration',Opt.vibration);
      option(Icons.print_outlined,'Printer paper',Opt.printSize);
      option(Icons.picture_as_pdf_outlined,'Shared PDF size',Opt.pdfSize);
    }
    if(allowed('stock')||allowed('orders')){
      section('Stock & orders','Defaults on this device');
      if(allowed('stock')){
        option(Icons.inventory_2_outlined,'Stock view',Opt.stockView);
        option(Icons.filter_alt_outlined,'Initial stock filter',Opt.stockFilter);
        link(Icons.insights_outlined,'Stock planning',const CounterTools());
      }
      if(allowed('orders'))option(Icons.event_outlined,'Default pickup date',Opt.pickup);
    }
    section('Security');
    link(Icons.shield_outlined,'Two-step login & devices',const ShopSecurity());
    toggle(Icons.lock_outline,'PIN lock',_pinOn,!_loaded?null:(v)=>v?_turnOn():_turnOff(),
      'Hold unfinished bills before locking.');
    if(_pinOn){
      option(Icons.timer_outlined,'Lock after inactivity',Opt.idle);
      option(Icons.phonelink_lock_outlined,'Lock in background',Opt.background);
      row(Icons.pin_outlined,'PIN badlo',_change);
      if(Platform.isAndroid)row(Icons.fingerprint,'Fingerprint / biometric unlock',null,
        hint:tr('Any biometric saved on this device can unlock the app.'),
        control:FutureBuilder<bool>(future:PinStore.biometricEnabled(),builder:(_,s)=>
          Switch(value:s.data==true,onChanged:s.hasData?_bio:null)));
    }
    section('Access & activity');
    if(widget.owner)link(Icons.group_outlined,'Users',const UsersScreen());
    link(Icons.fact_check_outlined,'Approvals',const Approvals());
    if(widget.owner)link(Icons.timeline_outlined,'Activity',const ShopOperations(activity:true));
    section('This device');
    if(Platform.isAndroid)link(Icons.notifications_outlined,notificationTitle,const NotificationSettings());
    link(Icons.cloud_sync_outlined,'Sync & pending entries',const SyncScreen());
    if(widget.owner)row(Icons.restart_alt_outlined,'Reset counter defaults',()async{
      if(await _confirm('Reset counter defaults',tr('Reset billing, print, stock and pickup preferences only. Bills, PIN and shop data stay unchanged.'))&&mounted){
        await _save(()async{await counterPrefs.reset();_message('Defaults restored');});
      }
    });
    row(Icons.logout,'Logout',_confirmLogout);
    finish();

    return Scaffold(appBar:AppBar(title:Text(tr('Settings'))),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:700),
        child:ListView(padding:const EdgeInsets.fromLTRB(16,12,16,32),
          keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,children:[
            TextField(controller:_search,onChanged:(v)=>setState(()=>query=v.trim().toLowerCase()),
              decoration:InputDecoration(prefixIcon:const Icon(Icons.search),
                hintText:tr('Search settings'),suffixIcon:query.isEmpty?null:IconButton(
                  tooltip:tr('Clear search'),onPressed:_clear,icon:const Icon(Icons.close)))),
            if(groups.isEmpty)Padding(padding:const EdgeInsets.all(24),child:Text(tr('No matching settings'))),
            ...groups,
          ])))));
  }
}
