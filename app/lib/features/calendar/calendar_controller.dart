// Owns account-scoped calendar knowledge, polling and bounded refresh attempts.
// Logical deadlines fence publication; raw requests retain app-session permits.

import 'dart:async';

import 'package:logging/logging.dart';

import '../../core/settings/settings_service.dart';
import 'calendar_event.dart';
import 'calendar_fetch_budget.dart';
import 'calendar_service.dart';
import 'schedule_snapshot.dart';

class CalendarController {
  CalendarController(this._service,
      {SettingsService? settingsService,
      CalendarFetchBudget? fetchBudget,
      Object? accountEpoch,
      DateTime Function()? now,
      Duration Function()? elapsed,
      this.sourceTimeout = const Duration(seconds: 15)})
      : _settingsService = settingsService,
        _fetchBudget = fetchBudget ?? CalendarFetchBudget(),
        accountEpoch = accountEpoch ?? Object(),
        _now = now ?? DateTime.now,
        _elapsed = elapsed ?? _monotonicClock() {
    _coverage = ScheduleCoverage.forTime(_now());
    _sources = {
      for (final id in _selectedIds()) id: CalendarSourceSnapshot(sourceId: id)
    };
    _snapshot = _buildSnapshot();
    _settingsService?.addListener(_onSettingsChanged);
  }

  static final _log = Logger('CalendarController');
  final CalendarService _service;
  final SettingsService? _settingsService;
  final CalendarFetchBudget _fetchBudget;
  final Object accountEpoch;
  final DateTime Function() _now;
  final Duration Function() _elapsed;
  final Duration sourceTimeout;
  final _snapshotsController = StreamController<ScheduleSnapshot>.broadcast();
  final _attempts = <String, _CalendarAttempt>{};
  late Map<String, CalendarSourceSnapshot> _sources;
  late ScheduleCoverage _coverage;
  late ScheduleSnapshot _snapshot;
  Timer? _pollTimer;
  Future<void>? _inFlightFetch;
  int _generation = 0;
  int _revision = 0;
  int _nextAttempt = 0;
  int _admissionCursor = 0;
  bool _disposed = false;
  bool _hasRequested = false;

  CalendarService get service => _service;
  Stream<ScheduleSnapshot> get snapshots => _snapshotsController.stream;
  ScheduleSnapshot get snapshot => _snapshot;

  Future<void> start() async {
    if (_disposed) return;
    unawaited(_scheduleFetch());
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => unawaited(_scheduleFetch()),
    );
  }

  void stop() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> refresh() => _scheduleFetch();

  List<String> _selectedIds() =>
      {'primary', ...?_settingsService?.current.selectedCalendarIds}.toList();

  void _onSettingsChanged() {
    if (_disposed) return;
    if (_synchronizeScope() && _hasRequested) unawaited(_scheduleFetch());
  }

  bool _synchronizeScope() {
    final ids = _selectedIds();
    final coverage = ScheduleCoverage.forTime(_now());
    if (coverage == _coverage &&
        ids.length == _sources.length &&
        List.generate(ids.length, (i) => ids[i] == _sources.keys.elementAt(i))
            .every((same) => same)) {
      return false;
    }
    _retireAttempts();
    _generation++;
    _coverage = coverage;
    _sources = {
      for (final id in ids)
        id: (_sources[id] ?? CalendarSourceSnapshot(sourceId: id))
            .settled(CalendarRefreshOutcome.unknown),
    };
    _inFlightFetch = null;
    _publish();
    return true;
  }

  Future<void> _scheduleFetch() {
    if (_disposed) return Future<void>.value();
    _hasRequested = true;
    _synchronizeScope();
    final active = _inFlightFetch;
    if (active != null) return active;
    final generation = _generation;
    final cycle = _startCycle(generation);
    late final Future<void> tracked;
    tracked = cycle.whenComplete(() {
      if (identical(_inFlightFetch, tracked)) _inFlightFetch = null;
    });
    _inFlightFetch = tracked;
    return tracked;
  }

  Future<void> _startCycle(int generation) async {
    final ids = _sources.keys.toList();
    final waits = <Future<void>>[];
    final offset = _admissionCursor % ids.length;
    _admissionCursor = (offset + CalendarFetchBudget.totalLimit) % ids.length;
    // Rotate scarce raw admission, while the source map keeps publication order.
    for (var i = 0; i < ids.length; i++) {
      final id = ids[(offset + i) % ids.length];
      final attempt = _CalendarAttempt(
          ++_nextAttempt, generation, _coverage, _elapsed() + sourceTimeout);
      _sources[id] = _sources[id]!.attempting(attempt.id);
      final permit = _fetchBudget.tryAcquire(accountEpoch, id);
      if (permit == null) {
        _sources[id] =
            _sources[id]!.settled(CalendarRefreshOutcome.unavailable);
        continue;
      }
      _attempts[id] = attempt;
      waits.add(attempt.done.future);
      attempt.timer = Timer(sourceTimeout, () {
        _finishAttempt(id, attempt, CalendarRefreshOutcome.deadline);
      });
      // Install both raw completion handlers immediately. Logical expiry or
      // owner disposal never cancels OAuth transport or returns these permits.
      final raw = Future<List<CalendarEvent>>.sync(
          () => _service.fetchEvents(id, coverage: attempt.coverage));
      unawaited(raw.then<void>((events) {
        permit.release();
        _finishAttempt(id, attempt, CalendarRefreshOutcome.success, events);
      }, onError: (Object error, StackTrace stack) {
        permit.release();
        _log.warning('Configured calendar fetch failed');
        _finishAttempt(id, attempt, CalendarRefreshOutcome.failed);
      }));
    }
    _publish();
    await Future.wait(waits);
  }

  void _finishAttempt(
      String id, _CalendarAttempt attempt, CalendarRefreshOutcome outcome,
      [List<CalendarEvent>? events]) {
    if (_disposed ||
        attempt.generation != _generation ||
        !identical(_attempts[id], attempt) ||
        _sources[id]?.latestAttempt != attempt.id) {
      return;
    }
    _attempts.remove(id);
    attempt.timer?.cancel();
    // A completion microtask may run before an overdue timer's event. Expiry
    // depends on elapsed time, never callback order or appointment wall time.
    if (_elapsed() >= attempt.expiresAt) {
      outcome = CalendarRefreshOutcome.deadline;
    }
    if (outcome == CalendarRefreshOutcome.success) {
      _sources[id] = CalendarSourceSnapshot(
        sourceId: id,
        lastGoodEvents: events!,
        lastGoodCoverage: attempt.coverage,
        lastSuccess: _now(),
        latestAttempt: attempt.id,
        outcome: outcome,
      );
    } else {
      _sources[id] = _sources[id]!.settled(outcome);
    }
    _publish();
    attempt.done.complete();
  }

  ScheduleSnapshot _buildSnapshot() => ScheduleSnapshot(
        accountEpoch: accountEpoch,
        generation: _generation,
        revision: _revision,
        coverage: _coverage,
        sources: _sources,
      );

  void _publish() {
    _revision++;
    _snapshot = _buildSnapshot();
    _snapshotsController.add(_snapshot);
  }

  void _retireAttempts() {
    for (final attempt in _attempts.values) {
      attempt.timer?.cancel();
      attempt.done.complete();
    }
    _attempts.clear();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stop();
    _settingsService?.removeListener(_onSettingsChanged);
    _retireAttempts();
    _generation++;
    _sources = {};
    _revision++;
    _snapshot = _buildSnapshot();
    unawaited(_snapshotsController.close());
  }

  static Duration Function() _monotonicClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }
}

class _CalendarAttempt {
  _CalendarAttempt(this.id, this.generation, this.coverage, this.expiresAt);
  final int id;
  final int generation;
  final ScheduleCoverage coverage;
  final Duration expiresAt;
  final done = Completer<void>();
  Timer? timer;
}
