import 'package:flutter/material.dart';

const kBlue = Color(0xFF0B4AA8);
const kRed = Color(0xFFD3142A);
const kBg = Color(0xFFF4F6FA);

ThemeData buildTheme() => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: kBlue, primary: kBlue),
      scaffoldBackgroundColor: kBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        centerTitle: false,
      ),
    );

/// Placeholder logo: replace with the real shop logo later.
class DishaLogo extends StatelessWidget {
  const DishaLogo({super.key, this.size = 72, this.light = false});
  final double size;
  final bool light;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: light ? Colors.white : kBlue,
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      child: Text(
        'D',
        style: TextStyle(
          color: light ? kBlue : Colors.white,
          fontSize: size * 0.56,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
