import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// True when the call failed because the phone could not reach the server
/// (not when the server answered with an error).
bool isNetworkError(Object e) {
  if (e is SocketException || e is TimeoutException) return true;
  final s = e.toString();
  if (s.contains('AuthRetryableFetchException') ||
      s.contains('ClientException') ||
      s.contains('SocketException') ||
      s.contains('Failed host lookup') ||
      s.contains('HandshakeException') ||
      s.contains('Connection refused') ||
      s.contains('Connection closed') ||
      s.contains('Connection reset') ||
      s.contains('Network is unreachable')) {
    return true;
  }
  return false;
}

/// Thrown by createBill when there is no internet and the bill was kept on this phone.
class OfflineSaved implements Exception {
  const OfflineSaved();
  @override
  String toString() => 'Net nahi hai. Bill phone me save ho gaya.';
}

/// Last good copy of lists (items, categories, customers, shop info) so billing still opens without internet.
class LocalCache {
  LocalCache._();

  /// True while the screen is showing saved data because the server could not be reached.
  static final ValueNotifier<bool> fromCache = ValueNotifier<bool>(false);

  static Future<void> put(String key, Object? data) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('cache_$key', jsonEncode(data));
    } catch (_) {}
  }

  static Future<dynamic> get(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString('cache_$key');
      return s == null ? null : jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  /// Fetch from the server; save the answer. With no internet, use the saved copy (if any).
  static Future<T> withCache<T>(String key, Future<dynamic> Function() fetch, T Function(dynamic raw) parse) async {
    try {
      final raw = await fetch();
      fromCache.value = false;
      await put(key, raw);
      return parse(raw);
    } catch (e) {
      if (!isNetworkError(e)) rethrow;
      final c = await get(key);
      if (c == null) rethrow;
      fromCache.value = true;
      return parse(c);
    }
  }
}

/// Bills made without internet. Each keeps its own request id, so sending it twice can never make two bills.
class OfflineQueue {
  OfflineQueue._();
  static const _k = 'pending_bills';
  static final ValueNotifier<int> count = ValueNotifier<int>(0);

  static Future<List<Map<String, dynamic>>> all() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_k);
      if (s == null) return [];
      return [for (final m in (jsonDecode(s) as List)) Map<String, dynamic>.from(m as Map)];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _save(List<Map<String, dynamic>> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_k, jsonEncode(l));
    count.value = l.length;
  }

  static Future<void> init() async {
    count.value = (await all()).length;
  }

  static Future<void> add(Map<String, dynamic> entry) async {
    final l = await all();
    l.add(entry);
    await _save(l);
  }

  static Future<void> remove(String rid) async {
    final l = await all();
    l.removeWhere((e) => e['rid'] == rid);
    await _save(l);
  }

  static Future<void> setError(String rid, String? err) async {
    final l = await all();
    for (final e in l) {
      if (e['rid'] == rid) e['error'] = err;
    }
    await _save(l);
  }
}

class SyncResult {
  const SyncResult(this.done, this.failed, this.offline);
  final int done;
  final int failed;
  final bool offline;
}

/// Sends waiting bills to the server, oldest first.
class SyncService {
  SyncService._();
  static bool _busy = false;

  static Future<SyncResult> run({bool retryFailed = false}) async {
    if (_busy) return const SyncResult(0, 0, false);
    _busy = true;
    var done = 0, failed = 0;
    var offline = false;
    try {
      for (final e in await OfflineQueue.all()) {
        if (e['error'] != null && !retryFailed) continue;
        final rid = e['rid'] as String;
        try {
          await Supabase.instance.client
              .rpc('checkout_v2', params: Map<String, dynamic>.from(e['params'] as Map))
              .timeout(const Duration(seconds: 25));
          await OfflineQueue.remove(rid);
          done++;
        } catch (err) {
          final expired = err is PostgrestException && (err.code == 'PGRST301' || err.message.contains('JWT'));
          if (isNetworkError(err) || expired) {
            offline = true; // try again later (login may need renewing)
            break;
          }
          failed++;
          await OfflineQueue.setError(rid, err is PostgrestException ? err.message : err.toString());
        }
      }
    } finally {
      _busy = false;
    }
    return SyncResult(done, failed, offline);
  }
}
