import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;
import 'bill_pdf.dart';

/// Saved bill as a paper-style preview, with print, PDF share and WhatsApp.
class BillPreviewScreen extends StatefulWidget {
  const BillPreviewScreen({super.key, required this.billId});
  final String billId;
  @override
  State<BillPreviewScreen> createState() => _BillPreviewScreenState();
}

class _BillPreviewScreenState extends State<BillPreviewScreen> {
  late final Future<(BillFull, ShopInfo, String)> _f = _load();
  bool _busy = false;

  Future<(BillFull, ShopInfo, String)> _load() async {
    final b = await BillRepo.billFull(widget.billId);
    ShopInfo s;
    try {
      s = await BillRepo.shop();
    } catch (_) {
      s = ShopInfo();
    }
    final pt = await BillRepo.priceType(widget.billId);
    return (b, s, pt);
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) _msg('Nahi hua: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _waNumber(String? p) {
    if (p == null) return null;
    final d = p.replaceAll(RegExp(r'\D'), '');
    if (d.length == 10) return '91$d';
    if (d.length > 10) return d;
    return null;
  }

  Future<void> _whatsapp(BillFull b, ShopInfo s, String pt) async {
    final text = '${billText(b, s)}Rate: ${pt == 'wholesale' ? 'Wholesale' : 'Retail'}\n';
    final num = _waNumber(b.custPhone);
    final uri = Uri.parse('https://wa.me/${num ?? ''}?text=${Uri.encodeComponent(text)}');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) _msg('WhatsApp khul nahi paaya');
  }

  Future<void> _print(BillFull b, ShopInfo s, String pt) async {
    final paper = await showModalBottomSheet<BillPaper>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Kis size me print karna hai?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          ListTile(leading: const Icon(Icons.description_outlined), title: const Text('A4 (poora page)'), onTap: () => Navigator.of(ctx).pop(BillPaper.a4)),
          ListTile(leading: const Icon(Icons.receipt_long), title: const Text('Thermal 80 mm (receipt)'), onTap: () => Navigator.of(ctx).pop(BillPaper.thermal)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (paper == null) return;
    await _run(() async {
      final bytes = await buildBillPdf(b, s, paper, pt);
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: b.bill.billNo);
    });
  }

  Future<void> _sharePdf(BillFull b, ShopInfo s, String pt) async {
    await _run(() async {
      final bytes = await buildBillPdf(b, s, BillPaper.a4, pt);
      await Printing.sharePdf(bytes: bytes, filename: '${b.bill.billNo}.pdf');
    });
  }

  Widget _cell(String t, {TextAlign a = TextAlign.left, bool bold = false, double size = 13}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(t, textAlign: a, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: Colors.black87)),
      );

  Widget _kv(String k, String v, {bool bold = false, Color? color, double size = 14}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Text(k, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w400, color: color)),
          const Spacer(),
          Text(v, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
        ]),
      );

  Widget _paper(BillFull b, ShopInfo s, String pt) {
    final gst = b.bill.isGst;
    final tax = b.taxBreakup;
    return Container(
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD8DEE9)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(child: Text(s.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kBlue))),
        if (s.address.isNotEmpty) Center(child: Text(s.address, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
        if (s.phone.isNotEmpty) Center(child: Text('Ph: ${s.phone}', style: const TextStyle(fontSize: 12))),
        if (gst)
          Center(
            child: s.gstin.isNotEmpty
                ? Text('GSTIN: ${s.gstin}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))
                : const Text('Shop ka GSTIN set nahi hai (More > Shop info me daalo)', style: TextStyle(fontSize: 12, color: kRed)),
          ),
        const Divider(height: 20),
        Center(child: Text(gst ? 'TAX INVOICE' : 'BILL (Non-GST)', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 1))),
        const SizedBox(height: 8),
        _kv('Bill no', b.bill.billNo, bold: true),
        _kv('Date', fmtDateTime(b.bill.createdAt)),
        _kv('Customer', b.custName ?? 'Walk-in'),
        if (b.custPhone != null) _kv('Phone', b.custPhone!),
        if (gst && b.custGstin != null && b.custGstin!.isNotEmpty) _kv('Customer GSTIN', b.custGstin!),
        _kv('Rate type', pt == 'wholesale' ? 'Wholesale' : 'Retail'),
        const SizedBox(height: 10),
        Table(
          columnWidths: const {0: FixedColumnWidth(24), 1: FlexColumnWidth(), 2: FixedColumnWidth(36), 3: FixedColumnWidth(64), 4: FixedColumnWidth(74)},
          border: const TableBorder(horizontalInside: BorderSide(color: Color(0xFFE6EAF2))),
          children: [
            TableRow(decoration: const BoxDecoration(color: Color(0xFFF1F4FA)), children: [
              _cell('#', bold: true, size: 12),
              _cell('Item', bold: true, size: 12),
              _cell('Qty', a: TextAlign.right, bold: true, size: 12),
              _cell('Rate', a: TextAlign.right, bold: true, size: 12),
              _cell('Amount', a: TextAlign.right, bold: true, size: 12),
            ]),
            for (var i = 0; i < b.items.length; i++)
              TableRow(children: [
                _cell('${i + 1}', size: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(b.items[i].name, style: const TextStyle(fontSize: 13)),
                    if (gst && b.items[i].gstRate > 0)
                      Text(
                        '${(b.items[i].hsn ?? '').isNotEmpty ? 'HSN ${b.items[i].hsn} · ' : ''}GST ${b.items[i].gstRate.toStringAsFixed(b.items[i].gstRate % 1 == 0 ? 0 : 1)}%',
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFF6B7688)),
                      ),
                  ]),
                ),
                _cell('${b.items[i].qty}', a: TextAlign.right),
                _cell(money(b.items[i].rate), a: TextAlign.right),
                _cell(money(b.items[i].amount), a: TextAlign.right, bold: true),
              ]),
          ],
        ),
        const Divider(height: 24),
        if (gst && tax.isNotEmpty) ...[
          const Text('GST detail (rate me shamil)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          for (final e in tax.entries) ...[
            _kv('Taxable @${e.key.toStringAsFixed(e.key % 1 == 0 ? 0 : 1)}%', money(e.value.taxable), size: 12),
            _kv('CGST ${(e.key / 2).toStringAsFixed(e.key % 2 == 0 ? 0 : 1)}%', money(e.value.tax / 2), size: 12),
            _kv('SGST ${(e.key / 2).toStringAsFixed(e.key % 2 == 0 ? 0 : 1)}%', money(e.value.tax / 2), size: 12),
          ],
          const Divider(height: 20),
        ],
        _kv('TOTAL', money(b.bill.total), bold: true, size: 18, color: kBlue),
        _kv('Paid${b.bill.mode != null ? ' (${b.bill.mode!.toUpperCase()})' : ''}', money(b.bill.paid)),
        if (b.bill.due > 0) _kv('Baaki (udhar)', money(b.bill.due), bold: true, color: kRed),
        const SizedBox(height: 14),
        const Center(child: Text('Dhanyavaad! Phir aaiyega.', style: TextStyle(fontSize: 12, color: Color(0xFF6B7688)))),
      ]),
    );
  }

  Widget _actions(BillFull b, ShopInfo s, String pt) {
    final hasPhone = _waNumber(b.custPhone) != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(48)),
          onPressed: _busy ? null : () => _whatsapp(b, s, pt),
          icon: const Icon(Icons.send),
          label: Text(hasPhone ? 'WhatsApp pe bhejo (${b.custName ?? 'customer'})' : 'WhatsApp pe bhejo (number chuno)'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: _busy ? null : () => _print(b, s, pt),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: _busy ? null : () => _sharePdf(b, s, pt),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('PDF share'),
            ),
          ),
        ]),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
        if (!hasPhone)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Customer ka number nahi hai, isliye WhatsApp khulega aur tum contact chun sakte ho.', style: TextStyle(fontSize: 12, color: Color(0xFF6B7688))),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(BillFull, ShopInfo, String)>(
      future: _f,
      builder: (context, snap) {
        final ready = snap.connectionState == ConnectionState.done && !snap.hasError;
        return Scaffold(
          appBar: AppBar(
            title: Text(ready ? snap.data!.$1.bill.billNo : 'Bill'),
            actions: [
              if (ready)
                IconButton(tooltip: 'Print', icon: const Icon(Icons.print_outlined), onPressed: _busy ? null : () => _print(snap.data!.$1, snap.data!.$2, snap.data!.$3)),
            ],
          ),
          body: () {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Bill load nahi hua:\n${errText(snap.error!)}', style: const TextStyle(color: kRed))));
            final (b, s, pt) = snap.data!;
            return ListView(padding: const EdgeInsets.all(16), children: [
              Center(child: _paper(b, s, pt)),
              const SizedBox(height: 16),
              Center(child: _actions(b, s, pt)),
              const SizedBox(height: 24),
            ]);
          }(),
        );
      },
    );
  }
}
