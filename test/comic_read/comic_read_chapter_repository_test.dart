import 'package:flutter_test/flutter_test.dart';
import 'package:zephyr/main.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/page/comic_info/json/normal/normal_comic_all_info.dart';
import 'package:zephyr/page/comic_read/model/normal_comic_ep_info.dart';
import 'package:zephyr/service/reader/comic_read_chapter_repository.dart';
import 'package:zephyr/service/reader/reader_history_service.dart';

import '../test_helper.dart';

Future<void> _seedReadChapters() async {
  final repo = ComicReadChapterRepository.instance;
  await repo.markRead(
    source: 'src',
    comicId: 'c1',
    chapterId: 'ch1',
    chapterTitle: '第 1 话',
    chapterOrder: 1,
  );
  await repo.markRead(
    source: 'src',
    comicId: 'c1',
    chapterId: 'ch2',
    chapterTitle: '第 2 话',
    chapterOrder: 2,
  );
  await repo.markRead(
    source: 'src',
    comicId: 'c2',
    chapterId: 'ch1',
    chapterTitle: '另一本第 1 话',
    chapterOrder: 1,
  );
}

void main() {
  setUpAll(TestDatabaseHelper.setUpTestDatabase);
  tearDownAll(TestDatabaseHelper.tearDownTestDatabase);
  tearDown(TestDatabaseHelper.cleanComicFolderBoxes);

  test('按漫画隔离查询，重复标记同一章不新增记录', () async {
    final repo = ComicReadChapterRepository.instance;

    await _seedReadChapters();

    expect(await repo.readProgress(source: 'src', comicId: 'c1'), {
      'ch1': null,
      'ch2': null,
    });
    expect(await repo.readProgress(source: 'src', comicId: 'c2'), {'ch1': null});
    expect(await repo.readProgress(source: 'other', comicId: 'c1'), isEmpty);
    expect(await database.readChapters.count(), 3);

    await repo.markRead(
      source: 'src',
      comicId: 'c1',
      chapterId: 'ch1',
      chapterTitle: '第 1 话（重读）',
      chapterOrder: 1,
    );

    expect(await database.readChapters.count(), 3);
    expect(await repo.readProgress(source: 'src', comicId: 'c1'), {
      'ch1': null,
      'ch2': null,
    });
  });

  test('全书进度按章累加，兼容未读、未读完和缺少页数的历史', () {
    expect(BookReadProgress([55], 1).percentText, '55');
    final mixed = BookReadProgress([100, 55], 3);
    expect(mixed.percentText, '51.7');
    expect(mixed.fraction, closeTo(155 / 300, 0.00001));
    expect(BookReadProgress([], 3).percentText, '0');
    expect(BookReadProgress([0], 1).percentText, '<1');
    expect(BookReadProgress([100, 100], 2).percentText, '100');
    expect(BookReadProgress([null], 1).percentText, isNull);
    expect(BookReadProgress([55, null], 3).percentText, '≥18.3');
    expect(BookReadProgress([55], null).fraction, isNull);
  });

  test('用章内实际页数计算进度，兼容双页和旧记录', () {
    int? percent(int total, int stored, {int? visible}) => HistorySnapshot(
      epInfo: NormalComicEpInfo(length: total),
      pageIndex: stored,
      lastVisiblePage: visible,
      chapterOrder: 1,
    ).readPercent;
    expect(percent(24, 2), 4);
    expect(percent(24, 20, visible: 20), 83);
    expect(percent(24, 24, visible: 24), 100);
    expect(percent(1, 2, visible: 2), 100);
    expect(percent(0, 2), isNull);
  });

  test('逐章进度保持最远位置，批量未读可以同步并重新开始记录', () async {
    final repo = ComicReadChapterRepository.instance;
    await _seedReadChapters();
    Future<void> record(int percent) => repo.markRead(
      source: 'src', comicId: 'c1', chapterId: 'ch1',
      chapterTitle: '第一话', chapterOrder: 1, readPercent: percent,
    );
    await record(75);
    await record(25);
    expect((await repo.readProgress(source: 'src', comicId: 'c1'))['ch1'], 75);
    await database.readChapters.markUnread('src', 'c1', ['ch1', 'ch2']);
    expect(await repo.readProgress(source: 'src', comicId: 'c1'), isEmpty);
    expect(await repo.readProgress(source: 'src', comicId: 'c2'), {'ch1': null});
    final row = (await database.readChapters.getByKey('src:c1:ch1'))!;
    expect(ComicReadChapter.fromJson(row.toJson()).isRead, isFalse);
    await record(4);
    expect(await repo.readProgress(source: 'src', comicId: 'c1'), {'ch1': 4});
  });

  test('已读表写入后通过数据库变更流通知详情页刷新', () async {
    final repo = ComicReadChapterRepository.instance;
    final change = repo.changes.first;
    // 绕过 markRead 直接写库，证明订阅的是 SQLite 表变更而非内存通知。
    final now = DateTime.now().toUtc();
    await database.readChapters.put(
      ComicReadChapter(
        uniqueKey: comicReadChapterUniqueKey('src', 'c3', 'ch1'),
        source: 'src',
        comicId: 'c3',
        chapterId: 'ch1',
        chapterTitle: '第 1 话',
        chapterOrder: 1,
        readAt: now,
        updatedAt: now,
      ),
    );
    await change.timeout(const Duration(seconds: 5));
  });

  test('阅读器就绪时把当前章节写入已读', () async {
    final service = ReaderHistoryService.instance;
    await service.loadHistory(
      source: 'src',
      comicId: 'c9',
      comicInfo: const NormalComicAllInfo(
        comicInfo: ComicInfo(
          id: 'c9',
          title: '测试漫画',
          titleMeta: [],
          description: '',
          cover: ComicImage(id: 'cover', url: 'url', name: 'cover'),
          metadata: [],
        ),
        eps: [],
        recommend: [],
      ),
    );
    service.startPeriodicSave(
      () => HistorySnapshot(
        pageIndex: 1,
        chapterOrder: 1,
        epInfo: NormalComicEpInfo(epId: 'ch9', epName: '第 9 话'),
      ),
    );
    service.markLoaded();
    service.markCurrentChapterRead();
    service.stop();

    Map<String, int?> ids = const {};
    for (var i = 0; i < 40 && ids.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      ids = await ComicReadChapterRepository.instance.readProgress(
        source: 'src',
        comicId: 'c9',
      );
    }
    expect(ids, {'ch9': null});
  });

  test('周期保存直接写入历史', () async {
    final service = ReaderHistoryService.instance;
    await service.loadHistory(
      source: 'src',
      comicId: 'c10',
      comicInfo: const NormalComicAllInfo(
        comicInfo: ComicInfo(
          id: 'c10',
          title: '后台写入测试',
          titleMeta: [],
          description: '',
          cover: ComicImage(id: 'cover', url: 'url', name: 'cover'),
          metadata: [],
        ),
        eps: [Ep(name: 'One', order: 1), Ep(name: 'Two', order: 2)],
        recommend: [],
      ),
    );
    service.startPeriodicSave(
      () => HistorySnapshot(
        pageIndex: 4,
        chapterOrder: 2,
        epInfo: NormalComicEpInfo(epId: 'ch10', epName: '第 10 话'),
      ),
    );
    service.markLoaded();

    try {
      UnifiedComicHistory? history;
      for (var i = 0; i < 40 && history == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        history = await database.histories.getByKey('src:c10');
      }
      expect(history, isNotNull);
      expect(history?.pageIndex, 4);
      expect(history?.chapterCount, 2);
    } finally {
      service.stop();
    }
  });
}
