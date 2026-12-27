import 'dart:async';
import 'alerts.dart';
import 'shop_sync.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Only a successful server response confirms a queued counter action.
class BillQueue {
  static const storage = FlutterSecureStorage();
  static SupabaseClient get db => Supabase.instance.client;
  static String get prefix => 'sale_${db.auth.currentUser!.id}_';
  static bool _sending = false;
  static final conflicts = <String,String>{};
  static bool _empty = false;
  static int _added = 0;
  static String? _scope;

  static Future<Map<String,Map<String,dynamic>>> pending() async {
    final scope = prefix;
    final stored = await storage.readAll();
    if (scope != prefix) throw StateError('Session changed');
    return {for (final e in stored.entries)
      if (e.key.startsWith(scope)) e.key:jsonDecode(e.value) as Map<String,dynamic>};
  }

  static Future<String?> submit(Map<String,dynamic> body,{bool checkout=false}) async {
    _empty = false;
    final rng = Random.secure();
    final id = base64Url.encode(List.generate(24, (_) => rng.nextInt(256)));
    final request = {...body, 'p_request': id};
    final key = '$prefix$id';
    // A background sync must not block the counter: keep it for the next run.
    if (_sending) {
      await storage.write(key:key,value:jsonEncode(request));
      if(checkout)await storage.delete(key:'draft_$prefix');
      _added++;
      return null;
    }
    _sending = true;
    try {
      await storage.write(key:key,value:jsonEncode(request));
      try {
        if(checkout)await storage.delete(key:'draft_$prefix');
        return await _send(key,request);
      } on PostgrestException catch (e) {
        if (e.code == 'P0001' || e.code == '23514') {
          await storage.delete(key:key);
          rethrow;
        }
        conflicts[key] = e.message;
        unawaited(ShopAlerts.poll(pending:true));
        return null;
      } catch (_) {
        unawaited(ShopAlerts.poll(pending:true));
        return null;
      }
    } finally {
      _sending = false;
    }
  }

  static Future<String> _send(String key, Map<String,dynamic> request) async {
    if (!key.startsWith(prefix)) throw StateError('Login changed');
    final rpc = request['p_kind']=='pickup'?'new_pickup':request.containsKey('p_kind') ? 'counter_change'
        : request.containsKey('p_upi') ? 'checkout_v2' : 'save_bill';
    final id = await db.rpc(rpc, params:request) as String;
    await storage.delete(key:key);
    conflicts.remove(key);
    ShopSync.changed();
    return id;
  }

  static Future<String> discard(String key) async {
    if (_sending || !key.startsWith(prefix)) throw StateError('Retry after sync');
    _sending = true;
    try {
      return await _send(key,{'p_request':key.substring(prefix.length),'p_kind':'discard','p_body':{}});
    } finally {
      _sending = false;
    }
  }

  static Future<String?> sync({bool manual=false}) async {
    if (_sending || db.auth.currentUser == null) return null;
    if (!manual && _scope == prefix && _empty) return '';
    _sending = true;
    try {
      _scope = prefix;
      final added = _added;
      final entries = await pending();
      var count = 0;
      for (final e in entries.entries) {
        if (!manual && conflicts.containsKey(e.key)) continue;
        try {
          await _send(e.key,e.value);
          count++;
        } on PostgrestException catch (e2) {
          conflicts[e.key] = e2.message;
        } catch (_) {
          return 'Pending: ${entries.length-count}. Retry when online.';
        }
      }
      final sent = count == entries.length;
      _empty = sent && added == _added;
      if (!sent) return 'Pending: ${entries.length-count}. Check More > Sync.';
      return count == 0 ? '' : '$count synced. Check history.';
    } finally {
      _sending = false;
    }
  }
}
