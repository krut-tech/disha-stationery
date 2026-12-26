import '../../core/counter_preferences.dart';
import '../billing/upi.dart';
import '../../core/outline_icon.dart';
import '../../core/language.dart';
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
  const BillPreviewScreen({super.key, required this.billId, this.loadBill});
  final Future<(BillFull, ShopInfo)> Function(String)? loadBill;
  final String billId;
  @override
  State<BillPreviewScreen> createState() => _BillPreviewScreenState();
}

class _BillPreviewScreenState extends State<BillPreviewScreen> with ShopWatch<BillPreviewScreen> {
  @override
  void refreshShop() { if (!_busy) setState(() { _f = _load(); }); }

  late Future<(BillFull, ShopInfo, String)> _f = _load();
  bool _busy = false;

  Future<(BillFull, ShopInfo)> _read({bool preview = false}) {
    final loader = widget.loadBill;
    if (loader != null) return loader(widget.billId);
    final shop = BillRepo.shop();
    return (
      BillRepo.billFull(widget.billId),
      preview ? shop.catchError((Object _) => ShopInfo()) : shop,
    ).wait;
  }

  Future<(BillFull, ShopInfo, String)> _load() async {
    final (bill,shop) = await _read(preview: true);
    return (bill,shop,bill.bill.priceType);
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) _msg('${tr('Failed')}: $e');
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

  Future<(BillFull,ShopInfo)> _fresh()async{
    final pair = await _read();
    if (mounted) {
      final updated = Future.value((pair.$1, pair.$2, pair.$1.bill.priceType));
      setState(() {
        _f = updated;
      });
    }
    return pair;
  }
  Future<void> _whatsapp(BillFull b, ShopInfo s, String pt) async {
    (b,s)=await _fresh();
    final live=await BillRepo.paymentUrl(b.bill,s);
    final text = '${billText(b,s,liveUrl:live)}${tr('Rate')}: ${pt == 'wholesale' ? tr('Wholesale') : tr('Retail')}\n';
    final num = _waNumber(b.custPhone);
    final uri = Uri.parse('https://wa.me/${num ?? ''}?text=${Uri.encodeComponent(text)}');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) _msg(tr('Could not open WhatsApp'));
  }

  Future<void> _print(BillFull b, ShopInfo s, String pt) async {
    final selected=counterPrefs[Opt.printSize];
    final paper = selected=='A4'?BillPaper.a4:selected=='Thermal 80 mm'?BillPaper.thermal:await showModalBottomSheet<BillPaper>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: EdgeInsets.all(16), child: Text(tr('Choose paper size'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          ListTile(leading: const Icon(Icons.description_outlined), title: Text(tr('A4 (full page)')), onTap: () => Navigator.of(ctx).pop(BillPaper.a4)),
          ListTile(leading: const OutlineIcon(Icons.receipt_long), title: Text(tr('Thermal 80 mm')), onTap: () => Navigator.of(ctx).pop(BillPaper.thermal)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (paper == null) return;
    await _run(() async {
      (b,s)=await _fresh();
      final live=await BillRepo.paymentUrl(b.bill,s);
      final bytes = await buildBillPdf(b,s,paper,pt,liveUrl:live);
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: b.bill.billNo);
    });
  }

  Future<void> _sharePdf(BillFull b, ShopInfo s, String pt) async {
    await _run(() async {
      (b,s)=await _fresh();
      final live=await BillRepo.paymentUrl(b.bill,s);
      final bytes = await buildBillPdf(b,s,counterPrefs[Opt.pdfSize]=='A4'?BillPaper.a4:BillPaper.thermal,pt,liveUrl:live);
      await Printing.sharePdf(bytes: bytes, filename: '${b.bill.billNo}.pdf');
    });
  }

  Widget _actions(BillFull b, ShopInfo s, String pt) {
    final hasPhone = _waNumber(b.custPhone) != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if(b.bill.due>0&&b.bill.cancelReason==null)
          FilledButton.icon(icon:const Icon(Icons.qr_code),label:Text('UPI QR · ${money(b.bill.due)}'),
            onPressed:_busy?null:()=>_run(()async{
              final (current,shop)=await _fresh();
              if(!mounted)return;
              if(current.bill.due<=0||current.bill.cancelReason!=null){_msg(tr('Settled'));return;}
              await showUpi(context,current.bill.due,note:'Bill ${current.bill.billNo}',shop:shop);
            })),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(48)),
          onPressed: _busy ? null : () async {
            if(s.invoiceLink(b.bill)!=null){
              final pdf=await showModalBottomSheet<bool>(context:context,showDragHandle:true,builder:(ctx)=>SafeArea(child:Column(
                mainAxisSize:MainAxisSize.min,children:[
                  ListTile(leading:const Icon(Icons.qr_code),title:Text(tr('Share PDF with QR')),onTap:()=>Navigator.pop(ctx,true)),
                  ListTile(leading:const Icon(Icons.chat_outlined),title:Text('WhatsApp · ${tr('Bill')} + UPI'),onTap:()=>Navigator.pop(ctx,false)),
              ])));
              if(pdf==null||!mounted)return;
              if(pdf){await _sharePdf(b,s,pt);return;}
            }
            await _run(()=>_whatsapp(b,s,pt));
          },
          icon: const Icon(Icons.send),
          label: Text(hasPhone ? 'WhatsApp (${b.custName ?? tr('Customer')})' : tr('WhatsApp (select number)')),
        ),
        OutlinedButton.icon(onPressed:_busy?null:() async {await Navigator.push(context,MaterialPageRoute(
            builder:(_)=>ShopOperations(bill:b)));if(mounted)refreshShop();},icon:const Icon(Icons.assignment_return_outlined),
            label:const Text('Return / Exchange history')),
          const SizedBox(height: 8),
          Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: _busy ? null : () => _print(b, s, pt),
              icon: const Icon(Icons.print_outlined),
              label: Text(tr('Print')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: _busy ? null : () => _sharePdf(b, s, pt),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(tr(s.invoiceLink(b.bill)==null?'Share PDF':'Share PDF with QR')),
            ),
          ),
        ]),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
        Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            tr(s.invoiceLink(b.bill)!=null?'Open the PDF code with the camera for the current UPI QR. Anyone with the link can see the balance for 7 days.':'WhatsApp sends a text bill. To send a PDF, tap Share PDF and choose WhatsApp.'),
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
            title: Text(ready ? snap.data!.$1.bill.billNo : tr('Bill')),
            actions: [
              if (ready)
                IconButton(tooltip: tr('Print'), icon: const Icon(Icons.print_outlined), onPressed: _busy ? null : () => _print(snap.data!.$1, snap.data!.$2, snap.data!.$3)),
            ],
          ),
          body: () {
            if (!snap.hasData && snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${tr('Could not load bill')}:\n${errText(snap.error!)}', style: const TextStyle(color: kRed))));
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
