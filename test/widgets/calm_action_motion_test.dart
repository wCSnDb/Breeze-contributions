import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/ui/ui.dart';

Widget _page(Widget child, {bool reduceMotion = false}) => MaterialApp(
  theme: CalmTheme.build(brightness: Brightness.light),
  home: Scaffold(
    body: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Center(child: child),
    ),
  ),
);

void main() {
  testWidgets('同一帧和收起动画期间打开另一个章节菜单只保留最新项', (tester) async {
    await tester.pumpWidget(_page(const Text('anchor')));
    final context = tester.element(find.text('anchor'));
    Future<String?> open(String label) => showCalmContextMenu<String>(
      context,
      globalPosition: const Offset(80, 80),
      entries: [CalmPopupMenuEntry.item(value: label, label: label)],
    );
    final first = open('first');
    final second = open('second');
    expect(await first, isNull);
    await tester.pumpAndSettle();
    expect(find.text('first'), findsNothing);
    await tester.tap(find.text('second'));
    final third = open('third');
    expect(await second, 'second');
    await tester.pumpAndSettle();
    expect(find.text('second'), findsNothing);
    await tester.tap(find.text('third'));
    expect(await third, 'third');
    await tester.pumpAndSettle();
    expect(find.text('third'), findsNothing);
  });

  testWidgets('loading action stays in place and enables when ready', (tester) async {
    var taps = 0;
    final activation = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 120),
    );
    addTearDown(activation.dispose);
    Widget page(bool loading) => _page(CalmButton(
      label: 'Read',
      icon: Icons.menu_book_rounded,
      variant: CalmButtonVariant.primary,
      loading: loading,
      loadingTransition: loading ? kAlwaysDismissedAnimation : activation,
      onPressed: () => taps++,
    ));
    await tester.pumpWidget(page(true));
    final button = find.byType(CalmButton);
    final rect = tester.getRect(button);
    final spinner = find.byType(CircularProgressIndicator);
    final book = find.byIcon(Icons.menu_book_rounded);
    Color background() {
      final surface = find.descendant(of: button, matching: find.byType(AnimatedContainer));
      return (tester.widget<AnimatedContainer>(surface).decoration! as BoxDecoration).color!;
    }
    final neutral = background();
    expect(spinner, findsOneWidget);
    expect(book, findsNothing);
    await tester.tap(button);
    expect(taps, 0);
    activation.forward();
    await tester.pumpWidget(page(false));
    await tester.pump(const Duration(milliseconds: 80));
    final intermediate = background();
    expect(intermediate, isNot(neutral));
    expect(spinner, findsOneWidget);
    expect(book, findsOneWidget);
    expect(tester.getRect(button), rect);
    await tester.pumpAndSettle();
    expect(background(), isNot(intermediate));
    expect(spinner, findsNothing);
    expect(tester.getRect(button), rect);
    await tester.tap(button);
    expect(taps, 1);
  });

  testWidgets('阅读模式选项按住时只轻微缩小', (tester) async {
    await tester.pumpWidget(_page(CalmFilterChip(
      label: '条漫', selected: true, onSelected: (_) {},
    )));
    final chip = find.byType(CalmFilterChip);
    final press = await tester.startGesture(tester.getCenter(chip));
    await tester.pumpAndSettle();
    final transition = find.descendant(of: chip, matching: find.byType(ScaleTransition));
    expect(tester.widget<ScaleTransition>(transition).scale.value, closeTo(0.97, 0.001));
    await press.cancel();
    await tester.pumpAndSettle();
    expect(tester.widget<ScaleTransition>(transition).scale.value, 1);
  });

  for (final iconOnly in [true, false]) {
    testWidgets('press stays down until release (iconOnly=$iconOnly)', (
      tester,
    ) async {
      var calls = 0;
      await tester.pumpWidget(
        _page(
          iconOnly
              ? CalmIconButton(
                  icon: Icons.search_rounded,
                  onPressed: () => calls++,
                )
              : CalmButton(label: 'Save', onPressed: () => calls++),
        ),
      );
      final button = find.byType(CalmPressFeedback);
      double scale() => tester
          .widget<ScaleTransition>(
            find.descendant(of: button, matching: find.byType(ScaleTransition)),
          )
          .scale
          .value;
      final press = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(scale(), closeTo(iconOnly ? 0.90 : 0.97, 0.001));
      await tester.pump(const Duration(seconds: 1));
      expect(scale(), closeTo(iconOnly ? 0.90 : 0.97, 0.001));
      expect(calls, 0);
      await press.up();
      await tester.pumpAndSettle();
      expect(scale(), 1);
      expect(calls, 1);
      final canceled = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await canceled.cancel();
      await tester.pumpAndSettle();
      expect(scale(), 1);
      expect(calls, 1);
    });
  }

  testWidgets('quick taps can interrupt and replay the press feedback', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _page(
        CalmIconButton(icon: Icons.search_rounded, onPressed: () => taps++),
      ),
    );
    final button = find.byType(CalmIconButton);
    double scale() => tester
        .widget<ScaleTransition>(
          find.descendant(of: button, matching: find.byType(ScaleTransition)),
        )
        .scale
        .value;
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    final rebound = scale();
    expect(rebound, inExclusiveRange(0.90, 1));
    await tester.tap(button);
    expect(taps, 2);
    expect(scale(), rebound);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(scale(), lessThan(rebound));
    await tester.pumpAndSettle();
    expect(scale(), 1);
  });

  testWidgets(
    'refresh completes its turn while every tap reaches the callback',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        _page(
          CalmIconButton(icon: Icons.refresh_rounded, onPressed: () => calls++),
        ),
      );
      final button = find.byType(CalmIconButton);
      double turns() => tester
          .widget<RotationTransition>(
            find.descendant(
              of: button,
              matching: find.byType(RotationTransition),
            ),
          )
          .turns
          .value;
      final press = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widget<ScaleTransition>(
              find.descendant(
                of: button,
                matching: find.byType(ScaleTransition),
              ),
            )
            .scale
            .value,
        closeTo(0.90, 0.001),
      );
      expect(turns(), 0);
      expect(calls, 0);
      await press.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final midway = turns();
      expect(midway, inExclusiveRange(0, 1));
      await tester.tap(button);
      expect(calls, 2);
      expect(turns(), midway);
      await tester.pump(const Duration(milliseconds: 220));
      expect(turns(), 1);
      await tester.pumpAndSettle();
      await tester.tap(button);
      expect(turns(), 0);
      await tester.pumpAndSettle();
      expect(turns(), 1);
    },
  );

  testWidgets(
    'conditional toolbar action scales while the trailing action stays put',
    (tester) async {
      var visible = false;
      late StateSetter update;
      const fixed = SizedBox(key: ValueKey('fixed'), width: 40, height: 40);
      await tester.pumpWidget(
        _page(
          StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return Row(
                children: [
                  const Spacer(),
                  CalmAnimatedAction(
                    child: visible
                        ? const SizedBox.square(dimension: 40)
                        : null,
                  ),
                  fixed,
                ],
              );
            },
          ),
        ),
      );
      final slot = find.byType(CalmAnimatedAction);
      final trailing = find.byKey(fixed.key!);
      final origin = tester.getTopLeft(trailing);
      expect(tester.getSize(slot).width, 0);
      update(() => visible = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getSize(slot).width, inExclusiveRange(0, 40));
      expect(
        tester
            .widget<ScaleTransition>(
              find.descendant(of: slot, matching: find.byType(ScaleTransition)),
            )
            .scale
            .value,
        inExclusiveRange(0, 1),
      );
      expect(tester.getTopLeft(trailing), origin);
      await tester.pumpAndSettle();
      expect(tester.getSize(slot).width, 40);
      update(() => visible = false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(tester.getSize(slot).width, inExclusiveRange(0, 40));
      await tester.pumpAndSettle();
      expect(tester.getSize(slot).width, 0);
      expect(tester.getTopLeft(trailing), origin);
    },
  );

  testWidgets(
    'segmented controls center both labels vertically within the pill',
    (tester) async {
      await tester.pumpWidget(
        _page(
          const DefaultTabController(
            length: 2,
            child: CalmSegmentedTabBar<int>(
              options: [
                (value: 0, label: '下载队列', icon: Icons.download),
                (value: 1, label: '已完成', icon: Icons.history),
              ],
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(CalmSegmentedTabBar<int>)).dy;
      for (final icon in [Icons.download, Icons.history]) {
        expect(tester.getCenter(find.byIcon(icon)).dy, closeTo(center, 0.01));
      }
    },
  );

  testWidgets('a sort change during a half-turn settles on the latest order', (
    tester,
  ) async {
    var reversed = true;
    await tester.pumpWidget(
      _page(
        StatefulBuilder(
          builder: (_, setState) => CalmIconButton(
            icon: Icons.north_rounded,
            turns: reversed ? 0.5 : 0,
            onPressed: () => setState(() => reversed = !reversed),
          ),
        ),
      ),
    );
    final button = find.byType(CalmIconButton);
    double turns() => tester
        .widget<RotationTransition>(
          find.descendant(
            of: button,
            matching: find.byType(RotationTransition),
          ),
        )
        .turns
        .value;
    expect(turns(), 0.5);
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midway = turns();
    expect(midway, inExclusiveRange(0, 0.5));
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(turns(), lessThan(midway));
    await tester.pumpAndSettle();
    expect(reversed, isTrue);
    expect(turns(), 0.5);
  });

  testWidgets('reduced motion still invokes the refresh action', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _page(
        CalmIconButton(icon: Icons.refresh_rounded, onPressed: () => calls++),
        reduceMotion: true,
      ),
    );
    final button = find.byType(CalmIconButton);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, 1);
    expect(
      tester
          .widget<RotationTransition>(
            find.descendant(
              of: button,
              matching: find.byType(RotationTransition),
            ),
          )
          .turns
          .value,
      0,
    );
  });

  testWidgets('speed dial can reopen mid-close and select an action once', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _page(
        CalmSpeedDial(
          label: 'Open',
          alignLeft: true,
          actions: [
            (
              label: 'Action',
              icon: Icons.check,
              onTap: () {
                calls++;
              },
            ),
          ],
        ),
      ),
    );
    final trigger = find.descendant(
      of: find.byType(CalmSpeedDial),
      matching: find.byType(CalmButton),
    );
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final transition = find
        .ancestor(
          of: find.text('Action'),
          matching: find.byType(ScaleTransition),
        )
        .first;
    expect(
      tester.widget<ScaleTransition>(transition).alignment,
      Alignment.bottomLeft,
    );
    await tester.tap(trigger);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester.widget<ScaleTransition>(transition).scale.value,
      inExclusiveRange(0.94, 1),
    );
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(find.text('Action'), findsOneWidget);
    await tester.tap(find.text('Action'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Action'), findsNothing);
  });
}
