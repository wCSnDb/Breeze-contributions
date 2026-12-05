import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/page/mobile_tab_scaffold.dart';
import 'package:zephyr/ui/ui.dart';

void main() {
  const items = [
    CalmNavItem(label: 'A', icon: Icons.home),
    CalmNavItem(label: 'B', icon: Icons.book),
    CalmNavItem(label: 'C', icon: Icons.search),
    CalmNavItem(label: 'D', icon: Icons.settings),
  ];

  Future<void> pumpTabs(WidgetTester tester, {bool reduceMotion = false}) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(
      theme: CalmTheme.build(brightness: Brightness.light, layoutMode: CalmLayoutMode.phone),
      home: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: StatefulBuilder(builder: (context, setState) => MobileTabScaffold(
          items: items,
          pages: [
            for (final item in items)
              ColoredBox(
                key: ValueKey('page-${item.label}'),
                color: Colors.white,
                child: Builder(builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => Center(child: Text('detail-${item.label}')),
                    )),
                    child: Text('open-${item.label}'),
                  ),
                )),
              ),
          ],
          index: selected,
          exitOnBack: false,
          onChanged: (index) => setState(() => selected = index),
        )),
      )),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('interrupted and reversed slides keep the viewport covered and land on the last tap', (tester) async {
    await pumpTabs(tester);
    final view = tester.getRect(find.byType(PageView));
    void expectCovered() {
      final visible = [
        for (final item in items)
          for (final element in find.byKey(ValueKey('page-${item.label}')).evaluate())
            tester.getRect(find.byElementPredicate((e) => e == element)),
      ];
      for (final x in [view.left + 1, view.center.dx, view.right - 1]) {
        expect(visible.any((rect) => rect.contains(Offset(x, view.center.dy))), isTrue);
      }
    }

    for (final tab in ['D', 'A', 'C', 'B', 'D', 'D', 'B']) {
      await tester.tap(find.text(tab));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      expectCovered();
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const ValueKey('page-B'))), view);
    await tester.tap(find.text('open-B'));
    await tester.pumpAndSettle();
    expect(find.text('detail-B').hitTestable(), findsOneWidget);
    await tester.tap(find.text('D'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(find.text('detail-B').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open-B').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open-A').hitTestable(), findsOneWidget);
  });

  testWidgets('reduced motion switches directly to the selected page', (tester) async {
    await pumpTabs(tester, reduceMotion: true);
    await tester.tap(find.text('D'));
    await tester.pump();
    expect(tester.getRect(find.byKey(const ValueKey('page-D'))), tester.getRect(find.byType(PageView)));
  });

  testWidgets('shared segmented tabs settle on the latest selection during a slide', (tester) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(
      theme: CalmTheme.build(brightness: Brightness.light, layoutMode: CalmLayoutMode.phone),
      home: Scaffold(body: StatefulBuilder(builder: (context, setState) => CalmControlledTabs(
        index: selected,
        length: items.length,
        builder: (context, controller) => Column(children: [
          CalmSegmentedTabBar<int>(
            controller: controller,
            options: [for (var i = 0; i < items.length; i++) (value: i, label: items[i].label, icon: items[i].icon)],
            onChanged: (index) => setState(() => selected = index),
          ),
          Expanded(child: TabBarView(
            controller: controller,
            children: [for (final item in items) Center(child: Text('body-${item.label}'))],
          )),
        ]),
      ))),
    ));
    for (final tab in ['D', 'A', 'C', 'B']) {
      await tester.tap(find.text(tab));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(find.text('body-B').hitTestable(), findsOneWidget);
  });
}
