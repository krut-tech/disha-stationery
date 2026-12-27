import '../../core/language.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ShopSecurity extends StatefulWidget {
  const ShopSecurity({super.key, this.factor, this.onVerified});
  final String? factor;
  final VoidCallback? onVerified;

  @override
  State<ShopSecurity> createState() => _ShopSecurityState();
}

class _ShopSecurityState extends State<ShopSecurity> {
  final db = Supabase.instance.client;
  final code = TextEditingController();
  late String? factor = widget.factor;
  String? secret;
  bool busy = false;
  bool enabled = false;
  String error = '';
  List devices = [];

  @override
  void initState() {
    super.initState();
    if (widget.factor == null) _run(_load);
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    enabled = db.auth.mfa.getAuthenticatorAssuranceLevel().currentLevel == AuthenticatorAssuranceLevels.aal2;
    devices = await db.rpc('shop_devices') as List;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {busy = true; error = '';});
    try {
      await action();
    } catch (_) {
      error = 'Could not confirm. Check connection and authenticator code.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _enroll() async {
    final result = await db.auth.mfa.enroll(factorType: FactorType.totp);
    factor = result.id;
    secret = result.totp!.secret;
  }

  Future<void> _verify() async {
    await db.auth.mfa.challengeAndVerify(factorId: factor!, code: code.text.trim());
    if (!mounted) return;
    code.clear();
    secret = null;
    factor = null;
    if (widget.onVerified != null) {
      widget.onVerified!();
    } else {
      await _load();
    }
  }

  Future<void> _block(String sid) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(tr('Block this session?')),
      content: Text(tr('Shop data will require a new login on that device.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx,true), child: Text(tr('Block'))),
      ],
    ));
    if (ok != true) return;
    await db.rpc('block_shop_device',params:{'p_sid':sid});
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Account security'))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty) Text(error),
        if (factor != null) ...[
          if (secret != null) ...[
            const Text('Add Disha Stationery to your authenticator using this private setup key. Keep it secret.'),
            SelectableText(secret!),
          ],
          TextField(controller: code, keyboardType: TextInputType.number, maxLength: 6,
            decoration: InputDecoration(labelText: tr('Authenticator code'))),
          FilledButton(onPressed: busy ? null : () => _run(_verify), child: Text(tr('Verify'))),
          if (widget.factor != null)
            TextButton(onPressed: () => db.auth.signOut(), child: Text(tr('Sign out'))),
        ] else ...[
          if (enabled) Text(tr('Two-step verification active'))
          else FilledButton(onPressed: busy ? null : () => _run(_enroll), child: const Text('Enable authenticator 2FA')),
          const SizedBox(height: 24),
          Text(tr('Shop sessions'),style: TextStyle(fontSize: 20,fontWeight: FontWeight.bold)),
          for (final d in devices)
            ListTile(title: Text(d['device'].toString(),maxLines: 2,overflow: TextOverflow.ellipsis),
              subtitle: Text(DateTime.parse(d['started']).toLocal().toString()),
              trailing: d['current_device']==true ? Text(tr('This device')) :
                TextButton(onPressed: busy ? null : () => _run(() => _block(d['sid'])),child: Text(tr('Block')))),
        ],
      ]),
    );
  }
}
