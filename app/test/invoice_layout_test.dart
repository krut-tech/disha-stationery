import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final count in [5, 80]) {
    for (final gst in [true, false]) {
      test('A4 pagination with $count lines, GST=$gst', () async {
        final bill = BillFull(
          bill: BillRow(id: '1', billNo: 'A-1', isGst: gst, total: 59.0 * count,
              paid: gst ? 30 : 59.0 * count, createdAt: DateTime(2026)),
          items: List.generate(count, (i) => BillItemRow(
              name: 'Pencil $i', unit: 'pcs', qty: 1, rate: 59, gstRate: gst ? 18 : 0)),
        );
        final bytes = await buildBillPdf(bill, ShopInfo(), BillPaper.a4, 'retail');
        final pages = RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)).length;
        expect(pages, count == 5 ? equals(1) : greaterThan(1));
      });
    }
  }
}
