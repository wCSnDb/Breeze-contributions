import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zephyr/cubit/plugin_registry_cubit.dart';
import 'package:zephyr/page/comic_info/widgets/particulars.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/config/router/router.gr.dart';
import 'package:zephyr/type/enum.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/widgets/comic_cover_transition.dart';

void main() {
  testWidgets('慢加载首帧使用卡片标题、来源和已有信息，图片尚未解码也能预填', (tester) async {
    final preview = ComicCoverFlight(title: '海岸线', details: ['林木', '12 话']);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => PluginRegistryCubit(),
          child: Scaffold(
            body: ComicParticularsWidget(
              comicInfo: null,
              from: 'library',
              type: ComicEntryType.normal,
              coverFlight: preview,
            ),
          ),
        ),
      ),
    );
    expect(find.text('海岸线'), findsOneWidget);
    expect(find.text('library'), findsOneWidget);
    expect(find.text('林木'), findsOneWidget);
    expect(find.text('12 话'), findsOneWidget);
    expect(find.byType(CalmSkeletonBox), findsWidgets);
    expect(preview.canFly, isFalse);
  });

  for (final (sourceSurvives, imageReady) in [
    (true, true),
    (true, false),
    (false, true),
  ]) {
    testWidgets('封面直线移动，图片已加载=$imageReady，返回来源仍在=$sourceSurvives', (tester) async {
      var available = true;
      final navigator = GlobalKey<NavigatorState>();
      const image = AssetImage('asset/image/assets/default_cover.png');
      const start = Rect.fromLTWH(12, 502, 90, 120);
      const viewport = Rect.fromLTRB(0, 48, 800, 544);
      const end = Rect.fromLTWH(160, 24, 165, 220);
      final pending = Completer<ImageProvider?>();
      final flight = ComicCoverFlight(
        image: imageReady ? image : null,
        pendingImage: imageReady ? null : pending.future,
        start: start,
        sourceBounds: () => available ? start : null,
        radius: 10,
        sourceViewport: viewport,
        foreground: const Text('卡片标题'),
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
      // Navigator 先在 offstage 测量目标，下一帧才开始绘制转场。
      await tester.pump(const Duration(milliseconds: 1));
      final caption = find.text('卡片标题');
      final captionOpacity = find
          .ancestor(of: caption, matching: find.byType(Opacity))
          .first;
      expect(tester.widget<Opacity>(captionOpacity).opacity, closeTo(1, .01));
      final startClip = find
          .ancestor(of: caption, matching: find.byType(ClipRect))
          .first;
      ClipRect currentClip() => tester.widget<ClipRect>(startClip);
      expect(currentClip().clipBehavior, Clip.hardEdge);
      expect(
        currentClip().clipper!.getClip(tester.getSize(startClip)).bottom,
        viewport.bottom,
      );
      await tester.pump(const Duration(milliseconds: 159));
      final moving = find.byType(ComicCoverPreview);
      void checkMidpoint({required bool returning}) {
        final rect = tester.getRect(moving);
        final progress = (rect.left - start.left) / (end.left - start.left);
        expect(progress, inInclusiveRange(returning ? .1 : .55, returning ? .45 : .9));
        final expected = Rect.lerp(start, end, progress)!;
        expect(rect.top, closeTo(expected.top, 1));
        expect(rect.width, closeTo(expected.width, 1));
        expect(
          tester.widget<Opacity>(captionOpacity).opacity,
          closeTo(1 - progress, .01),
        );
        expect(
          currentClip().clipBehavior,
          rect.bottom > viewport.bottom ? Clip.hardEdge : Clip.none,
        );
        expect(find.text('书架'), findsOneWidget);
      }

      checkMidpoint(returning: false);
      if (!imageReady) {
        expect(find.byIcon(Icons.auto_stories_outlined), findsOneWidget);
        final before = tester.getRect(moving);
        pending.complete(image);
        await tester.pump();
        await tester.pump();
        expect(
          find.byWidgetPredicate((w) => w is Image && w.image == image),
          findsOneWidget,
        );
        expect(tester.getRect(moving), before);
      }
      await tester.pump(const Duration(milliseconds: 140));
      expect(tester.getRect(moving).top, lessThan(viewport.top));
      expect(currentClip().clipBehavior, Clip.none);
      await tester.pumpAndSettle();
      expect(moving, findsNothing);
      available = sourceSurvives;
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      if (sourceSurvives) {
        checkMidpoint(returning: true);
        await tester.pump(const Duration(milliseconds: 140));
        expect(tester.getRect(moving).bottom, greaterThan(viewport.bottom));
        expect(currentClip().clipBehavior, Clip.hardEdge);
      } else {
        expect(moving, findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.text('书架'), findsOneWidget);
    });
  }
}
