import 'package:disha_app/features/stock/receipt_scan.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/features/stock/receipt_parser.dart';
import 'package:disha_app/features/stock/receipt_review.dart';

void main(){
  test('A new item takes the shop category that already exists',(){
    final cats=[Category(id:'p',name:'PEN',visibleOnWeb:false),Category(id:'c',name:'colours',visibleOnWeb:false)];
    final have=[Product(id:'1',name:'FL Fighter',categoryId:'p',gstRate:18,purchasePrice:6,retailPrice:10,
        stock:1,minStock:0,unit:'pcs',visibleOnWeb:false,active:true)];
    expect(pickCategory('Blue gel pen',have,cats),'PEN');
    expect(pickCategory('FL Writo Gold',have,cats),'PEN');
    expect(pickCategory('Wax colours 12',have,cats),'colours');
    expect(pickCategory('Octane',have,cats),'');
    expect(pickCategory('Eraser small',have,cats),'Erasers');
  });
  final pen=Product.fromMap({'name':'Cello Pen','id':'abc','stock':5,'purchase_price':4,
    'box_size':10,'barcode':'1234567890123'});
  test('Totals in words and tax columns are never new stock',(){
    final receipt=ParsedReceipt('''Seven Thousand Eight Hundred Twenty One Only 10.00 5.00 5.00 10.00 50.00 10.00 60.00
Seven Thousand Eight Hundred Twenty One Only 50 10 500
Central Tax 4 50 200
For ACTIVE MARKETING 378.55 58.58 58.58 4 20 80
रुपये मात्र 2 100 200
રૂપિયા માત્ર 2 100 200''',[]);
    expect(receipt.items,isEmpty);
    expect(receipt.skipped.length,6);
  });
  for(final direction in [-1,1]){
    test('Sideways invoice $direction keeps rates on the correct rows',(){
      final cells=<ReceiptCell>[];
      for(final (y,name,qty,price,total) in [
        (20.0,'Cello Pen','2','50.00','100.00'),
        (40.0,'DOMS Pencil','4','10.00','40.00'),
      ]){
        var x=0.0;
        for(final value in [name,qty,price,total]){
          cells.add((text:value,box:Rect.fromLTWH(-y*direction,x*direction,10,30)));
          x+=100;
        }
      }
      final receipt=ParsedReceipt(receiptRows(cells.reversed.toList()),[pen]);
      expect(receipt.items.map((v)=>v.name),['Cello Pen','DOMS Pencil']);
      expect(receipt.items.map((v)=>v.price),['50.00','10.00']);
      expect(receipt.items.map((v)=>v.units),[2,4]);
    });
  }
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
  testWidgets('A matched product can be seen and edited from review',(tester)async{
    final r=ParsedReceipt('ABC\nInvoice No. S-4\n19/12/2026\nCello Pen 2 Box 50',[pen]);
    await tester.pumpWidget(MaterialApp(home:ReceiptReview(r,[pen],[])));
    await tester.tap(find.byIcon(Icons.expand_more).first);
    await tester.pumpAndSettle();
    expect(find.text('Edit product'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
