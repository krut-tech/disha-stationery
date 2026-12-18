import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../data/bill_models.dart';

enum BillPaper { a4, thermal }

/// Builds the bill as a PDF. A4 = full page, thermal = 80 mm roll.
/// Uses a Google font for the rupee sign (needs internet once); falls back to "Rs." if it cannot load.
Future<Uint8List> buildBillPdf(BillFull b, ShopInfo s, BillPaper paper, String priceType) async {
  pw.Font? regular;
  pw.Font? bold;
  var symbol = true;
  try {
    regular = await PdfGoogleFonts.notoSansRegular();
    bold = await PdfGoogleFonts.notoSansBold();
  } catch (_) {
    symbol = false;
  }
  String m(num v) => symbol ? money(v) : money(v).replaceAll('₹', 'Rs. ');
  final doc = pw.Document(
    theme: (regular != null && bold != null) ? pw.ThemeData.withFont(base: regular, bold: bold) : pw.ThemeData(),
  );

  final thermal = paper == BillPaper.thermal;
  final fs = thermal ? 8.5 : 10.5;
  final gst = b.bill.isGst;
  final tax = b.taxBreakup;

  pw.Widget txt(String t, {bool bold = false, double? size, pw.TextAlign? align}) =>
      pw.Text(t, textAlign: align, style: pw.TextStyle(fontSize: size ?? fs, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal));
  pw.Widget kv(String k, String v, {bool bold = false, double? size}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [txt(k, bold: bold, size: size), txt(v, bold: bold, size: size)]),
      );
  pw.Widget line() => pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 4), child: pw.Divider(thickness: 0.5, height: 1));

  String rateText(double r) => r.toStringAsFixed(r % 1 == 0 ? 0 : 1);

  List<pw.Widget> content() {
    final w = <pw.Widget>[
      pw.Center(child: txt(s.name, bold: true, size: fs + (thermal ? 4 : 8))),
      if (s.address.isNotEmpty) pw.Center(child: txt(s.address, align: pw.TextAlign.center)),
      if (s.phone.isNotEmpty) pw.Center(child: txt('Ph: ${s.phone}')),
      if (gst && s.gstin.isNotEmpty) pw.Center(child: txt('GSTIN: ${s.gstin}', bold: true)),
      line(),
      pw.Center(child: txt(gst ? 'TAX INVOICE' : 'BILL (Non-GST)', bold: true, size: fs + 1)),
      pw.SizedBox(height: 4),
      kv('Bill no', b.bill.billNo, bold: true),
      kv('Date', fmtDateTime(b.bill.createdAt)),
      kv('Customer', b.custName ?? 'Walk-in'),
      if (b.custPhone != null) kv('Phone', b.custPhone!),
      if (gst && (b.custGstin ?? '').isNotEmpty) kv('Customer GSTIN', b.custGstin!),
      kv('Rate type', priceType == 'wholesale' ? 'Wholesale' : 'Retail'),
      line(),
    ];
    if (thermal) {
      for (var i = 0; i < b.items.length; i++) {
        final it = b.items[i];
        w.add(txt('${i + 1}. ${it.name}', bold: true));
        w.add(kv('   ${it.qty} x ${m(it.rate)}', m(it.amount)));
      }
    } else {
      w.add(pw.Table(
        columnWidths: {
          0: const pw.FixedColumnWidth(24),
          1: const pw.FlexColumnWidth(),
          2: const pw.FixedColumnWidth(40),
          3: const pw.FixedColumnWidth(70),
          4: const pw.FixedColumnWidth(80),
        },
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(width: 0.4, color: PdfColors.grey500), bottom: pw.BorderSide(width: 0.4)),
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColors.grey200),
            children: [
              for (final h in ['#', 'Item', 'Qty', 'Rate', 'Amount']) pw.Padding(padding: const pw.EdgeInsets.all(4), child: txt(h, bold: true)),
            ],
          ),
          for (var i = 0; i < b.items.length; i++)
            pw.TableRow(children: [
              pw.Padding(padding: const pw.EdgeInsets.all(4), child: txt('${i + 1}')),
              pw.Padding(
                padding: const pw.EdgeInsets.all(4),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  txt(b.items[i].name),
                  if (gst && b.items[i].gstRate > 0)
                    txt('${(b.items[i].hsn ?? '').isNotEmpty ? 'HSN ${b.items[i].hsn}  ' : ''}GST ${rateText(b.items[i].gstRate)}%', size: fs - 2),
                ]),
              ),
              pw.Padding(padding: const pw.EdgeInsets.all(4), child: txt('${b.items[i].qty}', align: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(4), child: txt(m(b.items[i].rate), align: pw.TextAlign.right)),
              pw.Padding(padding: const pw.EdgeInsets.all(4), child: txt(m(b.items[i].amount), align: pw.TextAlign.right, bold: true)),
            ]),
        ],
      ));
    }
    w.add(line());
    if (gst && tax.isNotEmpty) {
      w.add(txt('GST detail (rate me shamil)', bold: true));
      for (final e in tax.entries) {
        final half = e.key / 2;
        final hs = half.toStringAsFixed(e.key % 2 == 0 ? 0 : 1);
        w.add(kv('Taxable @${rateText(e.key)}%', m(e.value.taxable)));
        w.add(kv('CGST $hs%', m(e.value.tax / 2)));
        w.add(kv('SGST $hs%', m(e.value.tax / 2)));
      }
      w.add(line());
    }
    w.add(kv('TOTAL', m(b.bill.total), bold: true, size: fs + 4));
    w.add(kv('Paid${b.bill.mode != null ? ' (${b.bill.mode!.toUpperCase()})' : ''}', m(b.bill.paid)));
    if (b.bill.due > 0) w.add(kv('Baaki (udhar)', m(b.bill.due), bold: true));
    w.add(pw.SizedBox(height: 10));
    w.add(pw.Center(child: txt('Dhanyavaad! Phir aaiyega.')));
    return w;
  }

  if (thermal) {
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(80 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: content()),
    ));
  } else {
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => content(),
    ));
  }
  return doc.save();
}
