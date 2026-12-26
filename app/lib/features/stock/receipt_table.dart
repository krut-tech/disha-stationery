import 'dart:math';

/// Reads a supplier invoice as a table, using where each OCR word sits.
/// Plain Dart on purpose: it is tested without a device.

/// One OCR word. [angle] is the direction of its baseline in radians.
class OcrWord {
  OcrWord(this.text, this.x, this.y, this.w, this.h, [this.angle = 0]);
  final String text;
  final double x, y, w, h, angle;
  double get left => x - w / 2;
}

class TableRowData {
  TableRowData(this.name);
  String name;
  String hsn = '';
  double qty = 0, free = 0;
  double? mrp, rate, tax, amount;
  double sd = 0, cd = 0;

  int get units {
    final total = qty + free;
    return (total - total.round()).abs() < .001 ? total.round() : 0;
  }

  /// Cost of one unit before GST, free goods included.
  double? get cost {
    if (units <= 0) return null;
    if (qty <= 0) return rate;
    final paid = amount ?? expected;
    return paid == null ? null : paid / units;
  }

  double? get expected =>
      rate == null || qty <= 0 ? null : rate! * qty * (1 - sd / 100) * (1 - cd / 100);

  /// True when the printed amount does not follow from qty, rate and discounts.
  bool get doubtful {
    final want = expected;
    if (qty <= 0) return false;
    if (want == null || amount == null) return true;
    // With no discount read, only an amount far from qty x rate is suspicious.
    if (sd == 0 && cd == 0) return amount! > want + 1 || amount! < want * .7;
    return (want - amount!).abs() > max(1, amount! * .01);
  }
}

class ParsedTable {
  ParsedTable(this.turns);
  /// Clockwise quarter turns that bring the page upright.
  final int turns;
  String supplier = '', invoice = '', date = '';
  final rows = <TableRowData>[];
  double? billTaxable;

  double get taxable => rows.fold(0, (sum, row) => sum + (row.amount ?? 0));
  bool get totalMatches =>
      billTaxable != null && (billTaxable! - taxable).abs() <= 1;
  int get score =>
      rows.where((r) => r.units > 0 && !r.doubtful).length * 4 +
      rows.length +
      (totalMatches ? 8 : 0) +
      (invoice.isEmpty ? 0 : 1);
}

const _headers = <String, String>{
  'name': r'^(product|item|description|particulars|goods)',
  'mrp': r'^m\.?r\.?p\.?$',
  'hsn': r'^hsn',
  'qty': r'^(qty|qnty|quantity)\.?$',
  'fq': r'^(fq|f\.?qty|free)\.?$',
  'rate': r'^(rate|price)$',
  'sd': r'^s\.?d\.?%?$',
  'cd': r'^(c\.?d\.?|disc(ount)?\.?)%?$',
  'gst': r'^gst%?$',
  'central': r'^(central|cgst)$',
  'state': r'^(state(/ut)?|sgst)$',
  'taxable': r'^taxable',
};

bool _is(String text, String pattern) =>
    RegExp(pattern, caseSensitive: false).hasMatch(text.trim());

double? _number(String text) {
  final clean = text.replaceAll(',', '').replaceAll(RegExp(r'^[^0-9]+|[^0-9]+$'), '');
  return RegExp(r'^\d+(\.\d+)?$').hasMatch(clean) ? double.parse(clean) : null;
}

double _percent(double? value) => value == null || value >= 100 ? 0 : value;

double _median(List<double> values) {
  if (values.isEmpty) return 0;
  values.sort();
  return values[values.length ~/ 2];
}

/// Returns null when the words do not contain a table we understand.
ParsedTable? parseTable(List<OcrWord> words) {
  ParsedTable? best;
  for (var turns = 0; turns < 4; turns++) {
    final found = _read(_upright(words, turns), turns);
    if (found != null && (best == null || found.score > best.score)) best = found;
  }
  return best;
}

List<OcrWord> _upright(List<OcrWord> words, int turns) {
  // Small tilt left after quarter turns, from the longer words.
  const quarter = pi / 2;
  final tilt = _median([
    for (final word in words)
      if (word.text.length >= 3) word.angle - (word.angle / quarter).round() * quarter
  ]);
  final c = cos(-tilt), s = sin(-tilt);
  return [
    for (final word in words)
      () {
        var x = word.x, y = word.y, w = word.w, h = word.h;
        for (var i = 0; i < turns; i++) {
          final nx = -y;
          y = x;
          x = nx;
          final nw = h;
          h = w;
          w = nw;
        }
        return OcrWord(word.text, x * c - y * s, x * s + y * c, w, h);
      }()
  ];
}

ParsedTable? _read(List<OcrWord> words, int turns) {
  for (final qty in words.where((w) => _is(w.text, _headers['qty']!))) {
    // A sideways box is taller than wide, so this turn cannot be the right one.
    if (qty.h > qty.w * 1.3) continue;
    final band = words.where((w) => (w.y - qty.y).abs() < qty.h * 3).toList();
    final columns = <String, OcrWord>{};
    for (final entry in _headers.entries) {
      for (final word in band) {
        if (_is(word.text, entry.value)) {
          columns.putIfAbsent(entry.key, () => word);
        }
      }
    }
    final name = columns['name'], rate = columns['rate'];
    if (name == null || rate == null || name.x >= qty.x || rate.x <= qty.x) continue;
    if (!columns.containsKey('taxable')) {
      final amounts = band.where((w) => _is(w.text, r'^amount$') && w.x > rate.x).toList()
        ..sort((a, b) => b.x.compareTo(a.x));
      if (amounts.isNotEmpty) columns['taxable'] = amounts.first;
    }
    final table = _body(words, turns, band, columns);
    if (table != null) return table;
  }
  return null;
}

ParsedTable? _body(List<OcrWord> words, int turns, List<OcrWord> band,
    Map<String, OcrWord> columns) {
  final line = columns['qty']!.h;
  var top = columns.values.map((w) => w.y).reduce(max);
  for (final word in band) {
    if (_is(word.text, r'^(code|amount|central|state(/ut)?|%)$')) top = max(top, word.y);
  }
  top += line * .7;
  var bottom = double.infinity;
  for (final word in words) {
    if (word.y > top &&
        _is(word.text, r'^(total|sub-?total|gstin|bank|terms|note|rtgs|grand)\b')) {
      bottom = min(bottom, word.y - line * .6);
    }
  }
  final body = words.where((w) => w.y > top && w.y < bottom).toList();

  final numeric = columns.entries.where((e) => e.key != 'name' && e.value.x > columns['name']!.x).toList()
    ..sort((a, b) => a.value.x.compareTo(b.value.x));
  final first = numeric.first.value;
  final edge = first.x - first.w * 1.5;

  // Item names give one anchor per printed row.
  final names = body.where((w) => w.x < edge).toList()..sort((a, b) => a.y.compareTo(b.y));
  final groups = <List<OcrWord>>[];
  for (final word in names) {
    if (groups.isEmpty || (word.y - groups.last.last.y).abs() > line * .65) groups.add([]);
    groups.last.add(word);
  }
  groups.removeWhere((g) => !g.any((w) => _is(w.text, r'[a-z\u0900-\u097f\u0a80-\u0aff]')));
  if (groups.isEmpty) return null;
  for (final group in groups) {
    group.sort((a, b) => a.x.compareTo(b.x));
  }
  final anchors = [for (final group in groups) group.last.y];
  final pitch = anchors.length < 2
      ? line * 2
      : _median([for (var i = 1; i < anchors.length; i++) anchors[i] - anchors[i - 1]]);

  // Walk the columns left to right, following each row as the paper bends.
  final cells = List.generate(groups.length, (_) => <String, OcrWord>{});
  final drift = List<double>.filled(groups.length, 0);
  final values = <String, List<OcrWord>>{};
  for (final word in body.where((w) => w.x >= edge)) {
    if (_number(word.text) == null) continue;
    var key = numeric.first.key;
    for (final column in numeric) {
      if ((column.value.x - word.x).abs() < (columns[key]!.x - word.x).abs()) key = column.key;
    }
    // Far from every heading: a column whose heading was not read. Leave it out
    // rather than count it as its neighbour.
    final heading = columns[key]!;
    if ((heading.x - word.x).abs() > max(line * 2.6, heading.w)) continue;
    values.putIfAbsent(key, () => []).add(word);
  }
  for (final column in numeric) {
    final list = values[column.key] ?? <OcrWord>[];
    list.sort((a, b) => a.y.compareTo(b.y));
    for (final word in list) {
      var row = 0;
      double gap(int i) => (word.y - anchors[i] - drift[i]).abs();
      for (var i = 1; i < anchors.length; i++) {
        if (gap(i) < gap(row)) row = i;
      }
      if (gap(row) > pitch * .6 || cells[row].containsKey(column.key)) continue;
      cells[row][column.key] = word;
      drift[row] = word.y - anchors[row];
    }
  }

  final table = ParsedTable(turns);
  for (var i = 0; i < groups.length; i++) {
    final text = groups[i].map((w) => w.text).join(' ')
        .replaceFirst(RegExp(r'^\d{1,3}(?:[.)]\s*|\s+)'), '').trim();
    final cell = cells[i];
    if (cell.isEmpty) {
      // A long name wrapped onto a second line.
      if (table.rows.isNotEmpty) table.rows.last.name = '${table.rows.last.name} $text';
      continue;
    }
    double? read(String key) => cell[key] == null ? null : _number(cell[key]!.text);
    final row = TableRowData(text)
      ..hsn = cell['hsn']?.text.replaceAll(RegExp(r'\D'), '') ?? ''
      ..qty = read('qty') ?? 0
      ..free = read('fq') ?? 0
      ..mrp = read('mrp')
      ..rate = read('rate')
      ..sd = _percent(read('sd'))
      ..cd = _percent(read('cd'))
      ..tax = read('gst')
      ..amount = read('taxable');
    table.rows.add(row);
  }
  if (table.rows.isEmpty) return null;
  _footer(table, words, columns, bottom, line);
  _heading(table, words.where((w) => w.y < columns['qty']!.y - line * 1.5).toList());
  return table;
}

void _footer(ParsedTable table, List<OcrWord> words, Map<String, OcrWord> columns,
    double bottom, double line) {
  final amount = columns['taxable'];
  if (amount == null) return;
  for (final total in words.where((w) => w.y >= bottom && _is(w.text, r'^total$'))) {
    final near = words.where((w) =>
        (w.y - total.y).abs() < line * 1.5 &&
        (w.x - amount.x).abs() < amount.w * 1.5 &&
        _number(w.text) != null).toList()
      ..sort((a, b) => (a.x - amount.x).abs().compareTo((b.x - amount.x).abs()));
    if (near.isNotEmpty) {
      table.billTaxable = _number(near.first.text);
      return;
    }
  }
}

void _heading(ParsedTable table, List<OcrWord> words) {
  words.sort((a, b) => a.y.compareTo(b.y));
  final lines = <List<OcrWord>>[];
  for (final word in words) {
    if (lines.isEmpty || (word.y - lines.last.last.y).abs() > word.h * .6) lines.add([]);
    lines.last.add(word);
  }
  var tallest = 0.0;
  for (final group in lines) {
    group.sort((a, b) => a.x.compareTo(b.x));
    final text = group.map((w) => w.text).join(' ');
    final invoice = RegExp(r'(?:invoice|bill)\s*(?:no\.?|number|#)\s*[:#-]?\s*([a-z0-9/_-]*\d[a-z0-9/_-]*)',
        caseSensitive: false).firstMatch(text);
    if (invoice != null) table.invoice = invoice[1]!;
    final day = RegExp(r'\b(\d{1,2})[./-](\d{1,2})[./-](\d{4})\b').firstMatch(text);
    if (day != null && table.date.isEmpty) {
      table.date = '${day[3]}-${day[2]!.padLeft(2, '0')}-${day[1]!.padLeft(2, '0')}';
    }
    // The supplier is printed in the biggest letters.
    final title = group.where((w) =>
        !_is(w.text, r'^(original|duplicate|tax|invoice|debit|credit|memo|cash)$')).toList();
    final name = title.map((w) => w.text).join(' ');
    final height = _median([for (final w in title) w.h]);
    if (height > tallest && RegExp(r'[a-zA-Z\u0900-\u097f\u0a80-\u0aff]{4}').hasMatch(name)) {
      tallest = height;
      table.supplier = name;
    }
  }
}
