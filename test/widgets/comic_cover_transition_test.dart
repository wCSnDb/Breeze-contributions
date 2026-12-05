import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/config/router/router.gr.dart';
import 'package:zephyr/type/enum.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/widgets/comic_cover_transition.dart';

void main() {
  for (final sourceSurvives in [true, false]) {
    testWidgets('封面直线移动并遮住底栏，返回时来源仍在=$sourceSurvives', (tester) async {
      var available = true;
      final navigator = GlobalKey<NavigatorState>();
      const image = AssetImage('asset/image/assets/default_cover.png');
      const start = Rect.fromLTWH(12, 362, 90, 120);
      const end = Rect.fromLTWH(160, 68, 165, 220);
      final flight = ComicCoverFlight(
        image: image,
        start: start,
        sourceBounds: () => available ? start : null,
        radius: 10,
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: CalmTheme.build(brightness: Brightness.light),
          home: const Scaffold(
            bottomNavigationBar: SizedBox(height: 56, child: Text('书架')),
          ),
        ),
      );
      final bottom = tester.getCenter(find.text('书架'));
      navigator.currentState!.push(
        PageRouteBuilder<void>(
          settings: RouteSettings(
            arguments: ComicInfoRouteArgs(
              comicId: '1',
              from: 'test',
              type: ComicEntryType.normal,
              coverFlight: flight,
            ),
          ),
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          transitionsBuilder: comicCoverPageTransitions,
          pageBuilder: (context, _, _) => Stack(
            children: [
              Positioned.fromRect(
                rect: end,
                child: flight.destination(
                  context,
                  const ColoredBox(color: Colors.blue),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      final moving = find.byWidgetPredicate(
        (widget) => widget is Image && widget.image == image,
      );
      void checkMidpoint() {
        final rect = tester.getRect(moving);
        final expected = Rect.lerp(
          start,
          end,
          Curves.easeInOutCubic.transform(.5),
        )!;
        expect(rect.left, closeTo(expected.left, 1));
        expect(rect.top, closeTo(expected.top, 1));
        expect(rect.width, closeTo(expected.width, 1));
        final background = tester.element(moving).calm.bg;
        final shield = find.ancestor(
          of: moving,
          matching: find.byWidgetPredicate(
            (widget) => widget is ColoredBox && widget.color == background,
          ),
        );
        expect(tester.getRect(shield.first).contains(bottom), isTrue);
      }

      checkMidpoint();
      await tester.pumpAndSettle();
      expect(moving, findsNothing);
      available = sourceSurvives;
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      if (sourceSurvives) {
        checkMidpoint();
      } else {
        expect(moving, findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.text('书架'), findsOneWidget);
    });
  }
}
