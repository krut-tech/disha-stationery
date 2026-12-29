import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import 'export.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/models.dart' show numD;
import '../../data/ops_repo.dart';
import '../../data/repo.dart' show errText;

/// Sales, collection, GST and approximate profit for a period (India time).
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> with ShopWatch<ReportsScreen> {
  @override
  void refreshShop() { if (!_loading) _load(); }

  List<String> get _periods => ['Today','Yesterday','7 days','This month','Last month','Financial year','Custom'].map(tr).toList();
  DateTimeRange? _custom;
  int _p = 0;
  Map<String, dynamic>? _r;
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Midnight in India (UTC+5:30), expressed as a UTC instant.
  DateTime _istMidnight(int y, int m, int d) => DateTime.utc(y, m, d).subtract(const Duration(hours: 5, minutes: 30));

  (DateTime, DateTime) _range() {
    final w = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)); // wall clock in IST
    final today = _istMidnight(w.year, w.month, w.day);
    switch (_p) {
      case 0:
        return (today, today.add(const Duration(days: 1)));
      case 1:
        return (today.subtract(const Duration(days: 1)), today);
      case 2:
        return (today.subtract(const Duration(days: 6)), today.add(const Duration(days: 1)));
      case 3:
        return (_istMidnight(w.year, w.month, 1), _istMidnight(w.year, w.month + 1, 1));
      case 5: // April to March
        final year = w.month >= 4 ? w.year : w.year - 1;
        return (_istMidnight(year, 4, 1), _istMidnight(year + 1, 4, 1));
      case 6:
        final c = _custom!;
        return (_istMidnight(c.start.year, c.start.month, c.start.day),
            _istMidnight(c.end.year, c.end.month, c.end.day + 1));
      default:
        return (_istMidnight(w.year, w.month - 1, 1), _istMidnight(w.year, w.month, 1));
    }
  }

  int _request = 0;
  bool _exporting = false;

  Future<void> _export(String format) async {
    final (a,b) = _range();
    String date(DateTime time) => time.add(const Duration(hours:5,minutes:30)).toIso8601String().split('T').first;
    final label = '${date(a)} to ${date(b.subtract(const Duration(days:1)))}';
    setState(() => _exporting = true);
    try {
      if (await exportReport(_r!,label,format) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Report saved'))));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errText(e))));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final (a, b) = _range();
      final r = await OpsRepo.salesReport(a, b);
      if (!mounted || request != _request) return;
      setState(() {
        _r = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _err = errText(e);
        _loading = false;
      });
    }
  }

  Widget _kv(String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
          Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
        ]),
      );

  Widget _card(String title, List<Widget> kids) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1, color: context.hint)),
            const SizedBox(height: 6),
            ...kids,
          ]),
        ),
      );

  Widget _body() {
    final r = _r!;
    final b = Map<String, dynamic>.from(r['bills'] as Map);
    final it = Map<String, dynamic>.from(r['items'] as Map);
    final gst = (r['gst'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final top = (r['top'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final sale = numD(b['sale']);
    final paid = numD(b['paid']);
    final exp = numD(r['expenses']);
    final tWithCost = numD(it['taxable_with_cost']);
    final tAll = numD(it['taxable_all']);
    final profit = tWithCost - numD(it['cost']);
    final coverage = tAll <= 0 ? 0 : (tWithCost / tAll * 100);
    final cnt = numD(b['count']).round();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(margin:const EdgeInsets.only(bottom:12),child:Padding(padding:const EdgeInsets.all(18),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(_periods[_p],style:TextStyle(color:context.hint)),
          Text(money(sale),style:TextStyle(color:context.accent,fontSize:28,fontWeight:FontWeight.w800)),
          const SizedBox(height:8),
          LinearProgressIndicator(value:sale==0?0.0:(paid/sale).clamp(0.0,1.0).toDouble(),minHeight:8,
            color:sea,backgroundColor:const Color(0xffffced4),borderRadius:BorderRadius.circular(8)),
          const SizedBox(height:6),
          Wrap(spacing:18,children:[Text('Collected  ${money(paid)}'),Text('Credit  ${money(sale-paid)}')]),
        ]))),
      _card(tr('Sales'), [
        _kv(tr('Total sales'), money(sale), bold: true, color: context.accent),
        _kv(tr('Refunds'),money(numD(b['refunds']))),
        _kv(tr('Sales after refunds'),money(sale-numD(b['refunds']))),
        _kv(tr('Bills'), '$cnt'),
        _kv(tr('GST sales'), money(numD(b['gst_sale']))),
        _kv(tr('Non-GST sales'), money(numD(b['non_gst_sale']))),
      ]),
      _card(tr('Collections'), [
        _kv(tr('Cash'), money(numD(b['cash']))),
        _kv(tr('Online (UPI/Card/Bank)'), money(numD(b['online']))),
        _kv(tr('Total received'), money(paid), bold: true),
        _kv(tr('Credit issued this period'), money(r2(sale - paid)), color: context.danger),
      ]),
      _card(tr('Estimated profit before returns'), [
        _kv(tr('Kharcha'), money(exp), color: context.danger),
        _kv(tr('Profit before expenses'), tWithCost > 0 ? money(profit) : '—'),
        _kv(tr('Profit after expenses'), tWithCost > 0 ? money(profit - exp) : '—', bold: true),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            tWithCost > 0
                ? '${tr('Profit excludes tax and uses only items with known costs. Sales covered')} ${coverage.toStringAsFixed(0)}%'
                : tr('Enter purchase costs to see profit.'),
            style: TextStyle(fontSize: 12, color: context.hint),
          ),
        ),
      ]),
      _card(tr('GST invoices only'), [
        if (gst.isEmpty) Text(tr('No GST invoices in this period')),
        for (final g in gst) ...[
          _kv('${numD(g['rate']).toStringAsFixed(numD(g['rate']) % 1 == 0 ? 0 : 1)}% · taxable', money(numD(g['taxable']))),
          _kv('   CGST + SGST', '${money(numD(g['tax']) / 2)} + ${money(numD(g['tax']) / 2)}'),
        ],
        if (gst.isNotEmpty) ...[
          const Divider(),
          _kv(tr('Total GST'), money(gst.fold<double>(0, (s, g) => s + numD(g['tax']))), bold: true),
        ],
      ]),
      _card('HSN • GST bills', [
        for (final h in r['hsn']) ...[
          _kv("${h['hsn']} · ${h['rate']}% · Qty ${h['qty']}",money(numD(h['taxable']))),
          _kv(tr('Tax'),money(numD(h['tax']))),
        ],
      ]),
      _card(tr('TOP 10 ITEMS'), [
        if (top.isEmpty) Text(tr('No sales')),
        for (final t in top) _kv('${t['name']}  × ${numD(t['qty']).round()}', money(numD(t['amount']))),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Reports')), actions: [
        if (_exporting) const Center(child: CircularProgressIndicator())
        else if (!_loading && _err == null && _r != null)
          PopupMenuButton<String>(icon: const Icon(Icons.download),tooltip:'Export report',
            onSelected: _export,itemBuilder: (_) => const [
              PopupMenuItem(value:'pdf',child: Text('PDF')),
              PopupMenuItem(value:'xlsx',child: Text('Excel (.xlsx)')),
            ]),
        IconButton(tooltip: tr('Refresh'), onPressed: _load, icon: const Icon(Icons.refresh)),
      ]),
      body: Column(children: [
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), children: [
            for (var i = 0; i < _periods.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(_periods[i]), selected: _p == i, onSelected: (_) async {
                  if (i == 6) {
                    final picked = await showDateRangePicker(context: context,
                        firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: _custom);
                    if (picked == null || !mounted) return;
                    _custom = picked;
                  }
                  setState(() => _p = i);
                  _load();
                }),
              ),
          ]),
        ),
        Expanded(
          child: () {
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (_err != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: TextStyle(color: context.danger))));
            return _body();
          }(),
        ),
      ]),
    );
  }
}
