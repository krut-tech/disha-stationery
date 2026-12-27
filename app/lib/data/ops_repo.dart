import 'package:supabase_flutter/supabase_flutter.dart';
import 'models.dart';
import 'bill_queue.dart';

SupabaseClient get _db => Supabase.instance.client;

String ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class OrderRow {
  OrderRow({this.pickup,this.billId,required this.id, required this.status, required this.source, required this.total, required this.createdAt, this.paymentMode, this.custName, this.custPhone, required this.address});
  final int id;
  final String status;
  final String? source,billId;
  final DateTime? pickup;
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
      pickup:DateTime.tryParse(m['pickup_on']??''),billId:m['pickup_bill'],
      custName: m['pickup_name']??c?['name'] as String?,
      custPhone: m['pickup_phone']??c?['phone'] as String?,
      address: a is Map ? Map<String, dynamic>.from(a) : <String, dynamic>{},
    );
  }
}

class OrderItem {
  OrderItem({this.gst=0,this.stock=0,required this.name, required this.qty, required this.rate});
  final String name;
  final int qty;
  final double rate,gst;
  final int stock;
  double get amount => qty * rate;
}

class Expense {
  Expense({this.mode, required this.id, required this.spentOn, required this.category, required this.amount, this.note});
  final String id;
  final DateTime spentOn;
  final String category;
  final String? mode;
  final double amount;
  final String? note;
  factory Expense.fromMap(Map<String, dynamic> m) => Expense(
        id: m['id'] as String,
        spentOn: DateTime.parse(m['spent_on'] as String),
        mode: m['mode'] as String?,
        category: m['category'] as String,
        amount: numD(m['amount']),
        note: m['note'] as String?,
      );
}

class StaffRow {
  StaffRow({required this.id, this.name, required this.role, this.email});
  final String id;
  final String? name;
  final String role;
  final String? email;
}

/// Orders, kharcha, reports and staff. Status changes, reports and staff go through server functions.
class OpsRepo {
  OpsRepo._();

  static Future<List<OrderRow>> orders({String? status, int offset = 0}) async {
    var f = _db.from('orders').select('*, customers(name,phone)');
    if (status != null) f = f.eq('status', status);
    final r = await f.order('created_at', ascending: false).order('id', ascending: false).range(offset, offset + 50);
    return r.map(OrderRow.fromMap).toList();
  }

  static Future<List<OrderItem>> orderItems(int orderId) async {
    final r = await _db.from('order_items').select('qty,rate,gst_rate, products(name,stock)').eq('order_id', orderId);
    return [
      for (final m in r)
        OrderItem(gst:numD(m['gst_rate']),stock:(m['products'] as Map?)?['stock']??0,name: ((m['products'] as Map?)?['name'] as String?) ?? 'Item', qty: (m['qty'] as num).toInt(), rate: numD(m['rate']))
    ];
  }

  static Future<bool> setOrderStatus(int orderId,String previous,String status) async {
    final result = await BillQueue.submit({
      'p_kind':'order',
      'p_body':{'order':orderId,'previous':previous,'status':status},
    });
    return result != null;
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

  static Future<bool> addExpense({required DateTime date, required String category, required double amount, String? note, String mode = 'cash'}) async {
    final result = await BillQueue.submit({'p_kind':'expense','p_body':{
      'spent_on': ymd(date),
      'category': category,
      'amount': amount,
      'mode': mode,
      'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
    }});
    return result != null;
  }

  static Future<void> updateExpense(String id, {required DateTime date, required String category,
      required double amount, required String mode, String? note}) async {
    final done = await _db.from('expenses').update({
      'spent_on': ymd(date), 'category': category, 'amount': amount, 'mode': mode,
      'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
    }).eq('id', id).select('id');
    if (done.isEmpty) throw StateError('Only the owner can edit expenses');
  }

  static Future<void> deleteExpense(String id) async {
    final gone = await _db.from('expenses').delete().eq('id', id).select('id');
    if (gone.isEmpty) throw StateError('Only the owner can delete expenses');
  }

  static Future<Map<String, dynamic>> salesReport(DateTime from, DateTime to) async {
    final r = await _db.rpc('shop_report_v2', params: {'p_from': from.toUtc().toIso8601String(), 'p_to': to.toUtc().toIso8601String()});
    return Map<String, dynamic>.from(r as Map);
  }

  static Future<List<StaffRow>> users() async {
    final r = await _db.rpc('list_users') as List;
    return [
      for (final m in r)
        StaffRow(id: m['id'] as String, name: m['name'] as String?, role: m['role'] as String, email: m['email'] as String?)
    ];
  }

  static Future<void> addStaff(String email, String name) async {
    await _db.rpc('add_staff', params: {'p_email': email.trim(), 'p_name': name.trim()});
  }

  static Future<void> removeStaff(String id) async {
    await _db.rpc('remove_staff', params: {'p_user': id});
  }
}
