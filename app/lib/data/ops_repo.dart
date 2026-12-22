import 'package:supabase_flutter/supabase_flutter.dart';
import 'models.dart';

SupabaseClient get _db => Supabase.instance.client;

String ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Permissions an owner can give to staff (names are fixed by the server).
const kStaffFeatures = <String, String>{
  'billing': 'Billing (bill banana)',
  'credit': 'Udhar / payment',
  'stock': 'Stock aur kharidi',
  'orders': 'Orders',
  'expenses': 'Kharcha dekhna',
  'reports': 'Reports aur GST',
};

class OrderRow {
  OrderRow({required this.id, required this.status, required this.source, required this.total, required this.createdAt, this.paymentMode, this.custName, this.custPhone, required this.address});
  final int id;
  final String status;
  final String? source;
  final double total;
  final DateTime createdAt;
  final String? paymentMode;
  final String? custName;
  final String? custPhone;
  final Map<String, dynamic> address;

  /// Address values in the order they were saved (the website decides the keys).
  List<String> get addressLines => [
        for (final e in address.entries)
          if (e.value != null && '${e.value}'.trim().isNotEmpty) '${e.value}'.trim()
      ];

  factory OrderRow.fromMap(Map<String, dynamic> m) {
    final c = m['customers'] as Map?;
    final a = m['address'];
    return OrderRow(
      id: (m['id'] as num).toInt(),
      status: (m['status'] as String?) ?? 'New',
      source: m['source'] as String?,
      total: numD(m['total']),
      createdAt: DateTime.parse(m['created_at'] as String),
      paymentMode: m['payment_mode'] as String?,
      custName: c?['name'] as String?,
      custPhone: c?['phone'] as String?,
      address: a is Map ? Map<String, dynamic>.from(a) : <String, dynamic>{},
    );
  }
}

class OrderItem {
  OrderItem({required this.name, required this.qty, required this.rate});
  final String name;
  final int qty;
  final double rate;
  double get amount => qty * rate;
}

class Expense {
  Expense({required this.id, required this.spentOn, required this.category, required this.amount, this.note});
  final String id;
  final DateTime spentOn;
  final String category;
  final double amount;
  final String? note;
  factory Expense.fromMap(Map<String, dynamic> m) => Expense(
        id: m['id'] as String,
        spentOn: DateTime.parse(m['spent_on'] as String),
        category: m['category'] as String,
        amount: numD(m['amount']),
        note: m['note'] as String?,
      );
}

class StaffRow {
  StaffRow({required this.id, this.name, required this.role, this.email, this.features = const []});
  final String id;
  final String? name;
  final String role;
  final String? email;
  final List<String> features;
}

/// Orders, kharcha, reports and staff. Status changes, reports and staff go through server functions.
class OpsRepo {
  OpsRepo._();

  static Future<List<OrderRow>> orders({String? status}) async {
    var f = _db.from('orders').select('*, customers(name,phone)');
    if (status != null) f = f.eq('status', status);
    final r = await f.order('created_at', ascending: false).limit(200);
    return r.map(OrderRow.fromMap).toList();
  }

  static Future<List<OrderItem>> orderItems(int orderId) async {
    final r = await _db.from('order_items').select('qty,rate, products(name)').eq('order_id', orderId);
    return [
      for (final m in r)
        OrderItem(name: ((m['products'] as Map?)?['name'] as String?) ?? 'Item', qty: (m['qty'] as num).toInt(), rate: numD(m['rate']))
    ];
  }

  static Future<void> setOrderStatus(int orderId, String status) async {
    await _db.rpc('set_order_status', params: {'p_order': orderId, 'p_status': status});
  }

  /// [from] inclusive, [to] exclusive (dates only).
  static Future<List<Expense>> expenses(DateTime from, DateTime to) async {
    final r = await _db
        .from('expenses')
        .select()
        .gte('spent_on', ymd(from))
        .lt('spent_on', ymd(to))
        .order('spent_on', ascending: false)
        .order('created_at', ascending: false);
    return r.map(Expense.fromMap).toList();
  }

  static Future<void> addExpense({required DateTime date, required String category, required double amount, String? note}) async {
    await _db.from('expenses').insert({
      'spent_on': ymd(date),
      'category': category,
      'amount': amount,
      'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
    });
  }

  static Future<void> deleteExpense(String id) async {
    await _db.from('expenses').delete().eq('id', id);
  }

  static Future<Map<String, dynamic>> salesReport(DateTime from, DateTime to) async {
    final r = await _db.rpc('sales_report', params: {'p_from': from.toUtc().toIso8601String(), 'p_to': to.toUtc().toIso8601String()});
    return Map<String, dynamic>.from(r as Map);
  }

  static Future<List<StaffRow>> users() async {
    final r = await _db.rpc('list_users') as List;
    // The owner can read every profile, so permissions come from there.
    final fm = <String, List<String>>{};
    try {
      final f = await _db.from('profiles').select('id,features');
      for (final m in f) {
        fm[m['id'] as String] = [for (final x in (m['features'] as List? ?? const [])) '$x'];
      }
    } catch (_) {}
    return [
      for (final m in r)
        StaffRow(
          id: m['id'] as String,
          name: m['name'] as String?,
          role: m['role'] as String,
          email: m['email'] as String?,
          features: fm[m['id'] as String] ?? const [],
        )
    ];
  }

  static Future<void> addStaff(String email, String name) async {
    await _db.rpc('add_staff', params: {'p_email': email.trim(), 'p_name': name.trim()});
  }

  static Future<void> removeStaff(String id) async {
    await _db.rpc('remove_staff', params: {'p_user': id});
  }

  static Future<void> setStaffFeatures(String id, List<String> features) async {
    await _db.rpc('staff_features', params: {'p_user': id, 'p_features': features});
  }

  /// Supplier purchase bill: adds stock and updates purchase price on the server.
  static Future<void> receiveInvoice({
    required String supplier,
    required String invoice,
    required DateTime day,
    required List<Map<String, dynamic>> items,
  }) async {
    await _db.rpc('receive_invoice', params: {
      'p_supplier': supplier.trim(),
      'p_invoice': invoice.trim(),
      'p_day': ymd(day),
      'p_items': items,
      'p_confirm': true,
    });
  }
}
