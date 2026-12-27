import '../../core/language.dart';
import 'dart:typed_data';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import 'khata.dart';

class KhataReport {
  KhataReport(this.title, this.details, this.headers, this.rows, this.total);
  final String title, total;
  final List<String> details, headers;
  final List<List<String>> rows;

  static List<String> customer(Customer c) => [
    [c.name, if (c.phone != null) c.phone!].join('  |  '),
    if ((c.address ?? '').isNotEmpty) c.address!,
  ];

  factory KhataReport.statement(Customer c, Khata k, String period) =>
      KhataReport('Account statement', [
        ...customer(c), period,
        'Opening: ${money(k.opening)}    Purchases: ${money(k.purchased)}',
        'New credit: ${money(k.credit)}    Received incl. checkout: ${money(k.received)}',
        if(k.returnCredit>0)'Return credit: ${money(k.returnCredit)}',
        'Current balance: ${money(c.balance)}'
          '${c.dueDate == null || c.balance <= 0 ? "" : "    Due: ${fmtDate(c.dueDate!)}"}',
      ], ['Date / time', 'Transaction', 'Bill', 'Credit / paid', 'Balance'], [
        for (final (r, balance) in k.entries)
          [fmtDateTime(r.createdAt),
           r.kind == 'bill' ? 'Bill ${r.billNo ?? ""}' : '${r.label} ${r.mode?.toUpperCase() ?? ""} ${r.billNo ?? ""}',
           r.kind == 'bill' ? money(r.amount) : '-',
           r.kind == 'payment' ? money(r.amount) : '-', money(balance)],
      ], 'Closing balance   ${money(k.closing)}');

  factory KhataReport.receipt(Customer c, LedgerRow r, double after) =>
      KhataReport(r.label=='Payment'?'Payment receipt':r.label, [
        ...customer(c), 'Receipt ID: ${r.id}',
        if (r.billNo != null) 'Bill: ${r.billNo}',
        'Previous balance: ${money(r2(after + r.amount))}',
      ], ['Date / time', 'Mode', 'Received'], [
        [fmtDateTime(r.createdAt), r.mode?.toUpperCase() ?? '-', money(r.amount)],
      ], 'Balance after payment   ${money(after)}');

  factory KhataReport.outstanding(List<Customer> all) {
    final due = all.where((c) => c.balance > 0).toList()
      ..sort((a,b) => b.balance.compareTo(a.balance));
    final today = DateUtils.dateOnly(DateTime.now());
    final total = due.fold<int>(0, (sum,c) => sum + (c.balance * 100).round());
    return KhataReport('Outstanding balances', ['All customers with dues (${due.length})'],
      ['Customer', 'Phone', 'Due date', 'Balance'], [
        for (final c in due)
          [c.name, c.phone ?? '-', c.dueDate == null ? '-' :
            '${fmtDate(c.dueDate!)}${c.dueDate!.isBefore(today) ? " overdue" : ""}', money(c.balance)],
      ], 'Total outstanding   ${money(total / 100)}');
  }
}

Future<Uint8List> khataPdf(KhataReport report, ShopInfo shop, {bool loadFonts = true}) async {
  final logo = pw.MemoryImage((await rootBundle.load('assets/disha.png')).buffer.asUint8List());
  pw.ThemeData? theme;
  if (loadFonts) {
    try {
      final fonts = await Future.wait([PdfGoogleFonts.notoSansRegular(), PdfGoogleFonts.notoSansBold(),
        PdfGoogleFonts.notoSansDevanagariRegular(), PdfGoogleFonts.notoSansGujaratiRegular()])
          .timeout(const Duration(seconds: 8));
      theme = pw.ThemeData.withFont(base: fonts[0], bold: fonts[1], fontFallback: [fonts[2], fonts[3]]);
    } catch (_) {
      // Printable currency fallback when fonts are unavailable offline.
    }
  }
  String label(String s) => theme == null ? s.replaceAll('₹', 'Rs. ') : s;
  final doc = pw.Document(theme: theme ?? pw.ThemeData());
  final blue = PdfColor.fromInt(0xff0b4aa8);
  final stamp = fmtDateTime(DateTime.now());
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(32),
    maxPages: report.rows.length + 10,
    header: (_) => pw.Padding(padding: const pw.EdgeInsets.only(bottom: 14), child: pw.Row(children: [
      pw.Image(logo, width: 36, height: 36), pw.SizedBox(width: 10),
      pw.Expanded(child: pw.Text(shop.name, style: pw.TextStyle(fontSize: 16, color: blue, fontWeight: pw.FontWeight.bold))),
      pw.Text(report.title, style: pw.TextStyle(color: blue, fontSize: 12)),
    ])),
    footer: (ctx) => pw.Padding(padding: const pw.EdgeInsets.only(top: 10),
      child: pw.Text('$stamp     |     ${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 9))),
    build: (_) => [
      for (final line in [shop.address, shop.phone, ...report.details])
        if (line.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4),
          child: pw.Text(label(line), style: const pw.TextStyle(fontSize: 10))),
      pw.SizedBox(height: 10),
      if (report.rows.isEmpty) pw.Text('No transactions in this selection.')
      else pw.TableHelper.fromTextArray(
        headers: report.headers, data: [for (final row in report.rows) row.map(label).toList()],
        headerDecoration: pw.BoxDecoration(color: blue),
        headerStyle: pw.TextStyle(color: PdfColors.white, fontSize: 9, fontWeight: pw.FontWeight.bold),
        cellStyle: const pw.TextStyle(fontSize: 9), border: null,
        oddRowDecoration: pw.BoxDecoration(color: PdfColor.fromInt(0xffeef4fc)),
        cellAlignments: {report.headers.length - 1: pw.Alignment.centerRight},
      ),
      pw.SizedBox(height: 14),
      pw.Align(alignment: pw.Alignment.centerRight, child: pw.Text(label(report.total),
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14, color: blue))),
    ],
  ));
  return doc.save();
}

Future<void> exportKhata(BuildContext context, KhataReport report) async {
  final action = await showModalBottomSheet<String>(context: context,
    builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(title: Text(report.title), subtitle: Text(report.total)),
      for (final (key, title, icon) in [
        ('share', 'WhatsApp / Share PDF', Icons.share_outlined),
        ('save', 'Save PDF', Icons.download_outlined),
        ('print', tr('Print'), Icons.print_outlined),
      ]) ListTile(leading: Icon(icon), title: Text(title), onTap: () => Navigator.pop(ctx, key)),
    ])));
  if (action == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final progress = messenger.showSnackBar(SnackBar(content: Text(tr('Creating PDF…'))));
  try {
    final bytes = await khataPdf(report, await BillRepo.shop());
    if (!context.mounted) return;
    final name = 'Disha-${report.title.replaceAll(" ", "-")}-${DateTime.now().millisecondsSinceEpoch}';
    progress.close();
    if (action == 'share') {
      await Printing.sharePdf(bytes: bytes, filename: '$name.pdf');
    } else if (action == 'print') {
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
    } else {
      final path = await FileSaver.instance.saveAs(name: name, fileExtension: 'pdf', mimeType: MimeType.pdf, bytes: bytes);
      if (context.mounted && path != null && path.isNotEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('PDF saved')));
      }
    }
  } catch (_) {
    if (context.mounted) {
      progress.close();
      messenger.showSnackBar(SnackBar(content: Text(tr('PDF export failed. Try again.'))));
    }
  }
}
