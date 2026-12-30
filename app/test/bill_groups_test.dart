import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/data/bill_models.dart';
import 'package:disha_app/features/billing/bill_groups.dart';

BillRow bill(String no, String? name, double total, double paid, {bool gst = false, String? cancelled}) => BillRow(
  id: no, billNo: no, isGst: gst, total: total, paid: paid, createdAt: DateTime.utc(2030, 1, 2, 6),
  customerName: name, cancelReason: cancelled);

void main() {
  test('Bills of one name are grouped with totals; cancelled bills add nothing', () {
    final groups = groupBills([
      bill('CS-3', 'Sample', 100, 40), bill('CS-2', null, 10, 10),
      bill('CS-1', 'sample ', 50, 50), bill('CS-0', 'Sample', 70, 0, cancelled: 'test'),
    ]);
    expect(groups.length, 2);
    expect(groups.first.bills.length, 3);
    expect(groups.first.total, 150);
    expect(groups.first.received, 90);
    expect(groups.first.due, 60);
    expect(groups.last.name, '');
  });
  test('Filters and search narrow the list', () {
    final b = bill('INV-7', 'Sample', 100, 40, gst: true);
    final now = DateTime.utc(2030, 1, 2, 10);
    expect(billMatches(b, 'due', 'sam', now), true);
    expect(billMatches(b, 'gst', 'inv-7', now), true);
    expect(billMatches(b, 'nongst', '', now), false);
    expect(billMatches(b, 'today', '', now), true);
    expect(billMatches(b, 'today', '', DateTime.utc(2030, 1, 4)), false);
    expect(billMatches(b, 'all', 'nobody', now), false);
  });
}
