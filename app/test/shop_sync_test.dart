import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/data/shop_sync.dart';

class Probe extends StatefulWidget {
  const Probe(this.refresh);
  final VoidCallback refresh;
  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState extends State<Probe> with ShopWatch<Probe> {
  @override
  void refreshShop() => widget.refresh();
  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  test('Payments update shared bill status without rewriting checkout', () {
    BillRow bill(double received) => BillRow.fromMap({
      'id':'x','bill_no':'INV-00003','is_gst':true,'paid':0,'total':90,
      'received':received,'created_at':'2026-12-19T12:03:00Z',
    });
    expect(bill(0).status, 'Unpaid');
    expect(bill(20).status, 'Partially paid');
    expect(bill(20).due, 70);
    final full = bill(90);
    expect(full.paid, 0);
    expect(full.status, 'Paid');
    expect(full.due, 0);
    final text = billText(BillFull(bill: full,items: []), ShopInfo());
    expect(text, contains('Received: ₹90'));
    expect(text, contains('Baaki (udhar): ₹0'));
  });
  testWidgets('Coalesce writes and defer hidden tab refresh', (tester) async {
    var count = 0;
    Widget app(bool active) => MaterialApp(home: TickerMode(enabled: active, child: Probe(() { count++; })));
    await tester.pumpWidget(app(false));
    ShopSync.changed();
    ShopSync.changed();
    await tester.pump(const Duration(seconds: 1));
    expect(count, 0);
    await tester.pumpWidget(app(true));
    await tester.pump(Duration.zero);
    expect(count, 1);
    await tester.pumpWidget(const SizedBox());
    ShopSync.changed();
    await tester.pump(const Duration(seconds: 1));
    expect(count, 1);
  });
}
