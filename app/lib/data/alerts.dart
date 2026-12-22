import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alert_rules.dart';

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
  static Future<void>? _ready;
  static bool busy = false;
  static Future<void> setup() => _ready ??= _start();
  static Future<void> _start() async {
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_shop_alert'),
      ),
      onDidReceiveNotificationResponse: (r) => tap.value = r.payload,
    );
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true)
      tap.value = launch?.notificationResponse?.payload;
  }

  static Future<void> clear() async {
    if (!Platform.isAndroid) return;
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
    if (!enabled) await plugin.cancel(id: number(id));
  }

  static Future<void> show(
    String id,
    String title,
    String body,
    String uid,
  ) async {
    if (user != uid) return;
    await plugin.show(
      id: number(id),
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

  static Future<void> poll({bool ask = false, bool? pending}) async {
    if (!Platform.isAndroid || busy || user == null) return;
    busy = true;
    final uid = user!;
    try {
      await setup();
      if (ask && await store.read(key: 'alertsAsked') == null) {
        await android?.requestNotificationsPermission();
        await store.write(key: 'alertsAsked', value: '1');
      }
      if (user != uid || await android?.areNotificationsEnabled() != true)
        return;
      final lang = await store.read(key: 'language') ?? 'en';
      final off = await muted(uid);
      if (pending != null) {
        final key = 'alert_pending_$uid';
        if (pending &&
            !off.contains('sync') &&
            await store.read(key: key) != '1') {
          await show(
            'sync',
            local(lang, labels['sync']!),
            alertBody('sync', {}, lang),
            uid,
          );
          await store.write(key: key, value: '1');
        } else if (!pending && await store.read(key: key) == '1') {
          await plugin.cancel(id: number('sync'));
          await store.delete(key: key);
        }
      }
      final key = 'alert_state_$uid';
      final old = jsonDecode(await store.read(key: key) ?? '{}') as Map;
      if (user != uid) return;
      final data =
          await db
                  .rpc('shop_alerts', params: {'p_since': old['asOf']})
                  .timeout(const Duration(seconds: 12))
              as Map;
      if (user != uid) return;
      final alerts = changes(old, data);
      for (final id in labels.keys) {
        if (user != uid) return;
        if (id == 'sync') continue;
        if (off.contains(id) ||
            (!data.containsKey(id) && id != 'summary') ||
            (['low', 'due', 'approval'].contains(id) && data[id] == 0)) {
          if ((old['allowed'] as List? ?? []).contains(id) &&
                  !data.containsKey(id) ||
              (old[id] is num && old[id] > 0))
            await plugin.cancel(id: number(id));
        } else if (alerts.contains(id)) {
          await show(
            id,
            local(lang, labels[id]!),
            alertBody(id, data, lang),
            uid,
          );
        }
      }
      await store.write(
        key: key,
        value: jsonEncode({
          ...checkpoint(data),
          'allowed': data.keys.where(labels.containsKey).toList(),
        }),
      );
    } on PostgrestException catch (e) {
      if (e.message == 'Access required') await clear();
    } catch (_) {
      // A notification failure must not interrupt billing or queue delivery.
      debugPrint('Shop alerts will retry on the next sync.');
    } finally {
      busy = false;
    }
  }
}
