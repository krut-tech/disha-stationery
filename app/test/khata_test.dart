import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/udhar/khata.dart';
import 'package:disha_app/features/udhar/khata_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final customer = Customer(id: 'c', name: 'Sample', wholesale: false, creditLimit: 200, balance: 70);
  final entries = [
    LedgerRow(kind: 'bill', amount: 100.25, billId: 'b', createdAt: DateTime(2026,12,1)),
    LedgerRow(kind: 'payment', amount: 10.25, billId: 'b', createdAt: DateTime(2026,12,1)),
    LedgerRow(kind: 'payment', amount: 20, id: 'p', mode: 'cash', createdAt: DateTime(2026,12,3,23,59)),
  ];
  test('Credit offset and reversal stay separate from checkout cash',(){
    final k=Khata([...entries,
      LedgerRow(kind:'payment',amount:40,mode:'return',billId:'b',createdAt:DateTime(2026,12,4)),
      LedgerRow(kind:'payment',amount:-20,mode:'cash',reversalOf:'p',createdAt:DateTime(2026,12,5))]);
    expect(k.closing,50);expect(k.received,10.25);expect(k.returnCredit,40);
    final b=BillRow(id:'b',billNo:'001',isGst:false,total:100.25,paid:10.25,
      received:50.25,returnCredit:40,createdAt:DateTime(2026,12,1));
    expect(b.due,50);expect(b.collected,10.25);
  });
  test('Checkout, later payment, and settled account retain each entry', () {
    final k = Khata(entries);
    expect(k.purchased, 100.25);
    expect(k.received, 30.25);
    expect(k.credit, 90);
    expect(k.closing, 70);
    final clear = Khata([...entries, LedgerRow(kind:'payment', amount:70, createdAt:DateTime(2026,12,4))]);
    expect(clear.closing, 0);
    expect(clear.entries.length, 4);
  });
  test('Inclusive local dates and opening balance even in an empty period', () {
    final day = DateTime(2026,12,3);
    final k = Khata(entries, from: day, through: day);
    expect(k.opening, 90);
    expect(k.received, 20);
    expect(k.credit, 0);
    expect(k.closing, 70);
    final empty = Khata(entries, from: DateTime(2026,12,2), through: DateTime(2026,12,2));
    expect(empty.entries, isEmpty);
    expect(empty.closing, 90);
  });
  test('Statement, payment receipt and outstanding PDF render offline', () async {
    final k = Khata(entries);
    final report = KhataReport.outstanding([customer,
      Customer(id:'z', name:'Clear', wholesale:false, creditLimit:0, balance:0)]);
    expect(report.rows.length, 1);
    for (final r in [report, KhataReport.statement(customer,k,'All dates'),
      KhataReport.receipt(customer, entries.last, k.closing)]) {
      final bytes = await khataPdf(r, ShopInfo(), loadFonts:false);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    }
  });
}
