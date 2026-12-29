import '../../core/packs.dart';
import '../billing/upi.dart';
import '../../core/outline_icon.dart';
import '../../core/language.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;
import '../udhar/customer_picker.dart';
import 'bill_draft.dart';
import 'bill_preview_screen.dart';

/// New bill, step 2: the bill as it will be saved. Customer, GST, rate type, items, payment, save.
class BillReviewScreen extends StatefulWidget {
  const BillReviewScreen({super.key, required this.draft,this.quick=false});
  final bool quick;
  final BillDraft draft;
  @override
  State<BillReviewScreen> createState() => _BillReviewScreenState();
}

class _BillReviewScreenState extends State<BillReviewScreen> {
  bool _saving = false;
  double? tender;
  final _tender=TextEditingController();
  @override
  void dispose(){
    _tender.dispose();
    super.dispose();
  }
  late final _people=BillRepo.customers().catchError((Object _) => <Customer>[]);
  Future<void> _discount([CartLine? item]) async {
    final v=await askNumber(context,item==null?'Bill discount %':'Extra discount % on current rate',
      item==null?d.percent.toString():'0',decimal:true);
    if(v==null || !mounted) return;
    if(!v.isFinite || v<0 || v>100) { _msg('Enter 0 to 100'); return; }
    if(item==null){d.percent=v; d.touch();} else {d.setRate(item,item.rate*(100-v)/100);}
  }
  BillDraft get d => widget.draft;

  void _msg(String? t) {
    if (t == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _pickCustomer() async {
    final c = await pickCustomer(context);
    if (c == null || !mounted) return;
    _msg(d.setCustomer(c));
  }

  Future<void> _editQty(CartLine l) async {
    final v = await askPackQuantity(context, l.product, l.qty, l.rate);
    if (v == null || !mounted) return;
    _msg(d.setQty(l, v));
  }

  Future<void> _editRate(CartLine l) async {
    final v = await askNumber(context, '${l.product.name} - rate ₹', l.rate.toStringAsFixed(l.rate % 1 == 0 ? 0 : 2), decimal: true);
    if (v == null || !v.isFinite || v < 0) return;
    d.setRate(l, v);
  }

  Future<void> _save() async {
    if (_saving) return;
    if(d.mode=='cash'&&tender!=null&&(!tender!.isFinite||tender!<d.paid)){_msg(tr('Short'));return;}
    if (d.cart.isEmpty) {
      _msg(tr('Add an item first'));
      return;
    }
    if(!d.full && d.paidCtl.text.trim().isNotEmpty && !(double.tryParse(d.paidCtl.text.trim())?.isFinite ?? false)){
      _msg(tr('Check payment amount'));return;
    }
    if(!d.full && d.paidCtl.text.trim().isNotEmpty && double.tryParse(d.paidCtl.text.trim())!=d.paid){
      _msg(tr('Check payment amount'));return;
    }
    if (d.paid < 0 || d.paid > d.total) {
      _msg(tr('Payment must be between zero and the bill total.'));
      return;
    }
    if (d.due > 0 && d.cust == null) {
      _msg(tr('Select a customer for credit'));
      return;
    }
    if(d.cust!=null&&d.due>0&&d.cust!.creditLimit>0&&r2(d.cust!.balance+d.due)>d.cust!.creditLimit){
      _msg(tr('Credit limit exceeded'));return;
    }
    if(!widget.quick&&d.mode=='upi'&&d.paid>0){
      final amount=d.paid;
      if(!await verifyUpi(context,amount)||!mounted||amount!=d.paid)return;
    }
    setState(() => _saving = true);
    try {
      d.submitting=true;
      await d.beforeSubmit?.call();
      final id = await BillRepo.createBill(
        customerId: d.cust?.id,
        isGst: d.gst,
        lines: d.netLines,
        discount:d.discount, upi:0,
        paid: d.paid,
        mode: d.paid==0?'cash':d.mode,
        priceType: d.wsale ? 'wholesale' : 'retail',
        walkInName: d.cust == null ? d.walkInCtl.text : null,
      );
      if (!mounted) return;
      d.submitting=false; d.reset();
      if(widget.quick){Navigator.of(context).pop(id??'pending');return;}
      if (id == null) {
        _msg(tr('Bill pending. Do not recreate it. Check Bills after sync.'));
        Navigator.of(context).pop();
        return;
      }
      _msg(tr('Bill saved'));
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => BillPreviewScreen(billId: id)));
    } catch (e) {
      if (!mounted) return;
      d.submitting=false; d.touch();
      setState(() => _saving = false);
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Bill could not be saved')),
          content: Text(errText(e)),
          actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(tr('OK')))],
        ),
      );
    }
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .7, color: context.hint)),
      );

  Widget _line(int i, CartLine l) {
    final packs = packSummary(l.product, l.qty);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text('${i + 1}. ${l.product.name}', style: const TextStyle(fontWeight: FontWeight.w700))),
            const SizedBox(width: 8),
            Padding(padding: const EdgeInsets.only(right: 6), child: Text(money(l.amount), style: heading(16))),
          ]),
          if (packs.isNotEmpty) Text(packs, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.hint)),
          Row(children: [
            Expanded(child: Wrap(spacing: 14, crossAxisAlignment: WrapCrossAlignment.center, children: [
              InkWell(onTap: () => _editRate(l), child: Padding(padding: const EdgeInsets.symmetric(vertical: 15),
                child: Text('${money(l.rate)} / ${l.product.unit}  ✎${d.gst && l.product.gstRate > 0 ? '  · GST ${l.product.gstRate.toStringAsFixed(0)}%' : ''}',
                  style: TextStyle(color: context.accent, fontSize: 12.5, fontWeight: FontWeight.w600)))),
              InkWell(onTap: () => _discount(l), child: Padding(padding: const EdgeInsets.symmetric(vertical: 15),
                child: Text(tr('Item discount %'), style: TextStyle(fontSize: 12, color: context.good)))),
            ])),
            IconButton(tooltip: tr('Remove'), icon: const Icon(Icons.remove_circle_outline), onPressed: () => d.dec(l.product)),
            InkWell(onTap: () => _editQty(l), child: Container(constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              alignment: Alignment.center, child: Text('${l.qty}', style: heading(17)))),
            IconButton(tooltip: tr('Aur item jodo'), icon: const Icon(Icons.add_circle_outline), onPressed: () => _msg(d.add(l.product))),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if(widget.quick){
      return PopScope(canPop:!_saving,child:SafeArea(child:SingleChildScrollView(
        padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
          Row(children:[Expanded(child:Text(tr(d.gst?'GST bill':'Non-GST bill'),style:Theme.of(context).textTheme.titleLarge)),
            IconButton(onPressed:_saving?null:()=>Navigator.pop(context),tooltip:tr('Back'),icon:const Icon(Icons.close))]),
          for(final l in d.netLines)ListTile(contentPadding:EdgeInsets.zero,
            title:Text(l.product.name),subtitle:Text(['${l.qty} × ${money(l.rate)}',packSummary(l.product,l.qty)].where((t)=>t.isNotEmpty).join(' · ')),trailing:Text(money(l.amount))),
          const Divider(),
          Text(money(d.total),style:Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height:14),
          if(_saving)const LinearProgressIndicator() else ...[
            SizedBox(height:52,width:double.infinity,child:FilledButton.icon(
              onPressed:(){d.setMode('cash');_save();},icon:const Icon(Icons.payments_outlined),label:Text(tr('Cash received')))),
            const SizedBox(height:8),
            SizedBox(height:52,width:double.infinity,child:OutlinedButton.icon(
              onPressed:()async{
                d.setMode('upi');
                final paid=await showUpi(context,d.total,confirm:true);
                if(mounted&&paid==true)await _save();
              },icon:const Icon(Icons.qr_code),label:const Text('UPI QR'))),
          ],
        ]))));
    }
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        return PopScope(
          canPop: !_saving,
          child: AbsorbPointer(
            absorbing: _saving,
            child: Scaffold(
          appBar: AppBar(title: Text(tr('Review bill'))),
          bottomNavigationBar: SafeArea(child: Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            decoration: BoxDecoration(color: context.panel, border: Border(top: BorderSide(color: context.line))),
            child: Center(heightFactor: 1, child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 608),
              child: SizedBox(width: double.infinity, height: 56, child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: kRed, foregroundColor: Colors.white, shape: const StadiumBorder()),
                onPressed: _saving || d.cart.isEmpty ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: FittedBox(child: Text(_saving ? tr('Bill ban raha hai...') : '${tr('Bill banao')} ${money(d.total)}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
              )),
            )),
          )),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                _section(tr('ITEMS')),
                if (d.cart.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Column(children: [
                      Text(tr('No items left.')),
                      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Back to products'))),
                    ]),
                  )
                else ...[
                  for (var i = 0; i < d.cart.length; i++) _line(i, d.cart[i]),
                  Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.add), label: Text(tr('Aur item jodo')))),
                ],
                const Divider(height: 24),
                Row(children: [
                  Text(tr('Total'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 12),
                  Expanded(child: FittedBox(alignment: Alignment.centerRight, fit: BoxFit.scaleDown, child: Text(money(d.total), style: heading(30, color: context.accent)))),
                ]),
                if (d.gst) Text(tr('Prices include GST. CGST and SGST appear separately on the bill.'), style: TextStyle(fontSize: 12, color: context.hint)),
                TextButton.icon(onPressed:()=>_discount(),icon:const Icon(Icons.percent),
                  label:Text('${tr('Bill')} ${d.percent}%  ·  ${tr('Total saved')} ${money(d.discount)}')),
                if(d.cust!=null&&d.cust!.creditLimit>0)
                  Text('${tr("Credit limit")} · ${money(r2(d.cust!.balance+d.due))} / ${money(d.cust!.creditLimit)}',
                    style:TextStyle(color:r2(d.cust!.balance+d.due)>d.cust!.creditLimit?kRed:null)),
                _section(tr('CUSTOMER')),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const OutlineIcon(Icons.person_outline),
                    title: Text(d.cust?.name ?? tr('Walk-in customer')),
                    subtitle: Text(d.cust == null
                        ? tr('Udhar ya wholesale ke liye customer chuno')
                        : [if (d.cust!.phone != null) d.cust!.phone!, if (d.cust!.wholesale) tr('Wholesale customer'), if (d.cust!.balance > 0) '${tr('Balance due')} ${money(d.cust!.balance)}'].join(' · ')),
                    trailing: d.cust == null ? const Icon(Icons.chevron_right) : IconButton(tooltip: tr('Remove customer'), icon: const Icon(Icons.close), onPressed: () => _msg(d.setCustomer(null))),
                    onTap: _pickCustomer,
                  ),
                ),
                if (d.cust == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(
                      controller: d.walkInCtl, onChanged:(_)=>d.touch(),
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(labelText: tr('Customer ka naam (optional, bill pe chhapega)'), prefixIcon: Icon(Icons.badge_outlined), border: OutlineInputBorder(), isDense: true),
                    ),
                  ),
                if(d.cust==null) ...[
                  FutureBuilder<List<Customer>>(future:_people,builder:(_,snap){
                    final q=d.walkInCtl.text.trim().toLowerCase();
                    if(q.isEmpty || !snap.hasData) return const SizedBox.shrink();
                    return Column(children:[for(final c in snap.data!.where((c)=>c.name.toLowerCase().contains(q)||(c.phone??'').contains(q)).take(4))
                      ListTile(title:Text(c.name),subtitle:Text(c.phone??''),trailing:Text(money(c.balance)),onTap:()=>_msg(d.setCustomer(c)))]);
                  }),
                  Align(alignment:Alignment.centerLeft,child:TextButton.icon(icon:const Icon(Icons.person_add_alt),label:Text(tr('Add customer')),onPressed:()async{
                    final c=await showCustomerForm(context,initialName:d.walkInCtl.text);
                    if(mounted && c!=null) _msg(d.setCustomer(c));
                  })),
                ],
                _section(tr('BILL TYPE')),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text(tr('GST bill')), icon: OutlineIcon(Icons.receipt_long)),
                    ButtonSegment(value: false, label: Text(tr('Non-GST bill')), icon: OutlineIcon(Icons.receipt_outlined)),
                  ],
                  selected: {d.gst},
                  onSelectionChanged: (s) => _msg(d.setGst(s.first)),
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: false, label: Text(tr('Retail rate')), icon: Icon(Icons.storefront_outlined)),
                    ButtonSegment(value: true, label: Text(tr('Wholesale rate')), icon: OutlineIcon(Icons.inventory_2_outlined)),
                  ],
                  selected: {d.wsale},
                  onSelectionChanged: (s) => _msg(d.setWsale(s.first)),
                ),
                if (d.wsale) Padding(padding: EdgeInsets.only(top: 6), child: Text(tr('Items without a wholesale price use the retail price.'), style: TextStyle(fontSize: 12, color: context.hint))),
                _section(tr('PAYMENT')),
                SegmentedButton<String>(
                  showSelectedIcon:false,
                  segments:[
                    ButtonSegment(value:'cash',label:Text(tr('Cash'))),
                    const ButtonSegment(value:'upi',label:Text('UPI')),
                    ButtonSegment(value:'credit',label:Text(tr('Udhar'))),
                  ],
                  selected:{d.full?d.mode:'credit'},
                  onSelectionChanged:(v){
                    tender=null;
                    _tender.clear();
                    d.paidCtl.clear();
                    d.setMode(v.first=='upi'?'upi':'cash');
                    d.setFull(v.first!='credit');
                  }),
                if (!d.full)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: TextField(
                      controller: d.paidCtl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: tr('Abhi kitna mila (₹)'), border: OutlineInputBorder(), isDense: true),
                      onChanged: (_) => d.touch(),
                    ),
                  ),
                if (!d.full && d.due > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${tr('Balance due')}: ${money(d.due)}${d.cust == null ? '  (${tr('Select customer')})' : ''}', style: TextStyle(color: context.danger, fontWeight: FontWeight.w700)),
                  ),
                const SizedBox(height: 10),
                if(!d.full&&d.paid>0)Wrap(spacing: 8, children: [
                  for (final m in const ['cash', 'upi'])
                    ChoiceChip(label: Text(m.toUpperCase()), selected: d.mode == m, onSelected: (_) {tender=null; _tender.clear(); d.setMode(m);}),
                ]),
                if(d.mode=='cash' && d.paid>0) Wrap(spacing:6,children:[
                  for(final n in <double>{d.paid,for(final note in const [50.0,100.0,200.0,500.0,2000.0])
                      if(note>d.paid)note})
                    ActionChip(label:Text(n==d.paid?'${tr('Exact')} ${money(n)}':money(n)),onPressed:()=>setState((){
                      tender=n;
                      _tender.text=n.toStringAsFixed(n%1==0?0:2);
                    })),
                ]),
                if(d.mode=='cash' && d.paid>0) TextField(
                  controller:_tender,
                  keyboardType:const TextInputType.numberWithOptions(decimal:true),
                  onChanged:(s)=>setState(()=>tender=double.tryParse(s.trim())),
                  decoration:InputDecoration(labelText:tr('Cash tendered'),helperText:tender!=null&&tender!.isFinite?
                    '${tr(tender!>=d.paid?"Change":"Short")} · ${money((tender!-d.paid).abs())}':null)),
                if(d.mode=='upi'&&d.paid>0&&d.paid<=d.total)
                  OutlinedButton.icon(onPressed:()=>showUpi(context,d.paid),icon:const Icon(Icons.qr_code),label:Text('UPI QR · ${money(d.paid)}')),
                const SizedBox(height: 14),
                Text(tr('Offline bills stay pending on this device until the server confirms them.'), style: TextStyle(fontSize: 12, color: context.hint)),
              ]),
            ),
          ),
            ),
          ),
        );
      },
    );
  }
}
