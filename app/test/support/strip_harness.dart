// Shared fakes and pumping for TimelineStrip freshness and fit tests.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:happening/features/timeline/timeline_strip.dart';
import 'package:mockito/mockito.dart';

/// Build with `ARGS=--dart-define=F35_IMAGES=true` to write review images.
const writeReviewImages = bool.fromEnvironment('F35_IMAGES');
const reviewImageDirectory = '../build/f35-phase4';

/// Family name for the SDK's real Roboto, kept apart from the test font.
const realFont = 'F35Real';

Future<void> loadReviewFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final fonts = '$root/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
          File('$fonts/$file').readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }

  await load(
      realFont, ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

class _FakeWindowManager extends Mock implements WindowAdapter {
  @override
  double getDevicePixelRatio() => 1.0;
}

class _StubProbe implements DisplayProbe {
  @override
  Future<List<DisplayInfo>> getAll() async => const [];
}

class _StubEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) => () {};
}

/// Records logical applications; any of them can be held open or failed.
class HarnessWindowService extends WindowService {
  HarnessWindowService()
      : super(
          windowManager: _FakeWindowManager(),
          displayService:
              DisplayService(probe: _StubProbe(), events: _StubEvents()),
        );

  final applied = <StripState>[];
  final failing = <StripState>{};
  Completer<void>? block;

  @override
  Future<void> applyState(StripState state) async {
    await block?.future;
    if (failing.contains(state)) throw StateError('apply $state failed');
    applied.add(state);
  }

  @override
  Future<void> reassertAppBar() async {}
  @override
  Future<void> setWindowMode(WindowMode mode) async {}
  @override
  Future<void> focus() async {}
}

class HarnessSettings extends SettingsService {
  HarnessSettings(this._current) : super(directory: Directory.systemTemp);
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

class HarnessClock extends ClockService {
  HarnessClock(this.time);
  DateTime time;
  @override
  DateTime get now => time;
  @override
  Stream<DateTime> get tick1s => const Stream.empty();
  @override
  Stream<DateTime> get tick10s => const Stream.empty();
}

class _EmptyCalendarService implements CalendarService {
  @override
  Future<List<CalendarEvent>> fetchEvents(String id,
          {ScheduleCoverage? coverage}) async =>
      [];
  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];
  @override
  Future<List<CalendarEvent>> fetchTodayEvents() async => [];
}

class HarnessCalendar extends CalendarController {
  HarnessCalendar(SettingsService settings)
      : super(_EmptyCalendarService(), settingsService: settings);
  int retries = 0;
  @override
  Future<void> refresh() async => retries++;
}

class _SilentAudio extends CountdownAudioService {
  _SilentAudio() : super(playerPool: const []);
  @override
  Future<void> playStartupSound({bool enabled = true}) async {}
  @override
  void updateRemainingSeconds(int seconds, {bool enabled = true}) {}
  @override
  void stop() {}
}

class StripHarness {
  StripHarness({
    double font = 15,
    DateTime? now,
    this.brightness = Brightness.dark,
    this.fontFamily,
    this.textScale = 1.0,
    this.animations = false,
    double idleOpacity = 1.0,
  })  : clock = HarnessClock(now ?? DateTime(2026, 3, 2, 10)),
        settings = HarnessSettings(
            AppSettings(fontSizePx: font, idleTimelineOpacity: idleOpacity)) {
    calendar = HarnessCalendar(settings);
  }

  final Brightness brightness;
  final String? fontFamily;
  final double textScale;
  final bool animations;
  final HarnessClock clock;
  final HarnessSettings settings;
  final window = HarnessWindowService();
  late final HarnessCalendar calendar;
  final boundary = GlobalKey();

  double get font => settings.current.fontSizePx;
  double get miniWidth => window.getMiniWidth(font);
  double get height => window.getCollapsedHeight();

  CalendarEvent event(String id, Duration start, Duration end) => CalendarEvent(
      id: id,
      title: 'Meeting $id',
      startTime: clock.time.add(start),
      endTime: clock.time.add(end),
      color: Colors.blue,
      calendarEventUrl: null,
      videoCallUrl: null);

  Future<void> pump(WidgetTester tester, ScheduleSnapshot snapshot) async {
    await window.updateHeights(font);
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: brightness, fontFamily: fontFamily),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: TimelineStrip(
            snapshot: snapshot,
            clockService: clock,
            calendarController: calendar,
            settingsService: settings,
            windowService: window,
            audioService: _SilentAudio(),
            platformOverride: TargetPlatform.linux,
            enableAnimations: animations,
            onSignOut: () {},
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  Future<void> surface(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    await tester.pump();
  }

  /// Hides from a wide surface, then shrinks to the mini window's own size.
  Future<void> hide(WidgetTester tester) async {
    await surface(tester, const Size(1280, 400));
    await tester.tap(find.byIcon(Icons.arrow_left));
    // Collapse settles, the fade runs, then the hidden state is submitted.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    await tester.pump();
    expect(window.applied.last, StripState.hidden);
    await surface(tester, Size(miniWidth, height));
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!writeReviewImages) return;
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(reviewImageDirectory).create(recursive: true);
      await File('$reviewImageDirectory/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    calendar.dispose();
    window.dispose();
    settings.dispose();
    await tester.binding.setSurfaceSize(null);
  }
}
