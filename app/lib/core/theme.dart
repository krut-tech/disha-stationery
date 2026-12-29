import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Premium palette: warm paper background, deep blue brand, red for the one main action.
const kBlue = Color(0xFF0B4AA8);
const kRed = Color(0xFFC8102E);
const kBg = Color(0xFFF4F2ED);
const ink = Color(0xFF111827);
const muted = Color(0xFF566074);
const sea = Color(0xFF0F7B4F);
const kLine = Color(0xFFE4E0D7);
const kBlueSoft = Color(0xFFE7EEFA);
const kRedSoft = Color(0xFFFDE8EA);
const kRedText = Color(0xFFA30F24);
const kGreenSoft = Color(0xFFE3F4EB);
const kAmber = Color(0xFF8A5200);
const kAmberSoft = Color(0xFFFFF1D6);
const headFont = 'SpaceGrotesk';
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
  /// A fixed tile height that grows with the phone's large-text setting.
  double tall(double base) {
    final scale = MediaQuery.textScalerOf(this).scale(14) / 14;
    return scale > 1 ? base + (scale - 1) * 110 : base;
  }
  Color get accent => night ? const Color(0xFF9DBDF5) : kBlue;
  Color get panel => Theme.of(this).colorScheme.surface;
  Color get hint => night ? const Color(0xFFA9B1C0) : muted;
  /// Error/due and success text that stays readable on dark surfaces.
  Color get danger => night ? const Color(0xFFFF9AA6) : kRed;
  Color get good => night ? const Color(0xFF6FD3A6) : sea;
  Color get line => night ? const Color(0xFF2E3540) : kLine;
  /// Soft badge background and its readable text colour.
  (Color,Color) tone(Color soft, Color strong) =>
      night ? (strong.withAlpha(70), Color.lerp(strong, Colors.white, .65)!) : (soft, strong);
}

/// Headings and money use the display font.
TextStyle heading(double size, {Color? color, FontWeight weight = FontWeight.w700}) =>
    TextStyle(fontFamily: headFont, fontFamilyFallback: const ['Inter'],
      fontSize: size, fontWeight: weight, letterSpacing: size * -.02, color: color, height: 1.15);

ThemeData buildTheme([bool dark = false]) {
  final surface = dark ? const Color(0xFF1A1F26) : Colors.white;
  final ground = dark ? const Color(0xFF101418) : kBg;
  final stroke = dark ? const Color(0xFF2E3540) : kLine;
  final text = dark ? const Color(0xFFF2F0EB) : ink;
  final soft = dark ? const Color(0xFF9DBDF5) : kBlue;
  final tint = dark ? const Color(0xFF26354F) : kBlueSoft;
  final track = dark ? const Color(0xFF252B34) : const Color(0xFFE9E5DC);
  final scheme = ColorScheme.fromSeed(seedColor:kBlue,
    brightness:dark?Brightness.dark:Brightness.light,
    primary:soft,
    onPrimary:dark?const Color(0xFF0B1B36):Colors.white,
    secondaryContainer:tint,onSecondaryContainer:soft,
    surface:surface,onSurface:text,outline:stroke,outlineVariant:stroke);
  RoundedRectangleBorder round(double r, [BorderSide side = BorderSide.none]) =>
      RoundedRectangleBorder(borderRadius:BorderRadius.circular(r),side:side);
  OutlineInputBorder field(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide(color:c,width:w));
  return ThemeData(
    useMaterial3:true,colorScheme:scheme,fontFamily:'Inter',
    scaffoldBackgroundColor:ground,
    canvasColor:surface,
    dividerColor:stroke,
    dividerTheme:DividerThemeData(color:stroke),
    textTheme:TextTheme(
      headlineMedium:heading(28,color:text),
      headlineSmall:heading(24,color:text),
      titleLarge:heading(22,color:text)),
    snackBarTheme:SnackBarThemeData(behavior:SnackBarBehavior.floating,shape:round(14)),
    pageTransitionsTheme:const PageTransitionsTheme(builders:{
      TargetPlatform.android:FadeUpwardsPageTransitionsBuilder(),
      TargetPlatform.windows:FadeUpwardsPageTransitionsBuilder(),
      TargetPlatform.iOS:FadeUpwardsPageTransitionsBuilder(),
    }),
    appBarTheme:AppBarTheme(backgroundColor:ground,surfaceTintColor:Colors.transparent,
      foregroundColor:text,centerTitle:false,elevation:0,scrolledUnderElevation:0,
      titleTextStyle:heading(21,color:text)),
    cardTheme:CardThemeData(color:surface,elevation:0,clipBehavior:Clip.antiAlias,
      surfaceTintColor:Colors.transparent,shape:round(18,BorderSide(color:stroke))),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
      minimumSize:const Size(64,44),shape:round(16),
      textStyle:const TextStyle(fontFamily:'Inter',fontSize:14,fontWeight:FontWeight.w700))),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
      backgroundColor:surface,foregroundColor:text,side:BorderSide(color:stroke),shape:round(16),
      minimumSize:const Size(64,44),
      textStyle:const TextStyle(fontFamily:'Inter',fontSize:14,fontWeight:FontWeight.w600))),
    floatingActionButtonTheme:const FloatingActionButtonThemeData(
      backgroundColor:kBlue,foregroundColor:Colors.white,elevation:3,
      extendedTextStyle:TextStyle(fontFamily:'Inter',fontSize:15,fontWeight:FontWeight.w700),
      shape:StadiumBorder()),
    chipTheme:ChipThemeData(
      shape:const StadiumBorder(),side:BorderSide(color:stroke),
      color:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?(dark?tint:ink):surface),
      checkmarkColor:Colors.white,
      labelStyle:TextStyle(fontFamily:'Inter',fontSize:13,fontWeight:FontWeight.w600,
        color:WidgetStateColor.resolveWith((states)=>
          states.contains(WidgetState.selected)?Colors.white:text))),
    segmentedButtonTheme:SegmentedButtonThemeData(style:ButtonStyle(
      backgroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?surface:track),
      foregroundColor:WidgetStateProperty.resolveWith((states)=>
        states.contains(WidgetState.selected)?soft:(dark?const Color(0xFFA9B1C0):muted)),
      side:WidgetStatePropertyAll(BorderSide(color:track,width:2)),
      shape:WidgetStatePropertyAll(round(14)),
      textStyle:const WidgetStatePropertyAll(
        TextStyle(fontFamily:'Inter',fontSize:13,fontWeight:FontWeight.w700)))),
    navigationBarTheme:NavigationBarThemeData(backgroundColor:surface,
      surfaceTintColor:Colors.transparent,height:70,indicatorColor:tint,
      labelTextStyle:WidgetStateProperty.resolveWith((states)=>TextStyle(fontFamily:'Inter',
        fontSize:11,fontWeight:FontWeight.w600,
        color:states.contains(WidgetState.selected)?soft:(dark?const Color(0xFFA9B1C0):muted)))),
    dialogTheme:DialogThemeData(backgroundColor:surface,surfaceTintColor:Colors.transparent,
      shape:round(24)),
    bottomSheetTheme:BottomSheetThemeData(backgroundColor:surface,surfaceTintColor:Colors.transparent,
      shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(24)))),
    inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:surface,
      border:field(stroke),enabledBorder:field(stroke),focusedBorder:field(soft,2)),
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
