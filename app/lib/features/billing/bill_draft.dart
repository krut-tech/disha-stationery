import '../../core/language.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../data/bill_models.dart';
import '../../data/models.dart';

/// The bill being made. Shared by the product picker and the review screen.
/// Methods that can refuse return a short message (or null when fine).
class BillDraft extends ChangeNotifier {
  Future<void> Function()? beforeSubmit;
  bool submitting=false;
  bool gst = false;
  bool wsale = false; // false = retail rate, true = wholesale rate
  Customer? cust;
  final List<CartLine> cart = [];
  bool full = true; // paid in full
  final paidCtl = TextEditingController();
  final walkInCtl = TextEditingController(); // optional name printed on a walk-in bill
  String mode = 'cash';

  double percent = 0;
  final upiCtl = TextEditingController();
  double get upi => mode == 'split' ? double.tryParse(upiCtl.text.trim()) ?? -1 : 0;
  List<CartLine> get netLines => [for(final l in cart)
    CartLine(l.product,l.qty,r2(l.rate*(100-percent)/100))];
  double get discount => r2(cart.fold<double>(0,(sum,l){
    final list=rateFor(l.product);
    return sum+(list>l.rate?list:l.rate)*l.qty;
  })-total);
  double get total => r2(netLines.fold<double>(0,(sum,l)=>sum+l.amount));
  double get paid {
    if(full)return total;
    final a=double.tryParse(paidCtl.text.trim())??0;
    return a.isFinite?r2(a):0;
  }
  bool get quickEligible=>cart.isNotEmpty&&full&&cust==null&&walkInCtl.text.trim().isEmpty&&!wsale&&total>0&&!submitting;
  double get due => r2(total - paid);

  double rateFor(Product p) => wsale && p.wholesalePrice != null ? p.wholesalePrice! : p.retailPrice;

  int qtyOf(String productId) {
    final i = cart.indexWhere((l) => l.product.id == productId);
    return i < 0 ? 0 : cart[i].qty;
  }

  final _manual=<String>{};
  void _reprice() {
    for (final l in cart) {
      if(!_manual.contains(l.product.id)) l.rate = rateFor(l.product);
    }
  }

  String? add(Product p) {
    if (p.stock <= 0) return '${p.name}: ${tr('Out of stock')}';
    final i = cart.indexWhere((l) => l.product.id == p.id);
    String? msg;
    // A taxed item can only go on a GST bill. Prices include GST, so the total stays the same.
    if (!gst && p.gstRate > 0) {
      gst = true;
      msg = tr('GST item added. Bill changed to GST.');
    }
    if (i >= 0) {
      if (cart[i].qty >= p.stock) {
        msg = '${p.name}: ${tr('Available quantity')} ${p.stock}';
      } else {
        cart[i].qty++;
      }
    } else {
      _manual.remove(p.id);
      cart.add(CartLine(p, 1, rateFor(p)));
    }
    notifyListeners();
    return msg;
  }

  void dec(Product p) {
    final i = cart.indexWhere((l) => l.product.id == p.id);
    if (i < 0) return;
    if (cart[i].qty <= 1) {
      cart.removeAt(i);
    } else {
      cart[i].qty--;
    }
    if(cart.isEmpty){reset();return;}
    notifyListeners();
  }

  String? setQty(CartLine l, int q) {
    String? msg;
    if (q <= 0) {
      cart.remove(l);
      if(cart.isEmpty){reset();return null;}
    } else if (q > l.product.stock) {
      l.qty = l.product.stock;
      msg = '${tr('Available quantity')} ${l.product.stock}';
    } else {
      l.qty = q;
    }
    notifyListeners();
    return msg;
  }

  void setRate(CartLine l, double v) {
    _manual.add(l.product.id);
    l.rate = r2(v);
    notifyListeners();
  }

  String? setGst(bool v) {
    if (v == gst) return null;
    if(!v && cart.any((l)=>l.product.gstRate>0))return tr('Remove taxable items before switching');
    gst = v;
    notifyListeners();
    return null;
  }

  String? setWsale(bool v) {
    if (v == wsale) return null;
    wsale = v;
    _reprice();
    notifyListeners();
    return cart.isEmpty ? null : (v ? tr('Wholesale rates applied') : tr('Retail rates applied'));
  }

  String? setCustomer(Customer? c) {
    cust = c;
    wsale = c?.wholesale ?? false;
    _reprice();
    notifyListeners();
    return (c != null && cart.isNotEmpty) ? (c.wholesale ? tr('Wholesale rates applied') : tr('Retail rates applied')) : null;
  }

  void setFull(bool v) {
    full = v;
    notifyListeners();
  }

  void setMode(String m) {
    mode = m;
    notifyListeners();
  }

  String snapshot()=>jsonEncode({
          'gst':gst,'customer':cust?.id,'name':walkInCtl.text,'wholesale':wsale,
          'discount':percent,'mode':mode,'paid':paidCtl.text,'upi':upiCtl.text,'full':full,
          'manual':_manual.toList(),'items':[for(final l in cart)[l.product.id,l.qty,l.rate]],
        });

  void restore(Map<String,dynamic> data,List<Product> products,Customer? customer){
    if(cart.isNotEmpty||data['customer']!=customer?.id)throw StateError('Draft mismatch');
        final items=<CartLine>[];
        for(final l in data['items']){
          final p=products.where((p)=>p.id==l[0]).firstOrNull;
          if(p==null){throw StateError('Draft product unavailable. Check stock.');}
          items.add(CartLine(p,l[1],numD(l[2])));
        }
        gst=data['gst'];cust=customer;wsale=data['wholesale'];percent=numD(data['discount']);
        walkInCtl.text=data['name'];full=data['full'];mode=data['mode']=='upi'?'upi':'cash';if(!['cash','upi'].contains(data['mode'])){full=false;}paidCtl.text=['cash','upi'].contains(data['mode'])?data['paid']:'';upiCtl.text=data['upi'];
        _manual.addAll((data['manual'] as List? ?? []).cast<String>());
        cart.addAll(items);touch();
  }

  void touch() => notifyListeners();

  void clearCart() => reset();

  /// After a bill is saved: back to a fresh draft (GST choice stays).
  void reset() {
    _manual.clear();
    cart.clear();
    percent=0; upiCtl.clear();
    paidCtl.clear();
    walkInCtl.clear();
    full = true;
    cust = null;
    wsale = false;
    mode = 'cash';
    notifyListeners();
  }

  @override
  void dispose() {
    upiCtl.dispose();
    paidCtl.dispose();
    walkInCtl.dispose();
    super.dispose();
  }
}

Future<double?> askNumber(BuildContext context, String title, String initial, {bool decimal = false}) {
  // Preselected, so typing replaces the old number.
  final c = TextEditingController(text: initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  return showDialog<double>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.numberWithOptions(decimal: decimal),
          onSubmitted: (v) => Navigator.of(ctx).pop(double.tryParse(v.trim()))),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.of(ctx).pop(double.tryParse(c.text.trim())), child: const Text('OK')),
      ],
    ),
  );
}
