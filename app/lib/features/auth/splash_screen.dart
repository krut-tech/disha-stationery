import 'package:flutter/material.dart';
import '../../core/theme.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B4AA8), Color(0xFF08357A)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            Spacer(flex: 3),
            TweenAnimationBuilder<double>(tween:Tween(begin:.75,end:1.0),
              duration:const Duration(milliseconds:420),curve:Curves.easeOutCubic,
              builder:(_,v,child)=>Transform.scale(scale:v,child:child),
              child:const DishaLogo(size:104,light:true)),
            SizedBox(height: 24),
            Text('Disha Stationery', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
            SizedBox(height: 8),
            Text('Billing · Stock · Orders', style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 14)),
            Spacer(flex: 3),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 70),
              child: LinearProgressIndicator(minHeight: 5, color: Colors.white, backgroundColor: Color(0x40FFFFFF)),
            ),
            SizedBox(height: 12),
            Text('App shuru ho rahi hai...', style: TextStyle(color: Color(0xBFFFFFFF), fontSize: 12)),
            SizedBox(height: 40),
          ]),
        ),
      ),
    );
  }
}
