import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/main.dart';
import 'package:zephyr/page/comic_edit/method/comic_edit_debug.dart';
import 'package:zephyr/page/comic_edit/view/comic_edit_page.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/util/storage/get_path.dart';
import 'package:zephyr/util/rust/rust_loader.dart';

import '../test_helper.dart';

Map<String, dynamic> _detail() => <String, dynamic>{
  'comicInfo': <String, dynamic>{
    'id': 'c1',
    'title': 'Original',
    'description': '',
    'cover': <String, dynamic>{
      'id': 'cover',
      'url': '',
      'name': '',
      'path': '',
      'extern': <String, dynamic>{},
    },
  },
  'eps': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'ch1',
      'name': '第1话',
      'order': 1,
      'requestId': 'r1',
      'storageChapterId': 's1',
      'logicalKey': 'ch1',
      'groupTitle': '',
      'extern': <String, dynamic>{},
    },
    <String, dynamic>{
      'id': 'ch2',
      'name': '第2话',
      'order': 2,
      'requestId': 'r2',
      'storageChapterId': 's2',
      'logicalKey': 'ch2',
      'groupTitle': '',
      'extern': <String, dynamic>{},
    },
  ],
  'extern': <String, dynamic>{},
};

List<Map<String, dynamic>> _chapters() => <Map<String, dynamic>>[
  <String, dynamic>{
    'id': 's1',
    'name': '第1话',
    'order': 1,
    'logicalKey': 'ch1',
    'taskChapterId': 'r1',
    'storageChapterId': 's1',
    'groupTitle': '',
    'images': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'i1',
        'name': '1.png',
        'path': 'p1',
        'url': '',
        'extern': <String, dynamic>{},
      },
    ],
  },
  <String, dynamic>{
    'id': 's2',
    'name': '第2话',
    'order': 2,
    'logicalKey': 'ch2',
    'taskChapterId': 'r2',
    'storageChapterId': 's2',
    'groupTitle': '',
    'images': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'i2',
        'name': '2.png',
        'path': 'p2',
        'url': '',
        'extern': <String, dynamic>{},
      },
    ],
  },
];

void main() {
  late Directory downloadRoot;

  /// 页面加载走真实异步（Rust SQLite FFI），必须用 runAsync 交替推进，
  /// 让真实事件循环把查询结果送回后再 pump 一帧。
  Future<void> settleImages(WidgetTester tester) async {
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.byType(CalmProgressBar).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  setUpAll(() async {
    await initRustLib(silent: true);
    await TestDatabaseHelper.setUpTestDatabase();
    debugComicEditImagePathResolver = ({
      required String from,
      required String comicId,
      required String storageChapterId,
      required String path,
    }) async => '';
    downloadRoot = await Directory.systemTemp.createTemp('breeze_edit_page_');
    debugDownloadRootPath = downloadRoot.path;
  });

  tearDownAll(() async {
    debugComicEditImagePathResolver = null;
    debugDownloadRootPath = null;
    if (await downloadRoot.exists()) {
      await downloadRoot.delete(recursive: true);
    }
    await TestDatabaseHelper.tearDownTestDatabase();
  });

  setUp(() async {
    await database.downloads.removeAll();
    await database.downloadTasks.removeAll();
    final record = createTestDownload('test:c1')
      ..comicId = 'c1'
      ..title = 'Original'
      ..chapters = jsonEncode(_chapters())
      ..detailJson = jsonEncode(_detail());
    await database.downloads.put(record);
  });

  testWidgets('编辑页渲染三个 Tab 与标题', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ComicEditPage(from: 'test', comicId: 'c1'),
      ),
    );
    await settleImages(tester);

    expect(find.text('编辑漫画'), findsOneWidget);
    expect(find.text('基本信息'), findsOneWidget);
    expect(find.text('章节'), findsOneWidget);
    expect(find.text('图片'), findsOneWidget);
    expect(find.text('Original'), findsOneWidget);
    final save = find.widgetWithText(CalmButton, '保存');
    expect(tester.widget<CalmButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Changed');
    await tester.pump();
    expect(tester.widget<CalmButton>(save).onPressed, isNotNull);
    // 标题必须是多行文本域：长漫画标题要换行完整展示，不能单行截断。
    expect(find.byType(CalmTextArea), findsOneWidget);
    final titleField = tester.widget<TextField>(
      find.descendant(
        of: find.byType(CalmTextArea),
        matching: find.byType(TextField),
      ),
    );
    expect(titleField.minLines, 1);
    expect(titleField.maxLines, 6);
    expect(titleField.keyboardType, TextInputType.multiline);

    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    expect(find.text('第1话'), findsWidgets);
    expect(tester.widget<CalmButton>(save).onPressed, isNotNull);
    expect(find.byTooltip('删除'), findsNWidgets(2));
    expect(find.text('导入章节'), findsOneWidget);
    expect(find.text('导入图片'), findsOneWidget);
    expect(find.byIcon(Icons.book_outlined), findsWidgets);

    await tester.tap(find.text('图片'));
    await settleImages(tester);
    await tester.tap(find.text('第1话'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第2话'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('p2')), findsOneWidget);
    await tester.tap(find.byTooltip('重新加载'));
    await settleImages(tester);
    expect(find.byKey(const ValueKey('p2')), findsOneWidget);
    await tester.tap(find.text('基本信息'));
    await tester.pumpAndSettle();
    expect(find.text('Changed'), findsOneWidget);
    await tester.tap(find.text('图片'));
    await settleImages(tester);
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('p2'))));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 张'), findsOneWidget);
    expect(find.byIcon(Icons.drive_file_move_outline), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final records = await tester.runAsync(() => database.downloads.getAll());
    expect(records!.single.title, 'Original');
  });

  testWidgets('三个标签左边距固定，章节选择另起一行靠左', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: ComicEditPage(from: 'test', comicId: 'c1'),
      ),
    );
    await settleImages(tester);
    final tabs = find.byType(CalmSegmentedTabBar<int>);
    final origin = tester.getTopLeft(tabs);
    for (final label in ['章节', '图片', '基本信息']) {
      await tester.tap(find.descendant(of: tabs, matching: find.text(label)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final controller = DefaultTabController.of(tester.element(tabs));
      expect(controller.indexIsChanging, isTrue);
      final pages = tester.widget<TabBarView>(find.byType(TabBarView));
      expect(pages.physics, isA<NeverScrollableScrollPhysics>());
      await settleImages(tester);
      expect(tester.getTopLeft(tabs), origin);
      if (label == '图片') {
        final chapter = find.text('章节').last;
        expect(tester.getTopLeft(chapter).dx, origin.dx);
        expect(
          tester.getTopLeft(chapter).dy,
          greaterThan(tester.getBottomLeft(tabs).dy),
        );
      }
    }
  });

  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: '/edit',
        routes: {
          '/': (_) => const Scaffold(body: Text('书架')),
          '/edit': (_) => const ComicEditPage(from: 'test', comicId: 'c1'),
        },
      ),
    );
    await settleImages(tester);
  }

  testWidgets('未保存时确认退出，取消和关闭章节菜单都保留草稿', (tester) async {
    await openEditor(tester);
    await tester.enterText(find.byType(TextField), 'Draft');
    await tester.tap(find.text('图片'));
    await settleImages(tester);
    await tester.tap(find.text('第1话'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的修改？'), findsNothing);
    expect(find.text('第2话'), findsNothing);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('基本信息'));
    await tester.pumpAndSettle();
    expect(find.text('Draft'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃并退出'));
    await tester.pumpAndSettle();
    expect(find.text('书架'), findsOneWidget);
    final records = await tester.runAsync(() => database.downloads.getAll());
    expect(records!.single.title, 'Original');
  });

  testWidgets('只切换标签时可直接退出', (tester) async {
    await openEditor(tester);
    await tester.tap(find.text('图片'));
    await settleImages(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('书架'), findsOneWidget);
  });

  testWidgets('保存后可直接退出', (tester) async {
    await openEditor(tester);
    await tester.enterText(find.byType(TextField), 'Saved');
    await tester.pump();
    await tester.tap(find.widgetWithText(CalmButton, '保存'));
    await settleImages(tester);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('书架'), findsOneWidget);
    expect(find.text('放弃未保存的修改？'), findsNothing);
  });

  testWidgets('手机图片只允许从手柄拖动，选中操作在同一行', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final record = (await database.downloads.getAll()).single;
      final chapters = _chapters();
      (chapters.first['images'] as List).add({'path': 'another'});
      record.chapters = jsonEncode(chapters);
      await database.downloads.put(record);
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: ComicEditPage(from: 'test', comicId: 'c1'),
      ),
    );
    await settleImages(tester);
    await tester.tap(find.text('图片'));
    await settleImages(tester);

    final page = find.byKey(const ValueKey('p1'));
    final other = find.byKey(const ValueKey('another'));
    final center = tester.getCenter(page);
    final delta = tester.getCenter(other) - center;
    await tester.dragFrom(center, delta);
    await tester.pumpAndSettle();
    expect(tester.getCenter(page), center);
    final bar = find.byType(CalmBatchActionBar);
    final hidden = tester.getTopLeft(bar).dy;
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final entering = tester.getTopLeft(bar).dy;
    // 首张被选中时，相邻未选图片的标记也随书架一起进入多选模式。
    for (final tile in [page, other]) {
      final badge = find.descendant(
        of: tile,
        matching: find.byType(CalmSelectionBadge),
      );
      final scale = find.descendant(
        of: badge,
        matching: find.byType(AnimatedScale),
      );
      final transition = find
          .descendant(of: scale, matching: find.byType(ScaleTransition))
          .first;
      expect(
        tester.widget<ScaleTransition>(transition).scale.value,
        inExclusiveRange(0, 1),
      );
      expect(tester.widget<CalmSelectionBadge>(badge).selected, tile == page);
    }
    await tester.pumpAndSettle();
    expect(entering, lessThan(hidden));
    expect(entering, greaterThan(tester.getTopLeft(bar).dy));
    await tester.tap(find.byTooltip('取消选择'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(bar).dy, lessThan(hidden));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(bar).dy, closeTo(hidden, 1));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    final select = tester.getCenter(find.widgetWithText(CalmButton, '全选'));
    expect(
      tester.getRect(find.byType(GridView)).bottom,
      greaterThan(tester.getRect(find.byType(CalmBatchActionBar)).bottom),
    );
    final close = tester.getCenter(find.byTooltip('取消选择'));
    expect(select.dy, closeTo(close.dy, 1));

    final handle = find.descendant(
      of: page,
      matching: find.byIcon(Icons.drag_handle_rounded),
    );
    final start = tester.getCenter(handle);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    await gesture.moveTo(start + delta);
    await tester.pumpAndSettle();
    await gesture.up();
    await settleImages(tester);
    expect(tester.getCenter(other).dx, closeTo(center.dx, 1));
    final beforeSave = await tester.runAsync(() => database.downloads.getAll());
    final unchanged = (jsonDecode(beforeSave!.single.chapters) as List).first;
    expect(unchanged['images'][0]['path'], 'p1');
    await tester.tap(find.widgetWithText(CalmButton, '保存'));
    List<dynamic>? savedPaths;
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      savedPaths = await tester.runAsync(() async {
        final record = (await database.downloads.getAll()).single;
        final chapter = (jsonDecode(record.chapters) as List).first;
        return [for (final image in chapter['images']) image['path']];
      });
      if (savedPaths?.first == 'another') break;
    }
    expect(savedPaths, ['another', 'p1']);
    await settleImages(tester);
    expect(tester.getCenter(other).dx, closeTo(center.dx, 1));
  });

  testWidgets('导入图片先选择章节并默认当前章节', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ComicEditPage(from: 'test', comicId: 'c1'),
      ),
    );
    await settleImages(tester);

    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入图片'));
    await tester.pumpAndSettle();

    expect(find.text('选择章节'), findsOneWidget);
    expect(find.textContaining('第1话'), findsWidgets);
    expect(find.textContaining('第2话'), findsWidgets);
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.tap(find.widgetWithText(CalmButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('选择章节'), findsNothing);
  });

  testWidgets('宽屏使用左右分栏且不显示 Tab', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: ComicEditPage(from: 'test', comicId: 'c1'),
      ),
    );
    await settleImages(tester);

    expect(find.byType(TabBar), findsNothing);
    expect(find.text('章节'), findsOneWidget);
    expect(find.text('基本信息'), findsNothing);
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('第1话'), findsWidgets);
    expect(find.byIcon(Icons.playlist_add), findsOneWidget);
    expect(find.byIcon(Icons.add_photo_alternate_outlined), findsOneWidget);
    expect(find.byIcon(Icons.book_outlined), findsWidgets);
  });
}
