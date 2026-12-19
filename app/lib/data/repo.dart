

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'bill_queue.dart';

SupabaseClient get _db => Supabase.instance.client;

String errText(Object e) => e is PostgrestException ? e.message : e.toString();

/// All server calls for the admin app. Rules (stock >= 0, roles) are enforced by Supabase.
class Repo {
  Repo._();

  static Future<Map<String, dynamic>?> myProfile() async {
    final result = await _db.rpc('counter_access');
    return result == null ? null : Map<String,dynamic>.from(result);
  }

  static Future<List<Category>> categories() async {
    final r = await _db.from('categories').select().order('name');
    return r.map(Category.fromMap).toList();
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

  static Future<List<Product>> products() async {
    final all = <Product>[];
    for (var offset = 0; ; offset += 500) {
      final rows = await _db.from('products').select().order('name').order('id').range(offset,offset+499);
      all.addAll(rows.map(Product.fromMap));
      if (rows.length < 500) return all;
    }
  }

  static Future<void> saveProduct(Map<String, dynamic> data, {String? id}) async {
    if (id == null) {
      await _db.from('products').insert(data);
    } else {
      await _db.from('products').update(data).eq('id', id);
    }
  }

  static Future<bool> adjustStock(Product p, int delta, String reason) async {
    final r = await BillQueue.submit({
      'p_kind':'stock',
      'p_body':{'product':p.id,'name':p.name,'expected':p.stock,'delta':delta,'reason':reason},
    });
    return r != null;
  }

  static Future<DashData> dashboard() async {
    final d = await _db.rpc('shop_dashboard') as Map;
    return DashData(
      bills: numD(d['bills']).toInt(), sale: numD(d['sale']),
      cash: numD(d['cash']), online: numD(d['online']), udhar: numD(d['udhar']),
      pendingOrders: numD(d['orders']).toInt(), lowStock: numD(d['low']).toInt(),
      totalDue: numD(d['due']), dueCustomers: numD(d['customers']).toInt(),
      chart: (d['chart'] as List?) ?? [], overdue: numD(d['overdue']).toInt(),
    );
  }
}
