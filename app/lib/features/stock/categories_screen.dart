import '../../data/shop_sync.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repo.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});
  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> with ShopWatch<CategoriesScreen> {
  @override
  void refreshShop() { if (!_loading) _load(); }

  List<Category> _list = [];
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
      final l = await Repo.categories();
      if (!mounted) return;
      setState(() {
        _list = l;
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

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      await _load();
    } catch (e) {
      if (mounted) _snack('Nahi hua: ${errText(e)}');
    }
  }

  Future<String?> _ask(String title, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'Naam')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
  }

  Future<void> _add() async {
    final n = await _ask('Nayi category');
    if (n == null || n.isEmpty) return;
    _run(() => Repo.addCategory(n));
  }

  Future<void> _rename(Category c) async {
    final n = await _ask('Category ka naam badlo', initial: c.name);
    if (n == null || n.isEmpty || n == c.name) return;
    _run(() => Repo.renameCategory(c.id, n));
  }

  Future<void> _delete(Category c) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${c.name} delete karein?'),
        content: const Text('Agar is category me products hain to delete nahi hoga.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Nahi')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes == true) _run(() => Repo.deleteCategory(c.id));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Category')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Category')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: const TextStyle(color: kRed))))
              : _list.isEmpty
                  ? const Center(child: Text('Abhi koi category nahi.\nNeeche + Category se add karo.', textAlign: TextAlign.center))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                      itemCount: _list.length,
                      itemBuilder: (c, i) {
                        final cat = _list[i];
                        return Card(
                          child: ListTile(
                            title: Text(cat.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(cat.visibleOnWeb ? 'Website par dikhti hai' : 'Website par hidden'),
                            leading: Switch(value: cat.visibleOnWeb, onChanged: (v) => _run(() => Repo.setCategoryVisible(cat.id, v))),
                            trailing: PopupMenuButton<String>(
                              onSelected: (v) => v == 'rename' ? _rename(cat) : _delete(cat),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'rename', child: Text('Naam badlo')),
                                PopupMenuItem(value: 'delete', child: Text('Delete')),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
