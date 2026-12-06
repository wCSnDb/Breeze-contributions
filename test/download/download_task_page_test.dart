import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/main.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/page/donwload_task/view/download_task.dart';
import 'package:zephyr/service/download/models/download_task_json.dart';
import 'package:zephyr/ui/ui.dart';

import '../test_helper.dart';

DownloadTask _task({
  required int id,
  required String comicId,
  required String comicName,
  required String chapterTitle,
  bool downloading = false,
  int completed = 0,
  int total = 0,
  String stateCode = 'running',
}) {
  return DownloadTask()
    ..comicId = comicId
    ..comicName = comicName
    ..isCompleted = false
    ..isDownloading = downloading
    ..status = 'running'
    ..taskInfo = DownloadTaskJson(
      from: 'plugin-a',
      comicId: comicId,
      comicName: comicName,
      chapterRef: DownloadChapterTaskRef(
        chapterId: 'ch-$id',
        logicalKey: 'ch-$id',
        title: chapterTitle,
        order: id,
      ),
      stateCode: stateCode,
      completedImages: completed,
      totalImages: total,
    );
}

void main() {
  setUp(() async {
    await LocaleSettings.setLocale(AppLocale.zhCn);
  });
  tearDown(() async {
    await LocaleSettings.useDeviceLocale();
  });

  testWidgets('同一个漫画的下载中与等待章节只渲染一张分组卡片', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // 真实 SQLite 走 FFI，必须放在 runAsync 里，否则 fake async 会把它挂住。
    await tester.runAsync(() async {
      await TestDatabaseHelper.setUpTestDatabase();
      await database.downloadTasks.putMany([
        _task(
          id: 1,
          comicId: 'comic-1',
          comicName: '测试漫画',
          chapterTitle: '第 1 话',
          downloading: true,
          completed: 5,
          total: 10,
        ),
        _task(
          id: 2,
          comicId: 'comic-1',
          comicName: '测试漫画',
          chapterTitle: '第 2 话',
        ),
      ]);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: CalmTheme.build(
          brightness: Brightness.light,
          layoutMode: CalmLayoutMode.phone,
        ),
        home: const DownloadTaskPage(),
      ),
    );
    await tester.pump();
    // bloc 的 watchIncomplete() 首帧要读真实 SQLite：给一段真实时间再 pump。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 分区里只有一本漫画：一张分组卡片 = 一处「共 2 章」概览。
    expect(find.text('测试漫画'), findsWidgets);
    expect(find.text('共 2 章'), findsOneWidget);
    // 正在下载的组默认展开，能直接看到两章明细。
    expect(find.text('第 1 话'), findsOneWidget);
    expect(find.text('第 2 话'), findsOneWidget);

    // 点组头可收起，再点一次展开：展开状态与数据刷新解耦。
    await tester.tap(find.text('测试漫画').first);
    await tester.pumpAndSettle();
    expect(find.text('第 1 话'), findsNothing);
    expect(find.text('第 2 话'), findsNothing);

    await tester.tap(find.text('测试漫画').first);
    await tester.pumpAndSettle();
    expect(find.text('第 1 话'), findsOneWidget);
    expect(find.text('第 2 话'), findsOneWidget);

    await tester.runAsync(TestDatabaseHelper.tearDownTestDatabase);
  });
}
