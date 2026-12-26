import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../data/bill_models.dart';
import 'bill_calc.dart';

enum BillPaper { a4, thermal }


final _red = PdfColor.fromInt(0xFFD3142A);
final _ink = PdfColor.fromInt(0xFF1B2430);
final _line = PdfColor.fromInt(0xFFCFD8E6);
final _grid = pw.TableBorder.all(color: PdfColor.fromInt(0xFFDEE5EF), width: 0.35);
final _soft = PdfColor.fromInt(0xFFE6ECF5);
final _head = PdfColor.fromInt(0xFFEAF1FC);
final _grey = PdfColor.fromInt(0xFF777788);

/// Builds the bill PDF in the approved Disha design. A4 = full page, thermal = 80 mm roll.
/// Uses a Google font for the rupee sign (needs internet once); falls back to "Rs." if it cannot load.
Future<Uint8List> buildBillPdf(BillFull b, ShopInfo s, BillPaper paper, String priceType,{String? liveUrl}) async {
  final _blue=PdfColor.fromInt(s.accent);
  final mark = pw.MemoryImage(s.logo.isNotEmpty?base64Decode(s.logo):(await rootBundle.load('assets/disha.png')).buffer.asUint8List());
  pw.Font? fReg;
  pw.Font? fBold;
  var symbol = true;
  try {
    fReg = await PdfGoogleFonts.notoSansRegular();
    fBold = await PdfGoogleFonts.notoSansBold();
  } catch (_) {
    symbol = false;
  }
  final rs = symbol ? '₹' : 'Rs.';
  final fallback=<pw.Font>[];
  final content=[s.name,s.address,s.footer,b.custName,for(final i in b.items)i.name].join(' ');
  try{
    if(RegExp(r'[ऀ-ॿ]').hasMatch(content))fallback.add(await PdfGoogleFonts.notoSansDevanagariRegular());
    if(RegExp(r'[઀-૿]').hasMatch(content))fallback.add(await PdfGoogleFonts.notoSansGujaratiRegular());
  }catch(_){ /* Cached fonts can be unavailable on a first offline print. */ }
  final doc = pw.Document(
    theme: (fReg != null && fBold != null) ? pw.ThemeData.withFont(base: fReg, bold: fBold,fontFallback:fallback) : pw.ThemeData(),
  );

  final gst = b.bill.isGst;
  final c = BillCalc.of(b);
  final wholesale = priceType == 'wholesale';
  final due = b.bill.due;

  pw.Widget t(String text, {double size = 9.5, bool bold = false, PdfColor? color, pw.TextAlign? align, double? ls}) => pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color ?? _ink, letterSpacing: ls),
      );

  final upi=s.invoiceLink(b.bill);
  final link=upi==null?null:liveUrl??upi;
  pw.Widget payCode()=>pw.Center(child:pw.Column(mainAxisSize:pw.MainAxisSize.min,children:[
    pw.Padding(padding:const pw.EdgeInsets.all(11),child:pw.BarcodeWidget(
      barcode:pw.Barcode.qrCode(),data:link!,width:96,height:96,drawText:false)),
    if(liveUrl==null)...[t('Pay by UPI  $rs ${fmt2(due)}',bold:true),t(s.upiId,size:8)]
    else ...[
      pw.UrlLink(destination:liveUrl,child:t('Tap for current UPI QR',bold:true,color:_blue,size:9)),
      t('Or scan with camera - valid 7 days',size:7),
    ],
  ]));
  if (paper == BillPaper.thermal) {
    pw.Widget kv(String k, String v, {bool bold = false, double size = 8.5}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
          child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [t(k, bold: bold, size: size), t(v, bold: bold, size: size)]),
        );
    pw.Widget rule() => pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 3), child: pw.Divider(thickness: 0.5, height: 1));
    final w = <pw.Widget>[
      pw.Center(child:pw.Image(mark,width:28,height:28)),
      pw.Center(child: t(s.name.toUpperCase(), bold: true, size: 12, color: _blue)),
      if (s.address.isNotEmpty) pw.Center(child: t(s.address, size: 8, align: pw.TextAlign.center)),
      if (s.phone.isNotEmpty) pw.Center(child: t('Ph: ${s.phone}', size: 8)),
      if (gst && s.gstin.isNotEmpty) pw.Center(child: t('GSTIN: ${s.gstin}', size: 8, bold: true)),
      pw.SizedBox(height: 4),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        alignment: pw.Alignment.center,
        color: _blue,
        child: t(billTitle(gst), size: 8.5, bold: true, color: PdfColors.white, ls: 1),
      ),
      pw.SizedBox(height: 4),
      kv('Bill No.', b.bill.billNo, bold: true),
      kv('Date', fmtDateTime(b.bill.createdAt)),
      kv('Customer', b.custName ?? 'Walk-in'),
      if ((b.custPhone ?? '').isNotEmpty) kv('Phone', b.custPhone!),
      if (gst && (b.custGstin ?? '').isNotEmpty) kv('GSTIN', b.custGstin!),
      kv('Type', wholesale ? 'Wholesale' : 'Retail'),
      rule(),
    ];
    for (var i = 0; i < c.lines.length; i++) {
      final l = c.lines[i];
      w.add(t('${i + 1}. ${l.name}', bold: true, size: 8.5));
      w.add(kv('   ${l.qty} x ${fmt2(l.rate)}${gst && l.gstRate > 0 ? '  (GST ${rateText(l.gstRate)}%)' : ''}', fmt2(l.amount)));
    }
    w.add(rule());
    w.add(kv('Sub Total', fmt2(c.subTotal)));
    if (gst) {
      for (final e in c.tax.entries) {
        w.add(kv('CGST ${rateText(e.key / 2)}%', fmt2(e.value.tax / 2)));
        w.add(kv('SGST ${rateText(e.key / 2)}%', fmt2(e.value.tax / 2)));
      }
    }
    w.add(kv('Round off', signed2(c.roundOff)));
    w.add(pw.Container(
      margin: const pw.EdgeInsets.symmetric(vertical: 3),
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      color: _blue,
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        t('GRAND TOTAL', bold: true, size: 10, color: PdfColors.white),
        t('$rs ${fmt2(c.grand)}', bold: true, size: 10, color: PdfColors.white),
      ]),
    ));
    if (b.bill.discount>0) w.add(kv('Discount included',fmt2(b.bill.discount)));
    if (b.bill.upiPart>0) w.add(t(b.bill.splitLabel.replaceAll('₹',rs)));
    if(b.bill.cancelReason!=null)w.add(t('CANCELLED',bold:true));
    if(b.bill.returnCredit>0)w.add(kv('Return credit',fmt2(b.bill.returnCredit)));
    w.add(kv('Received', fmt2(b.bill.collected)));
    w.add(kv('Status', b.bill.status));
    w.add(kv('Balance due', '$rs ${fmt2(due)}', bold: true, size: 9.5));
    w.add(pw.SizedBox(height: 4));
    if(link!=null)w.add(payCode());
    w.add(t(rupeesInWords(c.grand), size: 7.5));
    w.add(pw.SizedBox(height: 6));
    w.add(pw.Center(child: t(s.footer, size: 8, color: _grey)));
    if (!gst) w.add(pw.Center(child: t('GST not charged.', size: 7, color: _grey, align: pw.TextAlign.center)));
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(80 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: w),
    ));
    return doc.save();
  }

  // ---------- A4 ----------
  // Page margins keep the item table directly splittable by MultiPage.
  pw.Widget gap(double h) => pw.SizedBox(height: h);

  pw.Widget bar() => pw.Row(children: [
        pw.Expanded(flex: 5, child: pw.Container(height: 7, color: _blue)),
        pw.Expanded(flex: 1, child: pw.Container(height: 7, color: _red)),
      ]);

  pw.Widget logo() => pw.Image(mark,width:46,height:46);

  pw.Widget card(pw.Widget child) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: 0.8), borderRadius: pw.BorderRadius.circular(6)),
          child: child,
        ),
      );

  pw.Widget kvr(String k, String v, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.8),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [t(k), t(v, bold: bold)]),
      );

  pw.Widget cell(String text, {pw.TextAlign a = pw.TextAlign.left, bool bold = false, double size = 9.5, PdfColor? color, double ls = 0}) =>
      pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5), child: t(text, align: a, bold: bold, size: size, color: color, ls: ls == 0 ? null : ls));

  pw.Widget box(pw.Widget child, {PdfColor? fill}) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(top: 9),
        padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: pw.BoxDecoration(color: fill ?? PdfColor.fromInt(0xFFFAFCFF), border: pw.Border.all(color: PdfColor.fromInt(0xFF9DB4D8), width: 0.8), borderRadius: pw.BorderRadius.circular(6)),
        child: child,
      );

  pw.Widget totalRow(String k, String v, {PdfColor? bg, PdfColor? fg, bool bold = false, double size = 9.5}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: pw.BoxDecoration(color: bg, border: bg == null ? pw.Border(bottom: pw.BorderSide(color: _soft, width: 0.8)) : null),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [t(k, bold: bold, size: size, color: fg), t(v, bold: bold, size: size, color: fg)]),
      );

  final heads = gst ? ['#', 'Item description', 'HSN', 'Qty', 'Rate ($rs)', 'GST', 'Amount ($rs)'] : ['#', 'Item description', 'Qty', 'Rate ($rs)', 'Amount ($rs)'];
  final aligns = gst
      ? [pw.TextAlign.center, pw.TextAlign.left, pw.TextAlign.center, pw.TextAlign.center, pw.TextAlign.right, pw.TextAlign.center, pw.TextAlign.right]
      : [pw.TextAlign.center, pw.TextAlign.left, pw.TextAlign.center, pw.TextAlign.right, pw.TextAlign.right];
  final widths = gst
      ? <int, pw.TableColumnWidth>{0: const pw.FixedColumnWidth(24), 1: const pw.FlexColumnWidth(), 2: const pw.FixedColumnWidth(48), 3: const pw.FixedColumnWidth(36), 4: const pw.FixedColumnWidth(62), 5: const pw.FixedColumnWidth(38), 6: const pw.FixedColumnWidth(72)}
      : <int, pw.TableColumnWidth>{0: const pw.FixedColumnWidth(24), 1: const pw.FlexColumnWidth(), 2: const pw.FixedColumnWidth(44), 3: const pw.FixedColumnWidth(74), 4: const pw.FixedColumnWidth(84)};
  final emptyRows = (10 - c.lines.length).clamp(0, 10);

  pw.TableRow itemRow(int i) {
    final l = c.lines[i];
    final cells = gst
        ? [
            cell('${i + 1}', a: pw.TextAlign.center),
            cell(l.name),
            cell(l.hsn ?? '', a: pw.TextAlign.center),
            cell('${l.qty}', a: pw.TextAlign.center),
            cell(fmt2(l.rate), a: pw.TextAlign.right),
            cell(l.gstRate > 0 ? '${rateText(l.gstRate)}%' : '0%', a: pw.TextAlign.center),
            cell(fmt2(l.amount), a: pw.TextAlign.right),
          ]
        : [
            cell('${i + 1}', a: pw.TextAlign.center),
            cell(l.name),
            cell('${l.qty}', a: pw.TextAlign.center),
            cell(fmt2(l.rate), a: pw.TextAlign.right),
            cell(fmt2(l.amount), a: pw.TextAlign.right),
          ];
    return pw.TableRow(children: cells);
  }

  final itemsTable = pw.Table(
    columnWidths: widths,
    border: _grid,
    children: [
      pw.TableRow(
        repeat: true,
        decoration: pw.BoxDecoration(color: _head),
        children: [for (var i = 0; i < heads.length; i++) cell(heads[i], a: aligns[i], bold: true, size: 8.5, color: _blue, ls: 0.4)],
      ),
      for (var i = 0; i < c.lines.length; i++) itemRow(i),
      for (var i = 0; i < emptyRows; i++) pw.TableRow(children: [for (var k = 0; k < heads.length; k++) pw.SizedBox(height: 19)]),
    ],
  );

  final left = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    if (gst && c.tax.isNotEmpty)
      pw.Table(
        border: _grid,
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: PdfColor.fromInt(0xFFF4F6FA)),
            children: [for (final h in ['GST %', 'Taxable', 'CGST', 'SGST', 'Total tax']) cell(h, a: pw.TextAlign.center, bold: true, size: 8.5)],
          ),
          for (final e in c.tax.entries)
            pw.TableRow(children: [
              cell('${rateText(e.key)}%', a: pw.TextAlign.center, size: 9),
              cell(fmt2(e.value.taxable), a: pw.TextAlign.right, size: 9),
              cell(fmt2(e.value.tax / 2), a: pw.TextAlign.right, size: 9),
              cell(fmt2(e.value.tax / 2), a: pw.TextAlign.right, size: 9),
              cell(fmt2(e.value.tax), a: pw.TextAlign.right, size: 9),
            ]),
        ],
      ),
    if (!gst)
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: 0.8), borderRadius: pw.BorderRadius.circular(6)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          t('NOTE', size: 8, bold: true, color: _blue, ls: 1),
          gap(2),
          t('GST is not charged on this bill.', size: 9),
        ]),
      ),
    box(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [t('Amount in words:', bold: true), t(rupeesInWords(c.grand))])),
    box(
      pw.Wrap(crossAxisAlignment: pw.WrapCrossAlignment.center, spacing: 6, runSpacing: 3, children: [
        t('Payment: ${paymentText(b).replaceAll("₹",rs)}'),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: pw.BoxDecoration(color: _red, borderRadius: pw.BorderRadius.circular(10)),
          child: t(b.bill.status.toUpperCase(), size: 8, bold: true, color: PdfColors.white),
        ),
      ]),
      fill: PdfColors.white,
    ),
  ]);

  final right = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    totalRow('Sub Total', fmt2(c.subTotal)),
    if (gst) totalRow('CGST', fmt2(c.cgst)),
    if (gst) totalRow('SGST', fmt2(c.sgst)),
    totalRow('Round off', signed2(c.roundOff)),
    totalRow('GRAND TOTAL', '$rs ${fmt2(c.grand)}', bg: _blue, fg: PdfColors.white, bold: true, size: 12),
    if(b.bill.discount>0) totalRow('Discount included',fmt2(b.bill.discount)),
    if(b.bill.cancelReason!=null)totalRow('CANCELLED','',bold:true),
    if(b.bill.returnCredit>0)totalRow('Return credit',fmt2(b.bill.returnCredit)),
    totalRow('Received', '$rs ${fmt2(b.bill.collected)}'),
    if (due > 0) totalRow('Balance due', '$rs ${fmt2(due)}', bg: PdfColor.fromInt(0xFFFDECEE), fg: _red, bold: true, size: 11),
  ]);

  pw.Widget sigLine(String label) => pw.Container(
        width: 150,
        padding: const pw.EdgeInsets.only(top: 3),
        decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: 0.7))),
        child: t(label, size: 9, align: pw.TextAlign.center),
      );

  final body = <pw.Widget>[
    gap(16),
    pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Expanded(child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        logo(),
        pw.SizedBox(width: 8),
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          t(s.name.toUpperCase(), size: 18, bold: true, color: _blue),
          t('BOOKS • PENS • OFFICE • SCHOOL', size: 8, bold: true, color: _red, ls: 0.8),
        ])),
      ])),
      pw.Container(
        width: 200,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          if (s.address.isNotEmpty) t(s.address, size: 8.8, align: pw.TextAlign.right),
          if (s.phone.isNotEmpty) t('Phone: ${s.phone}', size: 8.8),
          if (gst && s.gstin.isNotEmpty) t('GSTIN: ${s.gstin}', size: 8.8, bold: true),
          if (!gst) t('Bill of Supply - GST not charged', size: 8.8, bold: true),
        ]),
      ),
    ]),
    gap(12),
    pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(color: _blue, borderRadius: pw.BorderRadius.circular(5)),
      child: t(billTitle(gst), size: 11, bold: true, color: PdfColors.white, ls: 2),
    ),
    gap(10),
    pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      card(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        t('BILL TO', size: 8, bold: true, color: _blue, ls: 1),
        gap(3),
        t(b.custName ?? 'Walk-in customer', size: 10.5, bold: true),
        if ((b.custPhone ?? '').isNotEmpty) t('Ph: ${b.custPhone}'),
        if (gst && (b.custGstin ?? '').isNotEmpty) t('GSTIN: ${b.custGstin}'),
      ])),
      pw.SizedBox(width: 10),
      card(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        t(gst ? 'INVOICE DETAILS' : 'BILL DETAILS', size: 8, bold: true, color: _blue, ls: 1),
        gap(3),
        kvr('Bill No.', b.bill.billNo, bold: true),
        kvr('Date', fmtDateTime(b.bill.createdAt)),
        kvr('Customer type', wholesale ? 'Wholesale' : 'Retail'),
        if (gst) kvr('Place of supply', placeOfSupply(s)),
      ])),
    ]),
    gap(10),
    itemsTable,
    gap(10),
    pw.Container(child: pw.Column(children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(flex: 5, child: left),
        pw.SizedBox(width: 10),
        pw.Expanded(flex: 4, child: right),
      ]),
      gap(18),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Column(children: [pw.SizedBox(height: 34), sigLine('Customer signature')]),
        if(link!=null)pw.Expanded(child:payCode()),
        pw.Column(children: [
          t('For ${s.name.toUpperCase()}', size: 9, bold: true),
          pw.SizedBox(height: 34),
          sigLine('Authorised signatory'),
        ]),
      ]),
    ])),
  ];

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(28, 8, 28, 22),
    maxPages: 100,
    header: (ctx) => ctx.pageNumber == 1 ? bar() : pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
      bar(), gap(8),
      kvr(b.bill.billNo, 'Page ${ctx.pageNumber}', bold: true),
      gap(6),
    ]),
    footer: (_) => pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
      pw.Container(height: 1.5, color: _blue),
      gap(4),
      t(s.footer, size: 8, color: _grey, align: pw.TextAlign.center),
    ]),
    build: (_) => body,
  ));
  return doc.save();
}
