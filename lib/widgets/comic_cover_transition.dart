import 'dart:math' as math;

import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/rendering.dart' show PipelineOwner, RenderAbstractViewport, RenderProxyBox;
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/config/global/global_setting.dart';
import 'package:zephyr/ui/ui.dart';

typedef ComicCoverObstacleBounds = ({RRect start, RRect? Function() current});

/// 标记浮在卡片列表上方的按钮。只在点开卡片时查询一次可见控件。
class ComicCoverObstacle extends SingleChildRenderObjectWidget {
  const ComicCoverObstacle({super.key, required super.child, this.radius = 999});

  final double radius;

  @override
  RenderProxyBox createRenderObject(BuildContext context) => _ObstacleBox(radius);

  @override
  void updateRenderObject(BuildContext context, covariant _ObstacleBox renderObject) {
    renderObject.radius = radius;
  }

  static List<ComicCoverObstacleBounds> visibleBounds(BuildContext context) {
    final result = <ComicCoverObstacleBounds>[];
    final view = View.of(context);
    for (final box in _ObstacleBox.attachedBoxes) {
      final bounds = box.globalBounds;
      if (bounds == null) continue;
      final hit = HitTestResult();
      WidgetsBinding.instance.hitTestInView(hit, bounds.outerRect.center, view.viewId);
      if (hit.path.any((entry) => identical(entry.target, box))) {
        final reference = WeakReference(box);
        result.add((start: bounds, current: () => reference.target?.globalBounds));
      }
    }
    return result;
  }
}

class _ObstacleBox extends RenderProxyBox {
  _ObstacleBox(this.radius);
  double radius;
  static final attachedBoxes = <_ObstacleBox>{};

  RRect? get globalBounds {
    if (!attached || !hasSize || size.isEmpty) return null;
    final rect = MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
    if (!rect.isFinite || rect.isEmpty) return null;
    final scaledRadius = radius * rect.shortestSide / size.shortestSide;
    return RRect.fromRectAndRadius(rect, Radius.circular(scaledRadius)).scaleRadii();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    attachedBoxes.add(this);
  }

  @override
  void detach() {
    attachedBoxes.remove(this);
    super.detach();
  }
}

/// 转场绑定点中的卡片。即使多处展示同一本漫画，返回也有独立的目标位置。
class ComicCoverFlight {
  ComicCoverFlight({
    this.title = '',
    this.image,
    this.pendingImage,
    this.start,
    this.sourceBounds,
    this.radius = 0,
    this.sourceViewport,
    this.sourceObstacles = const [],
    this.foreground,
    this.onDepart,
  });

  final String title;
  final ImageProvider? image;
  final Future<ImageProvider?>? pendingImage;
  final Rect? start;
  final Rect? Function()? sourceBounds;
  final Rect? sourceViewport;
  final List<ComicCoverObstacleBounds> sourceObstacles;
  final Widget? foreground;
  final ValueChanged<ModalRoute<dynamic>>? onDepart;
  ModalRoute<dynamic>? _route;

  bool get canFly => start != null;

  Widget get preview =>
      ComicCoverPreview(image: image, pendingImage: pendingImage);

  CurvedAnimation? _movement;
  static const _curve = Cubic(0.24, 0.16, 0.28, 1.0);

  void _attach(PageRoute<dynamic> route, Animation<double> animation) {
    if (_route == route) return;
    _route = route;
    final movement = CurvedAnimation(
      parent: animation,
      curve: _curve,
      reverseCurve: _curve.flipped,
    );
    _movement = movement;
    route.completed.then((_) => movement.dispose());
    onDepart?.call(route);
  }

  final double radius;
  final _pageKey = GlobalKey();
  final _targetKey = GlobalKey();

  static Rect? bounds(BuildContext? context, {RenderObject? ancestor}) {
    if (context == null || !context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(ancestor),
      Offset.zero & box.size,
    );
    return rect.isFinite && !rect.isEmpty ? rect : null;
  }

  /// 横向书单可能嵌在纵向列表里，两层可视区域都影响卡片的首帧。
  static Rect? viewportOf(BuildContext context) {
    Rect? viewport;
    RenderObject? node = context.findRenderObject();
    while (node != null) {
      if (node is RenderAbstractViewport) {
        final bounds = MatrixUtils.transformRect(
          node.getTransformTo(null),
          node.paintBounds,
        );
        viewport = viewport?.intersect(bounds) ?? bounds;
      }
      node = node.parent;
    }
    return viewport;
  }

  // Sliver 离屏后可能回收子元素，仍可用滚动位移推回封面的真实位置。
  static Rect Function() scrollAnchor(BuildContext context, Rect rect) {
    final positions = <(WeakReference<ScrollPosition>, double)>[];
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final position = (element.state as ScrollableState).position;
        if (position.hasPixels) {
          positions.add((WeakReference(position), position.pixels));
        }
      }
      return true;
    });
    return () {
      var offset = Offset.zero;
      for (final (ref, initial) in positions) {
        final position = ref.target;
        if (position == null || !position.hasPixels) continue;
        final delta = initial - position.pixels;
        offset += switch (position.axisDirection) {
          AxisDirection.down => Offset(0, delta),
          AxisDirection.up => Offset(0, -delta),
          AxisDirection.right => Offset(delta, 0),
          AxisDirection.left => Offset(-delta, 0),
        };
      }
      return rect.shift(offset);
    };
  }

  Rect Function()? _targetAnchor;

  void _rememberTarget() {
    final element = _targetKey.currentContext;
    final page = _pageKey.currentContext?.findRenderObject();
    if (element == null || page == null) return;
    final rect = bounds(element, ancestor: page);
    if (rect != null) _targetAnchor = scrollAnchor(element, rect);
  }

  Widget destination(BuildContext context, Widget child) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || !canFly) return child;
    WidgetsBinding.instance.addPostFrameCallback((_) => _rememberTarget());
    return KeyedSubtree(
      key: _targetKey,
      child: AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, child) => Opacity(
          opacity:
              animation.isCompleted ||
                  MediaQuery.disableAnimationsOf(context) ||
                  eInkInstantRoutes ||
                  (animation.status == AnimationStatus.reverse &&
                      sourceBounds?.call() == null)
              ? 1
              : 0,
          child: child,
        ),
      ),
    );
  }
}

/// 转场和详情共用封面外框，只随位移进度改变阴影的不透明度。
BoxDecoration comicCoverFrame(
  BuildContext context, {
  double radius = 16,
  double shadowOpacity = 1,
}) {
  final shadows = context.calm.shadowMd;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    boxShadow: shadowOpacity == 1
        ? shadows
        : [
            for (final shadow in shadows)
              shadow.copyWith(
                color: shadow.color.withValues(alpha: shadow.color.a * shadowOpacity),
              ),
          ],
  );
}

/// 卡片、飞行途中和详情预览共用同一占位。下载和解码均不阻塞导航。
class ComicCoverPreview extends StatelessWidget {
  const ComicCoverPreview({super.key, this.image, this.pendingImage});

  final ImageProvider? image;
  final Future<ImageProvider?>? pendingImage;

  @override
  Widget build(BuildContext context) {
    final c = context.calm;
    final placeholder = ColoredBox(
      color: c.surface2,
      child: Center(
        child: Icon(
          Icons.auto_stories_outlined,
          color: c.text3.withValues(alpha: 0.55),
          size: context.calmMetrics.isMobile ? 28 : 24,
        ),
      ),
    );
    Widget show(ImageProvider? provider) => provider == null
        ? placeholder
        : Image(
            image: provider,
            fit: BoxFit.cover,
            frameBuilder: (_, child, frame, synchronous) =>
                synchronous || frame != null ? child : placeholder,
            errorBuilder: (_, _, _) => placeholder,
          );
    if (image != null || pendingImage == null) return show(image);
    return FutureBuilder<ImageProvider?>(
      future: pendingImage,
      builder: (_, snapshot) => show(snapshot.data),
    );
  }
}

/// 仅在详情路由自身进出时绘制封面，阅读器等后续页面仍走平台转场。
class ComicCoverTransition extends StatefulWidget {
  const ComicCoverTransition({super.key, required this.flight, required this.child});

  final ComicCoverFlight? flight;
  final Widget child;

  @override
  State<ComicCoverTransition> createState() => _ComicCoverTransitionState();
}

class _ComicCoverTransitionState extends State<ComicCoverTransition> {
  final _overlay = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) {
    final flight = widget.flight;
    final route = ModalRoute.of(context);
    if (flight == null || !flight.canFly || route is! PageRoute ||
        eInkInstantRoutes || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final animation = route.animation!;
    flight._attach(route, animation);
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (context) => IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: animation,
            child: flight.preview,
            builder: (context, thumbnail) {
              if (animation.isCompleted) return const SizedBox.shrink();
              final returning = animation.status == AnimationStatus.reverse;
              final source = returning
                  ? flight.sourceBounds?.call()
                  : flight.start;
              if (source == null) return const SizedBox.shrink();
              final page = flight._pageKey.currentContext?.findRenderObject();
              final measured = page == null
                  ? null
                  : ComicCoverFlight.bounds(
                      flight._targetKey.currentContext,
                      ancestor: page,
                    );
              final target = measured ?? flight._targetAnchor?.call();
              final overlay =
                  Navigator.of(context).overlay?.context.findRenderObject()
                      as RenderBox?;
              final origin = overlay?.localToGlobal(Offset.zero) ?? Offset.zero;
              final start = source.shift(-origin);
              final viewport = Offset.zero & MediaQuery.sizeOf(context);
              if (returning && target == null) return const SizedBox.shrink();
              final sourceViewport = flight.sourceViewport?.shift(-origin);
              final end = target ?? start;
              final first = _edgeContact(start, end, sourceViewport ?? viewport);
              final last = _edgeContact(end, start, viewport);
              final progress = flight._movement!.value;
              final rect = Rect.lerp(first, last, progress)!;
              final clip = sourceViewport == null
                  ? null
                  : _FlightClip.at(sourceViewport, start, rect, viewport);
              final radius = flight.radius + (16 - flight.radius) * progress;
              final holes = [
                for (final obstacle in flight.sourceObstacles)
                  if (obstacle.current() case final bounds?)
                    if ((returning ? bounds : obstacle.start).outerRect.overlaps(source) &&
                        bounds.outerRect.shift(-origin).overlaps(rect))
                      bounds.shift(-origin),
              ];
              final flyingCard = Stack(
                children: [
                  Positioned.fromRect(
                    rect: rect,
                    child: DecoratedBox(
                      decoration: comicCoverFrame(
                        context,
                        radius: radius,
                        shadowOpacity: progress,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            thumbnail!,
                            if (flight.foreground case final foreground?)
                              Opacity(
                                opacity: 1 - progress,
                                child: FittedBox(
                                  fit: BoxFit.fill,
                                  child: SizedBox.fromSize(
                                    size: source.size,
                                    child: foreground,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
              return ClipRect(
                clipBehavior: clip == null ? Clip.none : Clip.hardEdge,
                clipper: clip,
                child: ClipPath(
                  clipBehavior: holes.isEmpty ? Clip.none : Clip.antiAlias,
                  clipper: _ObstacleClip(holes),
                  child: flyingCard,
                ),
              );
            },
          ),
        ),
      ),
      child: KeyedSubtree(key: flight._pageKey, child: widget.child),
    );
  }
}

// 截去路径完全不可见的部分。从矩形边缘首次接触视口处起算，
// 横纵方向共用同一进度，斜向进入时不会改变轨迹或宽高变化。
Rect _edgeContact(Rect from, Rect to, Rect view) {
  if (view.overlaps(from)) return from;
  var t = 0.0;
  void enter(double distance, double travel) {
    if (distance > 0 && travel > 0) t = math.max(t, distance / travel);
  }
  enter(view.left - from.right, to.right - from.right);
  enter(from.left - view.right, from.left - to.left);
  enter(view.top - from.bottom, to.bottom - from.bottom);
  enter(from.top - view.bottom, from.top - to.top);
  return Rect.lerp(from, to, t.clamp(0.0, 1.0))!;
}

class _FlightClip extends CustomClipper<Rect> {
  const _FlightClip(this.bounds);

  final Rect bounds;

  /// 只有首帧被挡的那条边参与交接。移出后解除裁切，返回时按相同边界恢复。
  static _FlightClip? at(Rect view, Rect start, Rect card, Rect overlay) {
    final bounds = Rect.fromLTRB(
      start.left < view.left && card.left < view.left
          ? view.left
          : overlay.left,
      start.top < view.top && card.top < view.top
          ? view.top
          : overlay.top,
      start.right > view.right && card.right > view.right
          ? view.right
          : overlay.right,
      start.bottom > view.bottom && card.bottom > view.bottom
          ? view.bottom
          : overlay.bottom,
    );
    return bounds == overlay ? null : _FlightClip(bounds);
  }

  @override
  Rect getClip(Size size) => bounds;

  @override
  bool shouldReclip(_FlightClip oldClipper) => oldClipper.bounds != bounds;
}

class _ObstacleClip extends CustomClipper<Path> {
  const _ObstacleClip(this.holes);
  final List<RRect> holes;

  @override
  Path getClip(Size size) {
    var path = Path()..addRect(Offset.zero & size);
    for (final hole in holes) {
      path = Path.combine(PathOperation.difference, path, Path()..addRRect(hole));
    }
    return path;
  }

  @override
  bool shouldReclip(_ObstacleClip oldClipper) => true;
}
