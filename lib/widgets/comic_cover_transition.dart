import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/config/global/global_setting.dart';
import 'package:zephyr/config/router/router.gr.dart';
import 'package:zephyr/ui/ui.dart';

/// 转场绑定点中的卡片。即使多处展示同一本漫画，返回也有独立的目标位置。
class ComicCoverFlight {
  ComicCoverFlight({
    this.title = '',
    this.details = const [],
    this.image,
    this.pendingImage,
    this.start,
    this.sourceBounds,
    this.radius = 0,
    this.sourceViewport,
    this.foreground,
    this.onDepart,
  });

  final String title;
  final List<String> details;
  final ImageProvider? image;
  final Future<ImageProvider?>? pendingImage;
  final Rect? start;
  final Rect? Function()? sourceBounds;
  final Rect? sourceViewport;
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

  Rect? _visibleSource(BuildContext context) {
    final rect = sourceBounds?.call();
    final viewport = Offset.zero & MediaQuery.sizeOf(context);
    return rect != null && (sourceViewport ?? viewport).overlaps(rect)
        ? rect
        : null;
  }

  Widget destination(BuildContext context, Widget child) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || !canFly) return child;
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
                      _visibleSource(context) == null)
              ? 1
              : 0,
          child: child,
        ),
      ),
    );
  }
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

/// 页面和导航栏随平台路由过渡，封面单独移动。
Widget comicCoverPageTransitions(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final route = ModalRoute.of(context)! as PageRoute<dynamic>;
  if (eInkInstantRoutes || MediaQuery.disableAnimationsOf(context)) {
    return child;
  }
  final args = route.settings.arguments;
  final preview = args is ComicInfoRouteArgs ? args.coverFlight : null;
  final flight = preview != null && preview.canFly ? preview : null;
  final native = Theme.of(context).pageTransitionsTheme.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    flight == null ? child : KeyedSubtree(key: flight._pageKey, child: child),
  );
  if (flight == null) return native;
  flight._attach(route, animation);
  return Stack(
    fit: StackFit.expand,
    children: [
      native,
      IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: animation,
            child: flight.preview,
            builder: (context, thumbnail) {
              if (animation.isCompleted) return const SizedBox.shrink();
              final returning = animation.status == AnimationStatus.reverse;
              final source = returning
                  ? flight._visibleSource(context)
                  : flight.start;
              if (source == null) return const SizedBox.shrink();
              final page = flight._pageKey.currentContext?.findRenderObject();
              final target = page == null
                  ? null
                  : ComicCoverFlight.bounds(
                      flight._targetKey.currentContext,
                      ancestor: page,
                    );
              final overlay =
                  Navigator.of(context).overlay?.context.findRenderObject()
                      as RenderBox?;
              final origin = overlay?.localToGlobal(Offset.zero) ?? Offset.zero;
              final start = source.shift(-origin);
              final viewport = Offset.zero & MediaQuery.sizeOf(context);
              if (returning &&
                  (target == null ||
                      !viewport.overlaps(start) ||
                      !viewport.overlaps(target))) {
                return const SizedBox.shrink();
              }
              final progress = flight._movement!.value;
              final rect = Rect.lerp(start, target ?? start, progress)!;
              final sourceViewport = flight.sourceViewport?.shift(-origin);
              final clip = sourceViewport == null
                  ? null
                  : _FlightClip.at(sourceViewport, start, rect, viewport);
              return ClipRect(
                clipBehavior: clip == null ? Clip.none : Clip.hardEdge,
                clipper: clip,
                child: Stack(
                  children: [
                    Positioned.fromRect(
                      rect: rect,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          flight.radius + (16 - flight.radius) * progress,
                        ),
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
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ],
  );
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
