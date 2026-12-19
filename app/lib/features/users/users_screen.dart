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
        title: const Text('Staff jodo'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Pehle Supabase > Authentication > Users me is email ka user banao (Auto Confirm ON), phir yahan jodo. Password kisi ko chat me mat bhejo.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 10),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder(), isDense: true)),
          const SizedBox(height: 10),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Naam', border: OutlineInputBorder(), isDense: true)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Jodo')),
        ],
      ),
    );
    if (ok != true) return;
    if (email.text.trim().isEmpty) {
      _msg('Email likho');
      return;
    }
    try {
      await OpsRepo.addStaff(email.text, name.text);
      _load();
    } catch (e) {
      _msg('Nahi hua: ${errText(e)}');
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
          title: Text(member.name ?? 'Staff access'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,children:[
            for (final key in const ['billing','stock','credit','orders','expenses','reports'])
              SwitchListTile(title: Text(key.toUpperCase()),value: selected.contains(key),
                onChanged: (v) => update(() {if (v == true) {selected.add(key);} else {selected.remove(key);}})),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx,true),child: const Text('Save access')),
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
        title: Text('${s.name ?? s.email} ko hata dein?'),
        content: const Text('Wo app me kaam nahi kar payega. Uska login Supabase me rahega.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Nahi')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Haan, hata do')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await OpsRepo.removeStaff(s.id);
      _load();
    } catch (e) {
      _msg('Nahi hua: ${errText(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Users')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Staff jodo')),
      body: () {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_err != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: const TextStyle(color: kRed))));
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 90), children: [
          for (final s in _rows)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: CircleAvatar(child: Icon(s.role == 'owner' ? Icons.verified_user_outlined : Icons.person_outline)),
                title: Text(s.name ?? s.email ?? 'User', style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('${s.email ?? ''} · ${s.role == 'owner' ? 'Owner' : 'Staff'}'),
                trailing: s.role == 'owner' ? null : Wrap(children:[
                  IconButton(tooltip:'Permissions',icon: const Icon(Icons.tune),onPressed: () => _permissions(s)),
                  IconButton(icon: const Icon(Icons.person_remove_outlined), onPressed: () => _remove(s)),
                ]),
              ),
            ),
        ]);
      }(),
    );
  }
}
