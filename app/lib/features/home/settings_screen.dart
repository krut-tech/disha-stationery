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
      appBar: AppBar(title: const Text('Settings')),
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
          subtitle: const Text('App kholne par PIN poochho. Sirf is device par lagu.'),
        ),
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
