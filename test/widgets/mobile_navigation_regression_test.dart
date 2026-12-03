import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/page/discover/view/discover_scheme_renderer.dart';
import 'package:zephyr/page/setting/common/plugin_user_info_card.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/widgets/comic_simplify_entry/cover.dart';

void main() {
  testWidgets('账号图片占满圆形裁剪区域', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: PluginUserInfoCard(
        from: 'test', avatarUrl: 'avatar', avatarPath: '', lines: ['test'],
      )),
    ));
    final cover = find.byType(CoverWidget);
    final clip = find.ancestor(of: cover, matching: find.byType(ClipOval));
    expect(tester.getSize(cover), const Size.square(56));
    expect(tester.getRect(cover), tester.getRect(clip));
    expect(tester.widget<CoverWidget>(cover).roundedCorner, isFalse);
  });

  testWidgets('哔咔缺图入口显示本地封面或分类图标，点击仍派发原动作', (tester) async {
    String? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => const DiscoverSchemeRenderer().buildPage(
        context,
        from: '0a0e5858-a467-4702-994a-79e608a4589d',
        scheme: {'body': {'type': 'action-grid', 'key': 'items'}},
        data: {'items': [
          for (final title in ['最近更新', '随机本子', '无封面'])
            {'title': title, 'action': {'title': title}},
        ]},
        onReachBottom: () async {},
        onAction: (action) async { selected = action['title'] as String; },
        isLoadingMore: false,
        showLoadMoreRetry: false,
        onRetryLoadMore: () {},
      ),
    ))));
    expect(find.byType(CoverWidget), findsNothing);
    for (final name in ['cat_latest', 'cat_random']) {
      expect(find.image(AssetImage('asset/image/bika_image/$name.jpg')), findsOneWidget);
    }
    expect(find.byIcon(Icons.category_outlined), findsOneWidget);
    await tester.tap(find.text('无封面'));
    expect(selected, '无封面');
  });

  for (final brightness in Brightness.values) {
    testWidgets('主题 $brightness 下状态栏跟随顶栏颜色且只留一次安全区', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 47);
      tester.view.viewPadding = const FakeViewPadding(top: 47);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: CalmTheme.build(brightness: brightness),
        home: const CalmPageScaffold(title: 'test', body: SizedBox.expand()),
      ));
      final status = find.byType(CalmStatusBar);
      expect(tester.getRect(status), const Rect.fromLTWH(0, 0, 390, 47));
      expect(tester.getTopLeft(find.byType(CalmAppBar)).dy, 47);
      final color = tester.element(status).calm.surface;
      expect(tester.widget<CalmStatusBar>(status).backgroundColor, color);
      final region = find.descendant(of: status, matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>));
      final style = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(region).value;
      expect(style.statusBarBrightness, brightness);
      expect(style.statusBarIconBrightness, brightness == Brightness.light ? Brightness.dark : Brightness.light);
    });
  }
}
