import 'dart:async';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/page/comic_edit/method/comic_edit_document.dart';
import 'package:zephyr/page/comic_edit/method/comic_edit_service.dart';
import 'package:zephyr/widgets/toast.dart';

class ComicEditState {
  const ComicEditState({
    this.loading = true,
    this.busy = false,
    this.imageRevision = 0,
    this.locked = false,
    this.error = '',
    this.record,
    this.document,
    this.selectedChapterId = '',
    this.selectedImagePaths = const <String>{},
  });

  final bool loading;
  final bool busy;
  final Object imageRevision;
  final bool locked;
  final String error;
  final UnifiedComicDownload? record;
  final ComicEditDocument? document;
  final String selectedChapterId;
  final Set<String> selectedImagePaths;

  List<Map<String, dynamic>> get chapters =>
      document?.chapterMaps ?? const <Map<String, dynamic>>[];

  String get title => document?.title ?? record?.title ?? '';

  Map<String, dynamic> get cover =>
      document?.cover ?? const <String, dynamic>{};

  Map<String, dynamic>? get selectedChapter {
    final id = selectedChapterId;
    for (final chapter in chapters) {
      if (comicEditChapterId(chapter) == id) return chapter;
    }
    return chapters.isEmpty ? null : chapters.first;
  }

  List<Map<String, dynamic>> get selectedImages {
    final chapter = selectedChapter;
    if (chapter == null) return const <Map<String, dynamic>>[];
    return ((chapter['images'] as List?) ?? const <dynamic>[])
        .whereType<Map>()
        .map((image) => Map<String, dynamic>.from(image))
        .toList();
  }

  ComicEditState copyWith({
    bool? loading,
    bool? busy,
    Object? imageRevision,
    bool? locked,
    String? error,
    UnifiedComicDownload? record,
    ComicEditDocument? document,
    String? selectedChapterId,
    Set<String>? selectedImagePaths,
  }) {
    return ComicEditState(
      loading: loading ?? this.loading,
      busy: busy ?? this.busy,
      imageRevision: imageRevision ?? this.imageRevision,
      locked: locked ?? this.locked,
      error: error ?? this.error,
      record: record ?? this.record,
      document: document ?? this.document,
      selectedChapterId: selectedChapterId ?? this.selectedChapterId,
      selectedImagePaths: selectedImagePaths ?? this.selectedImagePaths,
    );
  }
}

class ComicEditCubit extends Cubit<ComicEditState> {
  ComicEditCubit({required this.from, required this.comicId})
    : super(const ComicEditState());

  final String from;
  final String comicId;

  static const _service = ComicEditService();

  ComicEditDraft? _draft;
  Future<void>? _pending;
  bool get hasChanges => _draft?.dirty ?? false;
  File? get coverPreview => _draft?.coverPreview;
  Future<String> resolvePage(String storage, String path) =>
      _draft?.resolvePage(storage, path) ?? Future.value('');

  @override
  Future<void> close() async {
    final closed = super.close();
    await _pending;
    await _draft?.dispose();
    await closed;
  }

  Future<void> load() async {
    if (isClosed || state.busy) return;
    emit(state.copyWith(loading: true, error: ''));
    try {
      final record = await _service.findRecord(from, comicId);
      if (isClosed) return;
      if (record == null) {
        emit(ComicEditState(loading: false, error: t.comicEdit.notFound));
        return;
      }
      final locked = await _service.hasIncompleteDownload(from, comicId);
      if (isClosed) return;
      if (locked) {
        emit(state.copyWith(loading: false, locked: true, record: record));
        return;
      }
      // 有草稿时，重新读取预览即可；保存时会再次核对下载记录。
      if (!hasChanges) {
        await _draft?.dispose();
        if (isClosed) return;
        _draft = ComicEditDraft(record);
      }
      final document = _draft!.document;
      emit(
        state.copyWith(
          loading: false,
          locked: false,
          imageRevision: Object(),
          record: record,
          document: document,
          selectedChapterId: _resolveSelectedChapter(
            document,
            state.selectedChapterId,
          ),
          selectedImagePaths: const <String>{},
        ),
      );
    } catch (e) {
      if (!isClosed) emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> save(String title) => _edit((draft) async {
    if (title.trim().isEmpty) throw ArgumentError(t.comicEdit.titleEmpty);
    if (draft.document.title != title.trim()) {
      draft.document = draft.document.setTitle(title);
    }
    await draft.save();
    if (!isClosed) showSuccessToast(t.comicEdit.saveSuccess);
  });

  Future<void> saveCover(File file) =>
      _edit((draft) => draft.updateCover(file));
  Future<void> saveCoverFromImage(String id, String path) =>
      _edit((draft) => draft.updateCoverFromImage(id, path));

  Future<void> renameChapter(String id, String name) => _edit((draft) {
    if (name.trim().isEmpty) throw ArgumentError(t.comicEdit.chapterNameEmpty);
    draft.document = draft.document.renameChapter(id, name.trim());
  });

  Future<void> addChapter(String name) {
    final id = 'local:${const Uuid().v4()}';
    return _edit((draft) {
      if (name.trim().isEmpty) {
        throw ArgumentError(t.comicEdit.chapterNameEmpty);
      }
      draft.document = draft.document.addChapter(id: id, name: name.trim());
    }, select: id);
  }

  Future<void> deleteChapter(String id) => _edit((draft) {
    draft.document = draft.document.removeChapter(id);
  });

  Future<void> setChapterVolume(String id, String groupTitle) => _edit((draft) {
    draft.document = draft.document.setChapterVolume(id, groupTitle);
  });

  Future<void> importImagesToChapter(String id, List<File> files) =>
      _edit((draft) => draft.importImagesToChapter(id, files), select: id);

  Future<void> importChaptersFromPath({
    required String sourcePath,
    required bool isDirectory,
    String? cleanupRoot,
    String uncategorizedName = '未分类',
  }) => _edit(
    (draft) => draft.importChaptersFromPath(
      sourcePath: sourcePath,
      isDirectory: isDirectory,
      cleanupRoot: cleanupRoot,
      uncategorizedName: uncategorizedName,
    ),
  );

  Future<void> reorderChapters(int oldIndex, int newIndex) => _edit((draft) {
    final ordered = draft.document.chapters.map(comicEditChapterId).toList();
    final moved = ordered.removeAt(oldIndex);
    ordered.insert(newIndex, moved);
    draft.document = draft.document.reorderChapters(ordered);
  });

  void selectChapter(String chapterId) {
    emit(
      state.copyWith(
        selectedChapterId: chapterId,
        selectedImagePaths: const <String>{},
      ),
    );
  }

  void toggleImage(String path) {
    final next = Set<String>.from(state.selectedImagePaths);
    if (!next.add(path)) {
      next.remove(path);
    }
    emit(state.copyWith(selectedImagePaths: next));
  }

  void selectAllImages() {
    final paths = state.selectedImages
        .map((image) => image['path']?.toString() ?? '')
        .where((path) => path.isNotEmpty)
        .toSet();
    emit(state.copyWith(selectedImagePaths: paths));
  }

  void clearSelection() {
    emit(state.copyWith(selectedImagePaths: const <String>{}));
  }

  Future<void> reorderImages(List<String> paths) => _edit((draft) {
    draft.document = draft.document.reorderImages(
      state.selectedChapterId,
      paths,
    );
  });

  Future<void> deleteSelectedImages() => _edit((draft) {
    draft.document = draft.document.removeImages(
      state.selectedChapterId,
      state.selectedImagePaths.toList(),
    );
  });

  Future<void> moveSelectedToChapter(String target) => _edit(
    (draft) => draft.moveImages(
      state.selectedChapterId,
      target,
      state.selectedImagePaths.toList(),
    ),
    select: target,
  );

  Future<void> _edit(
    FutureOr<void> Function(ComicEditDraft) action, {
    String? select,
  }) {
    final draft = _draft;
    if (isClosed ||
        draft == null ||
        state.loading ||
        state.busy ||
        state.locked) {
      return Future.value();
    }
    return _pending = _apply(draft, action, select);
  }

  Future<void> _apply(
    ComicEditDraft draft,
    FutureOr<void> Function(ComicEditDraft) action,
    String? select,
  ) async {
    emit(state.copyWith(busy: true, error: ''));
    try {
      await action(draft);
      if (isClosed) return;
      emit(
        state.copyWith(
          busy: false,
          document: draft.document,
          record: draft.record,
          imageRevision: draft.dirty ? null : Object(),
          selectedChapterId: _resolveSelectedChapter(
            draft.document,
            select ?? state.selectedChapterId,
          ),
          selectedImagePaths: const {},
        ),
      );
    } on ComicEditLockedException {
      if (!isClosed) emit(state.copyWith(busy: false, locked: true));
    } catch (e) {
      if (!isClosed) emit(state.copyWith(busy: false, error: e.toString()));
    }
  }

  String _resolveSelectedChapter(ComicEditDocument document, String current) {
    final chapters = document.chapterMaps;
    if (chapters.isEmpty) return '';
    for (final chapter in chapters) {
      if (comicEditChapterId(chapter) == current) return current;
    }
    return comicEditChapterId(chapters.first);
  }
}
