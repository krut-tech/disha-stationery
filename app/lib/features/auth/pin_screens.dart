import '../../core/language.dart';
import 'package:flutter/material.dart';
import '../../core/pin_store.dart';
import '../../core/theme.dart';
import 'pin_pad.dart';

TextStyle _grey(BuildContext context) => TextStyle(color: context.hint, fontSize: 13);

/// Make a new PIN (asks twice). onSkip is optional (only on the first login offer).
class PinSetScreen extends StatefulWidget {
  const PinSetScreen({super.key, required this.onDone, this.onSkip});
  final VoidCallback onDone;
  final VoidCallback? onSkip;
  @override
  State<PinSetScreen> createState() => _PinSetScreenState();
}

class _PinSetScreenState extends State<PinSetScreen> {
  String? _first;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.onSkip == null ? AppBar(title: Text(tr('PIN lock'))) : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(height: 12),
                const DishaLogo(size: 64),
                const SizedBox(height: 16),
                Text(tr('Create a 4-digit PIN'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 40),
                  child: Text(
                    tr('This PIN unlocks the app on this device. You can disable it in Settings.'),
                    textAlign: TextAlign.center,
                    style: _grey(context),
                  ),
                ),
                const SizedBox(height: 22),
                Text(_first == null ? tr('Enter a new PIN') : tr('Confirm PIN'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                PinPad(
                  key: ValueKey(_first == null),
                  onDone: (pin) async {
                    if (_first == null) {
                      setState(() => _first = pin);
                      return null;
                    }
                    if (pin != _first) {
                      setState(() => _first = null);
                      return tr('PINs do not match. Try again.');
                    }
                    await PinStore.setPin(pin);
                    widget.onDone();
                    return null;
                  },
                ),
                if (widget.onSkip != null)
                  TextButton(onPressed: widget.onSkip, child: Text(tr('Later'))),
                const SizedBox(height: 12),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ask for the existing PIN. 5 wrong tries log the user out.
class PinLockScreen extends StatelessWidget {
  const PinLockScreen({super.key, required this.onUnlocked, required this.onForgot, this.biometric=false,this.title = 'Enter PIN'});
  final VoidCallback onUnlocked;
  final VoidCallback onForgot;
  final bool biometric;
  final String title;

  Future<void> _confirmForgot(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Forgot PIN?')),
        content: Text(tr('You will be signed out. Sign in again with your email and password to set a new PIN.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('No'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Logout'))),
        ],
      ),
    );
    if (yes == true) onForgot();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const DishaLogo(size: 64),
                const SizedBox(height: 16),
                const Text('Disha Stationery', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(tr(title), style: _grey(context)),
                const SizedBox(height: 26),
                PinPad(onDone: (pin) async {
                  final r = await PinStore.verify(pin);
                  if (r.ok) {
                    onUnlocked();
                    return null;
                  }
                  if (r.left == 0) {
                    onForgot();
                    return tr('Too many incorrect attempts. Sign in again.');
                  }
                  return '${tr('Incorrect PIN. Attempts left')} ${r.left}';
                }),
                const SizedBox(height: 16),
                if(biometric)FutureBuilder<bool>(future:PinStore.biometricEnabled(),builder:(_,s)=>
                  s.data!=true?const SizedBox.shrink():OutlinedButton.icon(icon:const Icon(Icons.fingerprint),
                    label:Text(tr('Biometric unlock')),onPressed:()async{
                      if(await PinStore.authenticateBio() && context.mounted)onUnlocked();
                    })),
                TextButton(onPressed: () => _confirmForgot(context), child: Text(tr('Forgot PIN?'))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
