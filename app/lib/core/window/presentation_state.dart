import 'package:flutter/foundation.dart';
import 'package:happening/core/window/request_result.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_result.dart';

/// Current stage of visibility orchestration inside `StripController`.
enum VisibilityPhase {
  idle,
  restoringToFront,
  collapsingToHide,
  fadingToHidden,
  hidingWindow,
  showingWindow,
  fadingToShown,
  sendingToBack,
}

/// Authoritative logical visibility and coordination state owned by
/// `StripController`.
///
/// TLDR:
/// Overview: Immutable snapshot combining desired intent, confirmed state,
///           transition generation, animation phase/target, and last outcome.
/// Problem: View animation progress (`_hideAnim`) and eager `_requested`
///          mutation caused split visibility truth across async boundaries.
/// Solution: Separate `desiredState` from `confirmedState`, track generation
///           and phase cleanly, and retain failed desired intent for retry.
/// Breaking Changes: No.
@immutable
class PresentationState {
  const PresentationState({
    this.desiredState = StripState.collapsedShown,
    this.confirmedState = StripState.collapsedShown,
    this.generation = 0,
    this.phase = VisibilityPhase.idle,
    this.animationTarget,
    this.lastResult,
    this.lastWindowResult,
  });

  final StripState desiredState;
  final StripState confirmedState;
  final int generation;
  final VisibilityPhase phase;
  final StripState? animationTarget;
  final RequestResult? lastResult;
  final WindowResult? lastWindowResult;

  static const _unset = Object();

  PresentationState copyWith({
    StripState? desiredState,
    StripState? confirmedState,
    int? generation,
    VisibilityPhase? phase,
    Object? animationTarget = _unset,
    Object? lastResult = _unset,
    Object? lastWindowResult = _unset,
  }) =>
      PresentationState(
        desiredState: desiredState ?? this.desiredState,
        confirmedState: confirmedState ?? this.confirmedState,
        generation: generation ?? this.generation,
        phase: phase ?? this.phase,
        animationTarget: identical(animationTarget, _unset)
            ? this.animationTarget
            : animationTarget as StripState?,
        lastResult: identical(lastResult, _unset)
            ? this.lastResult
            : lastResult as RequestResult?,
        lastWindowResult: identical(lastWindowResult, _unset)
            ? this.lastWindowResult
            : lastWindowResult as WindowResult?,
      );
}
