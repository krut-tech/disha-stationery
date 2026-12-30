import '../../data/bill_models.dart';

/// Same name and phone = same person. Typed walk-in names have no phone.
String billKey(BillRow b) => '${(b.customerName ?? '').trim().toLowerCase()}|${(b.customerPhone ?? '').trim()}';

class BillGroup {
  BillGroup(this.key, this.bills);
  final String key;
  /// Newest first, as they were given.
  final List<BillRow> bills;
  String get name => (bills.first.customerName ?? '').trim();
  String get phone => (bills.first.customerPhone ?? '').trim();
  Iterable<BillRow> get _valid => bills.where((b) => b.cancelReason == null);
  double get total => r2(_valid.fold(0.0, (s, b) => s + b.total));
  double get received => r2(_valid.fold(0.0, (s, b) => s + b.collected));
  double get due => r2(_valid.fold(0.0, (s, b) => s + (b.due > 0 ? b.due : 0)));
}

/// Groups keep the order of their latest bill.
List<BillGroup> groupBills(List<BillRow> bills) {
  final map = <String, List<BillRow>>{};
  for (final b in bills) {
    (map[billKey(b)] ??= []).add(b);
  }
  return [for (final e in map.entries) BillGroup(e.key, e.value)];
}

/// Filter is one of: all, due, gst, nongst, today, month. Dates are Indian time.
bool billMatches(BillRow b, String filter, String search, DateTime now) {
  final q = search.trim().toLowerCase();
  if (q.isNotEmpty && ![b.billNo, b.customerName ?? '', b.customerPhone ?? ''].any((t) => t.toLowerCase().contains(q))) {
    return false;
  }
  DateTime india(DateTime d) => d.toUtc().add(const Duration(hours: 5, minutes: 30));
  final d = india(b.createdAt), n = india(now);
  return switch (filter) {
    'due' => b.cancelReason == null && b.due > 0,
    'gst' => b.isGst,
    'nongst' => !b.isGst,
    'today' => d.year == n.year && d.month == n.month && d.day == n.day,
    'month' => d.year == n.year && d.month == n.month,
    _ => true,
  };
}
