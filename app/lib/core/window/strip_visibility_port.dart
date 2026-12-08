import 'package:flutter/foundation.dart';
import 'package:happening/core/window/strip_state.dart';

/// Port bridging view lifecycle/animation and focus z-order hooks into
/// `StripController` so visibility orchestration can live in `core/window/`
/// without importing feature widgets or focus controllers.
///
/// TLDR:
/// Overview: Immutable callback bundle for `StripController.hideStrip` and
///           `StripController.showStrip`.
/// Problem: Moving visibility orchestration out of `TimelineStrip` requires
///          driving widget animations, view cleanup, and focus z-order without
///          creating a reverse dependency from `core/window/` to `features/`.
/// Solution: Inject narrow lifecycle, animation, cleanup, and z-order callbacks
///           via this pure `core/window/` value object.
/// Breaking Changes: No.
@immutable
class StripVisibilityPort {
  const StripVisibilityPort({
    required this.isMounted,
    required this.isSentToBack,
    required this.restoreToFront,
    required this.sendToBack,
    required this.prepareHideCollapse,
    required this.prepareShowContent,
    required this.animateToHidden,
    required this.animateToShown,
    this.cancelAnimation,
    this.snapAnimationToState,
  });

  final bool Function() isMounted;
  final bool Function() isSentToBack;
  final Future<void> Function() restoreToFront;
  final Future<void> Function() sendToBack;
  final VoidCallback prepareHideCollapse;
  final VoidCallback prepareShowContent;
  final Future<void> Function() animateToHidden;
  final Future<void> Function() animateToShown;
  final VoidCallback? cancelAnimation;
  final void Function(StripState confirmedState)? snapAnimationToState;
}
