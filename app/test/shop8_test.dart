import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_draft.dart';
import 'package:disha_app/features/dashboard/dashboard_screen.dart';
import 'package:disha_app/core/theme.dart';

void main(){
  test('Item and bill discounts use the submitted paise rates',(){
    final p=Product(id:'x',name:'Pen',gstRate:0,purchasePrice:8,retailPrice:15,stock:9,
      minStock:2,unit:'pcs',visibleOnWeb:true,active:true);
    final d=BillDraft();
    d.add(p);d.add(p);d.setRate(d.cart.first,12);d.percent=10;
    expect(d.netLines.first.rate,10.8);
    expect(d.total,21.6);
    expect(d.discount,2.4);
    d.mode='split';d.upiCtl.text='10';
    expect(d.upi,10);
    d.reset();expect(d.percent,0);expect(d.upi,0);d.dispose();
  });
  test('Sale keeps paid split separately from later collections',(){
    final b=BillRow.fromMap({'id':'x','bill_no':'1','is_gst':false,'created_at':'2026-01-01',
      'total':100,'paid':75,'received':95,'upi_part':25,'discount':10});
    expect(b.splitLabel,'Cash ₹50 + UPI ₹25');
    expect(b.due,5);
  });
  testWidgets('Dashboard comparison fits narrow screens',(tester)async{
    tester.view.physicalSize=const Size(340,850);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final data=DashData(bills:1,sale:99,cash:50,online:49,udhar:0,pendingOrders:1,
      lowStock:1,totalDue:0,dueCustomers:0,overdue:0,chart:[],extra:const {
        'metrics':{'profit':22,'today':99},'velocity':{'fast':[],'slow':[]}});
    await tester.pumpWidget(MaterialApp(theme:buildTheme(),home:Scaffold(body:Overview(
      data:data,go:(_){},credit:(){},reload:(){}))));
    await tester.pumpAndSettle();
    expect(find.text('Today · net profit'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
