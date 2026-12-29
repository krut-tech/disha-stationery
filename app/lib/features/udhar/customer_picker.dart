import '../../core/ui.dart';
import '../../core/outline_icon.dart';
import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;

/// Bottom sheet to choose a customer (or add a new one). Returns null if closed.
Future<Customer?> pickCustomer(BuildContext context) => showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _CustomerPicker(),
    );

Future<Customer?> showCustomerForm(BuildContext context, {Customer? edit,String initialName='' }) =>
    showDialog<Customer>(context: context, builder: (_) => _CustomerFormDialog(edit: edit,initialName:initialName));

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker();
  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> with ShopWatch<_CustomerPicker> {
  @override
  void refreshShop() { setState(() { _f = BillRepo.customers(); }); }

  late Future<List<Customer>> _f = BillRepo.customers();
  String _q = '';

  Future<void> _add() async {
    final c = await showCustomerForm(context);
    if (c != null && mounted) Navigator.of(context).pop(c);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(children: [
            Expanded(child: Text(tr('Select customer'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            FilledButton.tonalIcon(onPressed: _add, icon: const Icon(Icons.person_add_alt_1), label: Text(tr('New'))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            autofocus: MediaQuery.of(context).size.width >= 700,
            decoration: InputDecoration(prefixIcon: OutlineIcon(Icons.search), hintText: tr('Naam ya phone'), border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Customer>>(
            future: _f,
            builder: (context, snap) {
              if (!snap.hasData && snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              if (snap.hasError) return Center(child: Text(errText(snap.error!), style: TextStyle(color: context.danger)));
              final list = snap.data!
                  .where((c) => _q.isEmpty || c.name.toLowerCase().contains(_q) || (c.phone ?? '').contains(_q))
                  .toList();
              if (list.isEmpty) return EmptyState(tr('No customer found'), icon: Icons.person_outline);
              return ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final c = list[i];
                  return ListTile(
                    title: Text(c.name),
                    subtitle: Text([if (c.phone != null) c.phone!, if (c.wholesale) tr('Wholesale')].join(' · ')),
                    trailing: c.balance > 0 ? Text(money(c.balance), style: TextStyle(color: context.danger, fontWeight: FontWeight.w700)) : null,
                    onTap: () => Navigator.of(context).pop(c),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _CustomerFormDialog extends StatefulWidget {
  const _CustomerFormDialog({this.edit,this.initialName=''});
  final String initialName;
  final Customer? edit;
  @override
  State<_CustomerFormDialog> createState() => _CustomerFormDialogState();
}

class _CustomerFormDialogState extends State<_CustomerFormDialog> {
  late final _name = TextEditingController(text: widget.edit?.name ?? widget.initialName);
  late final _phone = TextEditingController(text: widget.edit?.phone ?? '');
  late final _address = TextEditingController(text: widget.edit?.address ?? '');
  late final _limit = TextEditingController(
      text: (widget.edit?.creditLimit ?? 0) > 0 ? widget.edit!.creditLimit.toString() : '');
  late final _gstin = TextEditingController(text: widget.edit?.gstin ?? '');
  late bool _wholesale = widget.edit?.wholesale ?? false;
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _limit.dispose();
    _gstin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _err = tr('Enter a name'));
      return;
    }
    final digits = _phone.text.replaceAll(RegExp(r'[\s\-+()]'), '');
    if (digits.isNotEmpty && !RegExp(r'^[1-9]\d{9,14}$').hasMatch(digits)) {
      setState(() => _err = tr('Enter a 10 digit phone number'));
      return;
    }
    final gstin = _gstin.text.replaceAll(' ', '').toUpperCase();
    if (gstin.isNotEmpty && !RegExp(r'^\d{2}[A-Z]{5}\d{4}[A-Z][A-Z0-9]{3}$').hasMatch(gstin)) {
      setState(() => _err = tr('Check the 15 character GSTIN'));
      return;
    }
    final typed = _limit.text.replaceAll(RegExp(r'[,\s₹]'), '');
    final limit = typed.isEmpty ? 0.0 : double.tryParse(typed);
    if (limit == null || !limit.isFinite || limit < 0) {
      setState(() => _err = tr('Enter a valid credit limit'));
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final c = await BillRepo.saveCustomer(
        id: widget.edit?.id,
        name: _name.text,
        phone: _phone.text,
        address: _address.text,
        creditLimit: limit,
        wholesale: _wholesale,
        gstin: gstin,
      );
      if (mounted) Navigator.of(context).pop(c);
    } catch (e) {
      if (!mounted) return;
      final t = errText(e);
      setState(() {
        _saving = false;
        _err = t.contains('duplicate') ? tr('Phone number already registered') : t;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.edit == null ? tr('Naya customer') : tr('Edit customer')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _name, autofocus: widget.edit == null, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr('Name'))),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Phone (optional)'))),
          TextField(controller: _address, maxLines: 2, maxLength: 250,
              decoration: InputDecoration(labelText: tr('Address (optional)'))),
          Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(top: 8),
            child: Text(tr('Credit and pricing'), style: TextStyle(fontWeight: FontWeight.w800, color: context.accent)))),
          TextField(
            controller: _limit,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('Credit limit ₹ (blank for unlimited)')),
          ),
          TextField(controller: _gstin, maxLength: 15, textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: tr('GSTIN (optional)'))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Wholesale customer')),
            value: _wholesale,
            onChanged: (v) => setState(() => _wholesale = v),
          ),
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: TextStyle(color: context.danger))),
        ]),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? tr('Saving…') : tr('Save'))),
      ],
    );
  }
}
