import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:happening/app.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/time/clock_service.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:happening/features/auth/auth_service.dart';
import 'package:happening/features/calendar/calendar_controller.dart';
import 'package:happening/features/calendar/calendar_event.dart';
import 'package:happening/features/calendar/calendar_service.dart';
import 'package:happening/features/calendar/schedule_snapshot.dart';
import 'package:happening/features/timeline/timeline_strip.dart';
import 'package:mockito/mockito.dart';

import '../../support/schedule_fixtures.dart';

class _FakeWindowManager extends Mock implements WindowAdapter {}

class _StubProbe implements DisplayProbe {
  _StubProbe(this._displays);
  final List<DisplayInfo> _displays;
  @override
  Future<List<DisplayInfo>> getAll() async => List.of(_displays);
}

class _StubEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) {
    return () {};
  }
}

class _FakeWindowService extends WindowService {
  _FakeWindowService({required super.displayService})
      : super(
          windowManager: _FakeWindowManager(),
        );

  @override
  Future<void> applyState(StripState state) async {
    return;
  }

  @override
  Future<void> setWindowMode(WindowMode mode) async {
    return;
  }

  @override
  Future<void> focus() async {
    return;
  }

  @override
  Future<void> sendToBack() async {
    return;
  }

  @override
  Future<void> restoreToFront() async {
    return;
  }
}

class _FakeSettingsService extends SettingsService {
  _FakeSettingsService([double initial = kDefaultFontSizePx])
      : super(directory: Directory.systemTemp) {
    _cur = AppSettings(fontSizePx: initial);
  }

  late AppSettings _cur;
  final _controller = StreamController<AppSettings>.broadcast();

  @override
  AppSettings get current => _cur;

  @override
  Future<void> update(AppSettings s) async {
    _cur = s;
    _controller.add(s);
    notifyListeners();
  }

  @override
  Future<void> load() async {
    return;
  }

  @override
  Stream<AppSettings> get settings => _controller.stream;

  @override
  void dispose() {
    unawaited(_controller.close());
    super.dispose();
  }
}

class _FakeClock extends ClockService {
  _FakeClock(this.fixedTime);
  final DateTime fixedTime;
  @override
  DateTime get now => fixedTime;
  @override
  Stream<DateTime> get tick1s => Stream.value(fixedTime).asBroadcastStream();
  @override
  Stream<DateTime> get tick10s => Stream.value(fixedTime).asBroadcastStream();
}

class _MockService implements CalendarService {
  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
          {ScheduleCoverage? coverage}) async =>
      [];
  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];
  @override
  Future<List<CalendarEvent>> fetchTodayEvents() async => [];
}

class _SelectionService extends _MockService {
  _SelectionService(this.event);
  final CalendarEvent event;
  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage}) async {
    if (calendarId == 'primary') throw StateError('primary unavailable');
    return [event];
  }
}

class _FakeCalendarController extends CalendarController {
  _FakeCalendarController(super.service, {super.settingsService}) {
    _last = scheduleFixture([], accountEpoch: accountEpoch);
  }

  final _streamController = StreamController<ScheduleSnapshot>.broadcast();
  bool disposed = false;
  int starts = 0;
  ScheduleSnapshot? _last;

  @override
  Stream<ScheduleSnapshot> get snapshots => _streamController.stream;

  @override
  ScheduleSnapshot get snapshot => _last ?? super.snapshot;

  @override
  Future<void> start() async {
    starts++;
    return;
  }

  void emit(List<CalendarEvent> evs) {
    _last = scheduleFixture(evs,
        accountEpoch: accountEpoch, revision: snapshot.revision + 1);
    _streamController.add(_last!);
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    _last = null;
    unawaited(_streamController.close());
    super.dispose();
  }
}

class _FakeAuthService implements AuthService {
  _FakeAuthService({required this.shouldRestore});
  final bool shouldRestore;
  bool signedIn = false;
  Completer<bool>? restoreDelay;
  Completer<bool>? signInDelay;
  Completer<void>? signOutDelay;

  @override
  bool get isSignedIn => signedIn || shouldRestore;

  @override
  AutoRefreshingAuthClient? get client => null;

  @override
  Future<bool> tryRestore() async {
    if (restoreDelay != null) return restoreDelay!.future;
    return shouldRestore;
  }

  @override
  Future<bool> signIn() async {
    if (signInDelay != null) return signInDelay!.future;
    signedIn = true;
    return true;
  }

  @override
  void cancelSignIn() {
    return;
  }

  @override
  Future<void> signOut() async {
    signedIn = false;
    await signOutDelay?.future;
  }
}

void _wideScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('HappeningApp Headless Integration Tests', () {
    late _FakeSettingsService fakeSettings;
    late _FakeClock fakeClock;
    late _MockService mockCalendarService;
    late _FakeCalendarController fakeCalendar;

    setUp(() {
      fakeSettings = _FakeSettingsService();
      fakeClock = _FakeClock(DateTime(2026, 6, 3, 10, 0));
      mockCalendarService = _MockService();
      fakeCalendar = _FakeCalendarController(mockCalendarService,
          settingsService: fakeSettings);
    });

    tearDown(() {
      fakeSettings.dispose();
      fakeCalendar.dispose();
    });

    DisplayInfo display(String id,
            {bool primary = false, double originX = 0}) =>
        DisplayInfo(
          id: DisplayId(id),
          osName: 'M-$id',
          size: const Size(1920, 1080),
          workAreaOrigin: Offset(originX, 0),
          workAreaSize: const Size(1920, 1080),
          scaleFactor: 1.0,
          isPrimary: primary,
        );

    Future<DisplayService> mkSvc(List<DisplayInfo> displays) async {
      final svc = DisplayService(
        probe: _StubProbe(displays),
        events: _StubEvents(),
        sleep: (_) async {},
      );
      await svc.initialize();
      return svc;
    }

    testWidgets(
        'sign-out clears account publication before auth cleanup awaits',
        (tester) async {
      _wideScreen(tester);
      final displaySvc = await mkSvc([display('a', primary: true)]);
      final auth = _FakeAuthService(shouldRestore: true)
        ..signOutDelay = Completer<void>();
      await tester.pumpWidget(HappeningApp(
        settingsService: fakeSettings,
        windowService: _FakeWindowService(displayService: displaySvc),
        displayService: displaySvc,
        authServiceOverride: auth,
        calendarControllerOverride: fakeCalendar,
        clockServiceOverride: fakeClock,
        enableAnimations: false,
      ));
      await tester.pumpAndSettle();
      fakeCalendar.emit([
        CalendarEvent(
            id: 'account-A',
            title: 'Account A',
            startTime: fakeClock.now,
            endTime: fakeClock.now.add(const Duration(hours: 1)),
            color: Colors.blue,
            calendarEventUrl: null,
            videoCallUrl: null),
      ]);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TimelineStrip>(find.byType(TimelineStrip))
              .events
              .single
              .id,
          'account-A');
      final oldStrip = tester.widget<TimelineStrip>(find.byType(TimelineStrip));
      oldStrip.onSignOut();
      expect(fakeCalendar.disposed, isTrue);
      expect(fakeCalendar.snapshot.hasKnowledge, isFalse);
      expect(auth.signOutDelay!.isCompleted, isFalse);
      await tester.pump();
      expect(tester.widget<TimelineStrip>(find.byType(TimelineStrip)).events,
          isEmpty);
      auth.signOutDelay!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'removing last known source clears events without resetting hidden strip',
        (tester) async {
      _wideScreen(tester);
      final displaySvc = await mkSvc([display('a', primary: true)]);
      await fakeSettings.update(
          fakeSettings.current.copyWith(selectedCalendarIds: ['secondary']));
      final calendar = CalendarController(
          _SelectionService(CalendarEvent(
            id: 'removed-account-source',
            title: 'Secondary appointment',
            startTime: fakeClock.now,
            endTime: fakeClock.now.add(const Duration(hours: 1)),
            color: Colors.blue,
            calendarEventUrl: null,
            videoCallUrl: null,
          )),
          settingsService: fakeSettings);
      addTearDown(calendar.dispose);
      await tester.pumpWidget(HappeningApp(
        settingsService: fakeSettings,
        windowService: _FakeWindowService(displayService: displaySvc),
        displayService: displaySvc,
        authServiceOverride: _FakeAuthService(shouldRestore: true),
        calendarControllerOverride: calendar,
        clockServiceOverride: fakeClock,
        enableAnimations: false,
      ));
      await tester.pumpAndSettle();
      final stripState = tester.state(find.byType(TimelineStrip));
      expect(
          tester
              .widget<TimelineStrip>(find.byType(TimelineStrip))
              .events
              .single
              .id,
          'removed-account-source');
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      await fakeSettings
          .update(fakeSettings.current.copyWith(selectedCalendarIds: []));
      expect(calendar.snapshot.hasKnowledge, isFalse);
      await tester.pumpAndSettle();
      final strip = tester.widget<TimelineStrip>(find.byType(TimelineStrip));
      expect(strip.events, isEmpty);
      expect(strip.isLoading, isFalse);
      expect(calendar.snapshot.successfullyEmpty, isFalse);
      expect(tester.state(find.byType(TimelineStrip)), same(stripState));
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'app retains last-good events across partial failure and refreshes calendars',
        (tester) async {
      _wideScreen(tester);
      final displaySvc = await mkSvc([display('a', primary: true)]);
      await fakeSettings.update(
          fakeSettings.current.copyWith(selectedCalendarIds: ['secondary']));
      final service = _SelectionService(CalendarEvent(
        id: 'kept',
        title: 'Kept appointment',
        startTime: fakeClock.now,
        endTime: fakeClock.now.add(const Duration(hours: 1)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      ));
      final calendar =
          CalendarController(service, settingsService: fakeSettings);
      addTearDown(calendar.dispose);
      await tester.pumpWidget(HappeningApp(
        settingsService: fakeSettings,
        windowService: _FakeWindowService(displayService: displaySvc),
        displayService: displaySvc,
        authServiceOverride: _FakeAuthService(shouldRestore: true),
        calendarControllerOverride: calendar,
        clockServiceOverride: fakeClock,
        enableAnimations: false,
      ));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TimelineStrip>(find.byType(TimelineStrip))
              .events
              .single
              .id,
          'kept');
      expect(find.textContaining('primary unavailable'), findsNothing);

      final revision = calendar.snapshot.revision;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(calendar.snapshot.revision, greaterThan(revision));
      expect(calendar.snapshot.events.single.id, 'kept');
      expect(find.textContaining('primary unavailable'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('late sign-in result cannot revive a retired account epoch',
        (tester) async {
      _wideScreen(tester);
      final displaySvc = await mkSvc([display('a', primary: true)]);
      final auth = _FakeAuthService(shouldRestore: false)
        ..signInDelay = Completer<bool>();
      await tester.pumpWidget(HappeningApp(
        settingsService: fakeSettings,
        windowService: _FakeWindowService(displayService: displaySvc),
        displayService: displaySvc,
        authServiceOverride: auth,
        calendarControllerOverride: fakeCalendar,
        clockServiceOverride: fakeClock,
        enableAnimations: false,
      ));
      await tester.pumpAndSettle();
      tester.widget<TimelineStrip>(find.byType(TimelineStrip)).onSignIn!();
      await tester.pump();
      tester.widget<TimelineStrip>(find.byType(TimelineStrip)).onSignOut();
      await tester.pump();
      auth.signInDelay!.complete(true);
      await tester.pumpAndSettle();
      final strip = tester.widget<TimelineStrip>(find.byType(TimelineStrip));
      expect(fakeCalendar.starts, 0);
      expect(strip.onSignIn, isNotNull);
      expect(strip.events, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('late restored auth after app disposal cannot start calendar',
        (tester) async {
      _wideScreen(tester);
      final displaySvc = await mkSvc([display('a', primary: true)]);
      final auth = _FakeAuthService(shouldRestore: true)
        ..restoreDelay = Completer<bool>();
      await tester.pumpWidget(HappeningApp(
        settingsService: fakeSettings,
        windowService: _FakeWindowService(displayService: displaySvc),
        displayService: displaySvc,
        authServiceOverride: auth,
        calendarControllerOverride: fakeCalendar,
        clockServiceOverride: fakeClock,
        enableAnimations: false,
      ));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      auth.restoreDelay!.complete(true);
      await tester.pump();
      expect(fakeCalendar.starts, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('authenticated view shows Display section in SettingsPanel',
        (tester) async {
      _wideScreen(tester);
      final displaySvc = await mkSvc(
          [display('a', primary: true), display('b', originX: 1920)]);
      final fakeWindowService = _FakeWindowService(displayService: displaySvc);
      final fakeAuthService = _FakeAuthService(shouldRestore: true);

      await tester.pumpWidget(HappeningApp(
        settingsService: fakeSettings,
        windowService: fakeWindowService,
        displayService: displaySvc,
        authServiceOverride: fakeAuthService,
        calendarControllerOverride: fakeCalendar,
        clockServiceOverride: fakeClock,
        enableAnimations: false,
      ));

      // Wait for auth tryRestore and state initialization
      await tester.pump();
      await tester.pumpAndSettle();

      // Open settings panel
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();

      // Verify the Display section header and individual displays are rendered
      expect(find.text('Display'), findsOneWidget);
      expect(find.textContaining('M-a'), findsOneWidget);
      expect(find.textContaining('M-b'), findsOneWidget);
    });

    testWidgets('unauthenticated view forwards displayService to TimelineStrip',
        (tester) async {
      _wideScreen(tester);
      final displaySvc = await mkSvc(
          [display('a', primary: true), display('b', originX: 1920)]);
      final fakeWindowService = _FakeWindowService(displayService: displaySvc);
      final fakeAuthService = _FakeAuthService(shouldRestore: false);

      await tester.pumpWidget(HappeningApp(
        settingsService: fakeSettings,
        windowService: fakeWindowService,
        displayService: displaySvc,
        authServiceOverride: fakeAuthService,
        calendarControllerOverride: fakeCalendar,
        clockServiceOverride: fakeClock,
        enableAnimations: false,
      ));

      // Wait for auth tryRestore and state initialization
      await tester.pump();
      await tester.pumpAndSettle();

      // Find TimelineStrip and verify displayService is forwarded correctly
      final stripFinder = find.byType(TimelineStrip);
      expect(stripFinder, findsOneWidget);
      final TimelineStrip strip = tester.widget(stripFinder);
      expect(strip.displayService, same(displaySvc));
    });
  });
}
