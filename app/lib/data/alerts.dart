import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alert_rules.dart';
import 'alert_delivery.dart';

class ShopAlerts {
  static const store = FlutterSecureStorage();
  static final plugin = FlutterLocalNotificationsPlugin();
  static AndroidFlutterLocalNotificationsPlugin? get android => plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  static final tap = ValueNotifier<String?>(null);
  static SupabaseClient get db => Supabase.instance.client;
  static String? get user => db.auth.currentUser?.id;
  static bool get supported => Platform.isAndroid || Platform.isWindows;
  /// Set by the background worker: refresh a shown alert without sounding again.
  static bool quiet = false;
  static Future<bool> enabled() async =>
      Platform.isWindows || await android?.areNotificationsEnabled() == true;
  static Future<void>? _ready;
  static Future<void> setup() => _ready ??= _start().catchError((Object error) {
    _ready = null;
    throw error;
  });
  static Future<void> _start() async {
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_shop_alert'),
        windows: WindowsInitializationSettings(
          appName: 'Disha Stationery',
          appUserModelId: 'Disha.Stationery.Counter',
          guid: '6f1f4c1e-9a2b-4d7e-8c35-2b9d1a7e5f40',
        ),
      ),
      onDidReceiveNotificationResponse: (r) => tap.value = r.payload,
    );
    // A push shown by Android needs its channel to exist already.
    for (final id in labels.keys) {
      await android?.createNotificationChannel(AndroidNotificationChannel(
        'disha_$id', local('en', labels[id]!), importance: Importance.high));
    }
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true)
      tap.value = launch?.notificationResponse?.payload;
  }

  /// Android shares id 0 and a tag with the push, so one replaces the other.
  static int shownId(String id) => Platform.isAndroid ? 0 : number(id);
  static Future<void> dismiss(String id) =>
      plugin.cancel(id: shownId(id), tag: 'disha_$id');

  static Future<void> clear() async {
    if (!supported) return;
    tap.value = null;
    try {
      await setup();
      await plugin.cancelAll();
    } catch (_) {}
  }

  static Future<Set<String>> muted(String uid) async =>
      (await store.read(key: 'alerts_off_$uid') ?? '')
          .split(',')
          .where((x) => x.isNotEmpty)
          .toSet();
  static int number(String id) => 8200 + labels.keys.toList().indexOf(id);
  static Future<void> toggle(String uid, String id, bool enabled) async {
    final off = await muted(uid);
    if (enabled) {
      off.remove(id);
    } else {
      off.add(id);
    }
    await store.write(key: 'alerts_off_$uid', value: off.join(','));
    if (!enabled) {
      await dismiss(id);
      if (id == 'sync') await store.delete(key:'alert_pending_$uid');
    }
  }

  static Future<void> show(
    String id,
    String title,
    String body,
    String uid,
  ) async {
    if (user != uid) return;
    await plugin.show(
      id: shownId(id),
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'disha_$id',
          local('en', labels[id]!),
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.secret,
          channelShowBadge: true,
          tag: 'disha_$id',
          onlyAlertOnce: quiet,
          number: 1,
          playSound: true,
          enableVibration: true,
          autoCancel: true,
        ),
      ),
      payload: '$uid/$id',
    );
  }

  static Future<void> test() async {
    final uid = user;
    if (uid == null) return;
    final lang = await store.read(key: 'language') ?? 'en';
    await plugin.show(
      id: 8199,
      title: 'Disha Stationery',
      body: local(lang, (
        'Test notification',
        'परीक्षण सूचना',
        'પરીક્ષણ સૂચના',
      )),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'disha_test',
          'Test',
          visibility: NotificationVisibility.secret,
          importance: Importance.high,
        ),
      ),
      payload: '$uid/test',
    );
  }

  static final _runner = AlertRunner(_check);
  static Future<void> poll({bool ask = false, bool? pending}) async {
    if (!supported || user == null) return;
    await _runner.request(ask:ask, pending:pending);
  }

  static Future<void> _check(bool ask, bool? pending) async {
    final uid = user;
    if (uid == null) return;
    try {
      await setup();
      if (ask && await store.read(key: 'alertsAsked') == null) {
        await android?.requestNotificationsPermission();
        await store.write(key: 'alertsAsked', value: '1');
      }
      if (user != uid || !await enabled()) return;
      final lock = File('${Directory.systemTemp.path}/disha-alerts.lock');
      await withAlertLock(lock, () => _deliver(uid, pending));
    } on PostgrestException catch (e) {
      if (e.message == 'Access required' && uid == user) await clear();
      debugPrint('Shop notification check failed (${e.code}).');
    } catch (e) {
      debugPrint('Shop alerts will retry (${e.runtimeType}).');
    }
  }

  static Future<void> _deliver(String uid, bool? pending) async {
    if (uid != user) return;
    final lang = await store.read(key: 'language') ?? 'en';
    if (pending != null) {
      final key = 'alert_pending_$uid';
      final active = await store.read(key: key) == '1';
      if (pending && !(await muted(uid)).contains('sync') && !active) {
        await show('sync',local(lang, labels['sync']!),alertBody('sync', {}, lang),uid);
        await store.write(key:key,value:'1');
      } else if (!pending && active) {
        await dismiss('sync');
        await store.delete(key:key);
      }
    }
    final key = 'alert_state_$uid';
    final stored = await store.read(key:key);
    Map old = {};
    try {
      final decoded = jsonDecode(stored ?? '{}');
      if (decoded is Map) old = decoded;
    } on FormatException {
      // Recover instead of breaking every subsequent notification check.
    }
    if (user != uid) return;
    final data = await db.rpc('shop_alerts',params:{'p_since':old['asOf']})
        .timeout(const Duration(seconds:12)) as Map;
    if (user != uid || !await enabled()) return;
    final off = await muted(uid);
    final alerts = changes(old,data);
    final failed = <String, dynamic>{};
    final retry = old['retry'] as Map? ?? {};
    for (final id in labels.keys) {
      if (user != uid) return;
      if (id == 'sync') continue;
      if (off.contains(id) || !data.containsKey(id) ||
          (['low','due','approval'].contains(id) && data[id]==0)) {
        if (((old['allowed'] as List? ?? []).contains(id) && !data.containsKey(id)) ||
            (old[id] is num && old[id]>0)) {
          try { await dismiss(id); } catch (_) {}
        }
        continue;
      }
      if (!alerts.contains(id) && !retry.containsKey(id)) continue;
      final payload = retryAlert(id, data, retry[id] as Map?);
      try {
        await show(id,local(lang,labels[id]!),alertBody(id,payload,lang),uid);
      } catch (_) {
        // A failed channel must not replay every successful notification.
        failed[id] = payload;
      }
    }
    if (uid != user) return;
    await store.write(key:key,value:jsonEncode({
      ...checkpoint(data),
      'allowed':data.keys.where(labels.containsKey).toList(),
      if (failed.isNotEmpty) 'retry':failed,
    }));
  }
}
