import '../../core/outline_icon.dart';
import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;
import 'customer_account_screen.dart';
import 'customer_picker.dart';
import 'khata_pdf.dart';

/// Udhar khata: all customers with what they owe.
class UdharScreen extends StatefulWidget {
  const UdharScreen({super.key, this.dueOnly = true, this.embedded = false});
  final bool dueOnly;
  /// Shown as a bottom tab: the shell already has the title bar.
  final bool embedded;
  @override
  State<UdharScreen> createState() => _UdharScreenState();
}

class _UdharScreenState extends State<UdharScreen> with ShopWatch<UdharScreen> {
  @override
  void refreshShop() { _reload(); }

  late Future<List<Customer>> _f = BillRepo.customers();
  late bool _dueOnly = widget.dueOnly;
  String _q = '';
  int days=0;
  DateTime? dueOn;

  void _reload() => setState(() { _f = BillRepo.customers(); });

  Future<void> _open(Customer c) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CustomerAccountScreen(customerId: c.id)));
    if (mounted) _reload();
  }

  Future<void> _add() async {
    final c = await showCustomerForm(context);
    if (c != null && mounted) _reload();
  }

  String _initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
    if (words.isEmpty) return '?';
    return words.map((w) => String.fromCharCode(w.runes.first).toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final dateActions=[
      if(dueOn!=null)TextButton(onPressed:()=>setState(()=>dueOn=null),child:Text('${fmtDate(dueOn!)} ×')),
      IconButton(tooltip:tr('Due date'),icon:const Icon(Icons.calendar_month_outlined),onPressed:()async{
        final date=await showDatePicker(context:context,initialDate:dueOn??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));
        if(date!=null&&mounted)setState((){dueOn=date;days=0;});
      })];
    return Scaffold(
      backgroundColor: widget.embedded ? Colors.transparent : null,
      appBar: widget.embedded ? null : AppBar(title: Text(tr('Udhar khata')), actions: dateActions),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt_1), label: Text(tr('Naya customer'))),
      body: FutureBuilder<List<Customer>>(
        future: _f,
        builder: (context, snap) {
          if (!snap.hasData && snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(errText(snap.error!), style: TextStyle(color: context.danger)),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _reload, child: Text(tr('Try again'))),
                ]),
              ),
            );
          }
          final all = snap.data!;
          final due = all.where((c) => c.balance > 0).fold<double>(0, (s, c) => s + c.balance);
          final q = _q.trim().toLowerCase();
          final list = all.where((c) {
            if(dueOn!=null&&(c.balance<=0||!DateUtils.isSameDay(c.dueDate,dueOn)))return false;
            if(days>0){
              final now=DateTime.now(),due=c.dueDate;
              if(due==null||c.balance<=0||DateTime(now.year,now.month,now.day).difference(DateTime(due.year,due.month,due.day)).inDays<days)return false;
            }
            if (_dueOnly && c.balance <= 0) return false;
            return q.isEmpty || c.name.toLowerCase().contains(q) || (c.phone ?? '').contains(q);
          }).toList()
            ..sort((a, b) => b.balance.compareTo(a.balance));
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(children: [
                Builder(builder: (context) {
                  final (soft, strong) = context.tone(kAmberSoft, kAmber);
                  return Container(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
                    width: double.infinity,
                    decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(22)),
                    child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('Total udhar baaki'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: strong)),
                        FittedBox(fit: BoxFit.scaleDown, child: Text(money(due), style: heading(32, color: strong))),
                        Text('${all.where((c) => c.balance > 0).length} ${tr('customers')}', style: TextStyle(color: strong, fontSize: 12, fontWeight: FontWeight.w600)),
                      ])),
                      if (widget.embedded) ...dateActions,
                      IconButton(tooltip: 'All outstanding PDF', color: strong,
                        onPressed: () => exportKhata(context, KhataReport.outstanding(all)),
                        icon: const Icon(Icons.picture_as_pdf_outlined)),
                    ]),
                  );
                }),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        decoration: InputDecoration(prefixIcon: OutlineIcon(Icons.search), hintText: tr('Naam ya phone'), border: OutlineInputBorder(), isDense: true),
                        onChanged: (v) => setState(() => _q = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(label: Text(tr('Sirf udhar')), selected: _dueOnly, onSelected: (v) => setState(() => _dueOnly = v)),
                  ]),
                ),
                SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
                  for(final d in [0,7,15,30,60])Padding(padding:const EdgeInsets.only(left:8),child:ChoiceChip(
                    selected:dueOn==null&&days==d,label:Text(d==0?tr('All dates'):'$d+ ${tr("days overdue")}'),
                    onSelected:(_)=>setState((){dueOn=null;days=d;}))),
                ])),
                Expanded(
                  child: list.isEmpty
                      ? Center(child: Text(_dueOnly ? tr('No outstanding balances') : tr('No customers')))
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                          itemCount: list.length,
                          itemBuilder: (_, i) {
                            final c = list[i];
                            final latePayment=c.balance>0 && c.dueDate!=null &&
                              c.dueDate!.isBefore(DateUtils.dateOnly(DateTime.now()));
                            final (soft, strong) = latePayment ? context.tone(kRedSoft, kRedText)
                              : c.balance > 0 ? context.tone(kBlueSoft, kBlue) : context.tone(kGreenSoft, sea);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                                leading: CircleAvatar(radius: 21, backgroundColor: soft,
                                  child: Text(_initials(c.name), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: strong))),
                                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text([if(latePayment) 'OVERDUE',if (c.dueDate != null && c.balance > 0) '${tr('Due date')} ${fmtDate(c.dueDate!)}', if (c.phone != null) c.phone!, if (c.wholesale) tr('Wholesale')].join(' · '),
                                  style: TextStyle(fontSize: 12, color: latePayment ? strong : context.hint)),
                                trailing: Text(
                                  c.balance > 0 ? money(c.balance) : tr('Clear'),
                                  style: heading(17, color: c.balance > 0 ? (latePayment ? strong : null) : strong),
                                ),
                                onTap: () => _open(c),
                              ),
                            );
                          },
                        ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}
