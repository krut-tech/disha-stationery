import 'package:flutter/material.dart';
import '../../core/pin_store.dart';
import '../../core/theme.dart';
import 'pin_pad.dart';

const _grey = TextStyle(color: Color(0xFF6B7688), fontSize: 13);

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
      appBar: widget.onSkip == null ? AppBar(title: const Text('PIN lock')) : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(height: 12),
                const DishaLogo(size: 64),
                const SizedBox(height: 16),
                const Text('4 digit ka PIN banao', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 40),
                  child: Text(
                    'Ye PIN sirf is device par app kholne ke liye hai. Settings me kabhi bhi band kar sakte ho.',
                    textAlign: TextAlign.center,
                    style: _grey,
                  ),
                ),
                const SizedBox(height: 22),
                Text(_first == null ? 'Naya PIN daalo' : 'PIN dobara daalo', style: const TextStyle(fontWeight: FontWeight.w700)),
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
                      return 'PIN match nahi hua, dobara try karo';
                    }
                    await PinStore.setPin(pin);
                    widget.onDone();
                    return null;
                  },
                ),
                if (widget.onSkip != null)
                  TextButton(onPressed: widget.onSkip, child: const Text('Abhi nahi, baad me')),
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
  const PinLockScreen({super.key, required this.onUnlocked, required this.onForgot, this.biometric=false,this.title = 'PIN daalo'});
  final VoidCallback onUnlocked;
  final VoidCallback onForgot;
  final bool biometric;
  final String title;

  Future<void> _confirmForgot(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('PIN bhool gaye?'),
        content: const Text('Logout hoga. Phir email aur password se dobara login karke naya PIN banana padega.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nahi')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Logout')),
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
                Text(title, style: _grey),
                const SizedBox(height: 26),
                PinPad(onDone: (pin) async {
                  final r = await PinStore.verify(pin);
                  if (r.ok) {
                    onUnlocked();
                    return null;
                  }
                  if (r.left == 0) {
                    onForgot();
                    return 'Bahut galat PIN. Dobara login karo.';
                  }
                  return 'Galat PIN. ${r.left} try bache';
                }),
                const SizedBox(height: 16),
                if(biometric)FutureBuilder<bool>(future:PinStore.biometricEnabled(),builder:(_,s)=>
                  s.data!=true?const SizedBox.shrink():OutlinedButton.icon(icon:const Icon(Icons.fingerprint),
                    label:const Text('Biometric unlock'),onPressed:()async{
                      if(await PinStore.authenticateBio() && context.mounted)onUnlocked();
                    })),
                TextButton(onPressed: () => _confirmForgot(context), child: const Text('PIN bhool gaye?')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
