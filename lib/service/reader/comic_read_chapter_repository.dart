import 'dart:async';

import 'package:zephyr/database/repositories/reader_repository.dart'
    as db_reader;
import 'package:zephyr/main.dart';
import 'package:zephyr/object_box/model.dart';

/// 各章等权。未打开的章节由分母计入，旧版的已读标记没有页数进度。
class BookReadProgress {
  BookReadProgress(Iterable<int?> visitedChapters, this.chapterCount) {
    for (final percent in visitedChapters) {
      _visited++;
      if (percent == null) {
        _unknown++;
      } else {
        _sum += percent.clamp(0, 100);
      }
    }
  }

  final int? chapterCount;
  int _visited = 0;
  int get visited => _visited;
  int _unknown = 0;
  int _sum = 0;

  double? get fraction {
    final total = chapterCount;
    if (total == null || total <= 0 || total < visited) return null;
    return _sum / (100 * total);
  }

  String? get percentText {
    final value = fraction;
    if (value == null || (_unknown > 0 && _sum == 0)) return null;
    if (value == 0) return visited == 0 ? '0' : '<1';
    if (value == 1) return '100';
    // 有未知进度时仅显示下界，向下取整避免高估。
    final tenths = _unknown > 0
        ? _sum * 10 ~/ chapterCount!
        : (_sum * 10 / chapterCount!).round().clamp(0, 999);
    if (tenths == 0) return _unknown > 0 ? null : '<0.1';
    final text = (tenths / 10).toStringAsFixed(tenths % 10 == 0 ? 0 : 1);
    return _unknown > 0 ? '≥$text' : text;
  }
}

/// 已读章节仓库。
///
/// 详情页按 `source + comicId` 批量查询已读章节 id；阅读器打开章节时写入。
/// 写入后通过 [changes] 通知详情页重查置灰状态。
class ComicReadChapterRepository {
  ComicReadChapterRepository._();

  static final ComicReadChapterRepository instance =
      ComicReadChapterRepository._();

  /// 已读表（`ComicReadChapter`）变更流：提交/删除后触发，不携带漫画键。
  ///
  /// 直接订阅 SQLite 表级通知，因此阅读器、同步、备份恢复等任何写入都会
  /// 触发；订阅方收到后按当前漫画重查 id 集合。
  Stream<void> get changes => database.changes
      .where(
        (tables) => tables.contains(db_reader.ComicReadChapterRepository.table),
      )
      .map<void>((_) {});

  /// 查询已读章节及其页数进度；旧记录的进度为空。
  Future<Map<String, int?>> readProgress({
    required String source,
    required String comicId,
  }) async {
    final resolvedSource = source.trim();
    final resolvedComicId = comicId.trim();
    if (resolvedSource.isEmpty || resolvedComicId.isEmpty) {
      return const {};
    }

    return database.readChapters.readProgress(resolvedSource, resolvedComicId);
  }

  /// 标记章节已读；同一章重复调用保留最远进度。
  Future<void> markRead({
    required String source,
    required String comicId,
    required String chapterId,
    required String chapterTitle,
    required int chapterOrder,
    int? readPercent,
  }) async {
    final resolvedSource = source.trim();
    final resolvedComicId = comicId.trim();
    final resolvedChapterId = chapterId.trim();
    if (resolvedSource.isEmpty ||
        resolvedComicId.isEmpty ||
        resolvedChapterId.isEmpty) {
      return;
    }

    final key = comicReadChapterUniqueKey(
      resolvedSource,
      resolvedComicId,
      resolvedChapterId,
    );
    final now = DateTime.now().toUtc();
    await database.readChapters.recordRead(ComicReadChapter(
      uniqueKey: key,
      source: resolvedSource,
      comicId: resolvedComicId,
      chapterId: resolvedChapterId,
      chapterTitle: chapterTitle.trim(),
      chapterOrder: chapterOrder,
      readPercent: readPercent,
      readAt: now,
      updatedAt: now,
    ));
  }
}
