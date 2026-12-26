import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Refreshing a preview uses the latest outstanding amount before showing UPI', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var received = 0.0;
    var reads = 0;
    await tester.pumpWidget(MaterialApp(home: BillPreviewScreen(
      billId: '6',
      loadBill: (id) async {
        reads++;
        final bill = BillRow(id: id, billNo: 'INV-00006', isGst: true,
          total: 100, paid: 0, received: received, createdAt: DateTime(2026));
        return (BillFull(bill: bill, items: [
          BillItemRow(name: 'Pen', unit: 'pcs', qty: 10, rate: 10, gstRate: 0),
        ]), ShopInfo(upiId: 'example@bank'));
      },
    )));
    await tester.pumpAndSettle();
    final button = find.textContaining('UPI QR ·');
    await tester.scrollUntilVisible(button, 160, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    received = 35;
    await tester.tap(button);
    // The busy indicator runs until the QR dialog closes.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(reads, 2);
    expect(find.widgetWithText(AlertDialog, 'UPI · ₹65'), findsOneWidget);
    expect(find.textContaining('setState()'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    received = 100;
    await tester.scrollUntilVisible(button, 160, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(reads, 3);
    expect(button, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
