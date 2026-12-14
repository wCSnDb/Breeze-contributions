part of 'folder_shelf_page.dart';

/// 只登记懒加载列表中挂载的卡片，拖选和转场共用实际布局坐标。
class _ShelfCell extends StatefulWidget {
  const _ShelfCell({
    super.key,
    required this.index,
    required this.id,
    required this.builder,
  });
  final int index;
  final _ShelfId id;
  final Widget Function(Key coverKey) builder;

  @override
  State<_ShelfCell> createState() => _ShelfCellState();
}

class _ShelfCellState extends State<_ShelfCell> {
  final coverKey = GlobalKey();
  late final _FolderShelfPageContentState page;

  @override
  void initState() {
    super.initState();
    page = context.findAncestorStateOfType<_FolderShelfPageContentState>()!;
    page._cells.add(this);
  }

  @override
  void dispose() {
    page._cells.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = page._motion;
    return ListenableBuilder(
      listenable: motion,
      child: widget.builder(coverKey),
      builder: (_, child) => Opacity(
        opacity: motion.hidden.contains(widget.id) ? 0 : 1,
        child: _Reflow(
          origin: motion.origins[widget.id] ?? motion.expandFrom,
          animation: motion.controller,
          child: child!,
        ),
      ),
    );
  }
}

/// 直接在绘制时计算新旧位置的差，避免刷新后的第一帧先跳到终点。
class _Reflow extends SingleChildRenderObjectWidget {
  const _Reflow({
    required this.origin,
    required this.animation,
    required super.child,
  });
  final Offset? origin;
  final Animation<double> animation;

  @override
  _RenderReflow createRenderObject(BuildContext context) =>
      _RenderReflow(animation)..origin = origin;

  @override
  void updateRenderObject(BuildContext context, _RenderReflow renderObject) {
    renderObject.origin = origin;
  }
}

class _RenderReflow extends RenderProxyBox {
  _RenderReflow(this.animation);
  final Animation<double> animation;
  Offset? _origin;

  set origin(Offset? value) {
    if (_origin == value) return;
    if (attached && _origin != null) animation.removeListener(markNeedsPaint);
    _origin = value;
    if (attached && value != null) animation.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_origin != null) animation.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    if (_origin != null) animation.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final start = _origin;
    if (start != null && animation.value < 1) {
      final delta = start - localToGlobal(Offset.zero);
      offset += delta * (1 - Curves.easeOutCubic.transform(animation.value));
    }
    super.paint(context, offset);
  }
}

typedef _FlightSource = ({Rect rect, Widget preview});

class _ShelfMotion extends ChangeNotifier {
  _ShelfMotion(this.page) : controller = AnimationController(vsync: page);
  final _FolderShelfPageContentState page;
  final AnimationController controller;
  Rect? viewport;
  final hidden = <_ShelfId>{};
  final origins = <_ShelfId, Offset>{};
  final sources = <_FlightSource>[];
  Offset? expandFrom;
  Rect? target;
  Rect? label;
  String? name;
  bool busy = false;
  int get stagger => min(90, max(0, sources.length - 1) * 10);

  Future<void> run(FolderShelfEvent event) async {
    if (busy || !page.mounted) return;
    final bloc = page.context.read<FolderShelfBloc>();
    final state = bloc.state;
    final move = event is FolderShelfMoveSelected ? event : null;
    final dissolve = event is FolderShelfDissolveFolders ? event : null;
    final copy = event is FolderShelfCopySelected;
    final folders =
        dissolve?.paths ?? move?.sourceFolderPaths ?? state.selectedFolderPaths;
    final comics = move?.sourceComicKeys ?? state.selectedComicKeys;
    final targets = event is FolderShelfCopySelected
        ? event.targetPaths
        : move?.targetPaths;
    final view = ComicCoverFlight.bounds(page._viewport.currentContext);
    final animate =
        view != null && !MediaQuery.disableAnimationsOf(page.context);
    busy = true;
    try {
      final previous = <_ShelfId, Offset>{};
      if (animate) {
        viewport = view;
        name = move?.createFolderName;
        final cells = page._cells.toList()
          ..sort((a, b) => a.widget.index.compareTo(b.widget.index));
        for (final cell in cells) {
          final id = cell.widget.id;
          final card = ComicCoverFlight.bounds(cell.context);
          if (card == null) continue;
          previous[id] = card.topLeft;
          if (!view.overlaps(card)) continue;
          final folderCover = ComicCoverFlight.bounds(
            cell.coverKey.currentContext,
          );
          if (id.folder &&
              targets?.contains(id.key) == true &&
              folderCover != null &&
              target == null) {
            target = folderCover;
            // 目标名称位于封面下方（网格）或右边（详细行）。
            label = folderCover.width < card.width * .6
                ? Rect.fromLTRB(
                    folderCover.right,
                    card.top,
                    card.right,
                    card.bottom,
                  )
                : Rect.fromLTRB(
                    card.left,
                    folderCover.bottom,
                    card.right,
                    card.bottom,
                  );
          }
          if (!(id.folder ? folders : comics).contains(id.key)) continue;
          if (dissolve != null) {
            if (id.folder) expandFrom ??= card.topLeft;
            continue;
          }
          final snapshot = CoverWidget.snapshot(cell.context);
          final rect = folderCover ?? snapshot?.bounds;
          if (rect == null || !rect.overlaps(view)) continue;
          if (name != null) target ??= rect;
          if (!copy) hidden.add(id);
          sources.add((
            rect: rect,
            preview: snapshot == null
                ? ColoredBox(
                    color: page.context.calm.surface2,
                    child: const Icon(Icons.folder_rounded),
                  )
                : ComicCoverPreview(image: snapshot.image),
          ));
        }
      }
      controller.value = 0;
      final expand = expandFrom;
      expandFrom = null;
      notifyListeners();
      if (sources.isNotEmpty) {
        controller.duration = Duration(milliseconds: 270 + stagger);
        await controller.forward().orCancel;
      }
      if (!page.mounted ||
          bloc.isClosed ||
          bloc.state.currentPath != state.currentPath) {
        return;
      }
      // 成功时 Bloc 退出多选并重新加载，失败时立即还原源卡片。
      var loading = false;
      final refreshed = bloc.stream.firstWhere((next) {
        loading |= next.isLoading;
        return next.error != null || (loading && !next.isLoading);
      }, orElse: () => state);
      bloc.add(event);
      final result = await refreshed;
      if (!page.mounted || result.error != null || !animate || copy) return;
      hidden.clear();
      sources.clear();
      name = null;
      origins.addAll(previous);
      expandFrom = expand;
      if (move?.createFolderName != null && target != null) {
        origins[(
              folder: true,
              key: '${state.currentPath}/${move!.createFolderName}',
            )] =
            target!.topLeft;
      }
      controller.duration = const Duration(milliseconds: 180);
      notifyListeners();
      await controller.forward(from: 0).orCancel;
    } on TickerCanceled {
      // 页面离开。
    } finally {
      busy = false;
      sources.clear();
      hidden.clear();
      origins.clear();
      expandFrom = null;
      viewport = target = label = null;
      name = null;
      if (page.mounted) notifyListeners();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}

class _ShelfFlights extends StatelessWidget {
  const _ShelfFlights({required this.motion});
  final _ShelfMotion motion;
  static const _curve = Cubic(.16, .85, .2, 1);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: motion,
    builder: (context, _) {
      if (motion.sources.isEmpty) return const SizedBox.shrink();
      final view = motion.viewport;
      if (view == null) return const SizedBox.shrink();
      final local = Offset.zero & view.size;
      final visible = Rect.fromLTRB(
        0, 0, local.width, local.height - MobileNavScope.maybeInsetOf(context),
      );
      final target = motion.target?.shift(-view.topLeft);
      final destination =
          target ??
          Rect.fromCenter(center: local.topCenter, width: 32, height: 42);
      final label = motion.label?.shift(-view.topLeft);
      return AnimatedBuilder(
        animation: motion.controller,
        builder: (_, _) {
          final children = <Widget>[];
          final count = motion.sources.length;
          for (var i = 0; i < count; i++) {
            final source = motion.sources[i];
            final start = source.rect.shift(-view.topLeft);
            final elapsed = motion.controller.value * (270 + motion.stagger);
            final delay = motion.stagger * i / max(1, count - 1);
            final t = ((elapsed - delay) / 270).clamp(0.0, 1.0).toDouble();
            final rect = Rect.lerp(start, destination, _curve.transform(t))!;
            children.add(
              ClipRect(
                clipper: CoverFlightClip.at(visible, start, rect, local),
                child: Stack(
                  children: [
                    Positioned.fromRect(
                      rect: rect,
                      child: Opacity(
                        opacity: target == null
                            ? 1 - t
                            : 1 - const Interval(.72, 1).transform(t),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: source.preview,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          if (motion.name != null) {
            children.add(
              Positioned.fromRect(
                rect: destination,
                child: Opacity(
                  opacity: _curve.transform(motion.controller.value),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.calm.accentSoft,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Icon(
                      Icons.folder_rounded,
                      color: context.calm.accent,
                    ),
                  ),
                ),
              ),
            );
            children.add(
              Positioned(
                left: destination.left,
                bottom: local.height - destination.bottom,
                width: destination.width,
                child: ColoredBox(
                  color: context.calm.surface,
                  child: Text(
                    motion.name!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            );
          }
          final stack = Stack(fit: StackFit.expand, children: children);
          return label == null
              ? stack
              : ClipPath(clipper: _KeepLabel(label), child: stack);
        },
      );
    },
  );
}

class _KeepLabel extends CustomClipper<Path> {
  const _KeepLabel(this.label);
  final Rect label;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addRect(label);

  @override
  bool shouldReclip(_KeepLabel oldClipper) => oldClipper.label != label;
}
