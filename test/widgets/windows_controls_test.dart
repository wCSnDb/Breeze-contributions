import 'dart:typed_data';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/page/search/widget/search_input_dialog.dart';
import 'package:zephyr/widgets/fluent_dropdown.dart';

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

  // Sample actual glyph ink; RenderParagraph bounds alone can look centered
  // even when the Windows font's ascent puts the visible text below the icon.
  final fontFile = File(Platform.environment['BREEZE_TEST_CJK_FONT'] ??
      r'C:\Windows\Fonts\NotoSansSC-VF.ttf');
  testWidgets('Windows CJK ink is centered in search, segmented tabs and dropdowns', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader('Noto Sans SC');
      loader.addFont(fontFile.readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      await loader.load();
    });
    final boundary = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      theme: CalmTheme.build(brightness: Brightness.light, layoutMode: CalmLayoutMode.desktop),
      home: Scaffold(body: RepaintBoundary(key: boundary, child: SizedBox(
        width: 350,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SearchQueryField(query: '', hintText: '搜索列表', editInPlace: true),
          CalmSegmentedControl<int>(
            options: const [(value: 0, label: '下载队列', icon: Icons.download)],
            value: 0,
            onChanged: (_) {},
          ),
          FluentDropdown<String>(value: 'off', displayValue: '关闭',
              items: const {'off': '关闭'}, onChanged: (_) {}),
        ]),
      ))),
    ));
    await tester.pumpAndSettle();
    final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    addTearDown(tester.view.reset);
    final misaligned = <String>[];
    for (final dpr in [1.0, 1.5, 2.0]) {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(800 * dpr, 600 * dpr);
      await tester.pumpAndSettle();
      final data = await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: dpr);
        try {
          return (bytes: (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!, width: image.width);
        } finally {
          image.dispose();
        }
      });
      for (final (label, icon) in [('搜索列表', Icons.search_rounded),
          ('下载队列', Icons.download), ('关闭', Icons.keyboard_arrow_down_rounded)]) {
        final text = tester.getRect(find.text(label));
        final bounds = text.shift(-render.localToGlobal(Offset.zero));
        final rows = <int>[];
        for (var y = (bounds.top * dpr).ceil(); y < (bounds.bottom * dpr).floor(); y++) {
          for (var x = (bounds.left * dpr).ceil(); x < (bounds.right * dpr).floor(); x++) {
            final offset = (y * data!.width + x) * 4;
            if (data.bytes.getUint8(offset + 1) < 180 && data.bytes.getUint8(offset + 3) > 200) {
              rows.add(y);
              break;
            }
          }
        }
        expect(rows, isNotEmpty, reason: label);
        final inkCenter = (rows.first + rows.last + 1) / (2 * dpr);
        final iconCenter = render.globalToLocal(tester.getCenter(find.byIcon(icon))).dy;
        if ((inkCenter - iconCenter).abs() > 2.5) {
          misaligned.add('$label at ${dpr}x: ink=$inkCenter, icon=$iconCenter');
        }
      }
    }
    expect(misaligned, isEmpty);
  }, skip: !Platform.isWindows || !fontFile.existsSync(),
      variant: TargetPlatformVariant.only(TargetPlatform.windows));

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
