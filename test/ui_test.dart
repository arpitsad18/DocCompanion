import 'package:doc_companion/core/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<BuildContext> page(WidgetTester t) async {
    late BuildContext c;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: Builder(builder: (x) {
        c = x;
        return const SizedBox.expand();
      })),
    ));
    return c;
  }

  testWidgets('a message shows above an open sheet, then goes', (t) async {
    final c = await page(t);
    showModalBottomSheet<void>(context: c, builder: (_) => const SizedBox(height: 500, width: double.infinity, child: Text('Sheet')));
    await t.pumpAndSettle();
    toast(c, 'No connection');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('No connection').hitTestable(), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('No connection'), findsNothing);
  });

  testWidgets('a new message replaces the last, and Undo works once', (t) async {
    final c = await page(t);
    var undone = 0;
    toast(c, 'First');
    await t.pump(const Duration(milliseconds: 300));
    toast(c, 'Done: Repeat potassium', action: 'Undo', onAction: () => undone++);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('First'), findsNothing);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Undo'), findsNothing);
  });
}
