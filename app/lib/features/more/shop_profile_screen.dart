import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/bill_models.dart';
import '../../data/bill_repo.dart';
import '../../data/repo.dart' show errText;

/// Shop name, address, phone and GSTIN printed on bills. Only the owner can save.
class ShopProfileScreen extends StatefulWidget {
  const ShopProfileScreen({super.key});
  @override
  State<ShopProfileScreen> createState() => _ShopProfileScreenState();
}

class _ShopProfileScreenState extends State<ShopProfileScreen> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _gstin = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    _gstin.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await BillRepo.shop();
      _name.text = s.name;
      _address.text = s.address;
      _phone.text = s.phone;
      _gstin.text = s.gstin;
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _err = errText(e);
        });
      }
    }
  }

  Future<void> _save() async {
    final g = _gstin.text.trim().toUpperCase();
    if (g.isNotEmpty && g.length != 15) {
      setState(() => _err = 'GSTIN 15 character ka hota hai');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await BillRepo.saveShop(ShopInfo(
        name: _name.text.trim().isEmpty ? 'Disha Stationery' : _name.text.trim(),
        address: _address.text.trim(),
        phone: _phone.text.trim(),
        gstin: g,
      ));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Shop info save ho gayi')));
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _err = 'Save nahi hua (sirf owner badal sakta hai): ${errText(e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Shop info')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  const Text('Ye details bill par chhapti hain.', style: TextStyle(color: Color(0xFF6B7688))),
                  const SizedBox(height: 12),
                  TextField(controller: _name, decoration: const InputDecoration(labelText: 'Shop ka naam', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: _address, maxLines: 2, decoration: const InputDecoration(labelText: 'Address', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: _gstin, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'GSTIN (GST bill ke liye)', border: OutlineInputBorder())),
                  if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: const TextStyle(color: kRed))),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Save ho raha...' : 'Save')),
                ]),
              ),
            ),
    );
  }
}
