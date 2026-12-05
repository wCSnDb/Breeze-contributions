import 'package:flutter/rendering.dart' show MatrixUtils;
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/config/global/global_setting.dart';
import 'package:zephyr/config/router/router.gr.dart';
import 'package:zephyr/ui/ui.dart';

/// 转场绑定点中的卡片。即使多处展示同一本漫画，返回也有独立的目标位置。
class ComicCoverFlight {
  ComicCoverFlight({
    required this.image,
    required this.start,
    required this.sourceBounds,
    required this.radius,
  });

  final ImageProvider image;
  final Rect start;
  final Rect? Function() sourceBounds;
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
    final rect = sourceBounds();
    final viewport = Offset.zero & MediaQuery.sizeOf(context);
    return rect != null && viewport.overlaps(rect) ? rect : null;
  }

  Widget destination(BuildContext context, Widget child) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null) return child;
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

  Widget preview() => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: Image(image: image, fit: BoxFit.cover, excludeFromSemantics: true),
  );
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
  final flight = args is ComicInfoRouteArgs ? args.coverFlight : null;
  final native = Theme.of(context).pageTransitionsTheme.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    flight == null ? child : KeyedSubtree(key: flight._pageKey, child: child),
  );
  if (flight == null) return native;
  return ColoredBox(
    color: context.calm.bg,
    child: Stack(
      fit: StackFit.expand,
      children: [
        native,
        IgnorePointer(
          child: ExcludeSemantics(
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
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
                final progress = Curves.easeInOutCubic.transform(
                  animation.value,
                );
                final rect = Rect.lerp(start, target ?? start, progress)!;
                return Stack(
                  children: [
                    Positioned.fromRect(
                      rect: rect,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          flight.radius + (16 - flight.radius) * progress,
                        ),
                        child: Image(
                          image: flight.image,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}
