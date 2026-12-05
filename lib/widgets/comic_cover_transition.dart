import 'package:material_ui/material_ui.dart';
import 'package:zephyr/config/global/global_setting.dart';
import 'package:zephyr/config/router/router.gr.dart';
import 'package:zephyr/ui/ui.dart';

/// 手机标签页的可用区域以外才是底栏；普通详情和桌面页面没有这个遮挡区。
class ComicCoverTabBody extends InheritedWidget {
  const ComicCoverTabBody({super.key, required super.child});

  static double? bottomOf(BuildContext context) => ComicCoverFlight.bounds(
    context.getElementForInheritedWidgetOfExactType<ComicCoverTabBody>(),
  )?.bottom;

  @override
  bool updateShouldNotify(ComicCoverTabBody oldWidget) => false;
}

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
    this.tabBodyBottom,
    this.onDepart,
  });

  final String title;
  final List<String> details;
  final ImageProvider? image;
  final Future<ImageProvider?>? pendingImage;
  final Rect? start;
  final Rect? Function()? sourceBounds;
  final double? tabBodyBottom;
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

  Rect? _visibleSource(BuildContext context) {
    final rect = sourceBounds?.call();
    final viewport = Offset.zero & MediaQuery.sizeOf(context);
    return rect != null && viewport.overlaps(rect) ? rect : null;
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

/// 封面单独在原生页面过渡上层移动，底色一直遮住旧页底栏。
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
      if (flight.tabBodyBottom case final bottom?)
        Positioned(
          left: 0,
          right: 0,
          top: bottom.clamp(0.0, MediaQuery.sizeOf(context).height).toDouble(),
          bottom: 0,
          child: IgnorePointer(child: ColoredBox(color: context.calm.bg)),
        ),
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
              final start = source.shift(
                -(overlay?.localToGlobal(Offset.zero) ?? Offset.zero),
              );
              final viewport = Offset.zero & MediaQuery.sizeOf(context);
              if (returning &&
                  (target == null ||
                      !viewport.overlaps(start) ||
                      !viewport.overlaps(target))) {
                return const SizedBox.shrink();
              }
              final progress = flight._movement!.value;
              final rect = Rect.lerp(start, target ?? start, progress)!;
              return Stack(
                children: [
                  Positioned.fromRect(
                    rect: rect,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        flight.radius + (16 - flight.radius) * progress,
                      ),
                      child: thumbnail,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ],
  );
}
