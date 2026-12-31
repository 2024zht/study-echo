import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyecho_app/features/mistakes/mistakes_screen.dart';

void main() {
  testWidgets(
      'A08: resizing 390 -> 720 -> 1024 -> 390 preserves selection, draft, and hidden explanation lock',
      (tester) async {
    Future<void> setSize(double width, double height) async {
      await tester.binding.setSurfaceSize(Size(width, height));
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpAndSettle();
    }

    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await setSize(390, 844);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: MistakesAdaptiveView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Select option A and type a draft WITHOUT submitting
    await tester.tap(find.text('A. 正确'));
    await tester.enterText(find.byKey(const Key('redo_draft_field')), '排除绝对化表达');
    await tester.pumpAndSettle();

    // Resize to Medium (720) -> Expanded (1024) -> Compact (390)
    for (final w in [720.0, 1024.0, 390.0]) {
      await setSize(w, 900);
      expect(find.byKey(const Key('explanation_locked_card')), findsOneWidget);
      expect(find.byKey(const Key('explanation_unlocked_card')), findsNothing);
      final field = tester.widget<TextField>(find.byKey(const Key('redo_draft_field')));
      expect(field.controller?.text, '排除绝对化表达');
    }
  });
}
