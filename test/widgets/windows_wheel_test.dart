import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/ui/components/calm_scroll.dart';

void main() {
  Future<void> pumpList(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => ListView.builder(
          itemExtent: 40,
          itemCount: 100,
          itemBuilder: (_, index) => Text('Row $index'),
        ),
      ).withWindowsWheel(),
    ));
  }

  Future<void> wheel(WidgetTester tester, double amount) async {
    await tester.sendEventToBinding(PointerScrollEvent(
      position: tester.getCenter(find.byType(ListView)),
      scrollDelta: Offset(0, amount),
      kind: PointerDeviceKind.mouse,
    ));
    await tester.pump();
  }

  testWidgets('wheel input accumulates and reverses from the visible position', (tester) async {
    await pumpList(tester);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    await wheel(tester, 100);
    await tester.pump(const Duration(milliseconds: 45));
    expect(position.pixels, inExclusiveRange(0, 100));
    await wheel(tester, 100);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(200, 0.01));

    await wheel(tester, 100);
    await tester.pump(const Duration(milliseconds: 45));
    final before = position.pixels;
    await wheel(tester, -40);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(before - 40, 0.01));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('reduced motion preserves immediate wheel scrolling', (tester) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    await pumpList(tester);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    await wheel(tester, 100);
    expect(position.pixels, 100);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('other platforms keep native wheel handling', (tester) async {
    await pumpList(tester);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    await wheel(tester, 100);
    expect(position.pixels, 100);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
