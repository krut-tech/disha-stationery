import '../stock/operations.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;
import 'bill_paper.dart';
import 'bill_pdf.dart';

/// Saved bill shown in the approved Disha A4 design, with WhatsApp, print and PDF share.
class BillPreviewScreen extends StatefulWidget {
  const BillPreviewScreen({super.key, required this.billId});
  final String billId;
  @override
  State<BillPreviewScreen> createState() => _BillPreviewScreenState();
}

class _BillPreviewScreenState extends State<BillPreviewScreen> with ShopWatch<BillPreviewScreen> {
  @override
  void refreshShop() { if (!_busy) setState(() { _f = _load(); }); }

  late Future<(BillFull, ShopInfo, String)> _f = _load();
  bool _busy = false;

  Future<(BillFull, ShopInfo, String)> _load() async {
    final (bill,shop) = await (
      BillRepo.billFull(widget.billId),
      BillRepo.shop().catchError((Object _) => ShopInfo()),
    ).wait;
    return (bill,shop,bill.bill.priceType);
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
        OutlinedButton.icon(onPressed:_busy?null:() => Navigator.push(context,MaterialPageRoute(
            builder:(_)=>ShopOperations(bill:b))),icon:const Icon(Icons.assignment_return_outlined),
            label:const Text('Return / Exchange history')),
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
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'WhatsApp me bill ka text jaata hai. PDF file bhejni ho to "PDF share" dabao aur WhatsApp chuno.',
            style: TextStyle(fontSize: 12, color: Color(0xFF6B7688)),
          ),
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
            if (!snap.hasData && snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Bill load nahi hua:\n${errText(snap.error!)}', style: const TextStyle(color: kRed))));
            final (b, s, pt) = snap.data!;
            return ListView(padding: const EdgeInsets.all(12), children: [
              Center(
                child: Container(
                  decoration: BoxDecoration(border: Border.all(color: const Color(0xFFD8DEE9))),
                  child: FittedBox(fit: BoxFit.scaleDown, child: BillPaperView(b: b, s: s, priceType: pt)),
                ),
              ),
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
