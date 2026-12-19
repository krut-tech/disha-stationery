import 'dart:convert';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A pending sale belongs to one shop login. A server-issued ID is the
/// only confirmation. Replays keep the same request ID after a lost response.
class BillQueue {
  static const storage = FlutterSecureStorage();
  static SupabaseClient get db => Supabase.instance.client;
  static String get prefix => 'sale_${db.auth.currentUser!.id}_';
  static bool _sending = false;

  static Future<String?> submit(Map<String, dynamic> body) async {
    if (_sending) throw StateError('Sync running. Please retry in a moment.');
    _sending = true;
    try {
      final rng = Random.secure();
      final id = base64Url.encode(List.generate(24, (_) => rng.nextInt(256)));
      final request = {...body, 'p_request': id};
      final key = '$prefix$id';
      await storage.write(key: key, value: jsonEncode(request));
      try {
        return await _send(key, request);
      } on PostgrestException {
        // A rejected transaction has no committed invoice.
        await storage.delete(key: key);
        rethrow;
      } catch (_) {
        // Unknown outcome. Retain the original request and retry safely.
        return null;
      }
    } finally {
      _sending = false;
    }
  }

  static Future<String> _send(String key, Map<String, dynamic> request) async {
    if (!key.startsWith(prefix)) throw StateError('Login changed');
    final id = await db.rpc('save_bill', params: request) as String;
    await storage.delete(key: key);
    return id;
  }

  static Future<String?> sync() async {
    if (_sending || db.auth.currentUser == null) return null;
    _sending = true;
    try {
      final scope = prefix;
      final pending = (await storage.readAll()).entries.where((e) => e.key.startsWith(scope));
      var count = 0;
      String? conflict;
      for (final e in pending) {
        try {
          await _send(e.key, jsonDecode(e.value) as Map<String, dynamic>);
          count++;
        } on PostgrestException catch (error) {
          conflict ??= error.message;
        } catch (_) {
          return 'Pending: ${pending.length - count}. Online aane par sync hoga.';
        }
      }
      if (conflict != null) return 'Pending: ${pending.length - count}. $conflict';
      return count == 0 ? '' : '$count bill sync hue. Bills me dekhein.';
    } finally {
      _sending = false;
    }
  }
}
