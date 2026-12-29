import 'package:flutter/material.dart';
import 'outline_icon.dart';
import 'theme.dart';

/// Shared pieces so every screen looks the same.

/// A short word on a soft colour: order status, bill due, role.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = kBlue});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final (soft, strong) = context.tone(Color.alphaBlend(color.withAlpha(30), Colors.white), color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: strong, fontWeight: FontWeight.w700, fontSize: 12)),
    );
  }
}

/// The number that matters on a screen, on top of its list.
class SummaryCard extends StatelessWidget {
  const SummaryCard({super.key, required this.label, required this.value, this.note,
    this.color = kBlue, this.trailing, this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 10)});
  final String label, value;
  final String? note;
  final Color color;
  final Widget? trailing;
  final EdgeInsets margin;
  @override
  Widget build(BuildContext context) {
    final (soft, strong) = context.tone(Color.alphaBlend(color.withAlpha(28), Colors.white), color);
    return Container(
      width: double.infinity,
      margin: margin,
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(22)),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: strong, fontSize: 13, fontWeight: FontWeight.w600)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: heading(30, color: strong))),
          if (note != null) Text(note!, style: TextStyle(color: strong, fontSize: 12, fontWeight: FontWeight.w600)),
        ])),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// Initials in a soft circle, for people.
class Initials extends StatelessWidget {
  const Initials(this.name, {super.key, this.color = kBlue});
  final String name;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
    final text = words.map((w) => String.fromCharCode(w.runes.first).toUpperCase()).join();
    final (soft, strong) = context.tone(Color.alphaBlend(color.withAlpha(28), Colors.white), color);
    return CircleAvatar(radius: 21, backgroundColor: soft,
      child: Text(text.isEmpty ? '?' : text, style: TextStyle(color: strong, fontSize: 14, fontWeight: FontWeight.w700)));
  }
}

/// What an empty list shows instead of a lone line of text.
class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key, this.icon = Icons.inventory_2_outlined, this.action});
  final String text;
  final IconData icon;
  /// What to do next, when there is something to do.
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final (soft, strong) = context.tone(kBlueSoft, kBlue);
    return Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 64, height: 64, alignment: Alignment.center,
        decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(20)),
        child: OutlineIcon(icon, size: 30, color: strong)),
      const SizedBox(height: 14),
      Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.hint, fontSize: 14, fontWeight: FontWeight.w600)),
      if (action != null) Padding(padding: const EdgeInsets.only(top: 14), child: action!),
    ])));
  }
}
