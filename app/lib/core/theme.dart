import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const kBlue = Color(0xFF094EAD);
const kRed = Color(0xFFD3142A);
const kBg = Color(0xFFF3F6FB);
const ink = Color(0xFF0F2346);
const muted = Color(0xFF5F7089);
const sea = Color(0xFF087B67);
const logoPath = 'assets/disha.png';
final appearance = ValueNotifier(ThemeMode.light);

Future<void> setNight(bool night) async {
  appearance.value = night ? ThemeMode.dark : ThemeMode.light;
  try {
    await const FlutterSecureStorage().write(key:'night',value:night?'1':'0');
  } catch (_) { /* The current session still uses the selected theme. */ }
}

extension Surface on BuildContext {
  bool get night => Theme.of(this).brightness == Brightness.dark;
  Color get accent => night ? const Color(0xFF94BFFF) : kBlue;
  Color get panel => Theme.of(this).colorScheme.surface;
  Color get hint => night ? const Color(0xFFB2C3DA) : muted;
  Color get line => night ? const Color(0xFF304362) : const Color(0xFFE0E7F2);
}

ThemeData buildTheme([bool dark = false]) {
  final surface = dark ? const Color(0xFF172944) : Colors.white;
  final stroke = dark ? const Color(0xFF304362) : const Color(0xFFE0E7F2);
  final scheme = ColorScheme.fromSeed(seedColor:kBlue,
    brightness:dark?Brightness.dark:Brightness.light,
    primary:dark?const Color(0xFF94BFFF):kBlue,
    surface:surface,onSurface:dark?Colors.white:ink);
  return ThemeData(
    useMaterial3:true,colorScheme:scheme,
    scaffoldBackgroundColor:dark?const Color(0xFF0C192E):kBg,
    dividerColor:stroke,
    snackBarTheme:SnackBarThemeData(behavior:SnackBarBehavior.floating,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14))),
    pageTransitionsTheme:const PageTransitionsTheme(builders:{
      TargetPlatform.android:FadeUpwardsPageTransitionsBuilder(),
      TargetPlatform.windows:FadeUpwardsPageTransitionsBuilder(),
      TargetPlatform.iOS:FadeUpwardsPageTransitionsBuilder(),
    }),
    appBarTheme:AppBarTheme(backgroundColor:surface,foregroundColor:scheme.onSurface,
      centerTitle:false,elevation:0,scrolledUnderElevation:0,
      titleTextStyle:TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:scheme.onSurface)),
    cardTheme:CardThemeData(color:surface,elevation:0,clipBehavior:Clip.antiAlias,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18),side:BorderSide(color:stroke))),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
      textStyle:const TextStyle(fontSize:14,fontWeight:FontWeight.w700))),
    navigationBarTheme:NavigationBarThemeData(backgroundColor:surface,
      height:68,indicatorColor:dark?const Color(0xff244977):const Color(0xffDFEBFF)),
    inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:surface,
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(12)),
      enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide(color:stroke))),
  );
}

class DishaLogo extends StatelessWidget {
  const DishaLogo({super.key,this.size=72,this.light=false});
  final double size;
  final bool light;
  @override
  Widget build(BuildContext context) => Semantics(label:'Disha Stationery',
    child:ClipOval(child:ColoredBox(color:Colors.white,child:Padding(
      padding:EdgeInsets.all(light?size*.06:0),
      child:Image.asset(logoPath,width:size,height:size,filterQuality:FilterQuality.medium)))));
}
