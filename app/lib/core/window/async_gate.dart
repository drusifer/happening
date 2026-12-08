import 'dart:async';

import 'package:happening/core/window/request_result.dart';
import 'package:logging/logging.dart';

/// One raw handler at a time, with one last-wins pending request.
///
/// Each accepted run has a deadline measured from submission. Supersession,
/// timeout and disposal revoke publication rights; they cannot cancel raw work.
/// A timed-out raw handler quarantines this gate until it actually drains.
class AsyncGate<T> {
  AsyncGate(
    this._handler, {
    this.requestTimeout = const Duration(seconds: 20),
    Duration Function()? elapsed,
  }) : _elapsed = elapsed ?? (Stopwatch()..start()).elapsedDuration;

  static final _log = Logger('AsyncGate');

  final Future<void> Function(T value, RequestContext context) _handler;
  final Duration requestTimeout;
  final Duration Function() _elapsed;

  _Request<T>? _queued;
  _Request<T>? _active;
  T? _settled;
  bool _hasSettled = false;
  bool _started = false;
  bool _disposed = false;
  bool _quarantined = false;
  int _nextId = 0;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _drain();
  }

  Future<RequestResult> send(T value,
      {bool force = false, Duration? remainingBudget}) {
    if (_disposed) return _immediate(RequestStatus.disposed);
    final budget = remainingBudget == null || remainingBudget > requestTimeout
        ? requestTimeout
        : remainingBudget;
    if (budget <= Duration.zero) {
      return _immediate(RequestStatus.failed, failure: RequestFailure.deadline);
    }
    if (_quarantined) {
      return _immediate(RequestStatus.failed,
          failure: RequestFailure.unavailable);
    }
    final queued = _queued;
    if (queued != null && !queued.context.isCurrent) _expire(queued);
    final active = _active;
    if (active != null && _elapsed() >= active.deadline) {
      _expire(active);
      return _immediate(RequestStatus.failed,
          failure: RequestFailure.unavailable);
    }
    if (identical(_queued, queued) && queued != null && queued.value == value) {
      return queued.done.future;
    }
    if (!force &&
        _queued == null &&
        active != null &&
        active.value == value &&
        active.context.isCurrent) {
      return active.done.future;
    }
    if (!force &&
        active == null &&
        _queued == null &&
        _hasSettled &&
        value == _settled) {
      return _immediate(RequestStatus.completed);
    }

    final request =
        _Request<T>(value, ++_nextId, _elapsed() + budget, _elapsed);
    // Invalidate immediately: A(active) -> B -> A needs a fresh A context.
    if (active != null) _finish(active, RequestStatus.superseded);
    if (queued != null) _finish(queued, RequestStatus.superseded);
    _queued = request;
    request.timer = Timer(budget, () => _expire(request));
    _drain();
    return request.done.future;
  }

  Future<RequestResult> _immediate(RequestStatus status,
          {RequestFailure? failure}) =>
      Future.value(
          RequestResult(status, requestId: ++_nextId, failure: failure));

  void _drain() {
    if (!_started || _disposed || _active != null || _queued == null) return;
    final request = _queued!;
    _queued = null;
    _active = request;
    // A failed/partial attempt may have changed external state; old success
    // cannot justify deduplicating a later identical retry.
    _hasSettled = false;
    unawaited(_run(request));
  }

  Future<void> _run(_Request<T> request) async {
    try {
      if (request.context.isCurrent) {
        // Attach the error handler in this turn, including synchronous throws.
        await _handler(request.value, request.context);
        if (request.context.isCurrent) {
          _settled = request.value;
          _hasSettled = true;
          _finish(request, RequestStatus.completed);
        } else if (!request.done.isCompleted) {
          _expire(request);
        }
      } else {
        _expire(request);
      }
    } catch (error, stack) {
      if (error is RequestSettlementException) {
        _finish(request, error.result.status, failure: error.result.failure);
      } else {
        _log.severe('handler failed request=${request.id}', error, stack);
        _finish(request, RequestStatus.failed, failure: RequestFailure.handler);
      }
    } finally {
      request.timer?.cancel();
      request.timer = null;
      _active = null;
      _quarantined = false;
      _drain();
    }
  }

  void _expire(_Request<T> request) {
    if (identical(_active, request)) {
      _quarantined = true;
      _finish(request, RequestStatus.failed, failure: RequestFailure.deadline);
      final queued = _queued;
      _queued = null;
      if (queued != null) {
        _finish(queued, RequestStatus.failed,
            failure: RequestFailure.unavailable);
      }
    } else if (identical(_queued, request)) {
      _queued = null;
      _finish(request, RequestStatus.failed, failure: RequestFailure.deadline);
    }
  }

  void _finish(_Request<T> request, RequestStatus status,
      {RequestFailure? failure}) {
    request.valid = false;
    // For an active superseded run the same timer still bounds raw occupancy.
    // Every other terminal outcome can release its deadline timer immediately.
    if (!identical(_active, request) || status != RequestStatus.superseded) {
      request.timer?.cancel();
      request.timer = null;
    }
    if (!request.done.isCompleted) {
      request.done.complete(
          RequestResult(status, requestId: request.id, failure: failure));
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _hasSettled = false;
    final queued = _queued;
    _queued = null;
    if (queued != null) _finish(queued, RequestStatus.disposed);
    final active = _active;
    if (active != null) _finish(active, RequestStatus.disposed);
  }
}

class _Request<T> {
  _Request(this.value, this.id, this.deadline, Duration Function() elapsed) {
    context = RequestContext(id, () => valid && elapsed() < deadline);
  }

  final T value;
  final int id;
  final Duration deadline;
  final done = Completer<RequestResult>();
  late final RequestContext context;
  bool valid = true;
  Timer? timer;
}

extension on Stopwatch {
  Duration elapsedDuration() => elapsed;
}
