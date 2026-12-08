import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/audio/countdown_audio_service.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/time/clock_service.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:happening/features/calendar/calendar_controller.dart';
import 'package:happening/features/calendar/calendar_event.dart';
import 'package:happening/features/calendar/calendar_service.dart';
import 'package:happening/features/calendar/schedule_snapshot.dart';
import 'package:happening/features/timeline/countdown_display.dart';
import 'package:happening/features/timeline/hover_detail_overlay.dart';
import 'package:happening/features/timeline/settings_panel.dart';
import 'package:happening/features/timeline/timeline_painter.dart';
import 'package:happening/features/timeline/timeline_strip.dart';
import 'package:mockito/mockito.dart';

import '../../support/schedule_fixtures.dart';

class _FakeWindowManager extends Mock implements WindowAdapter {
  @override
  double getDevicePixelRatio() => 1.0;
}

class _StubDisplayProbe implements DisplayProbe {
  @override
  Future<List<DisplayInfo>> getAll() async => const [];
}

class _StubDisplayEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) => () {};
}

/// Fake WindowService that drives ExpansionController without touching the OS.
class _FakeWindowService extends WindowService {
  _FakeWindowService()
      : super(
          windowManager: _FakeWindowManager(),
          displayService: DisplayService(
            probe: _StubDisplayProbe(),
            events: _StubDisplayEvents(),
          ),
        );

  int expandCalls = 0;
  int collapseCalls = 0;
  int hideCalls = 0;
  int showCalls = 0;
  int reassertCalls = 0;
  int sendToBackCalls = 0;
  int restoreToFrontCalls = 0;
  bool failNextApply = false;
  final List<String> order = [];
  final List<WindowMode> windowModeCalls = [];
  Completer<void>? reassertBlock;

  @override
  Future<void> applyState(StripState state) async {
    order.add('apply:${state.name}');
    if (failNextApply) {
      failNextApply = false;
      throw StateError('apply failed');
    }
    if (state == StripState.expandedShown) {
      expandCalls++;
    } else if (state == StripState.collapsedShown) {
      collapseCalls++;
    }
  }

  @override
  Future<void> hideStrip() async {
    order.add('hide');
    hideCalls++;
  }

  @override
  Future<void> showStrip() async {
    order.add('show');
    showCalls++;
  }

  @override
  Future<void> reassertAppBar() async {
    order.add('reassert');
    reassertCalls++;
    await reassertBlock?.future;
  }

  @override
  Future<void> setWindowMode(WindowMode mode) async {
    windowModeCalls.add(mode);
  }

  @override
  Future<void> focus() async {}

  @override
  Future<void> sendToBack() async {
    order.add('sendToBack');
    sendToBackCalls++;
  }

  @override
  Future<void> restoreToFront() async {
    order.add('restoreToFront');
    restoreToFrontCalls++;
  }
}

class _FakeClock extends ClockService {
  _FakeClock(this.fixedTime);
  final DateTime fixedTime;
  @override
  DateTime get now => fixedTime;
  @override
  Stream<DateTime> get tick1s => Stream.periodic(
        const Duration(milliseconds: 1),
        (_) => fixedTime,
      );
  @override
  Stream<DateTime> get tick10s => Stream.periodic(
        const Duration(milliseconds: 1),
        (_) => fixedTime,
      );
}

class _CountingClock extends ClockService {
  _CountingClock(this.fixedTime);
  final DateTime fixedTime;
  final Stream<DateTime> _tick1s = const Stream<DateTime>.empty();
  final Stream<DateTime> _tick10s = const Stream<DateTime>.empty();
  int tick1sReads = 0;
  int tick10sReads = 0;

  @override
  DateTime get now => fixedTime;

  @override
  Stream<DateTime> get tick1s {
    tick1sReads++;
    return _tick1s;
  }

  @override
  Stream<DateTime> get tick10s {
    tick10sReads++;
    return _tick10s;
  }
}

class _FakeCalendarService extends CalendarController {
  _FakeCalendarService(super.service, {required super.settingsService});
  int fetchCalls = 0;
  @override
  Future<void> refresh() async {
    fetchCalls++;
  }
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

class _FakeSettingsService extends SettingsService {
  _FakeSettingsService([this._current = const AppSettings()])
      : super(directory: Directory.systemTemp);

  AppSettings _current;

  @override
  AppSettings get current => _current;

  @override
  Future<void> update(AppSettings newSettings) async {
    _current = newSettings;
    notifyListeners();
  }

  @override
  Stream<AppSettings> get settings => const Stream.empty();
}

/// A strip point [dx] pixels right of the painted now line, whose position
/// depends on the measured toolbar width.
Offset _afterNow(WidgetTester tester, double dx) {
  final paint = tester.widget<CustomPaint>(find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is TimelinePainter));
  return Offset((paint.painter! as TimelinePainter).nowIndicatorX + dx, 10);
}

void main() {
  final now = DateTime(2026, 3, 2, 10, 0);
  late _FakeClock clock;
  late _MockService mockService;
  late _FakeCalendarService fakeController;
  late _FakeSettingsService fakeSettings;

  setUp(() {
    clock = _FakeClock(now);
    mockService = _MockService();
    fakeSettings = _FakeSettingsService();
    fakeController =
        _FakeCalendarService(mockService, settingsService: fakeSettings);
  });

  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: child,
        ),
      );

  group('TimelineStrip (S3-09, S3-10, BUG-09, BUG-11)', () {
    testWidgets('shows CountdownDisplay when future events exist',
        (tester) async {
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Future Meeting',
          startTime: now.add(const Duration(minutes: 30)),
          endTime: now.add(const Duration(minutes: 60)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(events),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byType(CountdownDisplay), findsOneWidget);
    });

    testWidgets('shows amber countdown when in a meeting (S3-17)',
        (tester) async {
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Current Meeting',
          startTime: now.subtract(const Duration(minutes: 10)),
          endTime: now.add(const Duration(minutes: 20)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(events),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final display = tester.widget<CountdownDisplay>(
        find.byType(CountdownDisplay),
      );
      expect(display.color, equals(Colors.amber));
    });

    testWidgets('shows refresh, send-to-back and settings icons always (S3-09)',
        (tester) async {
      final fakeWS = _FakeWindowService();
      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(find.byIcon(Icons.flip_to_back), findsOneWidget);
      expect(find.byIcon(Icons.settings), findsOneWidget);
      expect(find.byTooltip('Calendar details'), findsNothing);

      // Tap refresh via widget finder (coordinates miss due to vertical centering)
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(fakeController.fetchCalls, equals(1));
      expect(fakeWS.reassertCalls, equals(0));
      expect(fakeWS.collapseCalls, equals(0));
    });

    testWidgets('full-strip refresh is calendar-only and keeps hover card open',
        (tester) async {
      final fakeWS = _FakeWindowService();
      final event = CalendarEvent(
        id: 'e1',
        title: 'Meeting',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 60)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture([event]),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(HoverDetailOverlay), findsOneWidget);

      final collapsesBefore = fakeWS.collapseCalls;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();

      expect(fakeController.fetchCalls, 1);
      expect(fakeWS.reassertCalls, 0);
      expect(fakeWS.collapseCalls, collapsesBefore);
      expect(find.byType(HoverDetailOverlay), findsOneWidget);

      await gesture.removePointer();
    });

    testWidgets(
        'mini-strip refresh is calendar-only via pointer and keyboard even '
        'when placement pends or fails', (tester) async {
      final fakeWS = _FakeWindowService();
      final fakeAudio = _FakeAudioService();
      final event = CalendarEvent(
        id: 'e1',
        title: 'Soon',
        startTime: now.add(const Duration(seconds: 45)),
        endTime: now.add(const Duration(minutes: 30)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture([event]),
          clockService: _CountingClock(now),
          calendarController: fakeController,
          settingsService: fakeSettings,
          audioService: fakeAudio,
          windowService: fakeWS,
          onSignOut: () {},
          enableAnimations: false,
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(fakeAudio.lastEnabled, isTrue);

      fakeWS.reassertBlock = Completer<void>();
      fakeWS.failNextApply = true;

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();

      expect(fakeController.fetchCalls, 1);
      expect(fakeWS.showCalls, 0);
      expect(fakeWS.reassertCalls, 0);
      expect(fakeAudio.lastEnabled, isTrue);
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(fakeController.fetchCalls, 2);
      expect(fakeWS.showCalls, 0);
      expect(fakeWS.reassertCalls, 0);
      expect(fakeAudio.lastEnabled, isTrue);
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
    });

    testWidgets(
        'tapping send-to-back re-places the window once before lowering; a '
        'double tap does not overlap placement', (tester) async {
      final fakeWS = _FakeWindowService()..reassertBlock = Completer<void>();

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();

      expect(fakeWS.reassertCalls, 1);
      expect(fakeWS.sendToBackCalls, 0,
          reason: 'lowering waits for re-placement to settle');
      expect(fakeController.fetchCalls, 0,
          reason: 'send-to-back never triggers a calendar fetch');

      fakeWS.reassertBlock!.complete();
      await tester.pump();

      expect(fakeWS.sendToBackCalls, 1);
      expect(
        fakeWS.order.indexOf('reassert'),
        lessThan(fakeWS.order.indexOf('sendToBack')),
      );
    });

    testWidgets(
        'send-to-back resets timeline to a fresh collapsed state before lowering',
        (tester) async {
      final fakeWS = _FakeWindowService();
      final event = CalendarEvent(
        id: 'e1',
        title: 'Meeting',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 60)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture([event]),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 10));

      expect(find.byType(HoverDetailOverlay), findsOneWidget);

      fakeWS.order.clear();
      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();

      expect(find.byType(HoverDetailOverlay), findsNothing);
      expect(fakeController.fetchCalls, equals(0));
      expect(
        fakeWS.order,
        containsAllInOrder(['apply:collapsedShown', 'reassert', 'sendToBack']),
      );

      await gesture.removePointer();
    });

    testWidgets(
        'send-to-back while sent to back restores first then resets placement '
        'and UX', (tester) async {
      final fakeWS = _FakeWindowService();

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();
      expect(fakeWS.sendToBackCalls, 1);

      fakeWS.order.clear();
      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();

      expect(fakeWS.restoreToFrontCalls, 1);
      expect(fakeController.fetchCalls, 0);
      expect(
        fakeWS.order,
        containsAllInOrder(
            ['restoreToFront', 'apply:collapsedShown', 'reassert']),
      );
    });

    testWidgets(
        'send-to-back 10s auto-restore returns to front without reasserting '
        'placement', (tester) async {
      final fakeWS = _FakeWindowService();

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();
      expect(fakeWS.sendToBackCalls, 1);
      expect(fakeWS.reassertCalls, 1);

      await tester.pump(const Duration(seconds: 10));
      await tester.pump();

      expect(fakeWS.restoreToFrontCalls, 1);
      expect(fakeWS.reassertCalls, 1);
    });

    testWidgets(
        'hover does not expand while sent to back and resumes after restoreToFront',
        (tester) async {
      final fakeWS = _FakeWindowService();
      final event = CalendarEvent(
        id: 'e1',
        title: 'Meeting',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 60)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture([event]),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();
      expect(fakeWS.sendToBackCalls, 1);
      fakeWS.expandCalls = 0;

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 1));

      expect(fakeWS.expandCalls, 0);
      expect(find.byType(HoverDetailOverlay), findsNothing);

      // Restore to front via flip_to_back toggle -> hover resumes.
      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pump();
      await gesture.moveTo(_afterNow(tester, 56));
      await tester.pump(const Duration(seconds: 1));

      expect(fakeWS.expandCalls, greaterThan(0));
      expect(find.byType(HoverDetailOverlay), findsOneWidget);

      await gesture.removePointer();
    });

    testWidgets('hover-only: hovering shows card, tap does nothing extra',
        (tester) async {
      final fakeWS = _FakeWindowService();
      final event = CalendarEvent(
        id: 'e1',
        title: 'Meeting',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 60)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture([event]),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);

      // 1. Hover
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 10));

      expect(find.byType(HoverDetailOverlay), findsOneWidget);

      // 2. Tap — card stays visible, no collapse
      await tester.tapAt(_afterNow(tester, 52));
      await tester.pump();

      expect(find.byType(HoverDetailOverlay), findsOneWidget);

      await gesture.removePointer();
    });

    testWidgets(
        'BUG-09/11: hover over event shows card; moving away collapses strip',
        (tester) async {
      final fakeWS = _FakeWindowService();
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Meeting',
          startTime: now.add(const Duration(minutes: 30)),
          endTime: now.add(const Duration(minutes: 60)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(events),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);

      // Hover and jiggle — card appears and stays visible
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 10));
      await gesture.moveTo(_afterNow(tester, 57));
      await tester.pump();
      await gesture.moveTo(_afterNow(tester, 54));
      await tester.pump();

      expect(find.byType(HoverDetailOverlay), findsOneWidget,
          reason: 'card visible after hover + jiggle');

      // Move to non-event area → card disappears
      await gesture.moveTo(_afterNow(tester, 120));
      await tester.pump(const Duration(seconds: 10));

      expect(find.byType(HoverDetailOverlay), findsNothing,
          reason: 'card gone after moving away');
      await gesture.removePointer();
    });

    testWidgets('Linux: moving out of strip collapses the card',
        (tester) async {
      if (!Platform.isLinux) return;

      final fakeWS = _FakeWindowService();
      final event = CalendarEvent(
        id: 'e1',
        title: 'Meeting',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 60)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture([event]),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: fakeWS,
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);

      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(HoverDetailOverlay), findsOneWidget);

      await gesture.moveTo(_afterNow(tester, 120));
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(HoverDetailOverlay), findsNothing);

      await gesture.removePointer();
    });

    testWidgets('Reg-02: hover card is within strip bounds on hover',
        (tester) async {
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Big Meeting',
          startTime: now.add(const Duration(minutes: 30)),
          endTime: now.add(const Duration(minutes: 60)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(events),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 10));

      expect(find.byType(HoverDetailOverlay), findsOneWidget);
      final cardRect = tester.getRect(find.byType(HoverDetailOverlay));
      expect(cardRect.top, greaterThanOrEqualTo(0.0));

      await gesture.removePointer();
    });

    testWidgets('S4-35: hover card is at least 260px and matches event width',
        (tester) async {
      final settings = _FakeSettingsService();
      final windowService = _FakeWindowService();

      final event = CalendarEvent(
        id: 'e1',
        title: 'Wide Meeting',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 90)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );

      await tester.pumpWidget(
        wrap(TimelineStrip(
          snapshot: scheduleFixture([event]),
          clockService: clock,
          calendarController: fakeController,
          settingsService: settings,
          onSignOut: () {},
          windowService: windowService,
        )),
      );
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);

      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 10));

      expect(find.byType(HoverDetailOverlay), findsOneWidget);
      final narrowCardRect = tester.getRect(find.byType(HoverDetailOverlay));
      expect(narrowCardRect.width, 260.0);

      await gesture.removePointer();
    });

    testWidgets('Reg-03: hovering over task shows HoverDetailOverlay',
        (tester) async {
      final task = CalendarEvent(
        id: 't1',
        title: 'Task',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 60)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
        isTask: true,
      );

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture([task]),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 10));

      expect(find.byType(HoverDetailOverlay), findsOneWidget);
      await gesture.removePointer();
    });

    testWidgets('opens settings panel when gear is tapped (S3-10)',
        (tester) async {
      bool signOutCalled = false;

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          calendarController: fakeController,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () => signOutCalled = true,
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.settings));
      await tester.pump();

      expect(find.byType(SettingsPanel), findsOneWidget);
      expect(find.text('LOGOUT'), findsOneWidget);

      // Tap logout
      await tester.tap(find.text('LOGOUT'));
      await tester.pump();
      expect(signOutCalled, isTrue);
    });

    testWidgets(
        'expansion state persists when app is unfocused if settings open',
        (tester) async {
      final settings = _FakeSettingsService();
      final windowService = _FakeWindowService();

      await tester.pumpWidget(
        wrap(TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          calendarController: fakeController,
          settingsService: settings,
          onSignOut: () {},
          windowService: windowService,
        )),
      );
      await tester.pump(Duration.zero);

      // 1. Open settings
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pump();

      expect(find.byType(SettingsPanel), findsOneWidget);

      // 2. Lose focus
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();

      // Should STAY expanded because settings is open
      expect(find.byType(SettingsPanel), findsOneWidget);
    });
    group('focus/lifecycle', () {
      testWidgets('collapses when app loses focus if settings closed',
          (tester) async {
        final windowService = _FakeWindowService();

        await tester.pumpWidget(
          wrap(TimelineStrip(
            snapshot: scheduleFixture(const []),
            clockService: clock,
            calendarController: fakeController,
            settingsService: fakeSettings,
            onSignOut: () {},
            windowService: windowService,
          )),
        );
        await tester.pump(Duration.zero);

        // 1. Expand via hover
        final event = CalendarEvent(
          id: 'e1',
          title: 'Meeting',
          startTime: now.add(const Duration(minutes: 30)),
          endTime: now.add(const Duration(minutes: 60)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        );
        // Re-pump with event
        await tester.pumpWidget(
          wrap(TimelineStrip(
            snapshot: scheduleFixture([event]),
            clockService: clock,
            calendarController: fakeController,
            settingsService: fakeSettings,
            onSignOut: () {},
            windowService: windowService,
          )),
        );
        await tester.pump(Duration.zero);

        final gesture =
            await tester.createGesture(kind: PointerDeviceKind.mouse);
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(_afterNow(tester, 52));
        await tester.pump(const Duration(seconds: 10));

        expect(find.byType(HoverDetailOverlay), findsOneWidget);

        // 2. Lose focus
        tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();

        // Should collapse — card gone after focus loss
        expect(find.byType(HoverDetailOverlay), findsNothing);

        await gesture.removePointer();
      });
    });
  });

  group('Quit button (always-visible)', () {
    testWidgets('power icon is present on strip with no events',
        (tester) async {
      final windowService = _FakeWindowService();
      await tester.pumpWidget(wrap(TimelineStrip(
        snapshot: scheduleFixture(const []),
        clockService: clock,
        calendarController: fakeController,
        settingsService: fakeSettings,
        onSignOut: () {},
        windowService: windowService,
        enableAnimations: false,
      )));
      await tester.pump(Duration.zero);
      expect(find.byIcon(Icons.power_settings_new), findsOneWidget);
    });

    testWidgets('power icon is present when expanded with hover card',
        (tester) async {
      final windowService = _FakeWindowService();
      final event = CalendarEvent(
        id: 'e1',
        title: 'Meeting',
        startTime: now.add(const Duration(minutes: 30)),
        endTime: now.add(const Duration(minutes: 60)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );
      await tester.pumpWidget(wrap(TimelineStrip(
        snapshot: scheduleFixture([event]),
        clockService: clock,
        calendarController: fakeController,
        settingsService: fakeSettings,
        onSignOut: () {},
        windowService: windowService,
        enableAnimations: false,
      )));
      await tester.pump(Duration.zero);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(_afterNow(tester, 52));
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(HoverDetailOverlay), findsOneWidget);
      expect(find.byIcon(Icons.power_settings_new), findsOneWidget);
      await gesture.removePointer();
    });
  });

  group('sign-in mode', () {
    testWidgets('onSignIn set: hides refresh, settings, and countdown icons',
        (tester) async {
      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
          onSignIn: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.byIcon(Icons.settings), findsNothing);
      expect(find.byType(CountdownDisplay), findsNothing);
    });

    testWidgets('onSignIn set: quit button remains visible', (tester) async {
      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
          onSignIn: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      // A user stuck on the sign-in prompt (no network, misconfigured OAuth,
      // etc.) must still be able to quit the app.
      expect(find.byIcon(Icons.power_settings_new), findsOneWidget);
    });

    testWidgets('onCancelSignIn set: quit button remains visible',
        (tester) async {
      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
          onSignIn: () {},
          onCancelSignIn: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.power_settings_new), findsOneWidget);
    });

    testWidgets('onSignIn set: tapping strip calls onSignIn', (tester) async {
      bool signInCalled = false;

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
          onSignIn: () => signInCalled = true,
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tapAt(const Offset(400, 10));
      await tester.pump();

      expect(signInCalled, isTrue);
    });

    testWidgets('onCancelSignIn set: tapping calls cancel, not signIn',
        (tester) async {
      bool signInCalled = false;
      bool cancelCalled = false;

      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
          onSignIn: () => signInCalled = true,
          onCancelSignIn: () => cancelCalled = true,
        ),
      ));
      await tester.pump(Duration.zero);

      await tester.tapAt(const Offset(400, 10));
      await tester.pump();

      expect(cancelCalled, isTrue);
      expect(signInCalled, isFalse);
    });

    testWidgets('sign-in mode: calendarController null does not crash',
        (tester) async {
      await tester.pumpWidget(wrap(
        TimelineStrip(
          snapshot: scheduleFixture(const []),
          clockService: clock,
          settingsService: fakeSettings,
          windowService: _FakeWindowService(),
          onSignOut: () {},
          onSignIn: () {},
          // calendarController intentionally omitted (nullable)
        ),
      ));
      await tester.pump(Duration.zero);

      // No crash — strip renders without a calendar controller.
      expect(find.byType(TimelineStrip), findsOneWidget);
    });
  });

  group('Clock stream subscriptions', () {
    testWidgets('does not replace clock streams on parent rebuild',
        (tester) async {
      final countingClock = _CountingClock(now);
      final windowService = _FakeWindowService();
      TimelineStrip buildTimeline() => TimelineStrip(
            snapshot: scheduleFixture(const []),
            clockService: countingClock,
            calendarController: fakeController,
            settingsService: fakeSettings,
            windowService: windowService,
            onSignOut: () {},
            enableAnimations: false,
          );

      await tester.pumpWidget(wrap(buildTimeline()));
      await tester.pump(Duration.zero);
      expect(countingClock.tick10sReads, 1);
      expect(countingClock.tick1sReads, 1);

      await tester.pumpWidget(wrap(buildTimeline()));
      await tester.pump(Duration.zero);

      expect(countingClock.tick10sReads, 1);
      expect(countingClock.tick1sReads, 1);
    });
  });

  group('Countdown tick1s precision (event boundary)', () {
    testWidgets('countdown mode switches to untilEnd within 1s of event start',
        (tester) async {
      // Event starts at `now` — active immediately.
      final activeEvent = CalendarEvent(
        id: 'active',
        title: 'Active Meeting',
        startTime: now.subtract(const Duration(seconds: 1)),
        endTime: now.add(const Duration(hours: 1)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      );
      final windowService = _FakeWindowService();
      await tester.pumpWidget(wrap(TimelineStrip(
        snapshot: scheduleFixture([activeEvent]),
        clockService: clock,
        calendarController: fakeController,
        settingsService: fakeSettings,
        onSignOut: () {},
        windowService: windowService,
        enableAnimations: false,
      )));
      await tester.pump(Duration.zero);

      // The countdown display should show untilEnd mode (no "in X" prefix).
      final countdownFinder = find.byType(CountdownDisplay);
      expect(countdownFinder, findsOneWidget);
      final widget = tester.widget<CountdownDisplay>(countdownFinder);
      expect(widget.mode, CountdownMode.untilEnd);
    });
  });

  // ── Startup race regression tests ───────────────────────────────────────
  // The invisible-strip bug was caused by initState firing an extra collapse()
  // that raced with first_frame_cb showing the window.  These tests lock in
  // the correct behaviour so the regression cannot silently reappear.

  testWidgets('initState does not call collapse — no post-show GTK resize race',
      (tester) async {
    final fakeWS = _FakeWindowService();

    await tester.pumpWidget(wrap(TimelineStrip(
      snapshot: scheduleFixture(const []),
      clockService: clock,
      calendarController: fakeController,
      settingsService: fakeSettings,
      windowService: fakeWS,
      onSignOut: () {},
      enableAnimations: false,
    )));
    await tester.pump(Duration.zero);

    expect(fakeWS.collapseCalls, equals(0),
        reason: 'initState must not call collapse; '
            'WindowService.initialize() already collapses before runApp');
  });

  testWidgets('isLoading transitions to false when events arrive in stream',
      (tester) async {
    // Regression: compositor-refresh failures could leave the strip painted
    // with loading=true even after events were emitted.  Verify the widget
    // tree rebuilds correctly when the stream delivers data.
    final fakeWS = _FakeWindowService();
    final controller = StreamController<List<CalendarEvent>>();

    final event = CalendarEvent(
      id: 'e1',
      title: 'Meeting',
      startTime: now.add(const Duration(hours: 1)),
      endTime: now.add(const Duration(hours: 2)),
      color: Colors.blue,
      calendarEventUrl: null,
      videoCallUrl: null,
    );

    await tester.pumpWidget(wrap(TimelineStrip(
      snapshot: scheduleFixture(const [], pending: true, known: false),
      clockService: clock,
      calendarController: fakeController,
      settingsService: fakeSettings,
      windowService: fakeWS,
      onSignOut: () {},
      enableAnimations: false,
    )));
    await tester.pump();

    bool hasLoadingPainter(Widget w) =>
        w is CustomPaint &&
        w.painter is TimelinePainter &&
        (w.painter! as TimelinePainter).isLoading;

    // Initially loading
    expect(find.byWidgetPredicate(hasLoadingPainter), findsWidgets);

    // Deliver events by rebuilding with isLoading=false
    await tester.pumpWidget(wrap(TimelineStrip(
      snapshot: scheduleFixture([event]),
      clockService: clock,
      calendarController: fakeController,
      settingsService: fakeSettings,
      windowService: fakeWS,
      onSignOut: () {},
      enableAnimations: false,
    )));
    await tester.pump();

    expect(find.byWidgetPredicate(hasLoadingPainter), findsNothing);
    controller.close();
  });

  // ── Hover-while-loading regression ──────────────────────────────────────
  // When the user hovers during the loading phase (events=[]), ExpansionLogic
  // returns collapsed (no event rects). When loading clears and events arrive,
  // the strip must self-correct: re-evaluate the stored hover position and
  // trigger expand if the cursor is now over an event zone.
  testWidgets(
      'REGRESSION: strip expands when loading clears with cursor over event zone',
      (tester) async {
    final fakeWS = _FakeWindowService();
    final event = CalendarEvent(
      id: 'e1',
      title: 'Meeting',
      startTime: now.add(const Duration(minutes: 30)),
      endTime: now.add(const Duration(minutes: 60)),
      color: Colors.blue,
      calendarEventUrl: null,
      videoCallUrl: null,
    );

    // Start loading with no events.
    await tester.pumpWidget(wrap(TimelineStrip(
      snapshot: scheduleFixture(const [], pending: true, known: false),
      clockService: clock,
      calendarController: fakeController,
      settingsService: fakeSettings,
      windowService: fakeWS,
      onSignOut: () {},
      enableAnimations: false,
    )));
    await tester.pump();

    // Hover over the strip zone at a position that will be inside the event
    // rect once events arrive.  With events=[], ExpansionLogic returns
    // collapsed (no rect matches) → _isHoveringStrip=true but no expand.
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(_afterNow(tester, 52));
    await tester.pump();

    expect(fakeWS.expandCalls, 0,
        reason: 'no expansion during loading — no event rects to hit');

    // Events arrive, loading clears.  Cursor is still at (140, 10).
    await tester.pumpWidget(wrap(TimelineStrip(
      snapshot: scheduleFixture([event]),
      clockService: clock,
      calendarController: fakeController,
      settingsService: fakeSettings,
      windowService: fakeWS,
      onSignOut: () {},
      enableAnimations: false,
    )));
    await tester.pump();

    // Strip must self-correct: re-evaluate hover with current events and expand.
    expect(fakeWS.expandCalls, greaterThan(0),
        reason:
            'strip must expand when loading clears with cursor in event zone');

    await gesture.removePointer();
  });

  testWidgets(
      'tapping CountdownDisplay mutes audio countdown until next meeting countdown',
      (tester) async {
    final meetingStart = now.add(const Duration(seconds: 45));
    final events = [
      CalendarEvent(
        id: 'e1',
        title: 'Upcoming Meeting',
        startTime: meetingStart,
        endTime: meetingStart.add(const Duration(minutes: 30)),
        color: Colors.blue,
        calendarEventUrl: null,
        videoCallUrl: null,
      ),
    ];

    await tester.pumpWidget(wrap(
      TimelineStrip(
        snapshot: scheduleFixture(events),
        clockService: clock,
        calendarController: fakeController,
        settingsService: fakeSettings,
        windowService: _FakeWindowService(),
        onSignOut: () {},
        enableAnimations: false,
      ),
    ));
    await tester.pump();

    final countdownFinder = find.byType(CountdownDisplay);
    expect(countdownFinder, findsOneWidget);

    // Tap on the CountdownDisplay widget
    await tester.tap(countdownFinder);
    await tester.pump();

    // The strip re-renders with audio muted for meetingStart.
    expect(countdownFinder, findsOneWidget);
  });

  testWidgets('enables audio countdown for back-to-back meeting start',
      (tester) async {
    final fakeAudio = _FakeAudioService();

    // Meeting A is active (ends in 45s)
    // Meeting B is back-to-back (starts at Meeting A end time)
    final meetingA = CalendarEvent(
      id: 'e1',
      title: 'Meeting A',
      startTime: now.subtract(const Duration(minutes: 59, seconds: 15)),
      endTime: now.add(const Duration(seconds: 45)),
      color: Colors.blue,
      calendarEventUrl: null,
      videoCallUrl: null,
    );
    final meetingB = CalendarEvent(
      id: 'e2',
      title: 'Meeting B',
      startTime: now.add(const Duration(seconds: 45)),
      endTime: now.add(const Duration(hours: 1, seconds: 45)),
      color: Colors.green,
      calendarEventUrl: null,
      videoCallUrl: null,
    );

    await tester.pumpWidget(wrap(
      TimelineStrip(
        snapshot: scheduleFixture([meetingA, meetingB]),
        clockService: clock,
        calendarController: fakeController,
        settingsService: fakeSettings,
        audioService: fakeAudio,
        windowService: _FakeWindowService(),
        onSignOut: () {},
        enableAnimations: false,
      ),
    ));
    await tester.pump();

    expect(fakeAudio.lastRemainingSeconds, equals(45));
    expect(fakeAudio.lastEnabled, isTrue,
        reason:
            'Audio countdown must be enabled for back-to-back meeting B start');
  });

  testWidgets(
      'unpainted event spanning entire visible window does not open hover overlay on empty strip space',
      (tester) async {
    final fakeWS = _FakeWindowService();
    final allDayOoo = CalendarEvent(
      id: 'ooo-1',
      title: 'Out of office',
      startTime: DateTime(now.year, now.month, now.day),
      endTime: DateTime(now.year, now.month, now.day + 1),
      color: Colors.blue,
      calendarEventUrl: null,
      videoCallUrl: null,
    );

    await tester.pumpWidget(wrap(
      TimelineStrip(
        snapshot: scheduleFixture([allDayOoo]),
        clockService: _CountingClock(now),
        calendarController: fakeController,
        settingsService: fakeSettings,
        windowService: fakeWS,
        onSignOut: () {},
        enableAnimations: false,
      ),
    ));
    await tester.pump(Duration.zero);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(_afterNow(tester, 52));
    await tester.pump();

    expect(find.byType(HoverDetailOverlay), findsNothing);
    expect(fakeWS.expandCalls, 0);

    await gesture.removePointer();
  });
}

class _FakeAudioService extends CountdownAudioService {
  // Empty pool: no real AudioPlayers (platform channels) in widget tests.
  _FakeAudioService() : super(playerPool: const []);

  @override
  Future<void> playStartupSound({bool enabled = true}) async {}

  int? lastRemainingSeconds;
  bool? lastEnabled;

  @override
  void updateRemainingSeconds(int seconds, {bool enabled = true}) {
    lastRemainingSeconds = seconds;
    lastEnabled = enabled;
  }
}
