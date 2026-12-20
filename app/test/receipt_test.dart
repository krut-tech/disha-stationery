import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/features/stock/receipt_parser.dart';
import 'package:disha_app/features/stock/receipt_review.dart';

void main(){
  final pen=Product.fromMap({'name':'Cello Pen','id':'abc','stock':5,'purchase_price':4,
    'box_size':10,'barcode':'1234567890123'});
  test('Invoice header, units, categories and existing catalog match',(){
    final r=ParsedReceipt('''ABC Traders
Invoice No. P-44 Date 19/12/2026
1. Cello Pen 2 Box 50 100
DOMS Pencil 3 dozen 60.00 180
Classmate Notebook 5 pcs 40 200
Grand Total 480''',[pen]);
    expect(r.supplier,'ABC Traders');
    expect(r.invoice,'P-44');
    expect(r.date,'2026-12-19');
    expect(r.items.length,3);
    expect(r.items.first.product,pen);
    expect(r.items.first.units,20);
    expect(r.items.first.cost,5);
    expect(r.items.first.payload()['stock'],5);
    expect(r.items[1].units,36);
    expect(r.items[1].category,'Pencils');
    expect(r.items[1].valid,isFalse);
    expect(r.items.last.category,'Notebooks');
  });
  test('Missing pack and conflicting line total require correction',(){
    final r=ParsedReceipt('Cello Pen 1 Packet 60\nCello Pen 4 pcs 10 90',[pen]);
    expect(r.items.length,2);
    expect(r.items.first.multiplier,isNull);
    expect(r.items.last.price,isEmpty);
    expect(r.items.any((i)=>i.valid),false);
    expect(ParsedReceipt('Pencil 200',[]).items,isEmpty);
  });
  test('Barcode, Hindi and Gujarati numbers',(){
    final r=ParsedReceipt('1234567890123 Pen 2 pcs 5\nपेंसिल २ दर्जन ६०\nપેન ૩ નંગ ૫',[pen]);
    expect(r.items.first.product,pen);
    expect(r.items[1].units,24);
    expect(r.items[2].units,3);
  });
  testWidgets('Back from final confirmation leaves stock unchanged',(tester)async{
    final r=ParsedReceipt('ABC\nInvoice No. S-3\n19/12/2026\nCello Pen 2 Box 50',[pen]);
    await tester.pumpWidget(MaterialApp(home:ReceiptReview(r,[pen],[])));
    await tester.tap(find.text('Review stock changes'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm and update stock'),findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(pen.stock,5);
    expect(tester.takeException(),isNull);
  });
}
