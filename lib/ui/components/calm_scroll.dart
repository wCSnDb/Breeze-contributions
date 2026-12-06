import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

/// Preserve Flutter's gesture arbitration, axis modifiers and nested scrollables.
/// Only the winning Windows scroll position animates its wheel delta.
class CalmScrollController extends ScrollController {
  CalmScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
    super.onAttach,
    super.onDetach,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    if (defaultTargetPlatform != TargetPlatform.windows) {
      return super.createScrollPosition(physics, context, oldPosition);
    }
    return _WindowsScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      debugLabel: debugLabel,
      oldPosition: oldPosition,
    );
  }
}

class _WindowsScrollPosition extends ScrollPositionWithSingleContext {
  _WindowsScrollPosition({
    required super.physics,
    required super.context,
    required super.initialPixels,
    super.keepScrollOffset,
    super.debugLabel,
    super.oldPosition,
  });

  double _target = 0;
  ScrollActivity? _wheelActivity;

  @override
  void pointerScroll(double delta) {
    if (delta == 0 ||
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations) {
      _wheelActivity = null;
      super.pointerScroll(delta);
      return;
    }
    final continuing = _wheelActivity != null &&
        identical(_wheelActivity, activity) &&
        (_target - pixels).sign == delta.sign;
    final next = (continuing ? _target : pixels) + delta;
    final target = math.min(math.max(next, minScrollExtent), maxScrollExtent);
    if (target == pixels) {
      goIdle();
      return;
    }
    if (continuing && target == _target) return;
    _target = target;
    updateUserScrollDirection(
      delta > 0 ? ScrollDirection.reverse : ScrollDirection.forward,
    );
    animateTo(
      _target,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
    );
    _wheelActivity = activity;
  }

  @override
  void beginActivity(ScrollActivity? newActivity) {
    _wheelActivity = null;
    super.beginActivity(newActivity);
  }
}

/// Give each implicit list its own primary controller, including lists in
/// adjacent tabs. Other platforms retain their inherited controller as usual.
extension WindowsWheelList on Widget {
  Widget withWindowsWheel() => defaultTargetPlatform == TargetPlatform.windows
      ? _WindowsWheelList(child: this)
      : this;
}

class _WindowsWheelList extends StatefulWidget {
  const _WindowsWheelList({required this.child});
  final Widget child;

  @override
  State<_WindowsWheelList> createState() => _WindowsWheelListState();
}

class _WindowsWheelListState extends State<_WindowsWheelList> {
  final _controller = CalmScrollController();

  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: _controller,
    automaticallyInheritForPlatforms: const {TargetPlatform.windows},
    child: widget.child,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
