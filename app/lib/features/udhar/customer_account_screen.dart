import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:flutter/services.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;
import 'customer_picker.dart';

/// One customer: balance, receive payment, ledger and a copyable statement.
class CustomerAccountScreen extends StatefulWidget {
  const CustomerAccountScreen({super.key, required this.customerId});
  final String customerId;
  @override
  State<CustomerAccountScreen> createState() => _CustomerAccountScreenState();
}

class _CustomerAccountScreenState extends State<CustomerAccountScreen> {
  late Future<(Customer, List<LedgerRow>)> _f = _load();

  Future<(Customer, List<LedgerRow>)> _load() async {
    return (BillRepo.customer(widget.customerId), BillRepo.ledger(widget.customerId)).wait;
  }

  void _reload() => setState(() => _f = _load());

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _due(Customer c) async {
    final date = await showDatePicker(context: context, initialDate: c.dueDate ?? DateTime.now(),
        firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (date == null) return;
    try {
      await Supabase.instance.client.from('customers').update({
        'due_date':date.toIso8601String().split('T').first,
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
    final due = c.dueDate == null ? '' : ' Due date: ${fmtDate(c.dueDate!)}.';
    final text = 'Namaste ${c.name}, Disha Stationery par ${money(c.balance)} baaki hai.$due Agar payment ho gaya hai to please ignore karein.';
    final ok = await showDialog<bool>(context: context,builder: (ctx) => AlertDialog(
      title: Text('WhatsApp +$phone'),content: Text(text),actions:[
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx,true),child: const Text('Open draft')),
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

  Future<void> _receive(Customer c) async {
    final amount = TextEditingController(text: c.balance.toStringAsFixed(c.balance % 1 == 0 ? 0 : 2));
    final ref = TextEditingController();
    var mode = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Payment lo - ${c.name}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Baaki: ${money(c.balance)}', style: const TextStyle(color: kRed, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Kitna mila (₹)'),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final m in const ['cash', 'upi', 'card', 'bank'])
                  ChoiceChip(label: Text(m.toUpperCase()), selected: mode == m, onSelected: (_) => setD(() => mode = m)),
              ]),
              TextField(controller: ref, decoration: const InputDecoration(labelText: 'Reference / note (optional)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Payment save')),
          ],
        ),
      ),
    );
    final amt = double.tryParse(amount.text.trim());
    final note = ref.text.trim();
    if (ok != true || !mounted) return;
    if (amt == null || amt <= 0) {
      _msg('Sahi amount daalo');
      return;
    }
    try {
      final left = await BillRepo.receivePayment(c, amt, mode, note.isEmpty ? null : note);
      if (!mounted) return;
      if (left == null) {
        _msg('Payment pending. Do not enter twice. Check More > Sync.');
        return;
      }
      _msg(left > 0 ? 'Payment save. Ab baaki ${money(left)}' : 'Payment save. Hisaab clear!');
      _reload();
    } catch (e) {
      if (mounted) _msg(errText(e));
    }
  }

  Future<void> _edit(Customer c) async {
    final r = await showCustomerForm(context, edit: c);
    if (r != null && mounted) _reload();
  }

  Future<void> _copyStatement(Customer c, List<LedgerRow> rows) async {
    ShopInfo s;
    try {
      s = await BillRepo.shop();
    } catch (_) {
      s = ShopInfo();
    }
    final w = StringBuffer()
      ..writeln('${s.name} - Udhar statement')
      ..writeln('Customer: ${c.name}${c.phone != null ? ' (${c.phone})' : ''}')
      ..writeln('Date: ${fmtDate(DateTime.now())}')
      ..writeln('------------------------');
    var run = 0.0;
    for (final r in rows) {
      run = r2(run + (r.kind == 'bill' ? r.amount : -r.amount));
      w.writeln('${fmtDate(r.createdAt)}  ${r.kind == 'bill' ? 'Bill ${r.billNo ?? ''}' : 'Payment${r.mode != null ? ' (${r.mode})' : ''}'}  ${r.kind == 'bill' ? '+' : '-'}${money(r.amount)}  baaki ${money(run)}');
    }
    w
      ..writeln('------------------------')
      ..writeln('Abhi baaki: ${money(c.balance)}');
    await Clipboard.setData(ClipboardData(text: w.toString()));
    if (mounted) _msg('Statement text copy ho gaya');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(Customer, List<LedgerRow>)>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Scaffold(appBar: AppBar(title: const Text('Customer')), body: const Center(child: CircularProgressIndicator()));
        }
        if (snap.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Customer')),
            body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(errText(snap.error!), style: const TextStyle(color: kRed)))),
          );
        }
        final (c, rows) = snap.data!;
        // Running balance, oldest to newest, then shown newest first.
        var run = 0.0;
        final withBal = <(LedgerRow, double)>[];
        for (final r in rows) {
          run = r2(run + (r.kind == 'bill' ? r.amount : -r.amount));
          withBal.add((r, run));
        }
        final shown = withBal.reversed.toList();
        return Scaffold(
          appBar: AppBar(title: Text(c.name), actions: [
            IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(c)),
            IconButton(tooltip: 'Statement copy', icon: const Icon(Icons.copy), onPressed: () => _copyStatement(c, rows)),
          ]),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                if (c.balance>0) Wrap(children: [
                  TextButton.icon(onPressed: () => _due(c),icon: const Icon(Icons.calendar_today),
                    label: Text(c.dueDate == null ? 'Set due date' : 'Due ${fmtDate(c.dueDate!)}')),
                  TextButton.icon(onPressed: () => _remind(c),icon: const Icon(Icons.message), label: const Text('WhatsApp reminder')),
                ]),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text([if (c.phone != null) c.phone!, if (c.wholesale) 'Wholesale', if (c.creditLimit > 0) 'Limit ${money(c.creditLimit)}'].join(' · '),
                          style: const TextStyle(color: Color(0xFF6B7688))),
                      const SizedBox(height: 6),
                      const Text('Udhar baaki', style: TextStyle(fontSize: 13)),
                      Text(money(c.balance), style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: c.balance > 0 ? kRed : const Color(0xFF16A34A))),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: c.balance > 0 ? () => _receive(c) : null,
                        icon: const Icon(Icons.currency_rupee),
                        label: const Text('Payment lo'),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Hisaab ki history', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                if (shown.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Abhi koi len-den nahi'))),
                for (final e in shown)
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      leading: Icon(e.$1.kind == 'bill' ? Icons.receipt_long : Icons.arrow_downward, color: e.$1.kind == 'bill' ? kRed : const Color(0xFF16A34A)),
                      title: Text(e.$1.kind == 'bill' ? 'Bill ${e.$1.billNo ?? ''}' : 'Payment${e.$1.mode != null ? ' (${e.$1.mode!.toUpperCase()})' : ''}'),
                      subtitle: Text('${fmtDateTime(e.$1.createdAt)}${(e.$1.reference ?? '').isNotEmpty ? ' · ${e.$1.reference}' : ''}'),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${e.$1.kind == 'bill' ? '+' : '-'}${money(e.$1.amount)}',
                            style: TextStyle(fontWeight: FontWeight.w800, color: e.$1.kind == 'bill' ? kRed : const Color(0xFF16A34A))),
                        Text('baaki ${money(e.$2)}', style: const TextStyle(fontSize: 11, color: Color(0xFF6B7688))),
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
