import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zephyr/cubit/plugin_registry_cubit.dart';
import 'package:zephyr/page/comic_info/widgets/particulars.dart';
import 'package:zephyr/page/comic_info/widgets/cover.dart' show DetailCoverReveal;
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/type/enum.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/widgets/comic_cover_transition.dart';

void main() {
  for (final cached in [true, false]) {
    testWidgets('详情封面在解码和路由入场都完成后短暂叠化，缓存=$cached', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final ready = ValueNotifier(cached);
      addTearDown(ready.dispose);
      const image = ColoredBox(key: ValueKey('detail-cover'), color: Colors.blue);
      const preview = ColoredBox(key: ValueKey('thumbnail'), color: Colors.red);
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold()));
      navigator.currentState!.push(PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 250),
        allowSnapshotting: false,
        pageBuilder: (_, _, _) => ValueListenableBuilder<bool>(
          valueListenable: ready,
          builder: (_, loaded, _) => DetailCoverReveal(preview: preview, ready: loaded, child: image),
        ),
      ));
      double opacity() {
        if (find.byWidget(image).evaluate().isEmpty) return 0;
        return tester.widget<Opacity>(
          find.ancestor(of: find.byWidget(image), matching: find.byType(Opacity)).first,
        ).opacity;
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 160));
      expect(opacity(), 0);
      await tester.pump(const Duration(milliseconds: 100));
      if (!cached) {
        await tester.pump(const Duration(milliseconds: 200));
        expect(opacity(), 0);
        ready.value = true;
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 50));
      expect(opacity(), inExclusiveRange(0, 1));
      expect(find.byWidget(preview), findsOneWidget);
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      expect(find.byWidget(preview), findsNothing);
    });
  }

  testWidgets('慢加载首帧显示卡片标题和来源，以占位块预留封面和标签', (tester) async {
    final preview = ComicCoverFlight(title: '海岸线');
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
    expect(find.byType(CalmSkeletonBox), findsNWidgets(3));
    expect(preview.canFly, isFalse);
  });

  testWidgets('阅读器进出时详情封面留在原位', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final flight = ComicCoverFlight(start: const Rect.fromLTWH(0, 100, 90, 120));
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold()));
    navigator.currentState!.push(MaterialPageRoute<void>(
      allowSnapshotting: false,
      builder: (_) => ComicCoverTransition(
        flight: flight,
        child: const Scaffold(body: Text('详情')),
      ),
    ));
    await tester.pumpAndSettle();
    navigator.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('阅读器')),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ComicCoverPreview), findsNothing);
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ComicCoverPreview), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('详情'), findsOneWidget);
  });

  for (final detailOutside in [true, false]) {
    testWidgets('离屏封面沿原方向经过边缘，详情端离屏=$detailOutside', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      const source = Rect.fromLTWH(50, 300, 90, 120);
      const detail = Rect.fromLTWH(280, 60, 160, 210);
      const outside = Offset(2000, -2400);
      final destination = ValueNotifier(detail);
      var currentSource = source;
      final flight = ComicCoverFlight(start: source, sourceBounds: () => currentSource);
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold()));
      navigator.currentState!.push(PageRouteBuilder<void>(
        reverseTransitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (context, _, _) => ComicCoverTransition(
          flight: flight,
          child: ValueListenableBuilder<Rect>(
            valueListenable: destination,
            builder: (_, rect, _) => Stack(children: [
              Positioned.fromRect(rect: rect, child: flight.destination(context, const SizedBox.expand())),
            ]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      if (detailOutside) {
        destination.value = detail.shift(outside);
      } else {
        currentSource = source.shift(outside);
      }
      await tester.pump();
      navigator.currentState!.pop();
      await tester.pump();
      final moving = find.byType(ComicCoverPreview);
      final screen = Offset.zero & tester.getSize(find.byType(Navigator));
      await tester.pump(const Duration(milliseconds: 16));
      final first = tester.getRect(moving);
      await tester.pump(const Duration(milliseconds: 144));
      final middle = tester.getRect(moving);
      expect(screen.overlaps(middle), isTrue);
      expect(middle.center.dy, detailOutside ? greaterThan(first.center.dy) : lessThan(first.center.dy));
      await tester.pump(const Duration(milliseconds: 150));
      final edge = detailOutside ? first : tester.getRect(moving);
      expect(edge.bottom.abs() < 45 || (edge.left - screen.right).abs() < 45, isTrue);
      await tester.pumpAndSettle();
      destination.dispose();
    });
  }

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
      final obstacles = <ComicCoverObstacleBounds>[];
      final flight = ComicCoverFlight(
        image: imageReady ? image : null,
        pendingImage: imageReady ? null : pending.future,
        start: start,
        sourceBounds: () => available ? start : null,
        radius: 10,
        sourceViewport: viewport,
        sourceObstacles: obstacles,
        foreground: const Text('卡片标题'),
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: CalmTheme.build(brightness: Brightness.light),
          home: const Scaffold(
            bottomNavigationBar: SizedBox(height: 56, child: Text('书架')),
            body: Stack(children: [
              Positioned(
                left: 20, top: 500, width: 72, height: 36,
                child: ComicCoverObstacle(child: ColoredBox(color: Colors.green)),
              ),
            ]),
          ),
        ),
      );
      obstacles.addAll(ComicCoverObstacle.visibleBounds(tester.element(find.text('书架'))));
      expect(obstacles, hasLength(1));
      navigator.currentState!.push(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          pageBuilder: (context, _, _) => ComicCoverTransition(
            flight: flight,
            child: Stack(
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
      ClipPath buttonsClip() => tester.widget<ClipPath>(
        find.ancestor(of: caption, matching: find.byType(ClipPath)).first,
      );
      final path = buttonsClip().clipper!.getClip(tester.getSize(startClip));
      expect(path.contains(const Offset(54, 518)), isFalse);
      expect(path.contains(const Offset(20, 502)), isTrue);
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
        final frame = tester.widget<DecoratedBox>(
          find.ancestor(of: moving, matching: find.byType(DecoratedBox)).first,
        );
        final shadows = (frame.decoration as BoxDecoration).boxShadow!;
        final resting = tester.element(moving).calm.shadowMd;
        expect(shadows.length, resting.length);
        for (var i = 0; i < shadows.length; i++) {
          expect(shadows[i].color.a, closeTo(resting[i].color.a * progress, .001));
          expect(shadows[i].blurRadius, resting[i].blurRadius);
        }
        expect(
          currentClip().clipBehavior,
          rect.bottom > viewport.bottom ? Clip.hardEdge : Clip.none,
        );
        expect(find.text('书架'), findsOneWidget);
      }

      checkMidpoint(returning: false);
      expect(buttonsClip().clipBehavior, Clip.none);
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
        expect(buttonsClip().clipBehavior, Clip.antiAlias);
      } else {
        expect(moving, findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.text('书架'), findsOneWidget);
    });
  }
}
