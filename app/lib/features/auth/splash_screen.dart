import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme.dart' show logoPath;

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.animate = false});
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final motion = animate && !MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: const Color(0xff0846ac),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xffe4f3ff),
        body: Stack(fit: StackFit.expand, children: [
          const RepaintBoundary(child: CustomPaint(painter: _Paper())),
          SafeArea(child: LayoutBuilder(builder: (context, box) {
            final width = math.min(480.0, math.min(box.maxWidth * .84, box.maxHeight * .83));
            return Align(
              alignment: const Alignment(0, -.09),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: motion ? .92 : 1.0, end: 1.0),
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                builder: (_, value, child) => Transform.scale(scale: value, child: child),
                child: SizedBox(width: width, child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // Blend the white canvas of the original logo into the paper.
                  ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => const RadialGradient(
                      radius: .55, colors: [Colors.white, Colors.white, Colors.transparent],
                      stops: [0, .94, 1],
                    ).createShader(bounds),
                    child: Image.asset(logoPath, width: width * .76, height: width * .76,
                      filterQuality: FilterQuality.high, excludeFromSemantics: true),
                  ),
                  SizedBox(height: width * .03),
                  const FittedBox(fit: BoxFit.scaleDown, child: Text('Disha Stationery',
                    maxLines: 1, style: TextStyle(fontSize: 64, height: 1.12,
                      fontWeight: FontWeight.w900, letterSpacing: -2, color: Color(0xff071c4d)))),
                ])),
              ),
            );
          })),
        ]),
      ),
    );
  }
}

class _Paper extends CustomPainter {
  const _Paper();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final unit = size.shortestSide;
    canvas.drawRect(rect, Paint()..shader = const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xffcdeaff), Color(0xfff2f9ff), Color(0xffdaeeff)],
    ).createShader(rect));
    final step = (unit / 23).clamp(13.0, 26.0).toDouble();
    final grid = Paint()..strokeWidth = 0.65 ..color = const Color(0x1f387bb5);
    for (var x = w / 2 % step; x < w; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), grid);
    }
    for (var y = 0.0; y < h; y += step) {
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }
    canvas.drawRect(rect, Paint()..shader = RadialGradient(
      center: const Alignment(0, -.10), radius: .88 * h / unit,
      colors: const [Colors.white, Color(0xf2f6fbff), Color(0x00e1f4ff)],
      stops: const [0, .21, .78],
    ).createShader(rect));
    final rise = math.min(h * .26, w * .49);
    final red = Path()
      ..moveTo(w * .31, h - rise * .18)
      ..quadraticBezierTo(w * .77, h - rise * .42, w, h - rise)
      ..lineTo(w, h - rise * .78)
      ..quadraticBezierTo(w * .73, h - rise * .38, w * .31, h - rise * .18)
      ..close();
    canvas.drawPath(red, Paint()..color = const Color(0xffed1029));
    Path wave(double height, double left) => Path()
      ..moveTo(0, h - left)
      ..quadraticBezierTo(w * .61, h - rise * .17, w, h - rise * height)
      ..lineTo(w, h)..lineTo(0, h)..close();
    canvas.drawPath(wave(.77, rise * .1), Paint()..color = Colors.white);
    canvas.drawPath(wave(.67, rise * .065), Paint()..shader = const LinearGradient(
      colors: [Color(0xff0941a4), Color(0xff0063d3), Color(0xff073fa2)],
    ).createShader(rect));
  }

  @override
  bool shouldRepaint(_Paper oldDelegate) => false;
}
