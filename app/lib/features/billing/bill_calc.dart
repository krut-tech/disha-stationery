import '../../data/bill_models.dart';

/// Number with Indian grouping and exactly 2 decimals: 1,52,000.00
String fmt2(num v) {
  final neg = v < 0;
  final a = (v.abs() * 100).round();
  final whole = a ~/ 100;
  final paise = a % 100;
  var s = whole.toString();
  if (s.length > 3) {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    s = '${parts.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$s.${paise.toString().padLeft(2, '0')}';
}

String rateText(double r) => r.toStringAsFixed(r % 1 == 0 ? 0 : 1);

const _ones = [
  '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve',
  'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'
];
const _tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

String _below100(int n) => n < 20 ? _ones[n] : '${_tens[n ~/ 10]}${n % 10 > 0 ? ' ${_ones[n % 10]}' : ''}';

String _below1000(int n) {
  final h = n ~/ 100;
  final r = n % 100;
  final parts = <String>[];
  if (h > 0) parts.add('${_ones[h]} Hundred');
  if (r > 0) parts.add(_below100(r));
  return parts.join(' ');
}

/// Use the same paise precision as fmt2 on the printed bill.
String rupeesInWords(num amount) {
  final minor = (amount * 100).round();
  var n = minor ~/ 100;
  final paise = minor % 100;
  final parts = <String>[];
  final crore = n ~/ 10000000;
  n %= 10000000;
  final lakh = n ~/ 100000;
  n %= 100000;
  final thousand = n ~/ 1000;
  n %= 1000;
  if (crore > 0) parts.add('${_below1000(crore)} Crore');
  if (lakh > 0) parts.add('${_below100(lakh)} Lakh');
  if (thousand > 0) parts.add('${_below100(thousand)} Thousand');
  if (n > 0) parts.add(_below1000(n));
  if (parts.isEmpty) parts.add('Zero');
  final fraction = paise == 0 ? '' : ' and ${_below100(paise)} Paise';
  return 'Rupees ${parts.join(' ')}$fraction Only';
}

class CalcLine {
  CalcLine({required this.name, this.hsn, required this.qty, required this.rate, required this.gstRate, required this.amount});
  final String name;
  final String? hsn;
  final int qty;
  final double rate; // GST bill: rate before GST. Non-GST: rate as sold.
  final double gstRate;
  final double amount; // GST bill: taxable amount. Non-GST: amount.
}

/// Everything the bill layouts need, computed once (rates in the app are GST-inclusive).
class BillCalc {
  BillCalc._(this.lines, this.tax, this.subTotal, this.cgst, this.sgst, this.roundOff, this.grand);
  final List<CalcLine> lines;
  final Map<double, ({double taxable, double tax})> tax;
  final double subTotal;
  final double cgst;
  final double sgst;
  final double roundOff;
  final double grand;

  factory BillCalc.of(BillFull b) {
    final gst = b.bill.isGst;
    final lines = <CalcLine>[];
    var sumIncl = 0.0;
    for (final it in b.items) {
      sumIncl += it.amount;
      if (gst && it.gstRate > 0) {
        final f = 100 / (100 + it.gstRate);
        lines.add(CalcLine(name: it.name, hsn: it.hsn, qty: it.qty, rate: it.rate * f, gstRate: it.gstRate, amount: it.amount * f));
      } else {
        lines.add(CalcLine(name: it.name, hsn: it.hsn, qty: it.qty, rate: it.rate, gstRate: it.gstRate, amount: it.amount));
      }
    }
    final tax = b.taxBreakup;
    final totalTax = tax.values.fold<double>(0, (a, e) => a + e.tax);
    return BillCalc._(lines, tax, sumIncl - totalTax, totalTax / 2, totalTax / 2, b.bill.total - sumIncl, b.bill.total);
  }
}

String payModeLabel(String? m) {
  switch (m) {
    case 'cash':
      return 'Cash';
    case 'upi':
      return 'UPI';
    case 'card':
      return 'Card';
    case 'bank':
      return 'Bank transfer';
    default:
      return m ?? '';
  }
}

String paymentText(BillFull b) {
  if(b.bill.cancelReason!=null)return 'Cancelled';
  if(b.bill.returnCredit>0)return 'Adjusted for return';
  if (b.bill.upiPart>0) return b.bill.splitLabel;
  if (b.bill.collected > b.bill.paid) return 'Account updated (oldest dues first)';
  final mode = payModeLabel(b.bill.mode);
  if (b.bill.due > 0 && b.bill.paid > 0) return 'Part ${mode.isEmpty ? 'paid' : mode}, balance on credit';
  if (b.bill.due > 0) return 'On credit (full amount due)';
  return mode.isEmpty ? 'Paid' : 'Paid by $mode';
}

String placeOfSupply(ShopInfo s) => s.state.toLowerCase() == 'gujarat' ? 'Gujarat (24)' : s.state;

String billTitle(bool gst) => gst ? 'TAX INVOICE' : 'CASH MEMO / BILL OF SUPPLY';

String signed2(double v) => v.abs() < 0.005 ? '0.00' : '${v > 0 ? '+' : '-'}${fmt2(v.abs())}';
