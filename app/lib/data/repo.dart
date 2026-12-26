import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../core/language.dart';


import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'bill_queue.dart';

SupabaseClient get _db => Supabase.instance.client;

String errText(Object e) => e is PostgrestException ? (e.code=='23505'
  ? (e.message.contains('customer')?tr('Customer already exists. Check phone or name.'):
     e.message.contains('product')?tr('Product already exists. Check barcode, name and brand.'):tr('Duplicate entry'))
  : localizeServerMessage(e.message)) : e.toString();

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

  // Keep a shared snapshot only for the current login. Never fall back
  // after a server permission error or reuse another session's inventory.
  static String? _session;
  static (List<Product>,List<Category>)? _snapshot;
  static Future<(List<Product>,List<Category>)>? _reading;
  static void clearCatalog() {
    _snapshot = null;
    _reading = null;
    _session = null;
  }

  static (List<Product>,List<Category>)? get cachedCatalog =>
      _session == _db.auth.currentSession?.accessToken ? _snapshot : null;

  // Orders only. Never persist cost, pictures or customer records in the catalog.
  static String orderSnapshot(List<Product> items)=>jsonEncode([
    for(final p in items)if(p.active){
      'id':p.id,'name':p.name,'brand':p.brand,'barcode':p.barcode,'unit':p.unit,
      'retail_price':p.retailPrice,'wholesale_price':p.wholesalePrice,'stock':p.stock,'active':true,
    }
  ]);
  static Future<void> _storeOrders(List<Product> items,String key)async{
    try{await BillQueue.storage.write(key:key,value:orderSnapshot(items));}catch(_){}
  }
  static Future<List<Product>> offlineOrders()async{
    final key='order_catalog_${BillQueue.prefix}';
    final raw=await BillQueue.storage.read(key:key);
    if(raw==null||key!='order_catalog_${BillQueue.prefix}')return [];
    return [for(final row in jsonDecode(raw))Product.fromMap(row)];
  }
  static Future<(List<Product>,List<Category>)> catalog() async {
    final token = _db.auth.currentSession?.accessToken;
    if (token == null) throw StateError('Login required');
    if (token != _session) {
      clearCatalog();
      _session = token;
    }
    final read = _reading ??= (products(),categories()).wait;
    try {
      final data = await read;
      if (_session != token) throw StateError('Login changed');
      if(!identical(_snapshot?.$1,data.$1)&&Platform.isAndroid){
        unawaited(_storeOrders(data.$1,'order_catalog_${BillQueue.prefix}'));
      }
      _snapshot = data;
      return data;
    } finally {
      if (identical(_reading,read)) _reading = null;
    }
  }

  static Future<Product> createForSale(Map<String,dynamic> data)async{
    final row=await _db.from('products').insert(data).select('id').single();
    clearCatalog();
    return Product.fromMap({...data,'id':row['id']});
  }

  static Future<bool> saveProduct(Map<String, dynamic> data, {String? id}) async {
    if (id == null) {
      await _db.from('products').insert(data); return true;
    } else {
      return (await _db.from('products').update(data).eq('id', id).select('id')).isNotEmpty;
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
    final d = await _db.rpc('shop_summary_v2') as Map;
    return DashData(extra:d,
      bills: numD(d['bills']).toInt(), sale: numD(d['sale']),
      cash: numD(d['cash']), online: numD(d['online']), udhar: numD(d['udhar']),
      pendingOrders: numD(d['orders']).toInt(), lowStock: numD(d['low']).toInt(),
      totalDue: numD(d['due']), dueCustomers: numD(d['customers']).toInt(),
      chart: (d['chart'] as List?) ?? [], overdue: numD(d['overdue']).toInt(),
    );
  }
}
