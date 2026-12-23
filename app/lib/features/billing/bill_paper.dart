import 'upi.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../data/bill_models.dart';
import 'bill_calc.dart';
import '../../core/theme.dart' show DishaLogo;


const _red = Color(0xFFD3142A);
const _ink = Color(0xFF1B2430);
const _line = Color(0xFFCFD8E6);
// Hairline strokes stay one physical pixel wide in the scaled preview.
final _grid = TableBorder.all(color: const Color(0xFFDEE5EF), width: 0);
const _soft = Color(0xFFE6ECF5);
const _head = Color(0xFFEAF1FC);

/// On-screen A4 bill in the approved Disha design (794 px wide, scaled to fit by the caller).
class BillPaperView extends StatelessWidget {
  const BillPaperView({super.key, required this.b, required this.s, required this.priceType});
  final BillFull b;
  final ShopInfo s;
  final String priceType;

  static const double width = 794;

  Widget _t(String t, {double size = 12, bool bold = false, Color? color, TextAlign? align, double? ls}) =>
      Text(t, textAlign: align, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w400, color: color ?? _ink, letterSpacing: ls, height: 1.35));

  Widget _cell(String t, {TextAlign a = TextAlign.left, bool bold = false, double size = 12, Color? color}) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), child: _t(t, align: a, bold: bold, size: size, color: color));

  Widget _hcell(String t, {TextAlign a = TextAlign.left}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: _t(t, align: a, bold: true, size: 10.5, color: _blue, ls: 0.5),
      );

  Widget _card(Widget child) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(8)),
          child: child,
        ),
      );

  Widget _kv(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(children: [_t(k), const Spacer(), _t(v, bold: bold)]),
      );

  Widget _box(Widget child, {Color? fill}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: fill ?? const Color(0xFFFAFCFF), border: Border.all(color: const Color(0xFF9DB4D8)), borderRadius: BorderRadius.circular(8)),
        child: child,
      );

  Widget _total(String k, String v, {Color? bg, Color? fg, bool bold = false, double size = 12}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: bg, border: bg == null ? const Border(bottom: BorderSide(color: _soft)) : null),
        child: Row(children: [_t(k, bold: bold, size: size, color: fg), const Spacer(), _t(v, bold: bold, size: size, color: fg)]),
      );

  Color get _blue=>Color(s.accent);
  Widget _logo() => s.logo.isEmpty?const DishaLogo(size:60):Image.memory(base64Decode(s.logo),width:60,height:60,fit:BoxFit.contain);

  @override
  Widget build(BuildContext context) {
    final gst = b.bill.isGst;
    final c = BillCalc.of(b);
    final wholesale = priceType == 'wholesale';
    final emptyRows = (10 - c.lines.length).clamp(0, 10);
    final widths = gst
        ? const <int, TableColumnWidth>{0: FixedColumnWidth(30), 1: FlexColumnWidth(), 2: FixedColumnWidth(70), 3: FixedColumnWidth(50), 4: FixedColumnWidth(90), 5: FixedColumnWidth(56), 6: FixedColumnWidth(100)}
        : const <int, TableColumnWidth>{0: FixedColumnWidth(30), 1: FlexColumnWidth(), 2: FixedColumnWidth(60), 3: FixedColumnWidth(100), 4: FixedColumnWidth(110)};
    final heads = gst ? ['#', 'Item description', 'HSN', 'Qty', 'Rate (₹)', 'GST', 'Amount (₹)'] : ['#', 'Item description', 'Qty', 'Rate (₹)', 'Amount (₹)'];
    final aligns = gst
        ? [TextAlign.center, TextAlign.left, TextAlign.center, TextAlign.center, TextAlign.right, TextAlign.center, TextAlign.right]
        : [TextAlign.center, TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.right];

    List<Widget> rowCells(int i) {
      final l = c.lines[i];
      return gst
          ? [
              _cell('${i + 1}', a: TextAlign.center),
              _cell(l.name),
              _cell(l.hsn ?? '', a: TextAlign.center),
              _cell('${l.qty}', a: TextAlign.center),
              _cell(fmt2(l.rate), a: TextAlign.right),
              _cell(l.gstRate > 0 ? '${rateText(l.gstRate)}%' : '0%', a: TextAlign.center),
              _cell(fmt2(l.amount), a: TextAlign.right),
            ]
          : [
              _cell('${i + 1}', a: TextAlign.center),
              _cell(l.name),
              _cell('${l.qty}', a: TextAlign.center),
              _cell(fmt2(l.rate), a: TextAlign.right),
              _cell(fmt2(l.amount), a: TextAlign.right),
            ];
    }

    final due = b.bill.due;
    final link=s.invoiceLink(b.bill);
    return DefaultTextStyle(
      style: const TextStyle(fontSize: 12, color: _ink),
      child: Container(
        width: width,
        constraints: const BoxConstraints(minHeight: 1123),
        color: Colors.white,
        child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(38, 10, 38, 0), child: Row(children: [
            Expanded(flex: 5, child: Container(height: 10, color: _blue)),
            Expanded(flex: 1, child: Container(height: 10, color: _red)),
          ])),
          Padding(
            padding: const EdgeInsets.fromLTRB(38, 24, 38, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // header
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _logo(),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _t(s.name.toUpperCase(), size: 24, bold: true, color: _blue),
                    _t('BOOKS • PENS • OFFICE • SCHOOL', size: 11, bold: true, color: _red, ls: 1),
                  ]),
                ),
                SizedBox(
                  width: 270,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    if (s.address.isNotEmpty) _t(s.address, size: 11.5, color: const Color(0xFF445555), align: TextAlign.right),
                    if (s.phone.isNotEmpty) _t('Phone: ${s.phone}', size: 11.5, color: const Color(0xFF445555)),
                    if (gst && s.gstin.isNotEmpty) _t('GSTIN: ${s.gstin}', size: 11.5, bold: true, color: const Color(0xFF445555)),
                    if (gst && s.gstin.isEmpty) _t('GSTIN missing (More > Shop info)', size: 11, color: _red),
                    if (!gst) _t('Bill of Supply — GST not charged', size: 11.5, bold: true, color: const Color(0xFF445555)),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(8),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(6)),
                child: _t(billTitle(gst), size: 14, bold: true, color: Colors.white, ls: 2),
              ),
              const SizedBox(height: 12),
              // bill to + details
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _t('BILL TO', size: 10, bold: true, color: _blue, ls: 1.2),
                    const SizedBox(height: 4),
                    _t(b.custName ?? 'Walk-in customer', size: 13, bold: true),
                    if (b.custPhone != null && b.custPhone!.isNotEmpty) _t('Ph: ${b.custPhone}'),
                    if (gst && (b.custGstin ?? '').isNotEmpty) _t('GSTIN: ${b.custGstin}'),
                  ])),
                  const SizedBox(width: 12),
                  _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _t(gst ? 'INVOICE DETAILS' : 'BILL DETAILS', size: 10, bold: true, color: _blue, ls: 1.2),
                    const SizedBox(height: 4),
                    _kv('Bill No.', b.bill.billNo, bold: true),
                    _kv('Date', fmtDateTime(b.bill.createdAt)),
                    _kv('Customer type', wholesale ? 'Wholesale' : 'Retail'),
                    if (gst) _kv('Place of supply', placeOfSupply(s)),
                  ])),
                ]),
              ),
              const SizedBox(height: 12),
              // items
              Table(
                columnWidths: widths,
                border: _grid,
                children: [
                  TableRow(decoration: const BoxDecoration(color: _head), children: [for (var i = 0; i < heads.length; i++) _hcell(heads[i], a: aligns[i])]),
                  for (var i = 0; i < c.lines.length; i++) TableRow(children: rowCells(i)),
                  for (var i = 0; i < emptyRows; i++) TableRow(children: [for (var k = 0; k < heads.length; k++) const SizedBox(height: 25)]),
                ],
              ),
              const SizedBox(height: 12),
              // bottom
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  flex: 5,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (gst && c.tax.isNotEmpty)
                      Table(
                        border: _grid,
                        children: [
                          TableRow(decoration: const BoxDecoration(color: Color(0xFFF4F6FA)), children: [
                            for (final h in ['GST %', 'Taxable', 'CGST', 'SGST', 'Total tax']) _cell(h, a: TextAlign.center, bold: true, size: 10),
                          ]),
                          for (final e in c.tax.entries)
                            TableRow(children: [
                              _cell('${rateText(e.key)}%', a: TextAlign.center, size: 11),
                              _cell(fmt2(e.value.taxable), a: TextAlign.right, size: 11),
                              _cell(fmt2(e.value.tax / 2), a: TextAlign.right, size: 11),
                              _cell(fmt2(e.value.tax / 2), a: TextAlign.right, size: 11),
                              _cell(fmt2(e.value.tax), a: TextAlign.right, size: 11),
                            ]),
                        ],
                      ),
                    if (!gst)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(8)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _t('NOTE', size: 10, bold: true, color: _blue, ls: 1.2),
                          const SizedBox(height: 3),
                          _t('GST is not charged on this bill.', size: 11),
                        ]),
                      ),
                    _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _t('Amount in words:', bold: true),
                      _t(rupeesInWords(c.grand)),
                    ])),
                    _box(
                      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                        Text.rich(TextSpan(children: [
                          const TextSpan(text: 'Payment: ', style: TextStyle(fontWeight: FontWeight.w800)),
                          TextSpan(text: paymentText(b)),
                        ]), style: const TextStyle(fontSize: 12, color: _ink)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(color: _red, borderRadius: BorderRadius.circular(20)),
                          child: _t(b.bill.status.toUpperCase(), size: 10, bold: true, color: Colors.white),
                        ),
                      ]),
                      fill: Colors.white,
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 4,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _total('Sub Total', fmt2(c.subTotal)),
                    if (gst) _total('CGST', fmt2(c.cgst)),
                    if (gst) _total('SGST', fmt2(c.sgst)),
                    _total('Round off', signed2(c.roundOff)),
                    _total('GRAND TOTAL', '₹ ${fmt2(c.grand)}', bg: _blue, fg: Colors.white, bold: true, size: 15),
                    if(b.bill.discount>0) _total('Discount included',fmt2(b.bill.discount)),
                    if(b.bill.cancelReason!=null)_total('CANCELLED','',bold:true),
                    if(b.bill.returnCredit>0)_total('Return credit',fmt2(b.bill.returnCredit)),
                    _total('Received', '₹ ${fmt2(b.bill.collected)}'),
                    if (due > 0) _total('Balance due', '₹ ${fmt2(due)}', bg: const Color(0xFFFDECEE), fg: _red, bold: true, size: 14),
                  ]),
                ),
              ]),
              const SizedBox(height: 24),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Column(children: [
                  const SizedBox(width: 190, height: 40),
                  Container(width: 190, padding: const EdgeInsets.only(top: 4), decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF333333)))), child: _t('Customer signature', size: 11, align: TextAlign.center)),
                ]),
                const Spacer(),
                if(link!=null)...[
                  SizedBox(width:165,child:Column(children:[
                    upiImage(link),_t('UPI · ${money(due)}',bold:true),_t(s.upiId,size:10),
                  ])),
                  const Spacer(),
                ],
                Column(children: [
                  Text.rich(TextSpan(children: [
                    const TextSpan(text: 'For '),
                    TextSpan(text: s.name.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ]), style: const TextStyle(fontSize: 11, color: Color(0xFF556677))),
                  const SizedBox(width: 190, height: 40),
                  Container(width: 190, padding: const EdgeInsets.only(top: 4), decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF333333)))), child: _t('Authorised signatory', size: 11, align: TextAlign.center)),
                ]),
              ]),
            ]),
          ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(38, 4, 38, 28),
            child: Container(
                padding: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: _blue, width: 2))),
                child: _t(s.footer, size: 10.5, color: const Color(0xFF777788), align: TextAlign.center),
              ),
          ),
        ]),
      ),
    );
  }
}
