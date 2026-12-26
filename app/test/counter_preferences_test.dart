import 'package:disha_app/core/counter_preferences.dart';
import 'package:disha_app/core/language.dart';
import 'package:disha_app/features/home/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>FlutterSecureStorage.setMockInitialValues({'unrelated':'untouched'}));
  tearDown(()=>language.value='en');

  test('Counter preferences persist and reset without weakening PIN timers',()async{
    final prefs=CounterPreferences();
    expect(prefs.idle,const Duration(minutes:5));
    expect(prefs.background,const Duration(minutes:1));
    await prefs.set(Opt.idle,'1 minute');
    await prefs.set(Opt.background,'Immediately');
    await prefs.set(Opt.printSize,'Thermal 80 mm');
    await prefs.set(Opt.pickup,'In 2 days');
    await prefs.set(Opt.stockFilter,'Low stock');
    final restored=CounterPreferences();
    await restored.load();
    expect(restored[Opt.printSize],'Thermal 80 mm');
    expect(restored[Opt.pdfSize],'A4');
    expect(restored.stockFilter,'low');
    expect(restored.pickupDay(DateTime(2026,12,31)),DateTime(2027,1,2));
    await restored.reset();
    final after=CounterPreferences();
    await after.load();
    expect(after.idle,const Duration(minutes:1));
    expect(after.background,Duration.zero);
    expect(after[Opt.printSize],'Ask every time');
    expect(after.stockFilter,'all');
    expect(await const FlutterSecureStorage().read(key:'unrelated'),'untouched');
  });

  test('Reject corrupt or unsupported choices',()async{
    for(final value in ['{','{"idle":"never","billingView":"Table"}']){
      FlutterSecureStorage.setMockInitialValues({CounterPreferences.key:value});
      final prefs=CounterPreferences();
      await prefs.load();
      expect(prefs[Opt.billingView],'Grid');
      expect(prefs.idle,const Duration(minutes:5));
      expect(()=>prefs.set(Opt.idle,'never'),throwsArgumentError);
    }
  });

  for(final code in languages.keys){
    testWidgets('Settings search respects access in $code',(tester)async{
      language.value=code;
      await tester.binding.setSurfaceSize(const Size(360,740));
      addTearDown(()=>tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(theme:code=='en'?ThemeData.light():ThemeData.dark(),
        home:SettingsScreen(onPinChanged:(){},can:(key)=>key=='billing')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField),'UPI');
      await tester.pumpAndSettle();
      expect(find.text(tr('No matching settings')),findsOneWidget);
      await tester.enterText(find.byType(TextField),tr('Printer paper'));
      await tester.pumpAndSettle();
      final paper=find.widgetWithText(ListTile,tr('Printer paper'));
      await tester.tap(paper);
      await tester.pumpAndSettle();
      expect(find.text(tr('Thermal 80 mm')),findsOneWidget);
      await tester.tap(find.text(tr('Cancel')));
      await tester.pumpAndSettle();
      expect(counterPrefs[Opt.printSize],'Ask every time');
      await tester.tap(paper);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile,tr('Thermal 80 mm')));
      await tester.pumpAndSettle();
      expect(counterPrefs[Opt.printSize],'Thermal 80 mm');
      final reopened=CounterPreferences();
      await reopened.load();
      expect(reopened[Opt.printSize],'Thermal 80 mm');
      await counterPrefs.reset();
      await tester.pumpAndSettle();
    });
  }
}
