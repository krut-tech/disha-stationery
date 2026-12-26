import 'dart:io';

import 'package:disha_app/core/language.dart';
import 'package:disha_app/core/theme.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/data/models.dart';
import 'package:disha_app/features/billing/upi.dart';
import 'package:disha_app/features/stock/receipt_scan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  if (!Platform.isWindows) return;
  tearDown(() => language.value = 'en');

  for (final locale in languages.keys) {
    testWidgets('Windows manual purchase review and cancellation in $locale', (tester) async {
      language.value = locale;
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final pen = Product.fromMap({'name':'Cello Pen','id':'abc','stock':5,
        'purchase_price':4,'box_size':10,'barcode':'1234567890123'});
      await tester.pumpWidget(MaterialApp(theme:buildTheme(locale=='gu'),
        home:ReceiptScan([pen],const [])));
      expect(find.text(tr('Camera')), findsNothing);
      expect(find.text(tr('Gallery')), findsNothing);
      await tester.enterText(find.byType(TextField),
        'ABC Traders\nInvoice No. S-3\n19/12/2026\nCello Pen 2 Box 50 100');
      await tester.ensureVisible(find.text(tr('Review items')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Review items')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Review stock changes')));
      await tester.pumpAndSettle();
      expect(find.text(tr('Confirm and update stock')), findsOneWidget);
      await tester.tap(find.text(tr('Back')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(pen.stock,5);
    });
  }

  testWidgets('Windows Escape dismisses UPI without recording a payment', (tester) async {
    bool? paid;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(
      builder:(context)=>TextButton(onPressed:()async{
        paid=await showUpi(context,125.25,confirm:true,shop:ShopInfo(upiId:'demo@bank'));
      },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('125.25'),findsOneWidget);
    expect(find.text(tr('Payment received')),findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(paid,isNot(true));
  });
}
