import '../../data/bill_models.dart';

class Khata {
  Khata(List<LedgerRow> rows, {DateTime? from, DateTime? through}) {
    final end = through == null ? null : DateTime(through.year, through.month, through.day + 1);
    var balance = 0;
    var sales = 0;
    var receipts = 0;
    var atSale = 0;
    for (final row in rows) {
      if (end != null && !row.createdAt.isBefore(end)) break;
      final amount = (row.amount * 100).round();
      final bill = row.kind == 'bill';
      balance += bill ? amount : -amount;
      if (from != null && row.createdAt.isBefore(from)) {
        opening = balance / 100;
        continue;
      }
      if(row.mode=='return'){returned+=amount;entries.add((row,balance/100));continue;}
      if (bill) {
        sales += amount;
      } else {
        receipts += amount;
        if (row.billId != null) atSale += amount;
        if(row.amount>0)lastPayment = row.createdAt;
      }
      entries.add((row, balance / 100));
    }
    purchased = sales / 100;
    received = receipts / 100;
    credit = (sales - atSale) / 100;
    closing = balance / 100;
  }

  int returned=0;
  double get returnCredit=>returned/100;
  final entries = <(LedgerRow, double)>[];
  double opening = 0;
  late final double purchased, received, credit, closing;
  DateTime? lastPayment;
}
