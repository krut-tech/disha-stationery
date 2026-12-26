import 'dart:math';
import 'package:disha_app/features/stock/receipt_parser.dart';
import 'package:disha_app/features/stock/receipt_table.dart';
import 'package:flutter_test/flutter_test.dart';

/// An invented invoice in the layout wholesalers print: MRP, HSN, quantity,
/// free quantity, rate, two discounts, GST and taxable amount in columns.
List<OcrWord> invoice({int turns = 0, double tilt = 0, bool heading = true}) {
  const x = {'name': 120.0, 'mrp': 480.0, 'hsn': 565.0, 'qty': 660.0, 'fq': 730.0,
    'rate': 805.0, 'sd': 873.0, 'cd': 925.0, 'gst': 972.0, 'taxable': 1200.0};
  final words = <(String, double, double, double)>[
    ('SAMPLE', 180, 40, 30), ('TRADERS', 340, 40, 30),
    ('Invoice', 850, 100, 14), ('No.', 910, 100, 14), (':', 945, 100, 14), ('T/101', 1000, 100, 14),
    ('Date', 850, 125, 14), ('05/11/2026', 990, 125, 14),
    ('Sr.', 40, 200, 14), ('Product', 120, 200, 14), ('Name', 190, 200, 14),
    if (heading) ...[
      ('MRP', x['mrp']!, 200, 14), ('HSN', x['hsn']!, 200, 14), ('Qty', x['qty']!, 200, 14),
      ('FQ', x['fq']!, 200, 14), ('Rate', x['rate']!, 200, 14), ('SD', x['sd']!, 200, 14),
      ('CD', x['cd']!, 200, 14), ('GST', x['gst']!, 195, 14), ('Taxable', x['taxable']!, 195, 14),
    ],
  ];
  void row(double y, String serial, List<String> name, Map<String, String> cells) {
    words.add((serial, 40, y, 14));
    for (var i = 0; i < name.length; i++) {
      words.add((name[i], 110.0 + i * 70, y, 14));
    }
    cells.forEach((key, value) => words.add((value, x[key]! + 14, y, 14)));
  }
  row(240, '1', ['Test', 'Paper'], {'mrp': '50.00', 'hsn': '48202000', 'qty': '50.00',
    'rate': '40.00', 'sd': '10.00', 'cd': '2.00', 'gst': '18.0', 'taxable': '1764.00'});
  row(262, '2', ['Blue', 'Pen'], {'mrp': '10.00', 'hsn': '960810', 'qty': '100.00',
    'fq': '10.00', 'rate': '6.00', 'cd': '4.00', 'gst': '18.0', 'taxable': '576.00'});
  row(284, '3', ['Free', 'Gel'], {'mrp': '20.00', 'hsn': '960810', 'fq': '4.00', 'rate': '12.00'});
  words.addAll([
    ('Total', 320, 340, 14), ('2340.00', 1214, 340, 14),
    ('GSTIN', 60, 370, 14), ('No.:', 120, 370, 14),
    ('Bank', 60, 395, 14), ('Ac.', 110, 395, 14), ('No.', 150, 395, 14),
    ('123456789012', 300, 395, 14), ('0.22', 1214, 395, 14),
  ]);
  return [
    for (final (text, px, py, h) in words)
      () {
        final w = max(14.0, text.length * h * .55);
        var a = px * cos(tilt) - py * sin(tilt), b = px * sin(tilt) + py * cos(tilt);
        var width = w, height = h;
        // Turn the page anticlockwise, the reverse of what the reader must undo.
        for (var i = 0; i < turns; i++) {
          final next = b;
          b = -a;
          a = next;
          final swap = width;
          width = height;
          height = swap;
        }
        return OcrWord(text, a, b, width, height, tilt - turns * pi / 2);
      }()
  ];
}

void main() {
  for (final turns in [0, 1, 2, 3]) {
    test('Columns are read after $turns quarter turns and a small tilt', () {
      final table = parseTable(invoice(turns: turns, tilt: .03))!;
      expect(table.turns, turns);
      expect(table.supplier, 'SAMPLE TRADERS');
      expect(table.invoice, 'T/101');
      expect(table.date, '2026-11-05');
      expect(table.rows.map((r) => r.name), ['Test Paper', 'Blue Pen', 'Free Gel']);
      expect(table.rows.map((r) => r.units), [50, 110, 4]);
      expect(table.rows.map((r) => r.doubtful), [false, false, false]);
      expect(table.billTaxable, 2340);
      expect(table.totalMatches, isTrue);
    });
  }
  test('Cost follows the discounted amount and free goods', () {
    final receipt = ParsedReceipt.fromTables([parseTable(invoice())!], []);
    expect(receipt.items.map((i) => i.price), ['35.28', '5.24', '12.00']);
    expect(receipt.items.map((i) => i.quantity), ['50', '110', '4']);
    expect(receipt.items.map((i) => i.free), [0, 10, 4]);
    expect(receipt.items.first.retail, '50');
    expect(receipt.items.first.tax, '18');
    expect(receipt.items.first.missing, isEmpty);
    expect(receipt.items.last.missing, ['Category', 'GST %']);
    expect(receipt.skipped, isEmpty);
  });
  test('Without a table heading the old text reading is used', () {
    expect(parseTable(invoice(heading: false)), isNull);
  });
}
