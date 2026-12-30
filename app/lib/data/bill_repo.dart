import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/supabase_config.dart';
import 'bill_models.dart';
import 'bill_queue.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Billing + udhar calls. Bills and payments are written only through server functions.
class BillRepo {
  BillRepo._();

  static Future<String?> paymentUrl(BillRow b,ShopInfo s)async{
    if(s.invoiceLink(b)==null)return null;
    final token=await _db.rpc('issue_bill_link',params:{'p_bill':b.id,'p_due':b.due,'p_payee':s.upiId}) as String;
    final root=Uri.parse(SupabaseConfig.url);
    if(root.scheme!='https'||!RegExp(r'^[0-9a-f]{64}$').hasMatch(token))throw StateError('Check payment link');
    return root.resolve('/functions/v1/bill-payment?t=$token').toString();
  }

  static Future<List> topItems()async=>await _db.rpc('quick_items') as List;

  static Future<List<Customer>> customers() async {
    final result = <Customer>[];
    while (true) {
      final page = await _db.from('customers').select().order('name').order('id')
          .range(result.length, result.length + 499);
      result.addAll(page.map(Customer.fromMap));
      if (page.length < 500) return result;
    }
  }

  static Future<Customer> customer(String id) async {
    final r = await _db.from('customers').select().eq('id', id).single();
    return Customer.fromMap(r);
  }

  static Future<Customer> saveCustomer({
    String? id,
    required String name,
    String? phone,
    String? address,
    required double creditLimit,
    required bool wholesale,
    String? gstin,
  }) async {
    final data = <String, dynamic>{
      if (gstin != null) 'gstin': gstin.isEmpty ? null : gstin,
      'name': name.trim(),
      'phone': (phone == null || phone.trim().isEmpty) ? null : phone.trim(),
      if (address != null) 'address': address.trim().isEmpty ? null : address.trim(),
      'credit_limit': creditLimit,
      'is_wholesale': wholesale,
      'wholesale_status': wholesale ? 'approved' : 'none',
    };
    final r = id == null
        ? await _db.from('customers').insert(data).select().single()
        : await _db.from('customers').update(data).eq('id', id).select().single();
    return Customer.fromMap(r);
  }

  static Future<String?> createBill({
    String? customerId,
    required bool isGst,
    required List<CartLine> lines,
    required double paid,
    required String mode,
    String priceType = 'retail',
    String? walkInName,
    double upi=0, double discount=0,
  }) async {
    return BillQueue.submit({
      'p_customer': customerId, 'p_upi':upi, 'p_discount':discount,
      'p_is_gst': isGst,
      'p_items': [
        for (final l in lines) {'product_id': l.product.id, 'qty': l.qty, 'rate': l.rate}
      ],
      'p_paid': paid,
      'p_mode': mode,
      'p_type': priceType,
      'p_name': walkInName,
    },checkout:true);
  }

  static Future<List<BillRow>> recentBills({String search = '', int offset = 0}) async {
    var f = _db.from('bill_status').select();
    // These characters would change the meaning of the filter.
    final q = search.replaceAll(RegExp(r'[,()%*\\"]'), ' ').trim();
    if (q.isNotEmpty) f = f.or('bill_no.ilike.%$q%,customer_name.ilike.%$q%,customer_phone.ilike.%$q%');
    final r = await f.order('created_at', ascending: false).order('id', ascending: false).range(offset, offset + 50);
    return r.map(BillRow.fromMap).toList();
  }

  /// Every bill, newest first, for filtering and grouping by name.
  static Future<List<BillRow>> allBills() async {
    final all = <BillRow>[];
    for (var offset = 0; ; offset += 500) {
      final r = await _db.from('bill_status').select().order('created_at', ascending: false)
          .order('id', ascending: false).range(offset, offset + 499);
      all.addAll(r.map(BillRow.fromMap));
      if (r.length < 500) return all;
    }
  }

  static Future<BillFull> billFull(String id) async {
    final (b, items) = await (
      _db.from('bill_status').select().eq('id', id).single().then((v) => v),
      _db.from('bill_items').select('id,qty,rate,gst_rate,hsn_snapshot,products(name,hsn,unit)')
          .eq('bill_id', id).then((v) => v),
    ).wait;
    return BillFull(
      bill: BillRow.fromMap(b),
      items: items.map(BillItemRow.fromMap).toList(),
      custName: b['customer_name'] as String?,
      custPhone: b['customer_phone'] as String?,
      custGstin: b['customer_gstin'] as String?,
    );
  }

  /// Oldest first.
  static Future<List<LedgerRow>> ledger(String customerId) async {
    final result = <LedgerRow>[];
    while (true) {
      // Bill and checkout payment share a timestamp. Show the bill first.
      final page = await _db.from('ledger').select('*, bills(bill_no)')
          .eq('customer_id', customerId)
          .order('created_at', ascending: true).order('kind', ascending: true).order('id', ascending: true)
          .range(result.length, result.length + 499);
      result.addAll(page.map(LedgerRow.fromMap));
      if (page.length < 500) return result;
    }
  }

  static Future<double?> receivePayment(Customer customer, double amount, String mode, String? ref) async {
    final result = await BillQueue.submit({
      'p_kind':'payment',
      'p_body':{'customer':customer.id,'expected':customer.balance,'amount':amount,'mode':mode,'ref':ref},
    });
    return result == null ? null : double.parse(result);
  }

  static Future<ShopInfo> shop() async {
    final r = await _db.from('settings').select('value').eq('key', 'shop').maybeSingle();
    final v = r?['value'];
    return ShopInfo.fromMap(v is Map ? Map<String, dynamic>.from(v) : null);
  }

  static Future<void> saveShop(ShopInfo s) async {
    await _db.from('settings').upsert({'key': 'shop', 'value': s.toMap()});
  }
}
