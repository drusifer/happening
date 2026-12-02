// F-34 display-change fix: loop, base-top memo, queued events, ordering,
// event source. See docs/sprints/F-34-display-change/
// DISPLAY_CHANGE_FIX_ARCH_2026-12-02.md (DEC-012).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/display/persisted_display_choice.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/linux_dock_window_manager.dart';
import 'package:happening/core/window/linux_window_service.dart';
import 'package:happening/core/window/strip_controller.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:mockito/mockito.dart';

// MockWindowManager is generated for window_service_test.dart.
import 'window_service_test.mocks.dart';

DisplayInfo _d({
  String name = 'DP-3',
  String id = '1',
  double width = 1920,
  double height = 1080,
  double x = 0,
  double workTop = 0,
  double scale = 1.0,
  bool primary = true,
}) =>
    DisplayInfo(
      id: DisplayId(id),
      osName: name,
      size: Size(width, height),
      position: Offset(x, 0),
      workAreaOrigin: Offset(x, workTop),
      workAreaSize: Size(width, height - workTop),
      scaleFactor: scale,
      isPrimary: primary,
    );

class _Probe implements DisplayProbe {
  _Probe(this.displays);
  List<DisplayInfo> displays;

  /// When non-empty, successive reads pop from here first (models a stale read
  /// followed by the settled one).
  final List<List<DisplayInfo>> script = [];
  int calls = 0;

  @override
  Future<List<DisplayInfo>> getAll() async {
    calls++;
    if (script.isNotEmpty) return List.of(script.removeAt(0));
    return List.of(displays);
  }
}

class _Events implements DisplayEvents {
  void Function()? cb;
  void fire() => cb?.call();
  @override
  void Function() subscribe(void Function() onChange) {
    cb = onChange;
    return () => cb = null;
  }
}

/// Dock fake that records into a log shared with the window mock.
class _Dock extends LinuxDockWindowManager {
  _Dock(this.log);
  final List<String> log;
  final List<int> heights = [];

  @override
  Future<bool> isDockable() async => true;

  @override
  Future<void> dock({required int height}) async {
    log.add('dock');
    heights.add(height);
  }

  @override
  Future<void> undock() async {
    log.add('undock');
  }
}

void _stub(MockWindowManager m, List<String> log, {double dpr = 1.0}) {
  when(m.getDevicePixelRatio()).thenReturn(dpr);
  when(m.configureInitialWindow(
    size: anyNamed('size'),
    backgroundColor: anyNamed('backgroundColor'),
    alwaysOnTop: anyNamed('alwaysOnTop'),
    skipTaskbar: anyNamed('skipTaskbar'),
    hideTitleBar: anyNamed('hideTitleBar'),
  )).thenAnswer((_) async {});
  when(m.setResizable(any)).thenAnswer((_) async {});
  when(m.setMinimumSize(any)).thenAnswer((_) async {});
  when(m.setMaximumSize(any)).thenAnswer((_) async {});
  when(m.setSize(any, animate: anyNamed('animate'))).thenAnswer((i) async {
    log.add('setSize:${(i.positionalArguments[0] as Size).width}');
  });
  when(m.getSize()).thenAnswer((_) async => Size.zero);
  when(m.getPosition()).thenAnswer((_) async => Offset.zero);
  when(m.setPosition(any, animate: anyNamed('animate'))).thenAnswer((i) async {
    final o = i.positionalArguments[0] as Offset;
    log.add('setPosition:${o.dx},${o.dy}');
  });
  when(m.setAlwaysOnTop(any)).thenAnswer((_) async {});
  when(m.setHasShadow(any)).thenAnswer((_) async {});
  when(m.setAsFrameless()).thenAnswer((_) async {});
  when(m.setBackgroundColor(any)).thenAnswer((_) async {});
  when(m.show(inactive: anyNamed('inactive'))).thenAnswer((_) async {});
  when(m.focus()).thenAnswer((_) async {});
}

Future<void> _settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockWindowManager mockWM;
  late List<String> log;
  late _Probe probe;
  late _Events events;
  late DisplayService displayService;

  setUp(() async {
    mockWM = MockWindowManager();
    log = [];
    _stub(mockWM, log);
    probe = _Probe([_d(workTop: 35)]);
    events = _Events();
    displayService = DisplayService(
      probe: probe,
      events: events,
      sleep: (_) async {},
    );
    await displayService.initialize();
  });

  Future<WindowService> baseService() async {
    final svc =
        WindowService(windowManager: mockWM, displayService: displayService);
    final c = StripController(windowService: svc);
    addTearDown(() {
      c.dispose();
      svc.dispose();
    });
    await svc.initialize();
    return svc;
  }

  group('F-34 task 2: change detection ignores own strut', () {
    test(
        'work-area shift (y 35 -> 93 -> 151) causes no move, no setSize, '
        'no display notification', () async {
      final svc = await baseService();
      var notified = 0;
      displayService.addListener(() => notified += 1);
      log.clear();

      for (final y in [93.0, 151.0]) {
        probe.displays = [_d(workTop: y)];
        events.fire();
        await _settle();
        svc.didChangeMetrics();
        await _settle();
      }
      expect(notified, 0);
      expect(log.where((e) => e.startsWith('setPosition')), isEmpty);
      expect(log.where((e) => e.startsWith('setSize')), isEmpty);
    });
  });

  group('F-34 task 4: overlapping display changes are queued (Trin 7)', () {
    test(
        'a second change arriving mid-flight is applied afterwards '
        '(final width and dock height match the LAST display)', () async {
      var currentDpr = 1.0;
      when(mockWM.getDevicePixelRatio()).thenAnswer((_) => currentDpr);
      final dock = _Dock(log);
      final svc = LinuxWindowService(
        windowManager: mockWM,
        displayService: displayService,
        linuxDockWindowManager: dock,
      );
      final c = StripController(windowService: svc);
      addTearDown(() {
        c.dispose();
        svc.dispose();
      });
      await svc.initialize(initialWindowMode: WindowMode.reserved);

      // Gate the window move so the first change is "in flight".
      final gate = Completer<void>();
      when(mockWM.setPosition(any, animate: anyNamed('animate')))
          .thenAnswer((i) async {
        final o = i.positionalArguments[0] as Offset;
        log.add('setPosition:${o.dx},${o.dy}');
        if (!gate.isCompleted) await gate.future;
      });
      log.clear();
      dock.heights.clear();

      probe.displays = [_d(width: 1280, workTop: 35)];
      events.fire();
      await _settle();
      expect(log, contains('setPosition:0.0,35.0'),
          reason: 'first change is blocked inside moveToDisplay');

      // B arrives while A is still applying.
      currentDpr = 2.0;
      probe.displays = [_d(width: 1600, workTop: 35)];
      events.fire();
      await _settle();

      gate.complete();
      await _settle();

      final sizes = log
          .where((e) => e.startsWith('setSize'))
          .map((e) => double.parse(e.split(':').last))
          .toList();
      expect(sizes, isNotEmpty);
      expect(sizes.last, 1600, reason: 'last event must win');
      expect(dock.heights.last, (35 + 55) * 2,
          reason: 'dock height computed for the last display (dpr 2)');
    });
  });

  group('F-34 task 8: event source (Linux metrics refresh + poll)', () {
    Future<LinuxWindowService> linux({
      DisplayService? ds,
      Duration? poll,
    }) async {
      final svc = LinuxWindowService(
        windowManager: mockWM,
        displayService: ds ?? displayService,
        linuxDockWindowManager: _Dock(log),
        displayPollInterval: poll,
      );
      final c = StripController(windowService: svc);
      addTearDown(() {
        c.dispose();
        svc.dispose();
      });
      await svc.initialize(initialWindowMode: WindowMode.reserved);
      return svc;
    }

    List<double> setSizes() => log
        .where((e) => e.startsWith('setSize'))
        .map((e) => double.parse(e.split(':').last))
        .toList();

    test(
        'didChangeMetrics refreshes DisplayService and resizes to the new '
        'display even though no display event fires', () async {
      final svc = await linux();
      log.clear();
      final before = probe.calls;

      probe.displays = [_d(name: 'DP-4', width: 1280, workTop: 35)];
      svc.didChangeMetrics();
      await _settle();

      expect(probe.calls, greaterThan(before));
      expect(setSizes(), contains(1280.0));
    });

    test(
        'chosen display removed: falls back to primary and resizes to its '
        'width (Trin 9)', () async {
      final chosen = _d(
          name: 'DP-3',
          id: '2',
          x: 1920,
          width: 2560,
          workTop: 35,
          primary: false);
      final primary = _d(name: 'eDP-1', id: '1', width: 1920, workTop: 35);
      probe.displays = [primary, chosen];
      final ds = DisplayService(
        probe: probe,
        events: events,
        initialChoice: PersistedDisplayChoice.fromDisplay(chosen),
        sleep: (_) async {},
      );
      await ds.initialize();
      expect(ds.activeDisplay!.osName, 'DP-3');
      final svc = await linux(ds: ds);
      log.clear();

      probe.displays = [primary];
      svc.didChangeMetrics();
      await _settle();

      expect(ds.isInFallback, isTrue);
      expect(setSizes().last, 1920.0);
    });

    test('stale read then settled read converges on the final display (Trin 8)',
        () async {
      final svc = await linux();
      log.clear();

      // First refresh sees an intermediate (old) display, the next the final.
      probe.script.add([_d(name: 'DP-4', width: 1280, workTop: 35)]);
      probe.displays = [_d(name: 'DP-4', width: 1600, workTop: 35)];
      svc.didChangeMetrics();
      await _settle();
      svc.didChangeMetrics();
      await _settle();

      expect(setSizes().last, 1600.0);
    });

    test('safety poll refreshes periodically and stops after dispose',
        () async {
      final svc = await linux(poll: const Duration(milliseconds: 20));
      final base = probe.calls;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(probe.calls, greaterThanOrEqualTo(base + 2),
          reason: 'poll should have fired several times');

      svc.dispose();
      final afterDispose = probe.calls;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(probe.calls, afterDispose, reason: 'poll cancelled on dispose');
    });

    test('poll is off by default under flutter test', () async {
      await linux();
      final base = probe.calls;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(probe.calls, base);
    });

    test('non-Linux (base) WindowService never requests a display refresh',
        () async {
      final svc = WindowService(
        windowManager: mockWM,
        displayService: displayService,
        displayPollInterval: const Duration(milliseconds: 10),
      );
      final c = StripController(windowService: svc);
      addTearDown(() {
        c.dispose();
        svc.dispose();
      });
      await svc.initialize();
      final before = probe.calls;
      svc.didChangeMetrics();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(probe.calls, before,
          reason: 'no metrics refresh and no poll off Linux');
    });
  });

  group('F-34 task 5: Linux ordering and hidden state (Trin 6, 11)', () {
    late _Dock dock;
    late StripController controller;

    Future<LinuxWindowService> linux({
      Duration? settle,
      Duration poll = const Duration(milliseconds: 5),
    }) async {
      dock = _Dock(log);
      final svc = LinuxWindowService(
        windowManager: mockWM,
        displayService: displayService,
        linuxDockWindowManager: dock,
        positionSettleTimeout: settle,
        positionPollInterval: poll,
      );
      controller = StripController(windowService: svc);
      addTearDown(() {
        controller.dispose();
        svc.dispose();
      });
      await svc.initialize(initialWindowMode: WindowMode.reserved);
      return svc;
    }

    test('display change orders move < dock < setSize and docks once',
        () async {
      await linux();
      log.clear();
      probe.displays = [_d(width: 1280, workTop: 35)];
      events.fire();
      await _settle();

      final move = log.indexWhere((e) => e.startsWith('setPosition'));
      final dockAt = log.indexOf('dock');
      final size = log.indexWhere((e) => e.startsWith('setSize'));
      expect(move, greaterThanOrEqualTo(0));
      expect(dockAt, greaterThan(move), reason: 'dock after the move');
      expect(size, greaterThan(dockAt), reason: 'setSize after dock');
      expect(log.where((e) => e == 'dock'), hasLength(1),
          reason: 'applyState is the single docking site');
    });

    test('display change while hidden never docks after the last undock',
        () async {
      await linux();
      await controller.hide();
      expect(log.last, anyOf('undock', startsWith('setSize')));
      log.clear();

      probe.displays = [_d(width: 1280, workTop: 35)];
      events.fire();
      await _settle();

      expect(log.where((e) => e == 'dock'), isEmpty);
      expect(log, contains('undock'));
    });

    test('waits for the window to reach the target monitor before docking',
        () async {
      await linux(settle: const Duration(milliseconds: 500));
      var calls = 0;
      when(mockWM.getPosition()).thenAnswer((_) async {
        log.add('getPosition');
        calls++;
        return calls < 4 ? const Offset(5000, 0) : const Offset(0, 35);
      });
      log.clear();

      probe.displays = [_d(width: 1280, workTop: 35)];
      events.fire();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      final dockAt = log.indexOf('dock');
      expect(dockAt, greaterThan(0));
      expect(log.sublist(0, dockAt).where((e) => e == 'getPosition').length,
          greaterThanOrEqualTo(4),
          reason: 'polled until the position settled');
    });

    test('DPR-only change does not wait for a window settle', () async {
      var dpr = 1.0;
      when(mockWM.getDevicePixelRatio()).thenAnswer((_) => dpr);
      final svc = await linux(settle: const Duration(milliseconds: 600));
      when(mockWM.getPosition()).thenAnswer((_) async => const Offset(5000, 0));
      log.clear();

      dpr = 2.0; // same monitor, so no moveToDisplay
      svc.didChangeMetrics();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(log, contains('dock'),
          reason: 'no move happened, so there is nothing to settle');
    });

    test('a real move does wait for the settle before docking', () async {
      await linux(settle: const Duration(milliseconds: 600));
      when(mockWM.getPosition()).thenAnswer((_) async => const Offset(5000, 0));
      log.clear();

      probe.displays = [_d(width: 1280, workTop: 35)];
      events.fire();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(log.where((e) => e.startsWith('setPosition')), isNotEmpty);
      expect(log, isNot(contains('dock')), reason: 'still settling');
    });

    test('settle timeout is bounded: still docks and resizes', () async {
      await linux(settle: const Duration(milliseconds: 30));
      when(mockWM.getPosition()).thenAnswer((_) async => const Offset(5000, 0));
      log.clear();

      probe.displays = [_d(width: 1280, workTop: 35)];
      events.fire();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(log, contains('dock'));
      expect(log, contains('setSize:1280.0'));
    });
  });

  group('F-34 task 3: Linux stable base top', () {
    late _Dock dock;

    // dpr 2, default font -> collapsed 55 logical; DP-3 top bar 35 logical:
    // strut = (35 + 55) * 2 = 180 physical px. The WM rounds that to whole
    // logical px when it reports the work area back (91 logical = 182 px).
    Future<LinuxWindowService> linux() async {
      when(mockWM.getDevicePixelRatio()).thenReturn(2.0);
      dock = _Dock(log);
      final svc = LinuxWindowService(
        windowManager: mockWM,
        displayService: displayService,
        linuxDockWindowManager: dock,
      );
      final c = StripController(windowService: svc);
      addTearDown(() {
        c.dispose();
        svc.dispose();
      });
      await svc.initialize(initialWindowMode: WindowMode.reserved);
      return svc;
    }

    Future<void> repoll(LinuxWindowService svc, double workTop) async {
      probe.displays = [_d(workTop: workTop)];
      events.fire();
      await _settle();
      await svc.reassertAppBar();
      await _settle();
    }

    test('initial strut is (baseTop + collapsed) * dpr = 180', () async {
      await linux();
      expect(dock.heights.last, 180);
    });

    test(
        'polluted reads (WM reports 91 logical = 182 px for a 180 px strut) '
        'keep strut at 180 and strip y at 35', () async {
      final svc = await linux();
      dock.heights.clear();
      log.clear();

      for (var i = 0; i < 3; i++) {
        await repoll(svc, 91);
      }

      expect(dock.heights, isNotEmpty);
      expect(dock.heights.toSet(), {180}, reason: 'strut must not creep');
      final ys = log
          .where((e) => e.startsWith('setPosition'))
          .map((e) => double.parse(e.split(',').last))
          .toSet();
      expect(ys, {35.0}, reason: 'strip must stay at the clean top');
    });

    test('exact-px pollution (90 logical = 180 px) also stays at 35', () async {
      final svc = await linux();
      dock.heights.clear();
      await repoll(svc, 90);
      expect(dock.heights.toSet(), {180});
    });

    test('a read taller than our strut is a clean (foreign panel) read',
        () async {
      final svc = await linux();
      dock.heights.clear();
      // 151 logical = 302 px > 180 + 2: not explainable by our strut.
      await repoll(svc, 151);
      expect(dock.heights.last, (151 + 55) * 2);
    });

    test('memo is ignored for a monitor with a different x', () async {
      final svc = await linux();
      dock.heights.clear();
      probe.displays = [_d(name: 'DP-4', id: '2', x: 1920, workTop: 93)];
      events.fire();
      await _settle();
      await svc.reassertAppBar();
      await _settle();
      expect(dock.heights.last, (93 + 55) * 2,
          reason: 'different monitor: 93 is its own clean top bar');
    });

    test(
        'real display change moves the window to (workArea.dx, baseTop), '
        'not to the polluted work-area origin', () async {
      await linux();
      log.clear();
      // Resolution change on the same monitor, work area polluted by our strut.
      probe.displays = [_d(width: 1280, height: 720, workTop: 91)];
      events.fire();
      await _settle();
      final moves = log.where((e) => e.startsWith('setPosition')).toSet();
      expect(moves, {'setPosition:0.0,35.0'});
      expect(log.where((e) => e.startsWith('setSize:1280')), isNotEmpty);
    });
  });
}
