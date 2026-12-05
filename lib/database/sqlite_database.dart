import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zephyr/config/global/global_setting.dart';
import 'package:zephyr/database/app_database.dart';
import 'package:zephyr/database/backup_restore.dart';
import 'package:zephyr/database/database.dart';
import 'package:zephyr/database/db.dart';
import 'package:zephyr/database/repositories/comic_folder_repository.dart';
import 'package:zephyr/database/repositories/comic_follow_repository.dart';
import 'package:zephyr/database/repositories/download_task_repository.dart';
import 'package:zephyr/database/repositories/legacy_comic_repository.dart';
import 'package:zephyr/database/repositories/plugin_repository.dart';
import 'package:zephyr/database/repositories/reader_repository.dart';
import 'package:zephyr/database/repositories/search_bookmark_repository.dart';
import 'package:zephyr/database/repositories/unified_comic_repository.dart';
import 'package:zephyr/database/repositories/user_setting_repository.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/model/comic_info_meta.dart';
import 'package:zephyr/src/rust/api/database.dart' as rust;
import 'package:zephyr/util/async/worker_pool.dart';
import 'package:zephyr/util/rust/rust_loader.dart';

/// 本地 SQLite 能力子接口：暴露底层 SQL 执行与显式事务。
///
/// 业务代码只依赖 [Database]，不接触此接口；仅 `lib/database/` 内部与
/// 专门测试 SQLite 事务/表结构的白盒测试使用。
abstract interface class SqlDatabase implements Database {
  /// 查询并原样返回 JSON 字符串（第一层形态）。
  Future<String> queryJson(String sql, [List<Object?> params = const []]);

  Future<List<Map<String, dynamic>>> query(
    String sql, [
    List<Object?> params = const [],
  ]);

  Future<DbWriteResult> execute(String sql, [List<Object?> params = const []]);

  Future<void> executeScript(String sql);

  Future<DbTransaction> begin({bool write = true});

  /// 显式事务。
  ///
  /// 事务运行在独立 SQLite 连接上（`BEGIN IMMEDIATE`），句柄放在当前 Zone：
  /// 回调内的 repository 调用和 `query/execute` 都会自动路由到事务连接，
  /// 多表操作可以安全地包在一个事务里；嵌套的 repository 事务会复用当前事务。
  Future<T> transaction<T>(
    Future<T> Function(DbTransaction tx) action, {
    bool write = true,
  });
}

/// SQLite 实现：把 [BreezeDatabase] 与各仓库实现收在数据库层内部。
///
/// 业务代码只看到 [Database] 接口；连接句柄、`initRustLib()` 与 isolate 内的
/// 门面重建都由这里完成。
class SqliteDatabase implements SqlDatabase {
  SqliteDatabase._(this._db);

  /// 在 worker isolate 中基于已打开的连接句柄构造门面。
  factory SqliteDatabase.fromHandle(int handle) =>
      SqliteDatabase._(BreezeDatabase.fromHandle(handle));

  final BreezeDatabase _db;

  static Future<SqliteDatabase> open({
    required String path,
    required String legacyObjectBoxDir,
    bool archiveLegacyData = false,
  }) async {
    return SqliteDatabase._(
      await openAppDatabase(
        path: path,
        legacyObjectBoxDir: legacyObjectBoxDir,
        archiveLegacyData: archiveLegacyData,
      ),
    );
  }

  @override
  late final UserSettingRepository userSettings = SqliteUserSettingRepository(
    _db,
  );

  @override
  late final PluginRepository plugins = SqlitePluginRepository(_db);

  @override
  late final UnifiedComicFavoriteRepository favorites =
      SqliteUnifiedComicFavoriteRepository(_db);

  @override
  late final UnifiedComicHistoryRepository histories =
      SqliteUnifiedComicHistoryRepository(_db);

  @override
  late final UnifiedComicDownloadRepository downloads =
      SqliteUnifiedComicDownloadRepository(_db);

  @override
  late final ComicFolderRepository folders = SqliteComicFolderRepository(_db);

  @override
  late final ComicLinkRepository links = SqliteComicLinkRepository(_db);

  @override
  late final ComicFollowRepository follows = SqliteComicFollowRepository(_db);

  @override
  late final ComicReadPreferenceRepository readPreferences =
      SqliteComicReadPreferenceRepository(_db);

  @override
  late final ComicReadChapterRepository readChapters =
      SqliteComicReadChapterRepository(_db);

  @override
  late final SearchBookmarkRepository bookmarks =
      SqliteSearchBookmarkRepository(_db);

  @override
  late final DownloadTaskRepository downloadTasks =
      SqliteDownloadTaskRepository(_db);

  @override
  late final LegacyComicRepository legacy = SqliteLegacyComicRepository(_db);

  @override
  Future<String> queryJson(String sql, [List<Object?> params = const []]) =>
      _db.queryJson(sql, params);

  @override
  Future<List<Map<String, dynamic>>> query(
    String sql, [
    List<Object?> params = const [],
  ]) => _db.query(sql, params);

  @override
  Future<DbWriteResult> execute(
    String sql, [
    List<Object?> params = const [],
  ]) => _db.execute(sql, params);

  @override
  Future<void> executeScript(String sql) => _db.executeScript(sql);

  @override
  Future<DbTransaction> begin({bool write = true}) => _db.begin(write: write);

  @override
  Future<T> transaction<T>(
    Future<T> Function(DbTransaction tx) action, {
    bool write = true,
  }) => _db.transaction(action, write: write);

  @override
  Stream<Set<String>> get changes => _db.changes;

  @override
  Future<UnifiedComicDownload> saveEditedDownload({
    required UnifiedComicDownload original,
    required String chapters,
    required String detailJson,
    String? titleOverride,
    ComicImage? coverOverride,
  }) => transaction((_) async {
    if (await this.hasIncompleteDownload(original.source, original.comicId)) {
      throw const ComicEditLockedException();
    }
    final latest = await downloads.getByKey(original.uniqueKey);
    if (latest == null ||
        latest.id != original.id ||
        latest.deleted ||
        latest.chapters != original.chapters ||
        latest.detailJson != original.detailJson) {
      throw StateError('Comic changed since opening the editor');
    }
    final now = DateTime.now().toUtc();
    latest
      ..chapters = chapters
      ..detailJson = detailJson
      ..updatedAt = now;
    if (titleOverride != null) {
      latest
        ..title = titleOverride
        ..titleOverride = titleOverride;
    }
    if (coverOverride != null) {
      latest
        ..cover = coverOverride
        ..coverOverride = coverOverride;
    }
    await downloads.put(latest);
    if (titleOverride != null || coverOverride != null) {
      final history = await histories.getByKey(latest.uniqueKey);
      if (history != null && !history.deleted) {
        history
          ..title = latest.title
          ..cover = latest.cover
          ..updatedAt = now;
        await histories.put(history);
      }
      final favorite = await favorites.getByKey(latest.uniqueKey);
      if (favorite != null && !favorite.deleted) {
        favorite
          ..title = latest.title
          ..cover = latest.cover
          ..updatedAt = now;
        await favorites.put(favorite);
      }
    }
    return latest;
  });

  @override
  Future<void> replaceSyncedComicData({
    required List<UnifiedComicFavorite> favorites,
    required List<UnifiedComicHistory> histories,
    required List<ComicFollow> follows,
    required List<ComicReadPreference> readPreferences,
    required List<ComicReadChapter> readChapters,
    required List<ComicFolder> folders,
    required List<ComicLink> links,
  }) {
    return transaction((_) async {
      await this.favorites.removeAll();
      await this.histories.removeAll();
      await this.follows.removeAll();
      await this.folders.removeAll();
      await this.links.removeAll();
      await this.readPreferences.removeAll();
      await this.readChapters.removeAll();

      if (favorites.isNotEmpty) {
        await this.favorites.putMany(favorites);
      }
      if (histories.isNotEmpty) {
        await this.histories.putMany(histories);
      }
      if (follows.isNotEmpty) {
        await this.follows.putMany(follows);
      }
      if (readPreferences.isNotEmpty) {
        await this.readPreferences.putMany(readPreferences);
      }
      if (readChapters.isNotEmpty) {
        await this.readChapters.putMany(readChapters);
      }
      if (folders.isNotEmpty) {
        await this.folders.putMany(folders);
      }
      if (links.isNotEmpty) {
        await this.links.putMany(links);
      }
    });
  }

  @override
  Future<String> collectAllDataJson({
    bool removeIds = false,
    bool includeDownloadFolders = true,
  }) {
    return transaction((_) async {
      final exportedFolders = await folders.getAll();
      final exportedLinks = await links.getAll();
      if (!includeDownloadFolders) {
        final downloadType = ComicFolderType.download.name;
        exportedFolders.removeWhere((item) => item.typeData == downloadType);
        exportedLinks.removeWhere((item) => item.typeData == downloadType);
      }

      Future<List<Map<String, dynamic>>> read<T>(
        Future<List<T>> future,
        Map<String, dynamic> Function(T value) toJson,
      ) async {
        final values = await future;
        return values.map((value) {
          final json = Map<String, dynamic>.from(toJson(value));
          if (removeIds) json.remove('id');
          return json;
        }).toList();
      }

      final data = <String, dynamic>{
        'bikaComicHistory': await read(
          legacy.listBikaHistories(),
          (e) => e.toJson(),
        ),
        'bikaComicDownload': await read(
          legacy.listBikaDownloads(),
          (e) => e.toJson(),
        ),
        'jmFavorite': await read(legacy.listJmFavorites(), (e) => e.toJson()),
        'jmHistory': await read(legacy.listJmHistories(), (e) => e.toJson()),
        'jmDownload': await read(legacy.listJmDownloads(), (e) => e.toJson()),
        'unifiedComicFavorite': await read(
          favorites.getAll(),
          (e) => e.toJson(),
        ),
        'unifiedComicHistory': await read(
          histories.getAll(),
          (e) => e.toJson(),
        ),
        'comicFollow': await read(follows.getAll(), (e) => e.toJson()),
        'unifiedComicDownload': await read(
          downloads.getAll(),
          (e) => e.toJson(),
        ),
        'userSetting': await () async {
          final user = await userSettings.get();
          if (user == null) return <Map<String, dynamic>>[];
          final json = Map<String, dynamic>.from(user.toJson());
          if (removeIds) json.remove('id');
          return <Map<String, dynamic>>[json];
        }(),
        'downloadTask': await read(downloadTasks.getAll(), (e) => e.toJson()),
        'pluginConfig': await read(plugins.listConfigs(), (e) => e.toJson()),
        'pluginInfo': await read(
          plugins.listInfosWithScripts(),
          (e) => e.toJson(),
        ),
        'comicFolder': await read(
          Future<List<ComicFolder>>.value(exportedFolders),
          (e) => e.toJson(),
        ),
        'comicLink': await read(
          Future<List<ComicLink>>.value(exportedLinks),
          (e) => e.toJson(),
        ),
        'comicReadPreference': await read(
          readPreferences.getAll(),
          (e) => e.toJson(),
        ),
        'comicReadChapter': await read(
          readChapters.getAll(),
          (e) => e.toJson(),
        ),
        'searchBookmark': await read(bookmarks.getAll(), (e) => e.toJson()),
      };
      return jsonEncode(data);
    }, write: false);
  }

  @override
  Future<void> writeAllDataJsonFileAsync(
    String path, {
    bool removeIds = false,
    bool includeDownloadFolders = true,
  }) {
    final handle = _db.handle;
    return runInWorker(
      () => _writeAllDataJsonFile(
        handle,
        path,
        removeIds: removeIds,
        includeDownloadFolders: includeDownloadFolders,
      ),
    );
  }

  @override
  Future<GlobalSettingState?> restoreBackupData({
    required String? dataJsonPath,
    required bool includeDownloads,
    required String deviceId,
  }) {
    final handle = _db.handle;
    return runInWorker(
      () => _restoreBackupDataInWorker(
        handle,
        dataJsonPath: dataJsonPath,
        includeDownloads: includeDownloads,
        deviceId: deviceId,
      ),
    );
  }

  @override
  Future<R> runInIsolateWithDb<R>(FutureOr<R> Function(Database db) task) {
    return runInIsolate(_runDbTask<R>, (handle: _db.handle, task: task));
  }

  @override
  Future<R> runInWorkerWithDb<R>(FutureOr<R> Function(Database db) task) {
    // 句柄必须在调用方 isolate 取好：闭包只能捕获可跨 isolate 发送的值，
    // 不能带上 `_db`（BreezeDatabase 不可发送）。
    final message = (handle: _db.handle, task: task);
    return runInWorker(() => _runDbTask<R>(message));
  }

  @override
  Future<String> savePluginConfigValueJson(
    String pluginName,
    String key,
    String valueJson,
  ) {
    return rust.dbPluginConfigSave(
      handle: _db.handle,
      name: pluginName,
      key: key,
      value: valueJson,
    );
  }

  @override
  Future<String> loadPluginConfigValueJson(
    String pluginName,
    String key,
    String fallbackJson,
  ) {
    return rust.dbPluginConfigLoad(
      handle: _db.handle,
      name: pluginName,
      key: key,
      fallback: fallbackJson,
    );
  }

  @override
  Future<void> close() => _db.close();
}

/// 一次后台数据库任务：连接句柄由调用方 isolate 取好，任务在目标 isolate 执行。
typedef _DbTaskMessage<R> = ({
  int handle,
  FutureOr<R> Function(Database db) task,
});

/// isolate 入口：`initRustLib()` + 重建门面后执行任务。
Future<R> _runDbTask<R>(_DbTaskMessage<R> message) async {
  await initRustLib();
  return message.task(SqliteDatabase.fromHandle(message.handle));
}

/// 在 worker 池内读取全库 JSON 并落盘：全库序列化/编码不占 UI isolate。
Future<void> _writeAllDataJsonFile(
  int handle,
  String path, {
  required bool removeIds,
  required bool includeDownloadFolders,
}) async {
  await initRustLib();
  final json = await SqliteDatabase.fromHandle(handle).collectAllDataJson(
    removeIds: removeIds,
    includeDownloadFolders: includeDownloadFolders,
  );
  await File(path).writeAsString(json);
}

/// 在 worker 池内重建 SQLite 门面并原子导入备份数据。
Future<GlobalSettingState?> _restoreBackupDataInWorker(
  int handle, {
  required String? dataJsonPath,
  required bool includeDownloads,
  required String deviceId,
}) async {
  await initRustLib();
  return restoreBackupDataInTransaction(
    SqliteDatabase.fromHandle(handle),
    dataJsonPath: dataJsonPath,
    includeDownloads: includeDownloads,
    deviceId: deviceId,
  );
}
