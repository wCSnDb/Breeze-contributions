import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:zephyr/main.dart';
import 'package:zephyr/database/database.dart';

import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/object_box/model_json_codec.dart';
import 'package:zephyr/page/bookshelf/method/local_comic_import.dart';
import 'package:zephyr/page/bookshelf/method/local_comic_scanner.dart';
import 'package:zephyr/page/comic_edit/method/comic_edit_document.dart';
import 'package:zephyr/page/comic_info/method/export_comic.dart'
    show detectImageExtension;
import 'package:zephyr/service/download/download_asset_store.dart';
import 'package:zephyr/service/download/models/download_task_json.dart';
import 'package:zephyr/type/enum.dart';

export 'package:zephyr/database/database.dart' show ComicEditLockedException;

/// 已下载漫画的编辑入口。
///
/// 只改元数据与文件位置，不做任何图片重编码。所有写操作都先检查
/// “该漫画没有未完成下载任务”，避免和下载保存互相覆盖。
class ComicEditService {
  const ComicEditService();

  Future<UnifiedComicDownload?> findRecord(String from, String comicId) async {
    try {
      return await database.downloads.getByKey(
        buildDownloadTaskKey(from, comicId),
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasIncompleteDownload(String from, String comicId) =>
      database.hasIncompleteDownload(from, comicId);

  ComicEditDocument loadDocument(UnifiedComicDownload record) {
    return ComicEditDocument.fromJson(
      chaptersJson: record.chapters,
      detailJson: record.detailJson,
    );
  }
}

typedef _Asset = ({PictureType type, String chapter, String path});

/// 一次编辑页面的草稿。下载文件在保存前只读；导入的临时文件随草稿释放。
class ComicEditDraft {
  ComicEditDraft(this.record) : original = _service.loadDocument(record) {
    document = original;
  }

  static const _service = ComicEditService();
  UnifiedComicDownload record;
  ComicEditDocument original;
  late ComicEditDocument document;
  bool get dirty => !identical(original, document);

  Directory? _temp;
  final _sources = <_Asset, File>{};

  _Asset _page(String storageId, String path) => (
    type: PictureType.page,
    chapter: storageId,
    path: normalizeStoredAssetPath(path),
  );

  _Asset _cover(String path) => (
    type: PictureType.cover,
    chapter: '',
    path: normalizeStoredAssetPath(path),
  );

  DownloadAssetStore _store(_Asset key, [String? rawPath]) =>
      DownloadAssetStore(
        from: record.source,
        cartoonId: record.comicId,
        chapterId: '',
        path: rawPath ?? key.path,
        storageChapterId: key.chapter,
        pictureType: key.type,
      );

  Iterable<String> _paths(Map<String, dynamic> chapter) =>
      (chapter['images'] as List? ?? const [])
          .whereType<Map>()
          .map((image) => image['path']?.toString() ?? '')
          .where((path) => path.trim().isNotEmpty);

  Map<_Asset, String> _assets(ComicEditDocument doc) {
    final result = <_Asset, String>{};
    for (final chapter in doc.chapters) {
      final storage = comicEditChapterStorageId(chapter);
      for (final path in _paths(chapter)) {
        result[_page(storage, path)] = path;
      }
    }
    final path = comicImageFromField(doc.cover).path;
    if (path.isNotEmpty) result[_cover(path)] = path;
    return result;
  }

  File? get coverPreview {
    final path = document.cover['path']?.toString() ?? '';
    return path.isEmpty ? null : _sources[_cover(path)];
  }

  Future<String> resolvePage(String storageId, String path) async {
    final key = _page(storageId, path);
    return _sources[key]?.path ??
        (await _store(key, path).findExistingDownload())?.path ??
        '';
  }

  Future<File> _stage(File source) async {
    final dir = _temp ??= await Directory.systemTemp.createTemp(
      'breeze_comic_edit_',
    );
    return source.copy(p.join(dir.path, const Uuid().v4()));
  }

  Future<void> updateCover(File file) async {
    final extension = await detectImageExtension(file);
    final id = const Uuid().v4();
    final name = 'cover_$id$extension';
    final staged = await _stage(file);
    _sources[_cover(name)] = staged;
    document = document.setCover({
      'id': 'local_cover_$id',
      'url': '',
      'name': name,
      'path': name,
      'extern': {
        ...?document.cover['extern'] as Map?,
        'path': name,
        'local': true,
      },
    });
  }

  Map<String, dynamic> _chapter(String id) => document.chapters.firstWhere(
    (chapter) => comicEditChapterId(chapter) == id,
  );

  Future<void> updateCoverFromImage(String chapterId, String path) async {
    final source = await resolvePage(
      comicEditChapterStorageId(_chapter(chapterId)),
      path,
    );
    if (source.isEmpty) throw StateError('image not found: $path');
    await updateCover(File(source));
  }

  Set<String> _usedNames(String storageId) => {
    for (final doc in {original, document})
      for (final chapter in doc.chapters)
        if (comicEditChapterStorageId(chapter) == storageId)
          for (final path in _paths(chapter)) normalizeStoredAssetPath(path),
  };

  Future<String> _availableName(
    String storage,
    String name,
    Set<String> used,
  ) async {
    var candidate = uniqueLocalImageName(name, used);
    while (await _store(_page(storage, candidate)).findExistingDownload() !=
        null) {
      candidate = uniqueLocalImageName(name, used);
    }
    return candidate;
  }

  Future<List<Map<String, dynamic>>> _importImages(
    String storage,
    Iterable<File> files,
    Set<String> used,
  ) async {
    final images = <Map<String, dynamic>>[];
    for (final file in files) {
      final name = p.basename(file.path);
      if (!LocalComicScanner.isImageFile(name)) {
        throw FormatException('Unsupported image: $name');
      }
      final path = await _availableName(storage, name, used);
      _sources[_page(storage, path)] = await _stage(file);
      images.add({
        'id': 'local:${const Uuid().v4()}',
        'name': name,
        'path': path,
        'url': '',
        'extern': {'local': true},
      });
    }
    return images;
  }

  Future<void> importImagesToChapter(String chapterId, List<File> files) async {
    final storage = comicEditChapterStorageId(_chapter(chapterId));
    final images = await _importImages(storage, files, _usedNames(storage));
    if (images.isNotEmpty) document = document.appendImages(chapterId, images);
  }

  Future<void> importChaptersFromPath({
    required String sourcePath,
    required bool isDirectory,
    String? cleanupRoot,
    String uncategorizedName = '未分类',
  }) async {
    final name = isDirectory ? p.basename(sourcePath) : '';
    final scan = await prepareLocalComicScan(
      sourcePath: sourcePath,
      isDirectory: isDirectory,
      cleanupRoot: cleanupRoot,
      uncategorizedName: uncategorizedName,
      rootGroupTitle: name.toLowerCase() == document.title.toLowerCase()
          ? ''
          : name,
    );
    try {
      final chapters = <Map<String, dynamic>>[];
      for (final chapter in scan.scan.chapters) {
        final id = 'local:${const Uuid().v4()}';
        chapters.add({
          'id': id,
          'name': chapter.name,
          'order': 0,
          'logicalKey': id,
          'taskChapterId': '',
          'storageChapterId': id,
          'groupTitle': chapter.groupTitle,
          'images': await _importImages(
            id,
            chapter.images.map((image) => File(image.path)),
            {},
          ),
        });
      }
      if (chapters.isEmpty) throw StateError('no comic images found');
      document = document.addChapters(chapters);
    } finally {
      await scan.dispose();
    }
  }

  Future<void> moveImages(
    String sourceId,
    String targetId,
    List<String> paths,
  ) async {
    if (sourceId == targetId) return;
    final storage = comicEditChapterStorageId(_chapter(sourceId));
    final targetChapter = _chapter(targetId);
    final target = comicEditChapterStorageId(targetChapter);
    final used = _usedNames(target);
    final targetPaths = _paths(targetChapter)
        .map((path) => normalizeStoredAssetPath(path))
        .toSet();
    final names = <String, String>{};
    for (final path in paths) {
      final normalized = normalizeStoredAssetPath(path);
      if (storage == target && !targetPaths.contains(normalized)) continue;
      final source = await resolvePage(storage, path);
      if (source.isEmpty) throw StateError('image not found: $path');
      final name = await _availableName(target, normalized, used);
      names[path] = name;
      _sources[_page(target, name)] = File(source);
    }
    document = document.moveImages(
      sourceChapterId: sourceId,
      targetChapterId: targetId,
      imagePaths: paths,
      pathOverrides: names,
    );
  }

  Future<void> save() async {
    if (!dirty) return;
    final before = _assets(original);
    final after = _assets(document);
    final created = <File>[];
    final titleChanged = document.title != original.title;
    final coverChanged = coverPreview != null;
    try {
      for (final entry in _sources.entries) {
        if (!after.containsKey(entry.key)) continue;
        final store = _store(entry.key);
        final dest = File(await store.canonicalDownloadPath());
        await dest.parent.create(recursive: true);
        // 独占预留新路径，失败时只清理本次保存创建的文件。
        await dest.create(exclusive: true);
        created.add(dest);
        await store.copyFileAtomically(
          sourcePath: entry.value.path,
          finalPath: dest.path,
        );
      }
      record = await database.saveEditedDownload(
        original: record,
        chapters: document.toChaptersJson(),
        detailJson: document.toDetailJson(),
        titleOverride: titleChanged ? document.title : null,
        coverOverride: coverChanged
            ? comicImageFromField(document.cover)
            : null,
      );
    } catch (_) {
      for (final file in created) {
        await _remove(file);
      }
      rethrow;
    }
    original = document;
    for (final entry in before.entries.where(
      (e) => !after.containsKey(e.key),
    )) {
      try {
        final store = _store(entry.key, entry.value);
        final old = entry.key.type == PictureType.cover
            ? await store.findCanonicalDownload()
            : await store.findExistingDownload();
        if (old != null) await _remove(File(old.path));
      } catch (e) {
        logger.w('清理已移除的漫画图片失败', error: e);
      }
    }
    await dispose();
  }

  Future<void> _remove(FileSystemEntity entity) async {
    try {
      await entity.delete(recursive: entity is Directory);
    } on FileSystemException catch (e) {
      logger.w('清理漫画编辑文件失败: ${entity.path}', error: e);
    }
  }

  Future<void> dispose() async {
    _sources.clear();
    final dir = _temp;
    _temp = null;
    if (dir != null) await _remove(dir);
  }
}
