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
  const SettingsScreen({super.key, required this.onPinChanged});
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
    await PinStore.clearAll();
    await Supabase.instance.client.auth.signOut();
    nav.popUntil((r) => r.isFirst);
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
        title: 'PIN band karne ke liye PIN daalo',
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
      title:'Confirm PIN',onForgot:_logout,onUnlocked:()async{
        if(!ctx.mounted)return;
        Navigator.pop(ctx);
        if(value && !await PinStore.authenticateBio()){
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Biometrics unavailable or cancelled')));
          return;
        }
        if(mounted){await PinStore.setBio(value);if(mounted)setState((){});}
      })));
  }

  void _change() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => PinLockScreen(
        title: 'Purana PIN daalo',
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Settings'))),
      body: ListView(children: [
        const Padding(padding:EdgeInsets.all(16),child:Text('APPEARANCE',style:TextStyle(fontWeight:FontWeight.w800))),
        SwitchListTile(secondary:const Icon(Icons.dark_mode_outlined),title:const Text('Dark mode'),value:context.night,onChanged:setNight),
        ListTile(leading:const Icon(Icons.cloud_sync_outlined),title:const Text('Sync & pending entries'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const SyncScreen()))),
        const Padding(padding:EdgeInsets.all(16),child:Text('SECURITY',style:TextStyle(fontWeight:FontWeight.w800))),
        ListTile(leading:const Icon(Icons.shield_outlined),title:const Text('Two-step login & devices'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const ShopSecurity()))),
        SwitchListTile(
          value: _pinOn,
          onChanged: !_loaded ? null : (v) => v ? _turnOn() : _turnOff(),
          title: const Text('PIN lock'),
          subtitle: const Text('Auto-lock after 5 min idle or 60 sec in background. Hold unfinished bills first.'),
        ),
        if (_pinOn && Platform.isAndroid) FutureBuilder<bool>(future:PinStore.biometricEnabled(),
          builder:(_,s)=>SwitchListTile(title:const Text('Fingerprint / biometric unlock'),
            subtitle:const Text('Any biometric enrolled on this device can unlock the app.'),
            value:s.data==true,onChanged:s.hasData?_bio:null)),
        if (_pinOn)
          ListTile(
            leading: const Icon(Icons.pin_outlined),
            title: const Text('PIN badlo'),
            onTap: _change,
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Logout'),
          onTap: _logout,
        ),
      ]),
    );
  }
}
