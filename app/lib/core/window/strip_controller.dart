import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:happening/core/window/async_gate.dart';
import 'package:happening/core/window/presentation_state.dart';
import 'package:happening/core/window/request_result.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/strip_visibility_port.dart';
import 'package:happening/core/window/window_result.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:logging/logging.dart';

/// Owns the strip's logical [StripState] and exposes the transition API.
///
/// TLDR:
/// Overview: Sole visibility coordinator (`PresentationState`) owning desired
///           and confirmed [StripState], transition generation fencing, 1s
///           bounded view animations (`StripVisibilityPort`), and OS dispatch
///           through [WindowService.applyState].
/// Problem: Unfenced awaits, view-side `_hideAnim` ownership, and uncoordinated
///          refresh/reversals caused contradictions on cancel, failure, and dispose.
/// Solution: Fence visibility steps by generation, subordinate view rendering to
///           `shouldRenderMini`/`snapAnimationToState`, settle cancel/dispose
///           waiters immediately, and retain confirmed + retryable state on no-op.
/// Breaking Changes: `hideStrip`/`showStrip` return non-null `Future<RequestResult>`.
class StripController extends ChangeNotifier {
  StripController({
    required WindowService windowService,
    StripVisibilityPort? visibilityPort,
    this.hoverCollapseDelay = const Duration(milliseconds: 250),
    this.requestTimeout = const Duration(seconds: 20),
    this.animationTimeout = const Duration(seconds: 1),
    Future<bool> Function(StripState expected)? verifyState,
    Duration Function()? elapsed,
  })  : _windowService = windowService,
        _visibilityPort = visibilityPort,
        _verifyState = verifyState {
    final clock = Stopwatch()..start();
    _elapsed = elapsed ?? () => clock.elapsed;
    _gate = AsyncGate<StripState>(_apply,
        requestTimeout: requestTimeout, elapsed: _elapsed)
      ..start();
    _refreshGate = AsyncGate<bool>(_refreshPlacement,
        requestTimeout: requestTimeout, elapsed: _elapsed)
      ..start();
  }

  static final _log = Logger('StripController');

  final WindowService _windowService;
  final StripVisibilityPort? _visibilityPort;
  final Future<bool> Function(StripState expected)? _verifyState;
  late final AsyncGate<StripState> _gate;
  late final AsyncGate<bool> _refreshGate;
  final Duration requestTimeout;
  final Duration animationTimeout;
  late final Duration Function() _elapsed;

  PresentationState _presentation = const PresentationState();
  bool _isMiniRendered = false;
  bool _preHideSentToBack = false;
  bool _lastNativeHideAttempted = false;

  /// Grace period before a hover-driven collapse is applied. A pointer that
  /// wobbles across the strip edge would otherwise resize the window
  /// expanded → collapsed → expanded within tens of ms.
  final Duration hoverCollapseDelay;

  int _generation = 0;
  int _activeVisibilityGen = 0;
  Completer<RequestResult>? _activeVisibilityDone;
  Completer<RequestResult>? _activeAnimationDone;
  Timer? _animationTimer;
  int? _inFlightDirectHideGen;

  Timer? _hoverCollapseTimer;
  Completer<RequestResult>? _hoverCollapseDone;
  bool _disposed = false;

  /// The last native-confirmed logical state. Updated only after
  /// [WindowService.applyState] (and any optional `verifyState`) succeeds for
  /// the current request, then listeners are notified.
  StripState get state => _presentation.confirmedState;

  /// Snapshot of desired intent, confirmed state, generation, and animation phase.
  PresentationState get presentationState => _presentation;

  /// Authoritative coordinator signal for whether the mini widget renders.
  bool get shouldRenderMini => _isMiniRendered;

  /// Legacy alias kept for existing callers/tests; mirrors [shouldRenderMini].
  bool get isMiniRendered => _isMiniRendered;

  bool get _canStartVisibility =>
      !_disposed && (_visibilityPort?.isMounted() ?? true);

  bool _isCurrentVisibility(int gen) =>
      !_disposed &&
      _activeVisibilityGen == gen &&
      (_visibilityPort?.isMounted() ?? true);

  bool get _isActivelyHiding =>
      _inFlightDirectHideGen != null ||
      (_activeVisibilityDone != null &&
          _presentation.desiredState == StripState.hidden);

  bool get _ignoresIncidentalExpansion =>
      _presentation.confirmedState == StripState.hidden || _isActivelyHiding;

  void _setMiniRendered(bool value) {
    if (_disposed || _isMiniRendered == value) return;
    _isMiniRendered = value;
    notifyListeners();
  }

  void _syncViewToConfirmed() {
    if (_disposed) return;
    final mini = _presentation.confirmedState == StripState.hidden;
    _visibilityPort?.snapAnimationToState?.call(_presentation.confirmedState);
    _setMiniRendered(mini);
  }

  /// Transition to the full-width collapsed strip. Ignored while hidden or
  /// actively hiding so hover/deactivation cannot inflate the mini pill.
  Future<RequestResult> collapse() => _request(StripState.collapsedShown);

  /// Hover-driven collapse: waits [hoverCollapseDelay] when leaving expanded
  /// state, cancelled by any other transition in the meantime.
  Future<RequestResult> collapseFromHover() {
    if (_disposed || _ignoresIncidentalExpansion) return _declined();
    if (_presentation.desiredState != StripState.expandedShown) {
      return _request(StripState.collapsedShown);
    }
    final pending = _hoverCollapseDone;
    if (pending != null) return pending.future;
    final done = Completer<RequestResult>();
    final deadline = _elapsed() + requestTimeout;
    _hoverCollapseDone = done;
    _hoverCollapseTimer = Timer(hoverCollapseDelay, () {
      _hoverCollapseTimer = null;
      _hoverCollapseDone = null;
      unawaited(_request(StripState.collapsedShown,
              remainingBudget: deadline - _elapsed())
          .then(done.complete, onError: done.completeError));
    });
    return done.future;
  }

  /// Transition to the expanded (hover card / settings) strip. Ignored while
  /// hidden or actively hiding.
  Future<RequestResult> expand() => _request(StripState.expandedShown);

  /// Transition directly to the hidden mini pill.
  Future<RequestResult> hide() => _request(StripState.hidden);

  /// Restore directly from hidden to the full-width collapsed strip.
  Future<RequestResult> show() =>
      _request(StripState.collapsedShown, unhide: true);

  /// Multi-step hide orchestration with generation fencing and bounded fade.
  Future<RequestResult> hideStrip() {
    if (!_canStartVisibility) return _declined();
    final gen =
        _beginVisibility(StripState.hidden, VisibilityPhase.restoringToFront);
    final done = _activeVisibilityDone!;
    unawaited(_runHideStrip(gen, done));
    return done.future;
  }

  /// Multi-step show orchestration with generation fencing and bounded fade.
  Future<RequestResult> showStrip() {
    if (!_canStartVisibility) {
      return _declined();
    }
    final gen = _beginVisibility(
        StripState.collapsedShown, VisibilityPhase.showingWindow);
    final done = _activeVisibilityDone!;
    unawaited(_runShowStrip(gen, done));
    return done.future;
  }

  int _beginVisibility(StripState desired, VisibilityPhase initialPhase) {
    _retireActiveVisibility(RequestStatus.superseded);
    _cancelHoverCollapse();
    _inFlightDirectHideGen = null;
    final gen = ++_generation;
    _activeVisibilityGen = gen;
    _activeVisibilityDone = Completer<RequestResult>();
    _presentation = _presentation.copyWith(
      desiredState: desired,
      generation: gen,
      phase: initialPhase,
      animationTarget: null,
    );
    return gen;
  }

  void _setVisibilityPhase(int gen, VisibilityPhase phase,
      {StripState? animationTarget, bool? miniRendered}) {
    if (!_isCurrentVisibility(gen)) return;
    _presentation = _presentation.copyWith(
      phase: phase,
      animationTarget: animationTarget,
    );
    if (miniRendered != null) {
      _setMiniRendered(miniRendered);
    }
  }

  void _retireActiveVisibility(RequestStatus status) {
    _animationTimer?.cancel();
    _animationTimer = null;
    final animDone = _activeAnimationDone;
    _activeAnimationDone = null;
    if (animDone != null && !animDone.isCompleted) {
      animDone.complete(RequestResult(status));
    }
    final done = _activeVisibilityDone;
    _activeVisibilityDone = null;
    if (done != null && !done.isCompleted) {
      _visibilityPort?.cancelAnimation?.call();
      done.complete(RequestResult(status));
    }
  }

  void _finishVisibility(
      int gen, Completer<RequestResult> done, RequestResult result) {
    final retiredStatus =
        _disposed ? RequestStatus.disposed : RequestStatus.superseded;
    if (_activeVisibilityGen == gen) {
      _activeVisibilityDone = null;
      if (!_disposed) {
        _presentation = _presentation.copyWith(
          phase: VisibilityPhase.idle,
          animationTarget: null,
          lastResult: result,
        );
        if (!result.isCompleted) _syncViewToConfirmed();
      }
      if (!done.isCompleted) done.complete(result);
    } else if (!done.isCompleted) {
      done.complete(RequestResult(retiredStatus));
    }
  }

  Future<void> _runHideStrip(int gen, Completer<RequestResult> done) async {
    final port = _visibilityPort;
    final currentlySentToBack = port?.isSentToBack() ?? false;
    _preHideSentToBack = _preHideSentToBack || currentlySentToBack;
    if (currentlySentToBack && port != null) {
      final restored =
          await _runPortStep(gen, port.restoreToFront, 'restoreToFront');
      if (!_isCurrentVisibility(gen)) return _finishRetired(done);
      if (!restored.isCompleted) return _finishVisibility(gen, done, restored);
    }

    _setVisibilityPhase(gen, VisibilityPhase.collapsingToHide);
    port?.prepareHideCollapse();
    final collapsed = await reportRequest(
        _sendInternal(StripState.collapsedShown), _log, 'collapse before hide');
    if (!_isCurrentVisibility(gen)) return _finishRetired(done);
    if (!collapsed.isCompleted) return _finishVisibility(gen, done, collapsed);

    _setVisibilityPhase(gen, VisibilityPhase.fadingToHidden,
        animationTarget: StripState.hidden, miniRendered: true);
    if (port != null) {
      final animResult = await _awaitAnimation(gen, port.animateToHidden);
      if (!_isCurrentVisibility(gen)) return _finishRetired(done);
      if (!animResult.isCompleted) {
        return _finishVisibility(gen, done, animResult);
      }
    }

    _setVisibilityPhase(gen, VisibilityPhase.hidingWindow);
    final hidden = await reportRequest(
        _sendInternal(StripState.hidden), _log, 'hide strip');
    if (!_isCurrentVisibility(gen)) return _finishRetired(done);
    _finishVisibility(gen, done, hidden);
  }

  Future<void> _runShowStrip(int gen, Completer<RequestResult> done) async {
    final port = _visibilityPort;
    port?.prepareShowContent();
    final needsShow = _presentation.confirmedState == StripState.hidden ||
        _lastNativeHideAttempted;
    final shown = await reportRequest(
        _sendInternal(StripState.collapsedShown, force: needsShow),
        _log,
        'show strip');
    if (!_isCurrentVisibility(gen)) return _finishRetired(done);
    if (!shown.isCompleted) return _finishVisibility(gen, done, shown);

    _setVisibilityPhase(gen, VisibilityPhase.fadingToShown,
        animationTarget: StripState.collapsedShown);
    if (port != null) {
      final animResult = await _awaitAnimation(gen, port.animateToShown);
      if (!_isCurrentVisibility(gen)) return _finishRetired(done);
      if (!animResult.isCompleted) {
        return _finishVisibility(gen, done, animResult);
      }
    }

    _setVisibilityPhase(gen, VisibilityPhase.sendingToBack,
        miniRendered: false);
    if (port != null && _preHideSentToBack) {
      final sent = await _runPortStep(gen, port.sendToBack, 'sendToBack');
      if (!_isCurrentVisibility(gen)) return _finishRetired(done);
      if (!sent.isCompleted) return _finishVisibility(gen, done, sent);
      _preHideSentToBack = false;
    }
    _finishVisibility(gen, done, shown);
  }

  Future<RequestResult> _runPortStep(
      int gen, Future<void> Function() action, String label) async {
    try {
      await action();
      return const RequestResult(RequestStatus.completed);
    } catch (error, stack) {
      _log.warning('visibility step failed: $label gen=$gen', error, stack);
      return const RequestResult(RequestStatus.failed,
          failure: RequestFailure.handler);
    }
  }

  Future<RequestResult> _awaitAnimation(
      int gen, Future<void> Function() animate) async {
    if (!_isCurrentVisibility(gen)) {
      return RequestResult(
          _disposed ? RequestStatus.disposed : RequestStatus.superseded);
    }
    if (animationTimeout <= Duration.zero) {
      _visibilityPort?.cancelAnimation?.call();
      return const RequestResult(RequestStatus.failed,
          failure: RequestFailure.deadline);
    }
    final animDone = Completer<RequestResult>();
    _activeAnimationDone = animDone;
    _animationTimer = Timer(animationTimeout, () {
      if (!_isCurrentVisibility(gen) || animDone.isCompleted) return;
      _log.warning('visibility animation timed out after $animationTimeout');
      _visibilityPort?.cancelAnimation?.call();
      animDone.complete(const RequestResult(RequestStatus.failed,
          failure: RequestFailure.deadline));
    });
    unawaited(animate().then((_) {
      if (!animDone.isCompleted) {
        animDone.complete(const RequestResult(RequestStatus.completed));
      }
    }, onError: (Object error, StackTrace stack) {
      _log.warning('visibility animation failed', error, stack);
      if (!animDone.isCompleted) {
        animDone.complete(const RequestResult(RequestStatus.failed,
            failure: RequestFailure.handler));
      }
    }));
    try {
      return await animDone.future;
    } finally {
      if (_activeVisibilityGen == gen) {
        _animationTimer?.cancel();
        _animationTimer = null;
        if (identical(_activeAnimationDone, animDone)) {
          _activeAnimationDone = null;
        }
      }
    }
  }

  void _finishRetired(Completer<RequestResult> done) {
    if (!done.isCompleted) {
      done.complete(RequestResult(
          _disposed ? RequestStatus.disposed : RequestStatus.superseded));
    }
  }

  Future<RequestResult>? _refreshing;

  /// The refresh button: coordinates with any active visibility transition,
  /// collapses (unless hidden), then re-reads displays and re-places.
  Future<RequestResult> refreshPlacement() {
    if (_disposed) return _declined();
    return _refreshing ??= _refreshGate
        .send(true, force: true)
        .whenComplete(() => _refreshing = null);
  }

  Future<void> _refreshPlacement(bool value, RequestContext context) async {
    if (!context.isCurrent || _disposed) return;
    _log.info('refresh placement start state=$state');
    _cancelHoverCollapse();
    if (_activeVisibilityDone != null) {
      await _waitForActiveVisibility(context);
      if (!context.isCurrent || _disposed) return;
    }
    if (state != StripState.hidden) {
      final collapse =
          await _sendInternal(StripState.collapsedShown, force: true);
      if (!collapse.isCompleted) throw RequestSettlementException(collapse);
    }
    if (_activeVisibilityDone != null) {
      await _waitForActiveVisibility(context);
      if (!context.isCurrent || _disposed) return;
    }
    await _windowService.reassertAppBar();
    if (!context.isCurrent || _disposed) return;
    _log.info('refresh placement complete state=$state');
  }

  Future<void> _waitForActiveVisibility(RequestContext context) async {
    while (context.isCurrent && !_disposed && _activeVisibilityDone != null) {
      await _activeVisibilityDone!.future;
    }
  }

  /// Re-apply the current state's geometry without changing it.
  Future<RequestResult> reapply() => _gate.send(state, force: true);

  /// Stores a new mini allocation and, only while the latest desired state
  /// is hidden and the effective width changed, re-applies it through the gate.
  Future<RequestResult> updateMiniFootprint(double fontSizePx, double width) {
    if (_disposed) return _declined();
    if (!_windowService.setMiniFootprint(fontSizePx, width) ||
        _presentation.desiredState != StripState.hidden) {
      return Future.value(const RequestResult(RequestStatus.completed));
    }
    return _gate.send(StripState.hidden, force: true);
  }

  Future<RequestResult> _request(StripState s,
      {bool unhide = false, Duration? remainingBudget}) {
    if (_disposed) return _declined();
    if (!unhide && s != StripState.hidden && _ignoresIncidentalExpansion) {
      _log.fine('ignoring $s while hidden');
      return _declined();
    }
    if (s == StripState.hidden || unhide) {
      _retireActiveVisibility(RequestStatus.superseded);
    }
    _cancelHoverCollapse();
    final gen = ++_generation;
    _inFlightDirectHideGen = s == StripState.hidden ? gen : null;
    _presentation = _presentation.copyWith(desiredState: s, generation: gen);
    return _trackDirectRequest(
        gen, _gate.send(s, remainingBudget: remainingBudget));
  }

  Future<RequestResult> _trackDirectRequest(
      int gen, Future<RequestResult> pending) async {
    final result = await pending;
    if (_inFlightDirectHideGen == gen) _inFlightDirectHideGen = null;
    if (_disposed || _presentation.generation != gen) return result;
    _presentation = _presentation.copyWith(
      phase: _activeVisibilityDone == null
          ? VisibilityPhase.idle
          : _presentation.phase,
      animationTarget:
          _activeVisibilityDone == null ? null : _presentation.animationTarget,
      lastResult: result,
    );
    if (!result.isCompleted && _activeVisibilityDone == null) {
      _syncViewToConfirmed();
    }
    return result;
  }

  Future<RequestResult> _sendInternal(StripState target,
          {bool force = false}) =>
      _gate.send(target, force: force);

  void _cancelHoverCollapse({bool disposed = false}) {
    _hoverCollapseTimer?.cancel();
    _hoverCollapseTimer = null;
    final done = _hoverCollapseDone;
    _hoverCollapseDone = null;
    if (done != null && !done.isCompleted) {
      done.complete(RequestResult(
          disposed ? RequestStatus.disposed : RequestStatus.superseded));
    }
  }

  Future<RequestResult> _declined() => Future.value(RequestResult(
      _disposed ? RequestStatus.disposed : RequestStatus.superseded));

  Future<void> _apply(StripState target, RequestContext context) async {
    if (!context.isCurrent || _disposed) return;
    _log.fine('apply $target (from $state)');
    try {
      await _dispatchApply(target);
    } finally {
      if (!_disposed && context.isCurrent) {
        _presentation =
            _presentation.copyWith(lastWindowResult: _windowService.lastResult);
      }
    }
    if (!context.isCurrent || _disposed) return;
    final winResult = _windowService.lastResult;
    if (winResult != null &&
        winResult.hasObservationProbe &&
        !winResult.isApplied) {
      throw RequestSettlementException(
        RequestResult(
          RequestStatus.failed,
          failure: _requestFailureForWindow(winResult.outcome),
        ),
      );
    }
    final verify = _verifyState;
    if (verify != null && !await verify(target)) {
      throw const RequestSettlementException(
        RequestResult(RequestStatus.failed, failure: RequestFailure.handler),
      );
    }
    if (context.isCurrent && !_disposed) {
      _confirmState(target);
    }
  }

  RequestFailure _requestFailureForWindow(WindowOutcome outcome) {
    if (outcome == WindowOutcome.timedOut) return RequestFailure.deadline;
    if (outcome == WindowOutcome.unavailable) return RequestFailure.unavailable;
    return RequestFailure.handler;
  }

  Future<void> _dispatchApply(StripState target) async {
    final confirmed = _presentation.confirmedState;
    if (target == StripState.hidden && confirmed != StripState.hidden) {
      _lastNativeHideAttempted = true;
      await _windowService.hideStrip();
    } else if (target == StripState.collapsedShown &&
        (confirmed == StripState.hidden || _lastNativeHideAttempted)) {
      await _windowService.showStrip();
      _lastNativeHideAttempted = false;
    } else {
      await _windowService.applyState(target);
    }
  }

  void _confirmState(StripState target) {
    final changed = _presentation.confirmedState != target;
    _presentation = _presentation.copyWith(confirmedState: target);
    var miniChanged = false;
    if (target == StripState.hidden && !_isMiniRendered) {
      _isMiniRendered = true;
      miniChanged = true;
    } else if (target != StripState.hidden &&
        _activeVisibilityDone == null &&
        _isMiniRendered) {
      _isMiniRendered = false;
      miniChanged = true;
    }
    if (changed || miniChanged) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _inFlightDirectHideGen = null;
    _cancelHoverCollapse(disposed: true);
    _retireActiveVisibility(RequestStatus.disposed);
    _gate.dispose();
    _refreshGate.dispose();
    super.dispose();
  }
}
