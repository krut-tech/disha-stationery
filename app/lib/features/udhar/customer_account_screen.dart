import '../billing/upi.dart';
import '../../core/outline_icon.dart';
import '../../core/language.dart';
import '../../data/shop_sync.dart';
import '../../data/bill_queue.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:flutter/services.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText,Repo;
import 'customer_picker.dart';
import '../billing/bill_preview_screen.dart';
import 'khata.dart';
import 'khata_pdf.dart';

/// One customer: balance, receive payment, ledger and a copyable statement.
class CustomerAccountScreen extends StatefulWidget {
  const CustomerAccountScreen({super.key, required this.customerId});
  final String customerId;
  @override
  State<CustomerAccountScreen> createState() => _CustomerAccountScreenState();
}

class _CustomerAccountScreenState extends State<CustomerAccountScreen> with ShopWatch<CustomerAccountScreen> {
  @override
  void refreshShop() { _reload(); }

  late Future<(Customer, List<LedgerRow>)> _f = _load();

  Future<(Customer, List<LedgerRow>)> _load() async {
    return (BillRepo.customer(widget.customerId), BillRepo.ledger(widget.customerId)).wait;
  }

  void _reload() => setState(() { _f = _load(); });

  DateTimeRange? _range;
  String _filter = 'All';

  Future<void> _select(String filter) async {
    final today = DateUtils.dateOnly(DateTime.now());
    DateTimeRange? range;
    if (filter == 'Custom') {
      range = await showDateRangePicker(context: context, firstDate: DateTime(1900),
          lastDate: today, initialDateRange: _range);
      if (!mounted || range == null) return;
    } else if (filter != 'All') {
      final start = switch (filter) {
        'Week' => DateTime(today.year, today.month, today.day - today.weekday + 1),
        'Month' => DateTime(today.year, today.month),
        'Year' => DateTime(today.year),
        _ => today,
      };
      range = DateTimeRange(start: start, end: today);
    }
    setState(() {
      _filter = filter;
      _range = range;
    });
  }

  String get _period => _range == null ? tr('All dates') :
      '${fmtDate(_range!.start)} - ${fmtDate(_range!.end)}';

  Widget _line(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [Expanded(child: Text(title)), Flexible(child:
      Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600)))]));

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _due(Customer c) async {
    // -1 removes the date, 0 opens the calendar, others count days from today.
    final days = await showModalBottomSheet<int>(context: context, builder: (ctx) => SafeArea(child:
      Column(mainAxisSize: MainAxisSize.min, children: [
        for (final n in const [7, 15, 30])
          ListTile(title: Text('+$n ${tr('days')}'), onTap: () => Navigator.pop(ctx, n)),
        ListTile(leading: const Icon(Icons.calendar_today), title: Text(tr('Pick a date')), onTap: () => Navigator.pop(ctx, 0)),
        if (c.dueDate != null)
          ListTile(leading: const Icon(Icons.event_busy), title: Text(tr('Remove due date')), onTap: () => Navigator.pop(ctx, -1)),
      ])));
    if (days == null || !mounted) return;
    DateTime? date;
    if (days > 0) {
      date = DateTime.now().add(Duration(days: days));
    } else if (days == 0) {
      date = await showDatePicker(context: context, initialDate: c.dueDate ?? DateTime.now(),
          firstDate: DateTime(2000), lastDate: DateTime(2100));
      if (date == null) return;
    }
    try {
      await Supabase.instance.client.from('customers').update({
        'due_date':date?.toIso8601String().split('T').first,
      }).eq('id',c.id).select('id').single();
      if (mounted) _reload();
    } catch (e) {
      if (mounted) _msg(errText(e));
    }
  }

  Future<void> _remind(Customer c) async {
    var phone = (c.phone ?? '').replaceAll(RegExp('[^0-9]'), '');
    if (phone.length == 10) phone = '91$phone';
    if (phone.length < 11 || phone.length > 15) {
      _msg('Check phone number and country code.');
      return;
    }
    final due = c.dueDate == null ? '' : ' ${tr('Due date')}: ${fmtDate(c.dueDate!)}.';
    final text = '${tr('Hello')} ${c.name}, Disha Stationery · ${tr('Balance due')} ${money(c.balance)}.$due ${tr('Please ignore this message if already paid.')}';
    final ok = await showDialog<bool>(context: context,builder: (ctx) => AlertDialog(
      title: Text('WhatsApp +$phone'),content: Text(text),actions:[
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx,true),child: Text(tr('Open draft'))),
      ]));
    if (ok != true) return;
    try {
      if (!await launchUrl(Uri.https('wa.me','/$phone',{'text':text}),mode: LaunchMode.externalApplication)) {
        throw StateError('Unavailable');
      }
    } catch (_) {
      if (mounted) _msg('WhatsApp unavailable');
    }
  }

  late final owner=Repo.myProfile().then((p)=>p?['role']=='owner').catchError((_)=>false);
  Future<void> _reverse(Customer c,LedgerRow row)async{
    var reason='';
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(_,update)=>AlertDialog(
      title:Text(tr('Reverse payment')),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('${c.name} · ${fmtDateTime(row.createdAt)} · ${money(row.amount)}\n${tr("Balance due")} ${money(c.balance)} → ${money(r2(c.balance+row.amount))}'),
        Text(tr('Correct the ledger only. No money is transferred.')),
        TextField(maxLength:180,decoration:InputDecoration(labelText:tr('Reason')),onChanged:(v)=>update(()=>reason=v.trim())),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Back'))),
        FilledButton(onPressed:reason.length<3?null:()=>Navigator.pop(ctx,true),child:Text(tr('Confirm')))])));
    if(ok!=true||!mounted||collecting)return;
    setState(()=>collecting=true);
    try{
      await Supabase.instance.client.rpc('reverse_collection',params:{'p_id':row.id,'p_balance':c.balance,'p_reason':reason});
      ShopSync.changed();
      if(mounted)_msg(tr('Payment reversal'));
    }catch(e){if(mounted)_msg(errText(e));}
    finally{if(mounted){collecting=false;_reload();}}
  }

  bool collecting=false;
  Future<void> _receive(Customer c) async {
    if(collecting)return;
    setState(()=>collecting=true);
    try{
      final pending=await BillQueue.pending();
      if(!mounted)return;
      if(pending.values.any((p)=>(p['p_kind']=='payment'&&p['p_body']['customer']==c.id)||p['p_customer']==c.id)){
        _msg(tr('Finish sync first'));return;
      }
      await _collect(c);
    }catch(e){if(mounted)_msg(errText(e));}finally{if(mounted)setState(()=>collecting=false);}
  }
  Future<void> _collect(Customer c) async {
    final amount = TextEditingController(text: c.balance.toStringAsFixed(c.balance % 1 == 0 ? 0 : 2));
    final ref = TextEditingController();
    var mode = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${tr('Payment lo')} - ${c.name}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${tr('Balance due')}: ${money(c.balance)}', style: const TextStyle(color: kRed, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Amount received (₹)')),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final m in const ['cash', 'upi'])
                  ChoiceChip(label: Text(m.toUpperCase()), selected: mode == m, onSelected: (_) => setD(() => mode = m)),
              ]),
              if(mode=='upi')OutlinedButton.icon(icon:const Icon(Icons.qr_code),label:const Text('UPI QR'),
                onPressed:(){
                  final a=double.tryParse(amount.text.trim())??0;
                  showUpi(ctx,a>c.balance?0:a,note:'Customer payment');
                }),
              TextField(controller: ref, decoration: InputDecoration(labelText: tr('Reference / note (optional)'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Save payment'))),
          ],
        ),
      ),
    );
    final amt = double.tryParse(amount.text.trim());
    final note = ref.text.trim();
    if (ok != true || !mounted) return;
    if (amt == null || !amt.isFinite || amt <= 0 || amt > c.balance || r2(amt) != amt) {
      _msg(tr('Enter a valid amount'));
      return;
    }
    try {
      if(mode=='upi'&&(!await verifyUpi(context,amt)||!mounted))return;
      final rows=(await _f).$2;
      if(!mounted)return;
      final prior=rows.reversed.where((r)=>r.kind=='payment'&&r.amount==amt&&r.mode==mode&&
        (DateTime.now().difference(r.createdAt).inMinutes<10||note.isNotEmpty&&r.reference==note)).firstOrNull;
      if(prior!=null){
        final repeat=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:Text(tr('Similar payment found')),content:Text('${c.name} · ${money(amt)} · $mode\n${fmtDateTime(prior.createdAt)}'),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('Separate payment')))]));
        if(!mounted||repeat!=true)return;
      }
      final left = await BillRepo.receivePayment(c, amt, mode, note.isEmpty ? null : note);
      if (!mounted) return;
      if (left == null) {
        _msg('Payment pending. Do not enter twice. Check More > Sync.');
        return;
      }
      _msg(left > 0 ? '${tr('Payment saved. Balance due')} ${money(left)}' : tr('Payment saved. Balance cleared.'));
      _reload();
    } catch (e) {
      if(!mounted)return;
      if(e.toString().contains('Balance changed')){
        _reload();
        await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
          title:Text(tr('Balance changed')),content:FutureBuilder<(Customer,List<LedgerRow>)>(
            future:_f,builder:(_,s)=>Text([tr('Check history before paying again'),
              if(s.hasData)'${money(c.balance)} → ${money(s.data!.$1.balance)}',
              if(s.hasData)for(final row in s.data!.$2.reversed.where((r)=>r.kind=='payment').take(3))
                '${fmtDateTime(row.createdAt)} · ${money(row.amount)}',
              if(s.hasError)tr('Refresh')].join('\n'))),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('OK'))]));
      }else{_msg(errText(e));}
    }
  }

  Future<void> _edit(Customer c) async {
    final r = await showCustomerForm(context, edit: c);
    if (r != null && mounted) _reload();
  }

  Future<void> _copyStatement(Customer c, Khata k) async {
    final period = _period;
    ShopInfo s;
    try {
      s = await BillRepo.shop();
    } catch (_) {
      s = ShopInfo();
    }
    final w = StringBuffer()
      ..writeln('${s.name} - ${tr('Account statement')}')
      ..writeln('${tr('Customer')}: ${c.name}${c.phone != null ? ' (${c.phone})' : ''}')
      ..writeln('${tr('Date')}: ${fmtDate(DateTime.now())}')
      ..writeln('------------------------');
    w.writeln('$period | ${tr('Opening')} ${money(k.opening)}');
    for (final (r, run) in k.entries) {
      w.writeln('${fmtDate(r.createdAt)}  ${r.kind == 'bill' ? '${tr('Bill')} ${r.billNo ?? ''}' : '${tr(r.label)}${r.mode != null ? ' (${r.mode})' : ''}'}  ${r.kind == 'bill' ? '+' : '-'}${money(r.amount)}  ${tr('Balance due')} ${money(run)}');
    }
    w
      ..writeln('------------------------')
      ..writeln('${tr('Purchase')} ${money(k.purchased)} | ${tr('Received')} ${money(k.received)} | ${tr('Closing')} ${money(k.closing)}')
      ..writeln('${tr('Balance due')}: ${money(c.balance)}');
    await Clipboard.setData(ClipboardData(text: w.toString()));
    if (mounted) _msg(tr('Statement copied'));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(Customer, List<LedgerRow>)>(
      future: _f,
      builder: (context, snap) {
        if (!snap.hasData && snap.connectionState != ConnectionState.done) {
          return Scaffold(appBar: AppBar(title: Text(tr('Customer'))), body: const Center(child: CircularProgressIndicator()));
        }
        if (snap.hasError) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('Customer'))),
            body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(errText(snap.error!), style: const TextStyle(color: kRed)))),
          );
        }
        final (c, rows) = snap.data!;
        final k = Khata(rows, from: _range?.start, through: _range?.end);
        final shown = k.entries.reversed;
        final overdue = c.balance > 0 && c.dueDate != null &&
            c.dueDate!.isBefore(DateUtils.dateOnly(DateTime.now()));
        return Scaffold(
          appBar: AppBar(title: Text(c.name), actions: [
            IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(c)),
            IconButton(tooltip: tr('Statement copy'), icon: const Icon(Icons.copy), onPressed: () => _copyStatement(c, k)),
          ]),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Wrap(children: [
                  FilledButton.tonalIcon(icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(tr('Statement PDF')),
                    onPressed: () => exportKhata(context, KhataReport.statement(c, k, _period))),
                  if (c.balance > 0)
                  TextButton.icon(onPressed: () => _due(c),icon: const Icon(Icons.calendar_today),
                    label: Text(c.dueDate == null ? tr('Set due date') : '${tr('Due date')} ${fmtDate(c.dueDate!)}')),
                  if (c.balance > 0) TextButton.icon(onPressed: () => _remind(c),icon: const Icon(Icons.message), label: Text(tr('WhatsApp reminder'))),
                ]),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text([if (c.phone != null) c.phone!, if (c.wholesale) tr('Wholesale'), if (c.creditLimit > 0) 'Limit ${money(c.creditLimit)}'].join(' · '),
                          style: const TextStyle(color: Color(0xFF6B7688))),
                      const SizedBox(height: 6),
                      if ((c.address ?? '').isNotEmpty) Text(c.address!),
                      if (overdue) Text('${tr('OVERDUE')} · ${fmtDate(c.dueDate!)}', style: const TextStyle(color: kRed)),
                      if (c.creditLimit > 0) _line(tr('Available credit'), money(r2(c.creditLimit - c.balance).clamp(0, c.creditLimit))),
                      Text(tr('Outstanding balance'), style: TextStyle(fontSize: 13)),
                      Text(money(c.balance), style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: c.balance > 0 ? kRed : const Color(0xFF16A34A))),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: !collecting && c.balance > 0 ? () => _receive(c) : null,
                        icon: const Icon(Icons.currency_rupee),
                        label: Text(tr('Payment lo')),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: Text(tr('Hisaab ki history'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                  IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh)),
                ]),
                Wrap(spacing: 6, children: [
                  for (final f in ['All','Today','Week','Month','Year','Custom'])
                    ChoiceChip(label: Text(tr(f)), selected: _filter == f, onSelected: (_) => _select(f)),
                ]),
                Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
                  Text(_period, style: const TextStyle(fontWeight: FontWeight.bold)),
                  _line(tr('Opening'), money(k.opening)),
                  _line(tr('Total purchase'), money(k.purchased)),
                  _line(tr('New credit'), money(k.credit)),
                  _line(tr('Total received including checkout'), money(k.received)),
                  if (k.lastPayment != null) _line(tr('Last payment'), fmtDateTime(k.lastPayment!)),
                  const Divider(),
                  if(k.returnCredit>0)_line(tr('Return credit'),money(k.returnCredit)),
                  _line(tr('Closing balance'), money(k.closing)),
                ]))),
                const SizedBox(height: 6),
                if (shown.isEmpty) Padding(padding: EdgeInsets.all(24), child: Center(child: Text(tr('No transactions yet')))),
                FutureBuilder<bool>(future:owner,builder:(_,result){
                  if(result.data!=true)return const SizedBox.shrink();
                  final options=shown.where((e)=>e.$1.kind=='payment'&&e.$1.billId==null&&e.$1.amount>0&&e.$1.id!=null&&
                    !snap.data!.$2.any((r)=>r.reversalOf==e.$1.id)).toList();
                  if(options.isEmpty)return const SizedBox.shrink();
                  return OutlinedButton(onPressed:collecting?null:()async{
                    final row=await showModalBottomSheet<LedgerRow>(context:context,showDragHandle:true,builder:(ctx)=>
                      ListView.builder(itemCount:options.length,itemBuilder:(_,i){
                        final r=options[i].$1;
                        return ListTile(title:Text('${money(r.amount)} · ${r.mode}'),subtitle:Text('${fmtDateTime(r.createdAt)} · ${r.reference??""}'),
                          onTap:()=>Navigator.pop(ctx,r));
                      }));
                    if(row!=null&&mounted)await _reverse(c,row);
                  },child:Text(tr('Reverse payment')));
                }),
                for (final e in shown)
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      onTap: e.$1.kind == 'payment'
                        ? () => exportKhata(context, KhataReport.receipt(c, e.$1, e.$2))
                        : e.$1.billId == null ? null : () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => BillPreviewScreen(billId: e.$1.billId!))),
                      leading: OutlineIcon(e.$1.kind == 'bill' ? Icons.receipt_long : Icons.arrow_downward, color: e.$1.kind == 'bill' ? kRed : const Color(0xFF16A34A)),
                      title: Text(e.$1.kind == 'bill' ? '${tr('Bill')} ${e.$1.billNo ?? ''}' : '${tr(e.$1.label)}${e.$1.mode != null ? ' (${e.$1.mode!.toUpperCase()})' : ''}'),
                      subtitle: Text('${e.$1.kind == 'payment' ? tr('Receipt PDF') : tr('View bill')} · ${fmtDateTime(e.$1.createdAt)}${(e.$1.reference ?? '').isNotEmpty ? ' · ${e.$1.reference}' : ''}'),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${e.$1.kind == 'bill'||e.$1.amount<0 ? '+' : '-'}${money(e.$1.amount.abs())}',
                            style: TextStyle(fontWeight: FontWeight.w800, color: e.$1.kind == 'bill' ? kRed : const Color(0xFF16A34A))),
                        Text('${tr('Balance due')} ${money(e.$2)}', style: const TextStyle(fontSize: 11, color: Color(0xFF6B7688))),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
