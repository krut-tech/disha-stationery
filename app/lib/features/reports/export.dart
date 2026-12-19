import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/widgets.dart' as pw;

List<List<Object>> reportRows(Map data) {
  final b = data['bills'] as Map;
  final items = data['items'] as Map;
  final profit = ((items['taxable_with_cost'] ?? 0) as num) - ((items['cost'] ?? 0) as num);
  return [
    ['Disha Stationery',data['period'],'INR'],
    for (final key in ['count','sale','paid','gst_sale','non_gst_sale','cash','online'])
      [key,b[key] ?? 0],
    ['Expenses',data['expenses'] ?? 0],
    ['Gross profit (known costs)',profit],
    ['GST %','Taxable','CGST','SGST','Total tax'],
    for (final g in data['gst'])
      [g['rate'],g['taxable'],g['tax']/2,g['tax']/2,g['tax']],
    ['HSN','Rate %','Quantity','Taxable','Tax'],
    for (final h in data['hsn'])
      [h['hsn'],h['rate'],h['qty'],h['taxable'],h['tax']],
    ['Top items','Quantity','Amount'],
    for (final p in data['top']) [p['name'],p['qty'],p['amount']],
  ];
}

Future<Uint8List> encodeReport(Map data) async {
  final rows = reportRows(data);
  if (data['format']=='xlsx') {
    final book = xl.Excel.createExcel();
    final sheet = book['Sheet1'];
    for (var i=0;i<5;i++) {
      sheet.setColumnWidth(i,i==0?34:20);
    }
    for (final row in rows) {
      sheet.appendRow(<xl.CellValue>[
        for (final v in row)
          if (v is num) xl.DoubleCellValue(double.parse(v.toStringAsFixed(2)))
          else xl.TextCellValue(v.toString()),
      ]);
    }
    return Uint8List.fromList(book.encode()!);
  }
  final doc = pw.Document();
  doc.addPage(pw.MultiPage(maxPages: 200,build: (_) => [
    pw.TableHelper.fromTextArray(
      data: [
        for (final row in rows) [
          for (final v in row) v is double ? v.toStringAsFixed(2) : v.toString(),
          for (var i=row.length;i<5;i++) '',
        ],
      ],
    ),
  ]));
  return doc.save();
}

Future<bool> exportReport(Map data,String period,String format) async {
  final bytes = await compute(encodeReport, {...data,'period':period,'format':format});
  final path = await FilePicker.saveFile(
    dialogTitle: 'Save report',
    fileName: 'Disha-${DateTime.now().millisecondsSinceEpoch}.$format',
    type: FileType.custom,
    allowedExtensions: [format],
    bytes: bytes,
  );
  if (path == null) return false;
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await File(path).writeAsBytes(bytes, flush: true);
  }
  return true;
}
