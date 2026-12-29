import '../../core/ui.dart';
import '../../core/language.dart';
import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import '../../core/theme.dart';
import '../../data/ops_repo.dart';
import '../../data/repo.dart' show errText;

/// Staff list (owner only). The login is created in Supabase first, then added here.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> with ShopWatch<UsersScreen> {
  @override
  void refreshShop() { if (!_loading) _load(); }

  List<StaffRow> _rows = [];
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final r = await OpsRepo.users();
      if (!mounted) return;
      setState(() {
        _rows = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = errText(e);
        _loading = false;
      });
    }
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _add() async {
    final email = TextEditingController();
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Add staff')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('First create the user in Supabase under Authentication > Users with Auto Confirm enabled. Never share passwords in chat.'), style: TextStyle(fontSize: 12)),
          const SizedBox(height: 10),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: tr('Email'), border: OutlineInputBorder(), isDense: true)),
          const SizedBox(height: 10),
          TextField(controller: name, decoration: InputDecoration(labelText: tr('Name'), border: OutlineInputBorder(), isDense: true)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Add'))),
        ],
      ),
    );
    if (ok != true) return;
    if (email.text.trim().isEmpty) {
      _msg(tr('Enter an email address'));
      return;
    }
    try {
      await OpsRepo.addStaff(email.text, name.text);
      _load();
    } catch (e) {
      _msg('${tr('Failed')}: ${errText(e)}');
    }
  }

  Future<void> _permissions(StaffRow member) async {
    try {
      final db = Supabase.instance.client;
      final row = await db.from('profiles').select('features').eq('id',member.id).single();
      final selected = Set<String>.from(row['features']);
      if (!mounted) return;
      final save = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
        builder: (_, update) => AlertDialog(
          title: Text(member.name ?? tr('Staff access')),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,children:[
            OutlinedButton.icon(icon:const Icon(Icons.point_of_sale_outlined),label:Text(tr('Cashier preset')),
              onPressed:()=>update((){selected..clear()..addAll(['billing','credit','orders']);})),
            for (final key in const ['billing','stock','credit','orders','expenses','reports'])
              SwitchListTile(title: Text(tr(const {'billing':'Billing','stock':'Stock','credit':'Udhar','orders':'Orders','expenses':'Expenses','reports':'Reports'}[key]!)),value: selected.contains(key),
                onChanged: (v) => update(() {if (v == true) {selected.add(key);} else {selected.remove(key);}})),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx,true),child: Text(tr('Save access'))),
          ],
        )));
      if (save != true) return;
      await db.rpc('staff_features',params:{'p_user':member.id,'p_features':selected.toList()});
      if (mounted) _msg('Permissions saved. Reopen the app to refresh menus.');
    } catch (e) {
      if (mounted) _msg(errText(e));
    }
  }

  Future<void> _remove(StaffRow s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${tr('Remove')} ${s.name ?? s.email}?'),
        content: Text(tr('App access will be removed. The Supabase account will remain.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Remove'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await OpsRepo.removeStaff(s.id);
      _load();
    } catch (e) {
      _msg('${tr('Failed')}: ${errText(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Users'))),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: Text(tr('Add staff'))),
      body: () {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_err != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: TextStyle(color: context.danger))));
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 90), children: [
          for (final s in _rows)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Initials(s.name ?? s.email ?? 'User', color: s.role == 'owner' ? kBlue : sea),
                title: Text(s.name ?? s.email ?? 'User', style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Pill(s.role == 'owner' ? 'Owner' : tr('Staff'), color: s.role == 'owner' ? kBlue : sea),
                  Text(s.email ?? '', style: TextStyle(fontSize: 12, color: context.hint)),
                ])),
                trailing: s.role == 'owner' ? null : Wrap(children:[
                  IconButton(tooltip:'Permissions',icon: const Icon(Icons.tune),onPressed: () => _permissions(s)),
                  IconButton(tooltip: tr('Remove staff'), icon: const Icon(Icons.person_remove_outlined), onPressed: () => _remove(s)),
                ]),
              ),
            ),
        ]);
      }(),
    );
  }
}
