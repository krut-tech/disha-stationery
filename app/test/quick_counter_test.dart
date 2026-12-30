import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_draft.dart';
import 'package:disha_app/features/billing/bill_review_screen.dart';
import 'package:disha_app/features/billing/upi.dart';

void main(){
  test('A taxed item picked on a Non-GST bill moves the bill to GST',(){
    final taxed=Product(id:'9',name:'Gel pen',gstRate:18,purchasePrice:6,retailPrice:10,stock:5,
        minStock:0,unit:'pcs',visibleOnWeb:false,active:true);
    final d=BillDraft()..setGst(false);
    d.add(pen);expect(d.gst,false);
    d.add(taxed);expect(d.gst,true);expect(d.total,20);
    d.dispose();
  });
  final pen=Product(id:'1',name:'Blue pen',gstRate:0,purchasePrice:4,retailPrice:10,stock:5,
      minStock:2,unit:'pcs',visibleOnWeb:false,active:true);
  test('Small cash sale resets without carrying over to the next customer',(){
    final d=BillDraft();
    d.add(pen);expect(d.quickEligible,true);expect(d.total,10);
    d.reset();expect(d.quickEligible,false);
    d.add(pen);d.add(pen);expect(d.total,20);
    d.setFull(false);expect(d.quickEligible,false);
    d.setFull(true);d.walkInCtl.text='Sample';expect(d.quickEligible,false);
    d.dispose();
  });
  testWidgets('Quick sale shows item, cash confirmation and UPI without account selection',(t)async{
    final d=BillDraft()..add(pen);
    await t.pumpWidget(MaterialApp(home:Scaffold(body:BillReviewScreen(draft:d,quick:true))));
    expect(find.text('Blue pen'),findsOneWidget);
    expect(find.text('Cash received'),findsOneWidget);
    expect(find.text('UPI QR'),findsOneWidget);
    expect(find.text('CARD'),findsNothing);
    await t.pumpWidget(const SizedBox());d.dispose();
  });
  testWidgets('Opening and closing a payment QR never confirms payment',(t)async{
    bool? paid;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(c)=>TextButton(
      onPressed:()async{paid=await showUpi(c,10,shop:ShopInfo(upiId:'example@bank'),confirm:true);},
      child:const Text('QR'))))));
    await t.tap(find.text('QR'));await t.pumpAndSettle();
    expect(find.text('example@bank'),findsOneWidget);
    await t.tap(find.text('Close'));await t.pumpAndSettle();
    expect(paid,isNot(true));
  });
}
