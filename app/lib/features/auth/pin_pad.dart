import 'package:flutter/material.dart';
import '../../core/theme.dart';

/// 4 digit PIN pad. onDone gets the PIN and returns an error text, or null if fine.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onDone});
  final Future<String?> Function(String pin) onDone;
  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  String? _err;
  bool _busy = false;

  static const _ks = TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Colors.black87);

  Future<void> _tap(String d) async {
    if (_busy || _pin.length >= 4) return;
    setState(() {
      _pin += d;
      _err = null;
    });
    if (_pin.length == 4) {
      _busy = true;
      final err = await widget.onDone(_pin);
      if (!mounted) return;
      setState(() {
        _pin = '';
        _err = err;
        _busy = false;
      });
    }
  }

  void _back() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(
          4,
          (i) => Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < _pin.length ? kBlue : Colors.transparent,
              border: Border.all(color: i < _pin.length ? kBlue : const Color(0xFFB9C3D3), width: 2),
            ),
          ),
        ),
      ),
      SizedBox(height: 28, child: Center(child: Text(_err ?? '', style: const TextStyle(color: kRed, fontSize: 13)))),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 44),
        child: GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 3,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.45,
          children: [
            for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9'])
              _Key(onTap: () => _tap(d), child: Text(d, style: _ks)),
            const SizedBox.shrink(),
            _Key(onTap: () => _tap('0'), child: const Text('0', style: _ks)),
            _Key(onTap: _back, child: const Icon(Icons.backspace_outlined)),
          ],
        ),
      ),
    ]);
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Center(child: child),
        ),
      );
}
