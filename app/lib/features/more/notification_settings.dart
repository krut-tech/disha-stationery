import '../../data/push.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';

import '../../core/language.dart';
import '../../data/alert_rules.dart';
import '../../data/alerts.dart';
import '../../data/repo.dart';

String _t(Labels words) => local(language.value, words);
String get notificationTitle => _t(('Notifications', 'सूचनाएँ', 'સૂચનાઓ'));

class NotificationSettings extends StatefulWidget {
  const NotificationSettings({super.key});
  @override
  State<NotificationSettings> createState() => _Settings();
}

class _Settings extends State<NotificationSettings> {
  final uid = ShopAlerts.user!;
  Map? profile;
  Set<String> off = {};
  bool enabled = false, working = false, error = false;
  String? backup;
  late final AppLifecycleListener life;
  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(onResume: () => run(load));
    run(load);
  }

  @override
  void dispose() {
    life.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (working || ShopAlerts.user != uid) return;
    setState(() {
      working = true;
      error = false;
    });
    try {
      await action();
    } catch (_) {
      error = true;
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> load() async {
    await ShopAlerts.setup();
    enabled = await ShopAlerts.enabled();
    if(enabled) await ShopPush.register(force:true);
    off = await ShopAlerts.muted(uid);
    profile = await Repo.myProfile();
    if (profile == null || profile!['challenge'] != null)
      throw StateError('Access');
    if (profile!['role'] == 'owner') {
      final data = await ShopAlerts.db.rpc('shop_alerts') as Map;
      backup = alertBody('backup', data, language.value);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(notificationTitle)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (working) const LinearProgressIndicator(),
        if (error)
          TextButton(
            onPressed: () => run(load),
            child: Text(
              _t((
                'Could not refresh. Retry',
                'फिर कोशिश करें',
                'ફરી પ્રયાસ કરો',
              )),
            ),
          ),
        if (profile != null) ...[
          if(enabled&&Platform.isAndroid) ValueListenableBuilder<bool>(valueListenable:ShopPush.registered,
            builder:(_,ok,child)=>ListTile(
              contentPadding:EdgeInsets.zero,
              leading:Icon(ok?Icons.cloud_done_outlined:Icons.cloud_off_outlined),
              title:Text(ok?_t(('Device registered for push','पुश के लिए डिवाइस पंजीकृत है','પુશ માટે ઉપકરણ નોંધાયું છે')):
                _t(('Push registration pending','पुश पंजीकरण बाकी है','પુશ નોંધણી બાકી છે'))),
              trailing:IconButton(tooltip:tr('Refresh'),icon:const Icon(Icons.refresh),onPressed:working?null:()=>run(load)))),
          if(Platform.isWindows)Text(_t((
            'Alerts appear while Disha is open or minimised. They stop when the app is closed.',
            'Disha खुला या छोटा किया हो तब सूचनाएँ आती हैं। ऐप बंद करने पर नहीं आतीं।',
            'Disha ખુલ્લું કે નાનું કરેલું હોય ત્યારે સૂચનાઓ આવે છે. ઍપ બંધ કરવાથી આવતી નથી.')))
          else Text(
            _t((
              'Android controls sound, vibration and badges for each channel. Alerts are hidden on secure lock screens.',
              'ध्वनि, कंपन और बैज Android सेटिंग में बदलें। सुरक्षित लॉक स्क्रीन पर सूचनाएँ छिपी रहेंगी।',
              'અવાજ, વાઇબ્રેશન અને બેજ Android સેટિંગમાં બદલો. સુરક્ષિત લૉક સ્ક્રીન પર સૂચનાઓ છુપાયેલી રહેશે.',
            )),
          ),
          const SizedBox(height: 12),
          if (!enabled)
            Text(
              _t((
                'If permission is blocked, open Android Settings → Apps → Disha Stationery → Notifications.',
                'अनुमति बंद है तो Android सेटिंग → ऐप्स → Disha Stationery → सूचनाएँ खोलें।',
                'પરવાનગી બંધ હોય તો Android સેટિંગ → ઍપ્સ → Disha Stationery → સૂચનાઓ ખોલો.',
              )),
            ),
          FilledButton.icon(
            icon: const Icon(Icons.notifications_outlined),
            label: Text(
              enabled
                  ? _t((
                      'Send test notification',
                      'परीक्षण सूचना भेजें',
                      'પરીક્ષણ સૂચના મોકલો',
                    ))
                  : _t((
                      'Allow notifications',
                      'सूचनाएँ चालू करें',
                      'સૂચનાઓ ચાલુ કરો',
                    )),
            ),
            onPressed: working
                ? null
                : () => run(() async {
                    if (enabled) {
                      await ShopAlerts.test();
                    } else {
                      await ShopAlerts.android
                          ?.requestNotificationsPermission();
                      await load();
                      if (enabled) await ShopAlerts.poll();
                    }
                  }),
          ),
          for (final id in labels.keys.where(
            (id) => visibleAlert(id, profile!),
          ))
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(local(language.value, labels[id]!)),
              subtitle: id == 'backup' && backup != null ? Text(backup!) : null,
              value: !off.contains(id),
              onChanged: working
                  ? null
                  : (v) => run(() async {
                      await ShopAlerts.toggle(uid, id, v);
                      off = await ShopAlerts.muted(uid);
                      unawaited(ShopPush.register(force:true));
                    }),
            ),
        ],
      ],
    ),
  );
}
