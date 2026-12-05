import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/main.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/page/donwload_task/view/download_task.dart';
import 'package:zephyr/service/download/download_task_repository.dart';
import 'package:zephyr/service/download/models/download_task_json.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/util/rust/rust_loader.dart';

import '../test_helper.dart';

DownloadTask _task(String name, String chapter, String state) => DownloadTask()
  ..comicName = name
  ..comicId = name
  ..isCompleted = state == 'completed'
  ..taskInfo = DownloadTaskJson(
    from: 'test',
    comicName: name,
    comicId: name,
    stateCode: state,
    chapterRef: DownloadChapterTaskRef(
      chapterId: chapter,
      title: chapter,
      order: 1,
    ),
  );

void main() {
  setUpAll(() => initRustLib(silent: true));
  setUp(TestDatabaseHelper.setUpTestDatabase);
  tearDown(TestDatabaseHelper.tearDownTestDatabase);

  test('重新下载同一章时按章节键找到的是队列中的任务', () async {
    final done = _task('Series', 'One', 'completed');
    final queued = _task('Series', 'One', 'queued');
    final ids = await database.downloadTasks.putMany([done, queued]);
    const repo = DownloadTaskRepository();
    final key = queued.taskInfo!.taskKey;
    await repo.findByTaskKey(key);
    expect((await repo.findByTaskKey(key, incompleteOnly: true))?.id, ids.last);
    expect((await database.downloadTasks.listCompleted()).single.id, ids.first);
  });

  testWidgets('队列与完成记录独立排序，搜索同时匹配漫画和章节', (tester) async {
    await tester.runAsync(
      () => database.downloadTasks.putMany([
        _task('Zebra', 'North', 'failed'),
        _task('Alpha', 'South', 'queued'),
        _task('Archive', 'North', 'completed'),
      ]),
    );
    await tester.pumpWidget(const MaterialApp(home: DownloadTaskPage()));
    Future<void> waitFor(Finder target) async {
      for (var i = 0; i < 60 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(target, findsWidgets);
      await tester.pumpAndSettle();
    }

    final zebra = find.text('Zebra North');
    final alpha = find.text('Alpha South');
    final archive = find.text('Archive North');
    await waitFor(zebra);
    expect(archive, findsNothing);
    await tester.tap(find.text('最早在前'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    expect(find.byIcon(Icons.sort_by_alpha_rounded), findsOneWidget);
    await tester.tap(find.text('漫画名称'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(alpha).dy, lessThan(tester.getTopLeft(zebra).dy));
    await tester.tap(find.byTooltip('搜索'));
    await waitFor(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '  nOrTh  ');
    await tester.pump();
    expect(zebra, findsOneWidget);
    expect(alpha, findsNothing);
    await tester.tap(find.text('已完成').first);
    await waitFor(archive);
    final card = find
        .ancestor(of: archive, matching: find.byType(CalmCard))
        .first;
    final status = find.descendant(
      of: card,
      matching: find.byIcon(Icons.check_rounded),
    );
    expect(
      tester.getCenter(status).dy,
      closeTo(tester.getCenter(card).dy, 0.01),
    );
    expect(find.text('最新在前'), findsOneWidget);
    expect(zebra, findsNothing);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pump();
    expect(find.text('无结果'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(archive, findsOneWidget);
  });
}
