import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:disha_app/core/outline_icon.dart';
import 'package:disha_app/core/theme.dart';

void main() {
  for (final dark in [false,true]) {
    testWidgets('Outline navigation and quick actions, dark=$dark', (tester) async {
      final theme = buildTheme(dark);
      final foreground = theme.colorScheme.onSurface;
      for (final background in [theme.navigationBarTheme.backgroundColor!,
          theme.navigationBarTheme.indicatorColor!]) {
        final a = foreground.computeLuminance() + .05;
        final b = background.computeLuminance() + .05;
        expect(a>b ? a/b : b/a, greaterThan(3));
      }
      final icons = [Icons.home_outlined, Icons.receipt_long_outlined,
        Icons.inventory_2_outlined, Icons.shopping_cart_outlined,
        Icons.grid_view_outlined, Icons.menu_book_outlined, Icons.qr_code_scanner];
      await tester.pumpWidget(MaterialApp(theme:theme,home:Scaffold(
        body:Wrap(children:[for(final icon in icons) OutlineIcon(icon,size:22)]),
      )));
      for(final element in find.byType(OutlineIcon).evaluate()){
        expect(element.size, const Size.square(22));
      }
      expect(find.byType(OutlineIcon),findsNWidgets(icons.length));
      expect(find.descendant(of:find.byType(OutlineIcon),matching:find.byType(Icon)),findsNothing);
      expect(tester.takeException(),isNull);
    });
  }
}
