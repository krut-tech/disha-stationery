import '../core/language.dart';
import '../core/fmt.dart';
import 'models.dart';

double r2(double v) => (v * 100).round() / 100;

/// Rupee text that keeps paise when present (inr() rounds to whole rupees).
String money(num v) {
  final a = v.abs();
  final whole = a.floor();
  final paise = ((a - whole) * 100).round();
  if (paise == 0) return inr(v);
  if (paise == 100) return inr(v < 0 ? -(whole + 1) : whole + 1);
  return '${v < 0 ? '-' : ''}${inr(whole)}.${paise.toString().padLeft(2, '0')}';
}

String _two(int n) => n.toString().padLeft(2, '0');
String fmtDate(DateTime d) {
  final l = d.toLocal();
  return '${_two(l.day)}/${_two(l.month)}/${l.year}';
}

String fmtDateTime(DateTime d) {
  final l = d.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '${fmtDate(d)} $h:${_two(l.minute)} ${l.hour >= 12 ? 'PM' : 'AM'}';
}

class Customer {
  Customer({
    required this.id,
    required this.name,
    this.phone,
    this.gstin,
    this.dueDate,
    this.address,
    required this.wholesale,
    required this.creditLimit,
    required this.balance,
  });
  final String id;
  final String name;
  final String? phone;
  final String? gstin;
  final DateTime? dueDate;
  final String? address;
  final bool wholesale;
  final double creditLimit;
  final double balance;

  factory Customer.fromMap(Map<String, dynamic> m) => Customer(
        id: m['id'] as String,
        name: m['name'] as String,
        phone: m['phone'] as String?,
        gstin: m['gstin'] as String?,
        address: m['address'] as String?,
        dueDate: DateTime.tryParse(m['due_date'] ?? ''),
        wholesale: (m['is_wholesale'] as bool? ?? false) && m['wholesale_status'] == 'approved',
        creditLimit: numD(m['credit_limit']),
        balance: numD(m['balance']),
      );
}

class CartLine {
  CartLine(this.product, this.qty, this.rate);
  final Product product;
  int qty;
  double rate;
  double get amount => r2(rate * qty);
}

class ShopInfo {
  ShopInfo({this.upiId='',this.name = 'Disha Stationery', this.address = '', this.phone = '', this.gstin = '', this.state = 'Gujarat', this.logo='', this.accent=0xff0b4aa8,this.footer='Thank you for shopping with us!'});
  final String name;
  final String address;
  final String phone;
  final String gstin;
  final String state;
  final String logo,footer,upiId;
  static bool validUpi(String id)=>id.length<=100 && RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*@[A-Za-z][A-Za-z0-9.-]*$').hasMatch(id);
  String? paymentLink(double amount,String note){
    if(!validUpi(upiId)||!amount.isFinite||amount<=0||amount!=r2(amount))return null;
    final fields={'pa':upiId,'pn':name,'tn':note,'am':amount.toStringAsFixed(2),'cu':'INR'};
    return 'upi://pay?'+fields.entries.map((e)=>'${e.key}=${Uri.encodeComponent(e.value)}').join('&');
  }
  String? invoiceLink(BillRow b)=>b.cancelReason==null?paymentLink(b.due,'Bill ${b.billNo}'):null;
  final int accent;

  factory ShopInfo.fromMap(Map<String, dynamic>? m) {
    if (m == null) return ShopInfo();
    String s(String k, String d) {
      final v = (m[k] as String?)?.trim();
      return (v == null || v.isEmpty) ? d : v;
    }

    return ShopInfo(
      upiId:s('upiId',''), name: s('name', 'Disha Stationery'),
      address: s('address', ''),
      phone: s('phone', ''),
      gstin: s('gstin', ''),
      state: s('state', 'Gujarat'), logo:s('logo',''),
      accent:m['accent'] as int? ?? 0xff0b4aa8,footer:s('footer','Thank you for shopping with us!'),
    );
  }

  Map<String, dynamic> toMap() => {'upiId':upiId,'name': name, 'address': address, 'phone': phone, 'gstin': gstin, 'state': state,'logo':logo,'accent':accent,'footer':footer};
}

class BillRow {
  BillRow({
    required this.id,
    required this.billNo,
    required this.isGst,
    required this.total,
    required this.paid,
    this.received, this.returnCredit=0, this.cancelReason,
    this.upiPart=0, this.discount=0,
    this.mode,
    required this.createdAt,
    this.customerName,
    this.customerPhone,
    this.priceType = 'retail',
  });
  final String id;
  final String billNo;
  final bool isGst;
  final double total;
  final double paid;
  final String? mode;
  final DateTime createdAt;
  final String? customerName, customerPhone;
  final String priceType;
  // paid is immutable checkout history. received includes later khata payments.
  final double? received;
  final double upiPart, discount;
  String get splitLabel => '${tr('Cash')} ${money(r2(paid-upiPart))} + UPI ${money(upiPart)}';
  final double returnCredit;
  final String? cancelReason;
  double get collected => received==null?paid:r2(received!-returnCredit);
  double get due => r2(total - collected - returnCredit);
  String get status => cancelReason!=null?'Cancelled':returnCredit>0&&due==0?'Settled':due <= 0 ? 'Paid' : collected > 0 ? 'Partially paid' : 'Unpaid';

  factory BillRow.fromMap(Map<String, dynamic> m) => BillRow(
        id: m['id'] as String,
        billNo: m['bill_no'] as String,
        priceType: m['price_type'] ?? 'retail',
        isGst: m['is_gst'] as bool,
        total: numD(m['total']),
        paid: numD(m['paid']),
        upiPart:numD(m['upi_part']),discount:numD(m['discount']),
        returnCredit:numD(m['return_credit']),cancelReason:m['cancel_reason'],
        received: m['received'] == null ? null : numD(m['received']),
        mode: m['payment_mode'] as String?,
        createdAt: DateTime.parse(m['created_at'] as String),
        customerName: (m['customer_name'] as String?) ?? ((m['customers'] as Map?)?['name'] as String?) ?? (m['walk_in_name'] as String?),
        customerPhone: (m['customer_phone'] as String?) ?? ((m['customers'] as Map?)?['phone'] as String?),
      );
}

class BillItemRow {
  BillItemRow({this.id, required this.name, this.hsn, required this.unit, required this.qty, required this.rate, required this.gstRate});
  final String name;
  final String? hsn;
  final String unit;
  final int qty;
  final double rate;
  final String? id;
  final double gstRate;
  double get amount => r2(rate * qty);

  factory BillItemRow.fromMap(Map<String, dynamic> m) {
    final p = (m['products'] as Map?) ?? const {};
    return BillItemRow(
      id:m['id'] as String?,
      name: (p['name'] as String?) ?? 'Item',
      hsn: (m['hsn_snapshot'] ?? p['hsn']) as String?,
      unit: (p['unit'] as String?) ?? 'pcs',
      qty: (m['qty'] as num).toInt(),
      rate: numD(m['rate']),
      gstRate: numD(m['gst_rate']),
    );
  }
}

class BillFull {
  BillFull({required this.bill, required this.items, this.custName, this.custPhone, this.custGstin});
  final BillRow bill;
  final List<BillItemRow> items;
  final String? custName;
  final String? custPhone;
  final String? custGstin;

  /// Rates are GST-inclusive. Groups by GST rate: taxable value and total tax.
  Map<double, ({double taxable, double tax})> get taxBreakup {
    final out = <double, ({double taxable, double tax})>{};
    if (!bill.isGst) return out;
    for (final i in items) {
      if (i.gstRate <= 0) continue;
      final taxable = i.amount * 100 / (100 + i.gstRate);
      final tax = i.amount - taxable;
      final cur = out[i.gstRate];
      out[i.gstRate] = (taxable: (cur?.taxable ?? 0) + taxable, tax: (cur?.tax ?? 0) + tax);
    }
    return out;
  }
}

class LedgerRow {
  LedgerRow({this.reversalOf,this.id, this.billId, required this.kind, required this.amount, this.mode, this.reference, this.billNo, required this.createdAt});
  final String? id;
  final String? billId;
  final String? reversalOf;
  String get label=>mode=='return'?'Return credit':reversalOf!=null?'Payment reversal':'Payment';
  final String kind; // 'bill' or 'payment'
  final double amount;
  final String? mode;
  final String? reference;
  final String? billNo;
  final DateTime createdAt;

  factory LedgerRow.fromMap(Map<String, dynamic> m) => LedgerRow(
        id: m['id'] as String?,
        billId: m['bill_id'] as String?,
        reversalOf:m['reversal_of'],
        kind: m['kind'] as String,
        amount: numD(m['amount']),
        mode: m['mode'] as String?,
        reference: m['reference'] as String?,
        billNo: (m['bills'] as Map?)?['bill_no'] as String?,
        createdAt: DateTime.parse(m['created_at'] as String),
      );
}

String billText(BillFull b, ShopInfo s,{String? liveUrl}) {
  final w = StringBuffer();
  w.writeln(s.name);
  if (s.address.isNotEmpty) w.writeln(s.address);
  if (s.phone.isNotEmpty) w.writeln('${tr('Phone')}: ${s.phone}');
  if (b.bill.isGst && s.gstin.isNotEmpty) w.writeln('GSTIN: ${s.gstin}');
  w.writeln(b.bill.isGst ? tr('Tax invoice').toUpperCase() : tr('Bill').toUpperCase());
  w.writeln('${tr('Number')}: ${b.bill.billNo}   ${fmtDateTime(b.bill.createdAt)}');
  w.writeln('${tr('Customer')}: ${b.custName ?? tr('Walk-in')}${b.custPhone != null ? ' (${b.custPhone})' : ''}');
  w.writeln('------------------------');
  var n = 1;
  for (final i in b.items) {
    w.writeln('${n++}. ${i.name}');
    w.writeln('   ${i.qty} x ${money(i.rate)} = ${money(i.amount)}');
  }
  w.writeln('------------------------');
  for (final e in b.taxBreakup.entries) {
    final half = e.value.tax / 2;
    w.writeln('GST ${e.key.toStringAsFixed(e.key % 1 == 0 ? 0 : 1)}%: ${tr('Taxable')} ${money(e.value.taxable)}, CGST ${money(half)}, SGST ${money(half)}');
  }
  w.writeln('${tr('Total')}: ${money(b.bill.total)}');
  if (b.bill.upiPart>0) w.writeln(b.bill.splitLabel);
  if (b.bill.discount>0) w.writeln('${tr('Discount included')}: ${money(b.bill.discount)}');
  w.writeln('${tr('Payment')}: ${tr(b.bill.status)}');
  if (b.bill.collected > b.bill.paid) w.writeln('${tr('At checkout')}: ${money(b.bill.paid)}');
  if(b.bill.returnCredit>0)w.writeln('${tr('Return credit')}: ${money(b.bill.returnCredit)}');
  w.writeln('${tr('Received')}: ${money(b.bill.collected)}');
  w.writeln('${tr('Balance due')}: ${money(b.bill.due)}');
  final link=s.invoiceLink(b.bill);
  if(link!=null&&liveUrl!=null){
    w.writeln('${tr("Current UPI balance · valid for 7 days")}\n$liveUrl');
  }else if(link!=null)w.writeln('UPI · ${s.upiId} · ${money(b.bill.due)}\n$link');
  w.writeln(tr('Thank you!'));
  return w.toString();
}
