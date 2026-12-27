import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart' show PdfGoogleFonts;

List<List<Object>> reportRows(Map data) {
  final b = data['bills'] as Map;
  final items = data['items'] as Map;
  final profit = ((items['taxable_with_cost'] ?? 0) as num) - ((items['cost'] ?? 0) as num);
  return [
    ['Disha Stationery',data['period'],'INR'],
    for (final e in const {'count':'Bills','sale':'Total sales','paid':'Received','gst_sale':'GST sales',
        'non_gst_sale':'Non-GST sales','cash':'Cash','online':'UPI / online','refunds':'Refunds'}.entries)
      [e.value,b[e.key] ?? 0],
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

Future<Uint8List> encodeReport(Map data,[pw.ThemeData? theme]) async {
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
  final doc = pw.Document(theme: theme);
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
  final input = {...data,'period':period,'format':format};
  // The PDF needs fonts fetched here; the spreadsheet can be built in the background.
  final bytes = format == 'pdf' ? await encodeReport(input, await pdfTheme()) : await compute(encodeReport, input);
  final saved = await FileSaver.instance.saveAs(
    name: 'Disha-${DateTime.now().millisecondsSinceEpoch}',
    fileExtension: format,
    mimeType: format == 'pdf' ? MimeType.pdf : MimeType.microsoftExcel,
    bytes: bytes,
  );
  return saved != null && saved.isNotEmpty;
}

/// Fonts with rupee, Hindi and Gujarati characters. Null when they cannot be loaded.
Future<pw.ThemeData?> pdfTheme() async {
  try {
    final fonts = await Future.wait([
      PdfGoogleFonts.notoSansRegular(), PdfGoogleFonts.notoSansBold(),
      PdfGoogleFonts.notoSansDevanagariRegular(), PdfGoogleFonts.notoSansGujaratiRegular(),
    ]).timeout(const Duration(seconds: 8));
    return pw.ThemeData.withFont(base: fonts[0], bold: fonts[1], fontFallback: [fonts[2], fonts[3]]);
  } catch (_) {
    return null;
  }
}
