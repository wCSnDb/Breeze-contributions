import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/ui/ui.dart';

void main() {
  Future<void> pumpList(WidgetTester tester, {bool reducedMotion = false}) async {
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reducedMotion),
        child: ListView.builder(
          itemExtent: 40,
          itemCount: 100,
          itemBuilder: (_, index) => Text('Row $index'),
        ).withWindowsWheel(),
      ),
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
    await pumpList(tester, reducedMotion: true);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    await wheel(tester, 100);
    expect(position.pixels, 100);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('wrapped section counts do not pull the marker below the title', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: CalmTheme.build(brightness: Brightness.light, layoutMode: CalmLayoutMode.desktop),
      home: const Scaffold(body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 150,
          child: CalmSectionHeader(title: '章节目录', countText: '150 话 · 已读 55%'),
        ),
      )),
    ));
    final marker = find.descendant(
      of: find.byType(CalmSectionHeader),
      matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 4),
    );
    expect(tester.getCenter(marker).dy, closeTo(tester.getCenter(find.text('章节目录')).dy, 0.01));
    expect(tester.getTopLeft(find.text('150 话 · 已读 55%')).dy,
        greaterThan(tester.getTopLeft(find.text('章节目录')).dy));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
