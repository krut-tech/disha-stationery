import 'package:disha_app/core/outline_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Workspace outlines stay centered at icon size in a tight tile', (tester) async {
    const tile = Key('tile');
    await tester.pumpWidget(const Center(
      child: SizedBox.square(
        key: tile,
        dimension: 52,
        child: OutlineIcon(Icons.history, size: 26),
      ),
    ));
    final drawing = find.descendant(of: find.byKey(tile), matching: find.byType(CustomPaint));
    expect(tester.getSize(drawing), const Size.square(26));
    expect(tester.getCenter(drawing), tester.getCenter(find.byKey(tile)));
  });
}
