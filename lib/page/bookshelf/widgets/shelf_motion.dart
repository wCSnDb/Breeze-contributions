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
    final departing =
        widget.id.folder &&
        context.select(
          (FolderShelfBloc bloc) => bloc.state.currentPath == widget.id.key,
        ) &&
        page._opening.path == widget.id.key;
    return ListenableBuilder(
      listenable: motion,
      child: ShelfDragItem(
        index: widget.index,
        child: ValueListenableBuilder<String?>(
          valueListenable: page._menuComic,
          child: widget.builder(coverKey),
          builder: (_, key, child) => DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              color: !widget.id.folder && key == widget.id.key
                  ? Colors.black.withValues(alpha: .28)
                  : null,
              borderRadius: BorderRadius.circular(kComicCardBorderRadius),
            ),
            child: child,
          ),
        ),
      ),
      builder: (_, child) {
        final inserting =
            motion.ready && !motion.origins.containsKey(widget.id);
        return _Reflow(
          origin: motion.origins[widget.id] ?? motion.expandFrom,
          animation: motion.reflow,
          child: FadeTransition(
            opacity: departing
                ? kAlwaysDismissedAnimation
                : inserting
                ? motion.reflow
                : kAlwaysCompleteAnimation,
            child: ScaleTransition(
              scale: inserting ? motion.appear : kAlwaysCompleteAnimation,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// 沿用详情页的边缘裁切。只保留被点中卡片的一帧，
/// 原列表可以立即卸载，不需要为转场重新解码封面或等待子目录加载。
class _FolderOpening {
  static const _curve = Cubic(.18, .95, .2, 1);

  _FolderOpening(this.page) {
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _release();
    });
  }

  final _FolderShelfPageContentState page;
  final trail = GlobalKey();
  final _label = GlobalKey();
  late final controller = AnimationController(
    vsync: page,
    value: 1,
    duration: const Duration(milliseconds: 200),
  );
  // 卡片还在靠近时让文字接续显现，两者共用一条透明度曲线。
  late final _handoff = controller.drive(
    CurveTween(curve: const Interval(.46, .89, curve: Curves.easeInOut)),
  );
  late final _labelScale = controller
      .drive(CurveTween(curve: const Interval(.48, 1, curve: Curves.easeOut)))
      .drive(Tween<double>(begin: .92, end: 1));
  String? path;
  ui.Image? _image;
  Rect _start = Rect.zero;
  Rect _visible = Rect.zero;

  void _release() {
    _image?.dispose();
    _image = null;
  }

  void dispose() {
    controller.dispose();
    _release();
  }

  void changePath(String next, {required bool animate}) {
    controller.value = 1;
    path = null;
    // 连续进入两层时，透明度为零的中间列表还没有可用的绘制层。
    if (!animate ||
        !page.widget.isActive ||
        next.isEmpty ||
        page._pathMotion.value == 0) {
      return;
    }
    final cell = page._cells.firstWhereOrNull(
      (cell) => cell.widget.id == (folder: true, key: next),
    );
    if (cell == null) return;
    final host = page.context.findRenderObject();
    final start = ComicCoverFlight.bounds(cell.context, ancestor: host);
    final view = ComicCoverFlight.bounds(
      page._viewport.currentContext,
      ancestor: host,
    );
    if (start == null || view == null || !start.overlaps(view)) return;

    // GridView 和详情列的 SliverList 都已按条目设置重绘边界。
    final boundary = cell.context
        .findAncestorRenderObjectOfType<RenderRepaintBoundary>();
    if (boundary == null ||
        !boundary.hasSize ||
        boundary.size != cell.context.size) {
      return;
    }
    _image = boundary.toImageSync(
      pixelRatio: min(2.0, MediaQuery.devicePixelRatioOf(page.context)),
    );
    _start = start;
    _visible = Rect.fromLTRB(
      view.left,
      view.top,
      view.right,
      view.bottom - MobileNavScope.maybeInsetOf(page.context),
    );
    path = next;
    controller.forward(from: 0);
  }

  Widget buildLabel(Widget label) => FadeTransition(
    key: _label,
    opacity: _handoff,
    child: ScaleTransition(scale: _labelScale, child: label),
  );

  Widget buildOverlay() => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final image = _image;
      if (image == null) return const SizedBox.shrink();
      final host = page.context.findRenderObject();
      if (host is! RenderBox || !host.hasSize) return const SizedBox.shrink();
      final view = ComicCoverFlight.bounds(
        trail.currentContext,
        ancestor: host,
      );
      final label = ComicCoverFlight.bounds(
        _label.currentContext,
        ancestor: host,
      );
      // 首帧路径栏还在布局，先停在原卡位。横向滚动期间跟随可见的名称。
      final t = _curve.transform(controller.value);
      var rect = _start;
      if (view != null && label != null) {
        final visibleLabel = label.intersect(view);
        final center = visibleLabel.isEmpty
            ? view.centerRight
            : visibleLabel.center;
        final scale = min(
          label.height / _start.height,
          min(label.width, view.width) / _start.width,
        );
        final end = Rect.fromCenter(
          center: center,
          width: _start.width * scale,
          height: _start.height * scale,
        );
        rect = Rect.lerp(_start, end, t)!;
      }
      final area = Offset.zero & host.size;
      return ClipRect(
        clipper: CoverFlightClip.at(_visible, _start, rect, area),
        child: Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: Opacity(
                opacity: 1 - _handoff.value,
                child: RawImage(image: image, fit: BoxFit.fill),
              ),
            ),
          ],
        ),
      );
    },
  );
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
      if (delta.distanceSquared > 1) {
        final t = Curves.easeOutCubic.transform(animation.value);
        offset += delta * (1 - t);
        // 沿位移方向轻压，首尾保持原尺寸。只变换绘制，不重新布局封面。
        final squeeze = .05 * 4 * t * (1 - t);
        final horizontal = delta.dx.abs() > delta.dy.abs();
        final sx = horizontal ? 1 - squeeze : 1.0;
        final sy = horizontal ? 1.0 : 1 - squeeze;
        context.pushTransform(
          needsCompositing,
          offset + Offset(size.width * (1 - sx), size.height * (1 - sy)) * .5,
          Matrix4.diagonal3Values(sx, sy, 1),
          super.paint,
        );
        return;
      }
    }
    super.paint(context, offset);
  }
}

typedef _FlightSource = ({Rect rect, Widget preview});

class _ShelfMotion extends ChangeNotifier {
  _ShelfMotion(this.page) : controller = AnimationController(vsync: page);
  final _FolderShelfPageContentState page;
  final AnimationController controller;
  // 补位和飞行共享时间轴。目标随补位移动，封面始终落入实际位置。
  final _interval = CurveTween(curve: Curves.linear);
  late final reflow = controller.drive(_interval);
  late final appear = reflow.drive(Tween<double>(begin: .82, end: 1));
  int get flightMs => 245 + stagger;
  Rect? viewport;
  final images = <PictureInfo, ImageProvider>{};
  final origins = <_ShelfId, Offset>{};
  final sources = <_FlightSource>[];
  Offset? expandFrom;
  Rect? target;
  Rect? label;
  _ShelfId? destination;
  Offset travel = Offset.zero;
  bool busy = false;
  bool ready = false;
  int get stagger => min(90, max(0, sources.length - 1) * 10);

  void _setTarget(Rect card, Rect cover) {
    target = cover;
    // 名称位于封面下方（网格）或右边（详细行）。
    label = cover.width < card.width * .6
        ? Rect.fromLTRB(cover.right, card.top, card.right, card.bottom)
        : Rect.fromLTRB(card.left, cover.bottom, card.right, card.bottom);
  }

  void _measureDestination() {
    for (final cell in page._cells) {
      if (cell.widget.id != destination || !cell.mounted) continue;
      final card = ComicCoverFlight.bounds(cell.context);
      final cover = ComicCoverFlight.bounds(cell.coverKey.currentContext);
      if (card == null || cover == null) continue;
      final origin = origins[destination] ?? card.topLeft;
      travel = card.topLeft - origin;
      _setTarget(card.shift(-travel), cover.shift(-travel));
      break;
    }
  }

  /// 不传事件时只为已提交的列表变化补位，不再写库或刷新。
  Future<void> run([FolderShelfEvent? event]) async {
    if (busy || !page.mounted) return;
    final bloc = page.context.read<FolderShelfBloc>();
    final state = bloc.state;
    final move = event is FolderShelfMoveSelected ? event : null;
    final dissolve = event is FolderShelfDissolveFolders ? event : null;
    final create = event is FolderShelfCreateFolder;
    final name = event is FolderShelfCreateFolder
        ? event.name
        : move?.createFolderName;
    final folders =
        dissolve?.paths ?? move?.sourceFolderPaths ?? state.selectedFolderPaths;
    final comics = move?.sourceComicKeys ?? state.selectedComicKeys;
    final targets = event is FolderShelfCopySelected
        ? event.targetPaths
        : move?.targetPaths;
    final view = ComicCoverFlight.bounds(page._viewport.currentContext);
    final animate = !MediaQuery.disableAnimationsOf(page.context);
    if (event == null && (!animate || view == null)) return;
    busy = true;
    notifyListeners();
    try {
      final previous = <_ShelfId, Offset>{};
      Offset? expand;
      if (animate && view != null) {
        viewport = view;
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
            destination = id;
            _setTarget(card, folderCover);
          }
          final snapshot = CoverWidget.snapshot(cell.context);
          if (snapshot != null && snapshot.image != null) {
            images[snapshot.picture] = snapshot.image!;
          }
          if (event == null ||
              !(id.folder ? folders : comics).contains(id.key)) {
            continue;
          }
          if (dissolve != null) {
            if (id.folder) expand ??= card.topLeft;
            continue;
          }
          final rect = folderCover ?? snapshot?.bounds;
          if (rect == null || !rect.overlaps(view)) continue;
          if (name != null) target ??= rect;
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
      final hasFlight = sources.isNotEmpty;
      final startMs = hasFlight ? 52 : 0;
      final totalMs = hasFlight ? flightMs : 175;
      _interval.curve = Interval(startMs / totalMs, (startMs + 175) / totalMs);
      controller.duration = Duration(milliseconds: totalMs);
      controller.value = 0;
      if (animate) {
        origins.addAll(previous);
        expandFrom = expand;
        if (name != null) {
          final id = (folder: true, key: '${state.currentPath}/$name');
          destination = id;
          if (target != null) origins[id] = target!.topLeft;
        }
      }

      if (event != null) {
        // 先订阅再派发。让数据库提交和目标目录布局完成后再启动飞行。
        var loading = false;
        final completed = bloc.stream.firstWhere((next) {
          loading |= next.isLoading;
          if (next.error != null || next.currentPath != state.currentPath) {
            return true;
          }
          if (dissolve != null) return loading && !next.isLoading;
          if (create) return next.folders.any((folder) => folder.name == name);
          return !next.selectionMode;
        }, orElse: () => state);
        bloc.add(event);
        final next = await completed;
        if (!page.mounted ||
            !animate ||
            next.error != null ||
            next.currentPath != state.currentPath) {
          return;
        }
      }
      ready = true;
      notifyListeners();
      await WidgetsBinding.instance.endOfFrame;
      if (!page.mounted) return;
      _measureDestination();
      notifyListeners();
      await controller.forward().orCancel;
    } on TickerCanceled {
      // 页面离开。
    } finally {
      busy = false;
      ready = false;
      sources.clear();
      images.clear();
      origins.clear();
      expandFrom = null;
      destination = null;
      travel = Offset.zero;
      viewport = target = label = null;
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
      if (!motion.ready || motion.sources.isEmpty) {
        return const SizedBox.shrink();
      }
      final view = motion.viewport;
      if (view == null) return const SizedBox.shrink();
      final local = Offset.zero & view.size;
      final visible = Rect.fromLTRB(
        0,
        0,
        local.width,
        local.height - MobileNavScope.maybeInsetOf(context),
      );
      return AnimatedBuilder(
        animation: motion.controller,
        builder: (_, _) {
          final elapsed =
              motion.controller.value *
              motion.controller.duration!.inMilliseconds;
          if (elapsed >= motion.flightMs) {
            return const SizedBox.shrink();
          }
          final shift =
              motion.travel *
                  Curves.easeOutCubic.transform(motion.reflow.value) -
              view.topLeft;
          final target = motion.target?.shift(shift);
          final destination =
              target ??
              Rect.fromCenter(center: local.topCenter, width: 32, height: 42);
          final label = motion.label?.shift(shift);
          final children = <Widget>[];
          final count = motion.sources.length;
          for (var i = 0; i < count; i++) {
            final source = motion.sources[i];
            final start = source.rect.shift(-view.topLeft);
            final delay = motion.stagger * i / max(1, count - 1);
            final t = ((elapsed - delay) / 245).clamp(0.0, 1.0).toDouble();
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
