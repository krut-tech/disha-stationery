import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/core/theme.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/features/auth/email_login_screen.dart';
import 'package:disha_app/features/dashboard/dashboard_screen.dart';
import 'package:disha_app/features/billing/bill_draft.dart';
import 'package:disha_app/features/billing/billing_screen.dart';

void main() {
  for(final width in [360.0,1440.0]) {
    testWidgets('Branded login and dashboard at $width', (tester) async {
      tester.view.physicalSize=Size(width,800);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
      final data=DashData(bills:24,sale:12153.75,cash:8000,online:4000,udhar:153.75,
        pendingOrders:3,lowStock:4,totalDue:10502,dueCustomers:7,overdue:2,
        chart:[for(int i=1;i<8;i++){'day':'2026-12-0$i','sale':500*i,'profit':125*i,'expense':43*i}]);
      for(final dark in [false,true]) {
        await tester.pumpWidget(MaterialApp(theme:buildTheme(dark),home:const EmailLoginScreen()));
        await tester.pumpAndSettle();
        expect(find.byType(DishaLogo),findsOneWidget);
        expect(tester.takeException(),isNull);
        var tab=-1;
        await tester.pumpWidget(MaterialApp(theme:buildTheme(dark),home:Scaffold(
          body:Overview(data:data,go:(i)=>tab=i,credit:(){},reload:(){}))));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New bill'));
        expect(tab,1);
        expect(tester.takeException(),isNull);
      }
    });
  }
  testWidgets('Cart controls change quantity and total', (tester) async {
    final d=BillDraft();
    final p=Product(id:'1',name:'Pen',gstRate:0,purchasePrice:7,retailPrice:12,stock:8,
      minStock:1,unit:'pcs',visibleOnWeb:true,active:true);
    d.add(p);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SizedBox(width:310,
      child:ListenableBuilder(listenable:d,builder:(_,child)=>CartPanel(draft:d,review:(){},clear:(){}))))));
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pump();
    expect(d.total,24);
    await tester.tap(find.byIcon(Icons.remove_circle_outline));
    await tester.pump();
    expect(d.total,12);
    expect(tester.takeException(),isNull);
  });
}
