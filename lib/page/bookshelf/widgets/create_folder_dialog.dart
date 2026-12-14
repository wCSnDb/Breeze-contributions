import 'package:material_ui/material_ui.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/page/bookshelf/bloc/folder_shelf_state.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/widgets/comic_simplify_entry/comic_simplify_entry_info.dart';
import 'package:zephyr/widgets/comic_simplify_entry/cover.dart';

typedef FolderDraft = ({String name, Set<String> folders, Set<String> comics});
typedef _Item = ({
  String id,
  String title,
  bool folder,
  ComicSimplifyEntryInfo? cover,
});

Future<FolderDraft?> showCreateFolderDialog(
  BuildContext context, {
  FolderShelfState? selection,
}) => showCalmPanelDialog<FolderDraft>(
  context: context,
  builder: (_, sheet) => _FolderEditor(selection: selection, sheet: sheet),
);

class _FolderEditor extends StatefulWidget {
  const _FolderEditor({required this.selection, required this.sheet});

  final FolderShelfState? selection;
  final bool sheet;

  @override
  State<_FolderEditor> createState() => _FolderEditorState();
}

class _FolderEditorState extends State<_FolderEditor> {
  final _name = TextEditingController();
  final _items = <_Item>[];
  final _selected = <_Item>{};
  bool _adding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final state = widget.selection;
    if (state == null) return;
    for (final folder in state.folders) {
      final path = '${state.currentPath}/${folder.name}';
      _items.add((
        id: path,
        title: folder.name,
        folder: true,
        cover: state.folderCovers[path],
      ));
    }
    for (final comic in state.comics) {
      _items.add((
        id: comicFavoriteKey(comic.from, comic.id),
        title: comic.title,
        folder: false,
        cover: comic,
      ));
    }
    _selected.addAll(
      _items.where(
        (item) =>
            (item.folder ? state.selectedFolderPaths : state.selectedComicKeys)
                .contains(item.id),
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final error = name.isEmpty
        ? t.bookshelf.folderNameEmpty
        : name.contains('/')
        ? t.bookshelf.folderNameSlash
        : widget.selection?.folders.any((f) => f.name == name) == true
        ? t.bookshelf.folderNameExists
        : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop<FolderDraft>((
      name: name,
      folders: {
        for (final item in _selected)
          if (item.folder) item.id,
      },
      comics: {
        // 自动封面使用最近加入的一本，按逆序写入使首本与预览一致。
        for (final item in _items.reversed)
          if (!item.folder && _selected.contains(item)) item.id,
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.calm;
    final pending = _items.where(_selected.contains).toList();
    final items = _adding ? _items : pending;
    final preview = pending
        .where((item) => !item.folder)
        .map((item) => item.cover)
        .whereType<ComicSimplifyEntryInfo>()
        .firstOrNull;
    void close() => Navigator.of(context).pop();
    return CalmDialogSurface(
      title: t.bookshelf.newFolder,
      icon: Icons.create_new_folder_outlined,
      isBottomSheet: widget.sheet,
      onClose: close,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SizedBox(
                width: 66,
                height: 88,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _thumbnail(preview),
                    if (preview != null)
                      const Positioned(
                        left: 5,
                        top: 5,
                        child: Icon(
                          Icons.folder_rounded,
                          color: Colors.white,
                          shadows: [Shadow(blurRadius: 6)],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: CalmTextField(
                  controller: _name,
                  hintText: t.bookshelf.folderName,
                  errorText: _error,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _submit(),
                ),
              ),
            ],
          ),
          if (widget.selection != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_adding ? t.bookshelf.addItems : t.bookshelf.pendingItems} · ${pending.length}',
                  ),
                ),
                CalmIconButton(
                  icon: _adding ? Icons.check_rounded : Icons.add_rounded,
                  tooltip: _adding ? t.common.ok : t.bookshelf.addItems,
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    setState(() => _adding = !_adding);
                  },
                ),
              ],
            ),
            if (items.isNotEmpty)
              SizedBox(
                height: (MediaQuery.sizeOf(context).height * .36)
                    .clamp(120.0, 320.0)
                    .toDouble(),
                child: GridView.builder(
                  key: ValueKey(_adding),
                  primary: false,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 108,
                    childAspectRatio: .73,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, index) {
                    final item = items[index];
                    final selected = _selected.contains(item);
                    return Tooltip(
                      message: item.title,
                      child: GestureDetector(
                        onTap: () => setState(() {
                          if (selected) {
                            _selected.remove(item);
                          } else {
                            _selected.add(item);
                          }
                        }),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _thumbnail(item.cover),
                            if (item.folder)
                              const Positioned(
                                left: 5,
                                bottom: 5,
                                child: Icon(Icons.folder, color: Colors.white),
                              ),
                            Positioned(
                              top: 4,
                              right: 4,
                              child: CircleAvatar(
                                radius: 10,
                                backgroundColor: selected && _adding
                                    ? c.accent
                                    : c.surface,
                                child: Icon(
                                  !_adding
                                      ? Icons.close
                                      : selected
                                      ? Icons.check
                                      : Icons.add,
                                  color: selected && _adding
                                      ? c.accentFg
                                      : c.text,
                                  size: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
      actions: [
        CalmButton(
          label: t.common.cancel,
          variant: CalmButtonVariant.ghost,
          onPressed: close,
        ),
        CalmButton(
          label: t.common.ok,
          variant: CalmButtonVariant.primary,
          onPressed: _submit,
        ),
      ],
    );
  }

  Widget _thumbnail(ComicSimplifyEntryInfo? info) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: info == null
        ? ColoredBox(
            color: context.calm.accentSoft,
            child: Icon(
              Icons.folder_rounded,
              size: 36,
              color: context.calm.accent,
            ),
          )
        : CoverWidget(
            key: ValueKey(info),
            fileServer: info.fileServer,
            path: info.path,
            id: info.id,
            pictureType: info.pictureType,
            from: info.from,
            roundedCorner: false,
          ),
  );
}
