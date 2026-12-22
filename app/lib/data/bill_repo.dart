import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'bill_models.dart';
import 'offline.dart';

SupabaseClient get _db => Supabase.instance.client;

/// One-time id per bill attempt, so a double tap or retry never makes two bills.
String _requestId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  return b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
}

/// Billing + udhar calls. Bills and payments are written only through server functions.
class BillRepo {
  BillRepo._();

  static Future<List<Customer>> customers() {
    return LocalCache.withCache<List<Customer>>(
      'customers',
      () async => await _db.from('customers').select().order('name'),
      (raw) => [for (final m in (raw as List)) Customer.fromMap(Map<String, dynamic>.from(m as Map))],
    );
  }

  static Future<Customer> customer(String id) async {
    final r = await _db.from('customers').select().eq('id', id).single();
    return Customer.fromMap(r);
  }

  static Future<Customer> saveCustomer({
    String? id,
    required String name,
    String? phone,
    required double creditLimit,
    required bool wholesale,
  }) async {
    final data = <String, dynamic>{
      'name': name.trim(),
      'phone': (phone == null || phone.trim().isEmpty) ? null : phone.trim(),
      'credit_limit': creditLimit,
      'is_wholesale': wholesale,
      'wholesale_status': wholesale ? 'approved' : 'none',
    };
    final r = id == null
        ? await _db.from('customers').insert(data).select().single()
        : await _db.from('customers').update(data).eq('id', id).select().single();
    return Customer.fromMap(r);
  }

  /// Saves the bill in one server call. With no internet the bill is kept on this phone and
  /// [OfflineSaved] is thrown; it is sent later with the same request id (never twice).
  static Future<String> createBill({
    String? customerId,
    required bool isGst,
    required List<CartLine> lines,
    required double paid,
    required String mode,
    String priceType = 'retail',
    String? walkInName,
    String? customerName,
  }) async {
    final params = <String, dynamic>{
      'p_customer': customerId,
      'p_is_gst': isGst,
      'p_items': [
        for (final l in lines) {'product_id': l.product.id, 'qty': l.qty, 'rate': l.rate}
      ],
      'p_paid': paid,
      'p_mode': mode,
      'p_type': priceType,
      'p_name': (walkInName ?? '').trim(),
      'p_request': _requestId(),
      'p_upi': 0,
      'p_discount': 0,
    };
    try {
      final r = await _db.rpc('checkout_v2', params: params).timeout(const Duration(seconds: 20));
      return r as String;
    } catch (e) {
      if (!isNetworkError(e)) rethrow;
      final total = lines.fold<double>(0, (a, l) => a + l.amount);
      final who = (customerName != null && customerName.trim().isNotEmpty)
          ? customerName.trim()
          : ((walkInName ?? '').trim().isNotEmpty ? walkInName!.trim() : 'Walk-in');
      await OfflineQueue.add({
        'rid': params['p_request'],
        'params': params,
        'at': DateTime.now().toIso8601String(),
        'total': total,
        'who': who,
      });
      throw const OfflineSaved();
    }
  }

  static Future<String> priceType(String billId) async {
    try {
      final r = await _db.from('bills').select('price_type').eq('id', billId).maybeSingle();
      return (r?['price_type'] as String?) ?? 'retail';
    } catch (_) {
      return 'retail';
    }
  }

  static Future<List<BillRow>> recentBills({String search = ''}) async {
    var f = _db.from('bills').select('*, customers(name)');
    if (search.trim().isNotEmpty) f = f.ilike('bill_no', '%${search.trim()}%');
    final r = await f.order('created_at', ascending: false).limit(100);
    return r.map(BillRow.fromMap).toList();
  }

  static Future<BillFull> billFull(String id) async {
    final b = await _db.from('bills').select('*, customers(name,phone,gstin)').eq('id', id).single();
    final items = await _db.from('bill_items').select('qty,rate,gst_rate, products(name,hsn,unit)').eq('bill_id', id);
    final c = b['customers'] as Map?;
    return BillFull(
      bill: BillRow.fromMap(b),
      items: items.map(BillItemRow.fromMap).toList(),
      // A walk-in bill can carry a typed name instead of a saved customer.
      custName: (c?['name'] as String?) ?? (b['walk_in_name'] as String?),
      custPhone: c?['phone'] as String?,
      custGstin: c?['gstin'] as String?,
    );
  }

  /// Oldest first.
  static Future<List<LedgerRow>> ledger(String customerId) async {
    final r = await _db
        .from('ledger')
        .select('*, bills(bill_no)')
        .eq('customer_id', customerId)
        .order('created_at', ascending: true);
    return r.map(LedgerRow.fromMap).toList();
  }

  static Future<double> receivePayment(String customerId, double amount, String mode, String? ref) async {
    final r = await _db.rpc('receive_payment', params: {
      'p_customer': customerId,
      'p_amount': amount,
      'p_mode': mode,
      'p_ref': ref,
    });
    return (r as num).toDouble();
  }

  static Future<ShopInfo> shop() {
    return LocalCache.withCache<ShopInfo>(
      'shop',
      () async {
        final r = await _db.from('settings').select('value').eq('key', 'shop').maybeSingle();
        return r?['value'];
      },
      (raw) => ShopInfo.fromMap(raw is Map ? Map<String, dynamic>.from(raw) : null),
    );
  }

  static Future<void> saveShop(ShopInfo s) async {
    await _db.from('settings').upsert({'key': 'shop', 'value': s.toMap()});
  }
}
