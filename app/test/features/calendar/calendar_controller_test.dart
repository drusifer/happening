// Hermetic integration tests for CalendarController (S4-12).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/features/calendar/calendar_controller.dart';
import 'package:happening/features/calendar/calendar_event.dart';
import 'package:happening/features/calendar/calendar_fetch_budget.dart';
import 'package:happening/features/calendar/calendar_service.dart';
import 'package:happening/features/calendar/schedule_snapshot.dart';

// ── Fake ─────────────────────────────────────────────────────────────────────

class _FakeCalendarService implements CalendarService {
  List<CalendarEvent> mockEvents = [];
  bool shouldThrow = false;
  int fetchCalls = 0;

  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];

  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage}) async {
    return fetchTodayEvents();
  }

  @override
  Future<List<CalendarEvent>> fetchTodayEvents() async {
    fetchCalls++;
    if (shouldThrow) throw Exception('service error');
    return mockEvents;
  }
}

/// Fake that throws for specific calendar IDs, succeeds for others.
class _PerCalendarFakeService implements CalendarService {
  final Set<String> throwingIds;
  final List<CalendarEvent> eventsForGoodCals;

  _PerCalendarFakeService({
    required this.throwingIds,
    required this.eventsForGoodCals,
  });

  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];

  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage}) async {
    if (throwingIds.contains(calendarId)) {
      throw Exception('cal $calendarId failed');
    }
    return eventsForGoodCals;
  }

  @override
  Future<List<CalendarEvent>> fetchTodayEvents() async => eventsForGoodCals;
}

class _BlockingCalendarService implements CalendarService {
  final _completers = <Completer<List<CalendarEvent>>>[];
  final requestedCalendarIds = <String>[];
  int fetchCalls = 0;

  int get pendingCalls => _completers.length;

  void completeNext(List<CalendarEvent> events) {
    _completers.removeAt(0).complete(events);
  }

  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];

  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage}) {
    fetchCalls++;
    requestedCalendarIds.add(calendarId);
    final completer = Completer<List<CalendarEvent>>();
    _completers.add(completer);
    return completer.future;
  }

  @override
  Future<List<CalendarEvent>> fetchTodayEvents() => fetchEvents('primary');
}

class _MappedCalendarService implements CalendarService {
  _MappedCalendarService(this.eventsByCalendarId);

  final Map<String, List<CalendarEvent>> eventsByCalendarId;
  final requestedCalendarIds = <String>[];

  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];

  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage}) async {
    requestedCalendarIds.add(calendarId);
    return eventsByCalendarId[calendarId] ?? [];
  }

  @override
  Future<List<CalendarEvent>> fetchTodayEvents() => fetchEvents('primary');
}

class _MemorySettings extends SettingsService {
  _MemorySettings(List<String> ids) : super(directory: Directory.systemTemp) {
    value = AppSettings(selectedCalendarIds: ids);
  }
  late AppSettings value;
  @override
  AppSettings get current => value;
  void select(List<String> ids) {
    value = AppSettings(selectedCalendarIds: ids);
    notifyListeners();
  }
}

class _RawFetch {
  _RawFetch(this.source, this.coverage);
  final String source;
  final ScheduleCoverage? coverage;
  final result = Completer<List<CalendarEvent>>();
}

class _ControlledService implements CalendarService {
  final calls = <_RawFetch>[];
  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];
  @override
  Future<List<CalendarEvent>> fetchTodayEvents() => fetchEvents('primary');
  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage}) {
    final call = _RawFetch(calendarId, coverage);
    calls.add(call);
    return call.result.future;
  }
}

// ── Fixture ───────────────────────────────────────────────────────────────────

final _now = DateTime(2026, 2, 28, 10, 0);

CalendarEvent _event(String id) => CalendarEvent(
      id: id,
      title: id,
      startTime: _now.add(const Duration(minutes: 10)),
      endTime: _now.add(const Duration(minutes: 40)),
      color: Colors.blue,
      calendarEventUrl: null,
      videoCallUrl: null,
    );

CalendarEvent _calendarEvent(String id, String calendarId) =>
    _event(id).copyWith(calendarId: calendarId, calendarName: calendarId);

void main() {
  group('scoped schedule knowledge', () {
    test('elapsed deadline rejects raw success before delayed timer delivery',
        () async {
      final service = _ControlledService();
      var elapsed = Duration.zero;
      final ctrl = CalendarController(service, elapsed: () => elapsed);
      addTearDown(ctrl.dispose);
      final cycle = ctrl.refresh();
      // Keep the timer's event queued while completing the raw future. Its
      // microtask must not acquire publication rights after the elapsed budget.
      elapsed = const Duration(seconds: 16);
      service.calls.single.result.complete([_event('late')]);
      await cycle;
      expect(ctrl.snapshot.sources['primary']!.outcome,
          CalendarRefreshOutcome.deadline);
      expect(ctrl.snapshot.hasKnowledge, isFalse);
    });

    test(
        'success-empty clears only its source; failed source retains all facts',
        () async {
      final settings = _MemorySettings(['secondary']);
      addTearDown(settings.dispose);
      final service = _ControlledService();
      var now = DateTime(2026, 12, 3, 10);
      final ctrl = CalendarController(service,
          settingsService: settings, now: () => now);
      addTearDown(ctrl.dispose);
      final first = ctrl.refresh();
      service.calls[0].result.complete([_event('p')]);
      service.calls[1].result.complete([_event('s')]);
      await first;
      final before = ctrl.snapshot;
      now = now.add(const Duration(minutes: 5));
      final second = ctrl.refresh();
      expect(ctrl.snapshot.pending, isTrue);
      expect(ctrl.snapshot.sources['secondary']!.lastSuccess,
          before.sources['secondary']!.lastSuccess);
      service.calls[2].result.complete([]);
      service.calls[3].result
          .completeError(StateError('private provider detail'));
      await second;
      final after = ctrl.snapshot;
      expect(after.events.map((e) => e.id), ['s']);
      expect(after.sources['primary']!.lastGoodEvents, isEmpty);
      expect(after.sources['primary']!.lastSuccess, now);
      expect(after.sources['secondary']!.lastSuccess,
          before.sources['secondary']!.lastSuccess);
      expect(after.sources['secondary']!.lastGoodCoverage,
          before.sources['secondary']!.lastGoodCoverage);
      expect(after.partialFailure, isTrue);
      expect(after.allFailed, isFalse);
      expect(after.hasUnknownCoverage, isFalse);
      expect(after.pending, isFalse);
      expect(after.revision, greaterThan(before.revision));
      expect(before.events.map((e) => e.id), ['p', 's']);
      expect(() => after.sources.clear(), throwsUnsupportedError);
      expect(() => after.events.clear(), throwsUnsupportedError);
      expect(() => after.sources['secondary']!.lastGoodEvents!.clear(),
          throwsUnsupportedError);
    });

    test('all-failed and unknown preserve their independent meanings',
        () async {
      final service = _FakeCalendarService()..shouldThrow = true;
      final ctrl = CalendarController(service);
      addTearDown(ctrl.dispose);
      await ctrl.refresh();
      expect(ctrl.snapshot.allFailed, isTrue);
      expect(ctrl.snapshot.hasKnowledge, isFalse);
      expect(ctrl.snapshot.hasUnknownCoverage, isTrue);
      expect(ctrl.snapshot.successfullyEmpty, isFalse);
      service.shouldThrow = false;
      service.mockEvents = [_event('known')];
      await ctrl.refresh();
      final success = ctrl.snapshot.sources['primary']!.lastSuccess;
      service.shouldThrow = true;
      await ctrl.refresh();
      expect(ctrl.snapshot.allFailed, isTrue);
      expect(ctrl.snapshot.hasKnowledge, isTrue);
      expect(ctrl.snapshot.hasUnknownCoverage, isFalse);
      expect(ctrl.snapshot.sources['primary']!.lastSuccess, success);
      expect(ctrl.snapshot.events.single.id, 'known');
    });

    test('successful empty is accepted knowledge without completeness claims',
        () async {
      final ctrl = CalendarController(_FakeCalendarService());
      addTearDown(ctrl.dispose);
      await ctrl.refresh();
      expect(ctrl.snapshot.successfullyEmpty, isTrue);
      expect(ctrl.snapshot.hasKnowledge, isTrue);
      expect(ctrl.snapshot.hasUnknownCoverage, isFalse);
    });

    test(
        'published revisions combine source facts with the matching event list',
        () async {
      final settings = _MemorySettings(['secondary']);
      addTearDown(settings.dispose);
      final service = _ControlledService();
      final ctrl = CalendarController(service, settingsService: settings);
      addTearDown(ctrl.dispose);
      final seen = <ScheduleSnapshot>[];
      ctrl.snapshots.listen(seen.add);
      final cycle = ctrl.refresh();
      service.calls[1].result.complete([_event('early-secondary')]);
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.snapshot.pending, isTrue);
      expect(ctrl.snapshot.events.single.id, 'early-secondary');
      expect(ctrl.snapshot.sources['secondary']!.outcome,
          CalendarRefreshOutcome.success);
      service.calls[0].result.complete([_event('later-primary')]);
      await cycle;
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.snapshot.events.map((e) => e.id),
          ['later-primary', 'early-secondary']);
      expect(seen.map((s) => s.revision), orderedEquals([1, 2, 3]));
      expect(seen[1].events.single.id, 'early-secondary');
    });

    testWidgets('15s expiry releases logical cycle; raw work keeps permits',
        (tester) async {
      final settings = _MemorySettings(['secondary']);
      addTearDown(settings.dispose);
      final service = _ControlledService();
      final budget = CalendarFetchBudget();
      final ctrl = CalendarController(service,
          settingsService: settings, fetchBudget: budget);
      addTearDown(ctrl.dispose);
      var settled = false;
      final cycle = ctrl.refresh().then((_) => settled = true);
      service.calls[1].result.complete([_event('secondary')]);
      await tester.pump();
      expect(ctrl.snapshot.events.single.id, 'secondary');
      expect(settled, isFalse);
      await tester.pump(const Duration(seconds: 14));
      expect(settled, isFalse);
      await tester.pump(const Duration(seconds: 1));
      await cycle;
      expect(settled, isTrue);
      expect(ctrl.snapshot.sources['primary']!.outcome,
          CalendarRefreshOutcome.deadline);
      expect(ctrl.snapshot.partialFailure, isTrue);
      expect(budget.outstanding, 1);
      final next = ctrl.refresh();
      expect(service.calls, hasLength(4));
      service.calls[2].result.complete([_event('new-primary')]);
      service.calls[3].result.complete([]);
      await tester.pump();
      await next;
      final revision = ctrl.snapshot.revision;
      service.calls[0].result.complete([_event('obsolete')]);
      await tester.pump();
      expect(ctrl.snapshot.events.single.id, 'new-primary');
      expect(ctrl.snapshot.revision, revision);
      expect(budget.outstanding, 0);
    });

    testWidgets('two hung raw calls per source reject a third until raw drain',
        (tester) async {
      final service = _ControlledService();
      final budget = CalendarFetchBudget();
      final ctrl = CalendarController(service, fetchBudget: budget);
      addTearDown(ctrl.dispose);
      final first = ctrl.refresh();
      await tester.pump(const Duration(seconds: 15));
      await first;
      final second = ctrl.refresh();
      await tester.pump(const Duration(seconds: 15));
      await second;
      await ctrl.refresh();
      expect(service.calls, hasLength(2));
      expect(budget.outstanding, 2);
      expect(ctrl.snapshot.sources['primary']!.outcome,
          CalendarRefreshOutcome.unavailable);
      // A late raw error is consumed immediately and returns exactly one permit.
      service.calls[0].result.completeError(StateError('late raw failure'));
      await tester.pump();
      expect(budget.outstanding, 1);
      final third = ctrl.refresh();
      expect(service.calls, hasLength(3));
      service.calls[2].result.complete([_event('current')]);
      await tester.pump();
      await third;
      service.calls[1].result.complete([_event('older')]);
      await tester.pump();
      expect(ctrl.snapshot.events.single.id, 'current');
      expect(budget.outstanding, 0);
    });

    testWidgets('retired accounts share eight raw permits across all owners',
        (tester) async {
      final budget = CalendarFetchBudget();
      final service = _ControlledService();
      final owners = <CalendarController>[];
      for (var i = 0; i < 8; i++) {
        final owner = CalendarController(service,
            fetchBudget: budget, accountEpoch: Object());
        owners.add(owner);
        final cycle = owner.refresh();
        owner.dispose();
        await tester.pump();
        await cycle;
        expect(owner.snapshot.hasKnowledge, isFalse);
      }
      expect(budget.outstanding, 8);
      final current = CalendarController(service, fetchBudget: budget);
      addTearDown(current.dispose);
      await current.refresh();
      expect(service.calls, hasLength(8));
      expect(current.snapshot.sources['primary']!.outcome,
          CalendarRefreshOutcome.unavailable);
      service.calls[0].result
          .completeError(StateError('retired account error'));
      await tester.pump();
      expect(budget.outstanding, 7);
      final retry = current.refresh();
      expect(service.calls, hasLength(9));
      service.calls[8].result.complete([_event('new-account')]);
      await tester.pump();
      await retry;
      for (var i = 1; i < 8; i++) {
        service.calls[i].result.complete([_event('retired-$i')]);
      }
      await tester.pump();
      expect(current.snapshot.events.single.id, 'new-account');
      expect(budget.outstanding, 0);
      expect(owners.every((owner) => !owner.snapshot.hasKnowledge), isTrue);
    });

    testWidgets('same-account replacement cannot reset its per-source raw cap',
        (tester) async {
      final epoch = Object();
      final budget = CalendarFetchBudget();
      final service = _ControlledService();
      final old =
          CalendarController(service, fetchBudget: budget, accountEpoch: epoch);
      final first = old.refresh();
      await tester.pump(const Duration(seconds: 15));
      await first;
      final second = old.refresh();
      old.dispose();
      await tester.pump();
      await second;
      final replacement =
          CalendarController(service, fetchBudget: budget, accountEpoch: epoch);
      addTearDown(replacement.dispose);
      await replacement.refresh();
      expect(service.calls, hasLength(2));
      expect(budget.outstanding, 2);
      expect(replacement.snapshot.sources['primary']!.outcome,
          CalendarRefreshOutcome.unavailable);
      for (final call in service.calls) {
        call.result.complete([_event('retired')]);
      }
      await tester.pump();
      expect(budget.outstanding, 0);
      expect(replacement.snapshot.hasKnowledge, isFalse);
    });

    test('admission rotates beyond eight sources without changing event order',
        () async {
      final ids = List.generate(9, (i) => 'source-$i');
      final settings = _MemorySettings(ids);
      addTearDown(settings.dispose);
      final service = _MappedCalendarService({
        'primary': [_calendarEvent('dup', 'primary')],
        for (final id in ids) id: [_calendarEvent('dup', id), _event(id)],
      });
      final ctrl = CalendarController(service, settingsService: settings);
      addTearDown(ctrl.dispose);
      await ctrl.refresh();
      expect(service.requestedCalendarIds, hasLength(8));
      expect(ctrl.snapshot.sources['source-8']!.outcome,
          CalendarRefreshOutcome.unavailable);
      await ctrl.refresh();
      expect(service.requestedCalendarIds[8], 'source-7');
      expect(service.requestedCalendarIds.toSet(),
          containsAll(['primary', ...ids]));
      expect(ctrl.snapshot.sources.keys, ['primary', ...ids]);
      expect(ctrl.snapshot.events.first.calendarId, 'primary');
      expect(ctrl.snapshot.events.map((e) => e.id), ['dup', ...ids]);
    });

    testWidgets(
        'selection removal is synchronous and rejects removed late data',
        (tester) async {
      final settings = _MemorySettings(['secondary']);
      addTearDown(settings.dispose);
      final service = _ControlledService();
      final ctrl = CalendarController(service, settingsService: settings);
      addTearDown(ctrl.dispose);
      final initial = ctrl.refresh();
      service.calls[0].result.complete([]);
      service.calls[1].result.complete([_event('removed')]);
      await tester.pump();
      await initial;
      final old = ctrl.refresh();
      final generation = ctrl.snapshot.generation;
      settings.select([]);
      expect(ctrl.snapshot.sources.keys, ['primary']);
      expect(ctrl.snapshot.events, isEmpty);
      expect(ctrl.snapshot.generation, greaterThan(generation));
      await tester.pump();
      await old;
      service.calls[2].result.complete([_event('old-primary')]);
      service.calls[3].result.complete([_event('removed-late')]);
      service.calls[4].result.complete([_event('current-primary')]);
      await tester.pump();
      expect(ctrl.snapshot.events.single.id, 'current-primary');
      expect(ctrl.snapshot.sources.keys, ['primary']);
    });

    testWidgets(
        'coverage changes retire old attempts and keep old coverage facts',
        (tester) async {
      final service = _ControlledService();
      var now = DateTime(2026, 12, 3, 10);
      final ctrl = CalendarController(service, now: () => now);
      addTearDown(ctrl.dispose);
      final first = ctrl.refresh();
      final initialCoverage = service.calls[0].coverage;
      service.calls[0].result.complete([_event('known')]);
      await tester.pump();
      await first;
      final old = ctrl.refresh();
      now = now.add(const Duration(days: 1));
      final current = ctrl.refresh();
      expect(ctrl.snapshot.hasUnknownCoverage, isTrue);
      expect(
          ctrl.snapshot.sources['primary']!.lastGoodCoverage, initialCoverage);
      expect(service.calls[2].coverage, ctrl.snapshot.coverage);
      expect(service.calls[2].coverage!.start,
          DateTime(now.year, now.month, now.day).toUtc());
      expect(
          service.calls[2].coverage!.end
              .difference(service.calls[2].coverage!.start),
          const Duration(hours: 48));
      service.calls[2].result.complete([]);
      await tester.pump();
      await Future.wait([old, current]);
      final revision = ctrl.snapshot.revision;
      service.calls[1].result.complete([_event('obsolete-coverage')]);
      await tester.pump();
      expect(ctrl.snapshot.successfullyEmpty, isTrue);
      expect(ctrl.snapshot.revision, revision);
    });

    testWidgets('dispose settles waiters, clears facts and fences late errors',
        (tester) async {
      final service = _ControlledService();
      final budget = CalendarFetchBudget();
      final ctrl = CalendarController(service, fetchBudget: budget);
      final refresh = ctrl.refresh();
      final joined = ctrl.refresh();
      ctrl.dispose();
      await tester.pump();
      await Future.wait([refresh, joined]);
      expect(ctrl.snapshot.hasKnowledge, isFalse);
      expect(ctrl.snapshot.sources, isEmpty);
      expect(budget.outstanding, 1);
      service.calls[0].result.completeError(StateError('late disposal error'));
      await tester.pump();
      expect(budget.outstanding, 0);
      await ctrl.start();
      await ctrl.refresh();
      expect(service.calls, hasLength(1));
    });
  });

  group('CalendarController', () {
    late _FakeCalendarService fakeService;
    late CalendarController controller;

    setUp(() {
      fakeService = _FakeCalendarService();
      controller = CalendarController(fakeService);
    });

    tearDown(() => controller.dispose());

    // ── start() ──────────────────────────────────────────────────────────────

    test('start() triggers immediate fetch → stream emits events', () async {
      fakeService.mockEvents = [_event('e1')];
      final emitted = <List<CalendarEvent>?>[];
      controller.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .listen(emitted.add);

      controller.start();
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1));
      expect(emitted.first!.map((e) => e.id), equals(['e1']));
    });

    test('start() with empty service → stream emits empty list', () async {
      final emitted = <List<CalendarEvent>?>[];
      controller.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .listen(emitted.add);

      controller.start();
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1));
      expect(emitted.first, isEmpty);
    });

    test('start() calls service exactly once immediately', () async {
      controller.start();
      await Future<void>.delayed(Duration.zero);
      expect(fakeService.fetchCalls, equals(1));
    });

    // ── refresh() ────────────────────────────────────────────────────────────

    test('refresh() calls service even when cache is fresh', () async {
      fakeService.mockEvents = [_event('e1')];
      controller.start();
      await Future<void>.delayed(Duration.zero);
      expect(fakeService.fetchCalls, equals(1)); // cached after start

      await controller.refresh();
      expect(fakeService.fetchCalls,
          equals(2)); // forceRefresh=true bypasses cache
    });

    test('refresh() emits updated event list on second call', () async {
      // Prime with [e1]
      fakeService.mockEvents = [_event('e1')];
      await controller.refresh();

      // Subscribe BEFORE second refresh so we capture the next emission
      fakeService.mockEvents = [_event('e1'), _event('e2')];
      final nextEmission = controller.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .first;
      await controller.refresh();
      final result = await nextEmission;

      expect(result!.map((e) => e.id).toList(), equals(['e1', 'e2']));
    });

    test('refresh() deduplicates events with same id', () async {
      fakeService.mockEvents = [_event('dup'), _event('dup')];

      // Subscribe before triggering fetch
      final nextEmission = controller.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .first;
      await controller.refresh();
      final result = await nextEmission;

      expect(result, hasLength(1));
    });

    test('overlapping refresh calls are ignored and return active future',
        () async {
      final blockingService = _BlockingCalendarService();
      final ctrl = CalendarController(blockingService);
      addTearDown(ctrl.dispose);

      final firstRefresh = ctrl.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(blockingService.fetchCalls, 1);
      expect(blockingService.pendingCalls, 1);

      final secondRefresh = ctrl.refresh();
      final thirdRefresh = ctrl.refresh();
      await Future<void>.delayed(Duration.zero);

      expect(blockingService.fetchCalls, 1);
      blockingService.completeNext([_event('e1')]);
      await Future<void>.delayed(Duration.zero);

      await Future.wait([firstRefresh, secondRefresh, thirdRefresh]);
      expect(blockingService.fetchCalls, 1);
    });

    test('a hung primary does not block a selected source', () async {
      final tmp = Directory.systemTemp.createTempSync();
      final settingsSvc = SettingsService(directory: tmp);
      await settingsSvc.load();
      await settingsSvc
          .update(const AppSettings(selectedCalendarIds: ['secondary']));

      final blockingService = _BlockingCalendarService();
      final ctrl =
          CalendarController(blockingService, settingsService: settingsSvc);
      addTearDown(ctrl.dispose);

      final refresh = ctrl.refresh();
      await Future<void>.delayed(Duration.zero);

      expect(blockingService.fetchCalls, 2);
      expect(blockingService.pendingCalls, 2);
      expect(blockingService.requestedCalendarIds, ['primary', 'secondary']);

      blockingService.completeNext([_event('primary-event')]);
      await Future<void>.delayed(Duration.zero);

      expect(blockingService.fetchCalls, 2);
      expect(blockingService.pendingCalls, 1);
      expect(blockingService.requestedCalendarIds, ['primary', 'secondary']);

      blockingService.completeNext([_event('secondary-event')]);
      await refresh;

      expect(blockingService.fetchCalls, 2);
    });

    // ── Error handling ────────────────────────────────────────────────────────

    test(
        'service error on start retains unknown knowledge and explicit failure',
        () async {
      fakeService.shouldThrow = true;
      final emitted = <List<CalendarEvent>?>[];
      controller.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .listen(emitted.add);

      controller.start();
      await Future<void>.delayed(Duration.zero);

      expect(emitted, [null]);
      expect(controller.snapshot.hasKnowledge, isFalse);
      expect(controller.snapshot.allFailed, isTrue);
      expect(controller.snapshot.hasUnknownCoverage, isTrue);
      expect(controller.snapshot.successfullyEmpty, isFalse);
    });

    test('service error on refresh retains last-good events', () async {
      // A failed observation provides no evidence that an appointment disappeared.
      fakeService.mockEvents = [_event('e1')];
      final emitted = <List<CalendarEvent>?>[];
      controller.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .listen(emitted.add);

      controller.start();
      await Future<void>.delayed(Duration.zero);
      expect(emitted.first!.map((e) => e.id), equals(['e1']));

      fakeService.shouldThrow = true;
      await controller.refresh();
      // flush the stream delivery microtask
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2));
      expect(emitted.last!.map((e) => e.id), ['e1']);
    });

    // ── stop() / dispose() ────────────────────────────────────────────────────

    test('stop() halts polling (no additional fetches after stop)', () async {
      controller.start();
      await Future<void>.delayed(Duration.zero);
      expect(fakeService.fetchCalls, equals(1));

      controller.stop();
      // No more fetches fire spontaneously after stop
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(fakeService.fetchCalls, equals(1));
    });

    test('dispose() closes the events stream', () async {
      bool streamClosed = false;
      controller.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .listen(null, onDone: () => streamClosed = true);
      controller.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(streamClosed, isTrue);
    });

    test('always includes primary in fetch list', () async {
      // Logic check: if we have 0 selected, it should call fetch once (for primary).
      await controller.refresh();
      expect(fakeService.fetchCalls, 1);
    });

    test('per-calendar error: failing calendar does not block successful ones',
        () async {
      // 'primary' succeeds, 'secondary' throws — stream must still emit primary events.
      final tmp = Directory.systemTemp.createTempSync();
      final settingsSvc = SettingsService(directory: tmp);
      await settingsSvc.load();
      await settingsSvc
          .update(const AppSettings(selectedCalendarIds: ['secondary']));

      final isolationService = _PerCalendarFakeService(
        throwingIds: {'secondary'},
        eventsForGoodCals: [_event('primary-event')],
      );
      final ctrl =
          CalendarController(isolationService, settingsService: settingsSvc);
      addTearDown(ctrl.dispose);

      final nextEmission = ctrl.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .first;
      await ctrl.refresh();
      final result = await nextEmission;

      // Only primary-event survives — secondary's error was swallowed.
      expect(result!.map((e) => e.id).toList(), equals(['primary-event']));
    });

    test('fetches primary AND selected secondary calendars', () async {
      // Mock SettingsService with a secondary calendar
      final tmp = Directory.systemTemp.createTempSync();
      final settingsSvc = SettingsService(directory: tmp);
      await settingsSvc.load();
      await settingsSvc
          .update(const AppSettings(selectedCalendarIds: ['secondary']));

      final controller2 =
          CalendarController(fakeService, settingsService: settingsSvc);
      addTearDown(controller2.dispose);

      await controller2.refresh();
      // Should fetch 'primary' (Set default) and 'secondary' (selected)
      expect(fakeService.fetchCalls, 2);
    });

    test('dedup removes same recurring event id from selected calendars',
        () async {
      final tmp = Directory.systemTemp.createTempSync();
      final settingsSvc = SettingsService(directory: tmp);
      await settingsSvc.load();
      await settingsSvc
          .update(const AppSettings(selectedCalendarIds: ['secondary']));

      final mappedService = _MappedCalendarService({
        'primary': [_calendarEvent('same-id', 'primary')],
        'secondary': [_calendarEvent('same-id', 'secondary')],
      });
      final ctrl =
          CalendarController(mappedService, settingsService: settingsSvc);
      addTearDown(ctrl.dispose);

      final nextEmission = ctrl.snapshots
          .where((s) => !s.pending)
          .map((s) => s.hasKnowledge ? s.events : null)
          .first;
      await ctrl.refresh();
      final result = await nextEmission;

      expect(mappedService.requestedCalendarIds, ['primary', 'secondary']);
      expect(
          result!.map((e) => '${e.calendarId}:${e.id}'), ['primary:same-id']);
    });
  });
}
