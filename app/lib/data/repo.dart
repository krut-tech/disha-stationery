import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'offline.dart';

SupabaseClient get _db => Supabase.instance.client;

String errText(Object e) => e is PostgrestException ? e.message : e.toString();

/// All server calls for the admin app. Rules (stock >= 0, roles) are enforced by Supabase.
class Repo {
  Repo._();

  static Future<Map<String, dynamic>?> myProfile() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return null;
    return LocalCache.withCache<Map<String, dynamic>?>(
      'profile_$uid',
      () async => await _db.from('profiles').select().eq('id', uid).maybeSingle(),
      (raw) => raw is Map ? Map<String, dynamic>.from(raw) : null,
    );
  }

  static Future<void> claimOwner(String? name) async {
    await _db.rpc('claim_first_owner', params: {'p_name': name});
  }

  static Future<List<Category>> categories() {
    return LocalCache.withCache<List<Category>>(
      'categories',
      () async => await _db.from('categories').select().order('name'),
      (raw) => [for (final m in (raw as List)) Category.fromMap(Map<String, dynamic>.from(m as Map))],
    );
  }

  static Future<void> addCategory(String name) async {
    await _db.from('categories').insert({'name': name});
  }

  static Future<void> renameCategory(String id, String name) async {
    await _db.from('categories').update({'name': name}).eq('id', id);
  }

  static Future<void> setCategoryVisible(String id, bool v) async {
    await _db.from('categories').update({'visible_on_web': v}).eq('id', id);
  }

  static Future<void> deleteCategory(String id) async {
    await _db.from('categories').delete().eq('id', id);
  }

  static Future<List<Product>> products() {
    return LocalCache.withCache<List<Product>>(
      'products',
      () async => await _db.from('products').select().order('name'),
      (raw) => [for (final m in (raw as List)) Product.fromMap(Map<String, dynamic>.from(m as Map))],
    );
  }

  static Future<void> saveProduct(Map<String, dynamic> data, {String? id}) async {
    if (id == null) {
      await _db.from('products').insert(data);
    } else {
      await _db.from('products').update(data).eq('id', id);
    }
  }

  static Future<int> adjustStock(String productId, int delta, String reason) async {
    final r = await _db.rpc('adjust_stock', params: {
      'p_product': productId,
      'p_delta': delta,
      'p_reason': reason,
    });
    return (r as num).toInt();
  }

  static Future<DashData> dashboard() async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
    final bills = await _db.from('bills').select('total,paid,payment_mode').gte('created_at', start);
    double sale = 0, cash = 0, online = 0, udhar = 0;
    for (final b in bills) {
      final t = numD(b['total']);
      final p = numD(b['paid']);
      sale += t;
      udhar += max(0.0, t - p);
      if ('${b['payment_mode']}'.toLowerCase() == 'cash') {
        cash += p;
      } else {
        online += p;
      }
    }
    final orders = await _db.from('orders').select('id').eq('status', 'New');
    final prods = await _db.from('products').select('stock,min_stock').eq('active', true);
    var low = 0;
    for (final p in prods) {
      final s = (p['stock'] as num?) ?? 0;
      final m = (p['min_stock'] as num?) ?? 0;
      if (s <= m) low++;
    }
    final custs = await _db.from('customers').select('balance').gt('balance', 0);
    double due = 0;
    for (final c in custs) {
      due += numD(c['balance']);
    }
    return DashData(
      bills: bills.length,
      sale: sale,
      cash: cash,
      online: online,
      udhar: udhar,
      pendingOrders: orders.length,
      lowStock: low,
      totalDue: due,
      dueCustomers: custs.length,
    );
  }
}
