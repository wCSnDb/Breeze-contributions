import 'package:zephyr/database/db.dart';
import 'package:zephyr/database/db_read.dart';
import 'package:zephyr/database/row_codec.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/object_box/model_json_codec.dart';

const _preferenceInsert =
    'INSERT INTO "ComicReadPreference" '
    '("uniqueKey","source","comicId","readMode","updatedAt","deleted",'
    '"overridesJson") VALUES (?,?,?,?,?,?,?)';

const _preferenceUpsert =
    'INSERT INTO "ComicReadPreference" '
    '("id","uniqueKey","source","comicId","readMode","updatedAt","deleted",'
    '"overridesJson") VALUES (?,?,?,?,?,?,?,?) '
    'ON CONFLICT("id") DO UPDATE SET '
    '"uniqueKey"=excluded."uniqueKey","source"=excluded."source",'
    '"comicId"=excluded."comicId","readMode"=excluded."readMode",'
    '"updatedAt"=excluded."updatedAt","deleted"=excluded."deleted",'
    '"overridesJson"=excluded."overridesJson"';

/// 漫画阅读偏好仓库（阅读模式与逐漫画覆盖项）。
abstract interface class ComicReadPreferenceRepository {
  /// 数据表名（表变更流按它过滤）。
  static const String table = 'ComicReadPreference';

  Future<ComicReadPreference?> getByKey(String uniqueKey);

  Future<List<ComicReadPreference>> getAll();

  Future<List<ComicReadPreference>> listActive();

  Future<int> count();

  Future<int> put(ComicReadPreference value);

  Future<List<int>> putMany(List<ComicReadPreference> values);

  Future<int> removeAll();
}

class SqliteComicReadPreferenceRepository
    implements ComicReadPreferenceRepository {
  final BreezeDatabase db;

  const SqliteComicReadPreferenceRepository(this.db);

  static const String table = ComicReadPreferenceRepository.table;

  @override
  Future<ComicReadPreference?> getByKey(String uniqueKey) => runDbRead(
    db,
    sql: 'SELECT * FROM "ComicReadPreference" WHERE "uniqueKey" = ? LIMIT 1',
    params: <Object?>[uniqueKey],
    decode: _decodeFirst,
  );

  @override
  Future<List<ComicReadPreference>> getAll() => runDbRead(
    db,
    sql: 'SELECT * FROM "ComicReadPreference" ORDER BY "id"',
    decode: _decodeAll,
  );

  @override
  Future<List<ComicReadPreference>> listActive() => runDbRead(
    db,
    sql:
        'SELECT * FROM "ComicReadPreference" WHERE "deleted" = 0 '
        'ORDER BY "id"',
    decode: _decodeAll,
  );

  @override
  Future<int> count() => runDbRead(
    db,
    sql: 'SELECT COUNT(*) AS c FROM "ComicReadPreference"',
    decode: countFromRows,
  );

  @override
  Future<int> put(ComicReadPreference value) async {
    if (value.id > 0) {
      await db.execute(_preferenceUpsert, _params(value, includeId: true));
      return value.id;
    }
    final result = await db.execute(
      _preferenceInsert,
      _params(value, includeId: false),
    );
    value.id = result.lastInsertId;
    return value.id;
  }

  @override
  Future<List<int>> putMany(List<ComicReadPreference> values) async {
    if (values.isEmpty) return const <int>[];
    return db.transaction((tx) async {
      final ids = <int>[];
      for (final value in values) {
        ids.add(await _putInTx(tx, value));
      }
      return ids;
    });
  }

  @override
  Future<int> removeAll() async {
    final result = await db.execute('DELETE FROM "ComicReadPreference"');
    return result.changes;
  }

  Future<int> _putInTx(DbTransaction tx, ComicReadPreference value) async {
    if (value.id > 0) {
      await tx.execute(_preferenceUpsert, _params(value, includeId: true));
      return value.id;
    }
    final result = await tx.execute(
      _preferenceInsert,
      _params(value, includeId: false),
    );
    value.id = result.lastInsertId;
    return value.id;
  }

  List<Object?> _params(ComicReadPreference v, {required bool includeId}) {
    return <Object?>[
      if (includeId) v.id,
      v.uniqueKey,
      v.source,
      v.comicId,
      v.readMode,
      dateToDb(v.updatedAt),
      boolToDb(v.deleted),
      jsonObjectToField(v.overrides),
    ];
  }

  static ComicReadPreference _decodeRow(Map<String, dynamic> row) {
    return ComicReadPreference.fromJson(
      normalizeRow(
        withDefaultId(row),
        dates: const <String>{'updatedAt'},
        bools: const <String>{'deleted'},
      ),
    );
  }

  static List<ComicReadPreference> _decodeAll(
    List<Map<String, dynamic>> rows,
  ) => rows.map(_decodeRow).toList();

  static ComicReadPreference? _decodeFirst(List<Map<String, dynamic>> rows) =>
      rows.isEmpty ? null : _decodeRow(rows.first);
}

const _chapterInsert =
    'INSERT INTO "ComicReadChapter" '
    '("uniqueKey","source","comicId","chapterId","chapterTitle",'
    '"chapterOrder","readAt","updatedAt","isRead","readPercent") VALUES (?,?,?,?,?,?,?,?,?,?)';

const _chapterUpsert =
    'INSERT INTO "ComicReadChapter" '
    '("id","uniqueKey","source","comicId","chapterId","chapterTitle",'
    '"chapterOrder","readAt","updatedAt","isRead","readPercent") VALUES (?,?,?,?,?,?,?,?,?,?,?) '
    'ON CONFLICT("id") DO UPDATE SET '
    '"uniqueKey"=excluded."uniqueKey","source"=excluded."source",'
    '"comicId"=excluded."comicId","chapterId"=excluded."chapterId",'
    '"chapterTitle"=excluded."chapterTitle",'
    '"chapterOrder"=excluded."chapterOrder","readAt"=excluded."readAt",'
    '"updatedAt"=excluded."updatedAt","isRead"=excluded."isRead",'
    '"readPercent"=excluded."readPercent"';

/// 已读章节仓库。
abstract interface class ComicReadChapterRepository {
  /// 数据表名（表变更流按它过滤）。
  static const String table = 'ComicReadChapter';

  Future<ComicReadChapter?> getByKey(String uniqueKey);

  Future<List<ComicReadChapter>> listByComic({
    required String source,
    required String comicId,
  });

  Future<Map<String, int?>> readProgress(String source, String comicId);

  Future<List<ComicReadChapter>> getAll();

  Future<int> count();

  Future<void> recordRead(ComicReadChapter value);

  Future<void> markUnread(String source, String comicId, List<String> chapterIds);

  Future<int> put(ComicReadChapter value);

  Future<List<int>> putMany(List<ComicReadChapter> values);

  Future<int> removeAll();
}

class SqliteComicReadChapterRepository implements ComicReadChapterRepository {
  final BreezeDatabase db;

  const SqliteComicReadChapterRepository(this.db);

  static const String table = ComicReadChapterRepository.table;

  @override
  Future<ComicReadChapter?> getByKey(String uniqueKey) => runDbRead(
    db,
    sql: 'SELECT * FROM "ComicReadChapter" WHERE "uniqueKey" = ? LIMIT 1',
    params: <Object?>[uniqueKey],
    decode: _decodeFirst,
  );

  @override
  Future<List<ComicReadChapter>> listByComic({
    required String source,
    required String comicId,
  }) => runDbRead(
    db,
    sql:
        'SELECT * FROM "ComicReadChapter" WHERE "source" = ? AND '
        '"comicId" = ? ORDER BY "chapterOrder", "id"',
    params: <Object?>[source, comicId],
    decode: _decodeAll,
  );

  @override
  Future<Map<String, int?>> readProgress(String source, String comicId) async {
    final rows = await db.query(
      'SELECT "chapterId","readPercent" FROM "ComicReadChapter" '
      'WHERE "source"=? AND "comicId"=? AND "isRead"=1 AND length("chapterId")>0',
      [source, comicId],
    );
    return {
      for (final row in rows) row['chapterId'] as String: row['readPercent'] as int?,
    };
  }

  @override
  Future<List<ComicReadChapter>> getAll() => runDbRead(
    db,
    sql: 'SELECT * FROM "ComicReadChapter" ORDER BY "id"',
    decode: _decodeAll,
  );

  @override
  Future<int> count() => runDbRead(
    db,
    sql: 'SELECT COUNT(*) AS c FROM "ComicReadChapter"',
    decode: countFromRows,
  );

  @override
  Future<void> recordRead(ComicReadChapter value) async {
    await db.execute(
      '$_chapterInsert ON CONFLICT("uniqueKey") DO UPDATE SET '
      '"chapterTitle"=excluded."chapterTitle","chapterOrder"=excluded."chapterOrder",'
      '"readAt"=excluded."readAt","updatedAt"=excluded."updatedAt","isRead"=1,'
      '"readPercent"=CASE WHEN "readPercent" IS NULL THEN excluded."readPercent" '
      'WHEN excluded."readPercent" IS NULL THEN "readPercent" '
      'ELSE MAX("readPercent",excluded."readPercent") END',
      _params(value, includeId: false),
    );
  }

  @override
  Future<void> markUnread(String source, String comicId, List<String> chapterIds) async {
    if (chapterIds.isEmpty) return;
    final now = dateToDb(DateTime.now());
    await db.transaction((tx) async {
      for (final chunk in chunkParams(chapterIds)) {
        final marks = List.filled(chunk.length, '?').join(',');
        await tx.execute(
          'UPDATE "ComicReadChapter" SET "isRead"=0,"readPercent"=NULL,"updatedAt"=? '
          'WHERE "source"=? AND "comicId"=? AND "isRead"=1 AND "chapterId" IN ($marks)',
          [now, source, comicId, ...chunk],
        );
      }
    });
  }

  @override
  Future<int> put(ComicReadChapter value) async {
    if (value.id > 0) {
      await db.execute(_chapterUpsert, _params(value, includeId: true));
      return value.id;
    }
    final result = await db.execute(
      _chapterInsert,
      _params(value, includeId: false),
    );
    value.id = result.lastInsertId;
    return value.id;
  }

  @override
  Future<List<int>> putMany(List<ComicReadChapter> values) async {
    if (values.isEmpty) return const <int>[];
    return db.transaction((tx) async {
      final ids = <int>[];
      for (final value in values) {
        ids.add(await _putInTx(tx, value));
      }
      return ids;
    });
  }

  @override
  Future<int> removeAll() async {
    final result = await db.execute('DELETE FROM "ComicReadChapter"');
    return result.changes;
  }

  Future<int> _putInTx(DbTransaction tx, ComicReadChapter value) async {
    if (value.id > 0) {
      await tx.execute(_chapterUpsert, _params(value, includeId: true));
      return value.id;
    }
    final result = await tx.execute(
      _chapterInsert,
      _params(value, includeId: false),
    );
    value.id = result.lastInsertId;
    return value.id;
  }

  List<Object?> _params(ComicReadChapter v, {required bool includeId}) {
    return <Object?>[
      if (includeId) v.id,
      v.uniqueKey,
      v.source,
      v.comicId,
      v.chapterId,
      v.chapterTitle,
      v.chapterOrder,
      dateToDb(v.readAt),
      dateToDb(v.updatedAt),
      boolToDb(v.isRead),
      v.readPercent,
    ];
  }

  static ComicReadChapter _decodeRow(Map<String, dynamic> row) {
    return ComicReadChapter.fromJson(
      normalizeRow(
        withDefaultId(row),
        dates: const <String>{'readAt', 'updatedAt'},
        bools: const <String>{'isRead'},
      ),
    );
  }

  static List<ComicReadChapter> _decodeAll(List<Map<String, dynamic>> rows) =>
      rows.map(_decodeRow).toList();

  static ComicReadChapter? _decodeFirst(List<Map<String, dynamic>> rows) =>
      rows.isEmpty ? null : _decodeRow(rows.first);
}
