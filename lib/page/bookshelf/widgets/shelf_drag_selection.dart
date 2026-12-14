part of 'folder_shelf_page.dart';

typedef _ShelfId = ({bool folder, String key});

/// 长按由卡片原有的识别器胜出；这里只在松手时打开菜单，避免与列表滚动竞争。
class _ShelfDragSelection extends StatefulWidget {
  const _ShelfDragSelection({
    required this.ids,
    required this.selectionMode,
    required this.controller,
    required this.child,
  });

  final List<_ShelfId> ids;
  final bool selectionMode;
  final ScrollController controller;
  final Widget child;

  static void hold(BuildContext context, Offset position, VoidCallback action) {
    final state = context.findAncestorStateOfType<_ShelfDragSelectionState>();
    if (state == null || state._pointer == null) {
      action();
      return;
    }
    state._onRelease = action;
    state._start = position;
  }

  @override
  State<_ShelfDragSelection> createState() => _ShelfDragSelectionState();
}

class _ShelfDragSelectionState extends State<_ShelfDragSelection> {
  int? _pointer;
  Offset _start = Offset.zero;
  Offset _position = Offset.zero;
  VoidCallback? _onRelease;
  int? _anchor;
  int? _last;
  late FolderShelfState _initial;
  Timer? _timer;

  int? _hit(Offset position) {
    final page = context
        .findAncestorStateOfType<_FolderShelfPageContentState>()!;
    for (final cell in page._cells) {
      final rect = ComicCoverFlight.bounds(cell.context);
      if (rect != null && rect.contains(position)) return cell.widget.index;
    }
    return null;
  }

  void _begin() {
    _anchor = _hit(_start);
    if (_anchor == null) return;
    _onRelease = null;
    _initial = context.read<FolderShelfBloc>().state;
    _extend();
  }

  void _extend() {
    final anchor = _anchor;
    if (anchor == null || anchor >= widget.ids.length) return;
    final view = ComicCoverFlight.bounds(context);
    if (view == null) return;
    final dy = _position.dy;
    final edge = dy < view.top + 56
        ? dy - view.top - 56
        : dy > view.bottom - 88
        ? dy - view.bottom + 88
        : 0.0;
    if (edge == 0) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
        if (!widget.controller.hasClients) return;
        final scroll = widget.controller.position;
        final speed = (_position.dy < view.center.dy
            ? _position.dy - view.top - 56
            : _position.dy - view.bottom + 88);
        final next = (scroll.pixels + (speed * .23).clamp(-18.0, 18.0))
            .clamp(scroll.minScrollExtent, scroll.maxScrollExtent)
            .toDouble();
        if (next != scroll.pixels) scroll.jumpTo(next);
        _extend();
      });
    }
    final index =
        _hit(
          Offset(
            _position.dx,
            dy.clamp(view.top + 1, view.bottom - 1).toDouble(),
          ),
        ) ??
        _last ??
        anchor;
    if (index == _last || index >= widget.ids.length) return;
    _last = index;
    // 每次在手势起点的快照上应用区间，回拖时恢复原选中状态。
    final folders = {..._initial.selectedFolderPaths};
    final comics = {..._initial.selectedComicKeys};
    final first = widget.ids[anchor];
    final remove = (first.folder ? folders : comics).contains(first.key);
    for (final item in widget.ids.getRange(
      min(anchor, index),
      max(anchor, index) + 1,
    )) {
      final keys = item.folder ? folders : comics;
      if (remove) {
        keys.remove(item.key);
      } else {
        keys.add(item.key);
      }
    }
    context.read<FolderShelfBloc>().add(
      FolderShelfSelectRange(folders, comics),
    );
  }

  @override
  void didUpdateWidget(_ShelfDragSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller ||
        (oldWidget.selectionMode && !widget.selectionMode)) {
      _reset();
    }
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _pointer = _anchor = _last = null;
    _onRelease = null;
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (_pointer != null) return;
      _pointer = event.pointer;
      _start = _position = event.position;
    },
    onPointerMove: (event) {
      if (event.pointer != _pointer) return;
      _position = event.position;
      if (_onRelease != null && (_position - _start).distance > 10) {
        _begin();
      } else if (_anchor != null) {
        _extend();
      }
    },
    onPointerUp: (event) {
      if (event.pointer != _pointer) return;
      final release = _onRelease;
      _reset();
      release?.call();
    },
    onPointerCancel: (event) {
      if (event.pointer == _pointer) _reset();
    },
    child: GestureDetector(
      onHorizontalDragStart: widget.selectionMode ? (_) => _begin() : null,
      child: widget.child,
    ),
  );
}
