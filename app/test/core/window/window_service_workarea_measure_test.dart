// F-34 UAT follow-up: the Linux clean top must be measured with the strut
// released and the work area stable, never taken from a single read made in the
// middle of a monitor reconfiguration.
//
// Replays the two read sequences logged on 2026-12-02 10:38:35 and 10:39:14
// (font 16 -> collapsed 57.5, dpr 2).
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/linux_dock_window_manager.dart';
import 'package:happening/core/window/linux_window_service.dart';
import 'package:happening/core/window/strip_controller.dart';
import 'package:logging/logging.dart';
import 'package:mockito/mockito.dart';

// MockWindowManager is generated for window_service_test.dart.
import 'window_service_test.mocks.dart';

const _dpr = 2.0;

/// One monitor as it looks once the desktop has settled, without our strut.
DisplayInfo _monitor(
  String name, {
  required String id,
  double x = 0,
  double y = 0,
  double width = 1920,
  double height = 1200,
  double panel = 35,
  bool primary = true,
}) =>
    DisplayInfo(
      id: DisplayId(id),
      osName: name,
      size: Size(width, height),
      position: Offset(x, y),
      workAreaOrigin: Offset(x, y + panel),
      workAreaSize: Size(width, height - panel),
      scaleFactor: _dpr,
      isPrimary: primary,
    );

DisplayInfo _withWorkArea(DisplayInfo d, Rect workArea) => DisplayInfo(
      id: d.id,
      osName: d.osName,
      size: d.size,
      position: d.position,
      workAreaOrigin: workArea.topLeft,
      workAreaSize: workArea.size,
      scaleFactor: d.scaleFactor,
      isPrimary: d.isPrimary,
    );

final _dp1 = _monitor('DP-1',
    id: '1', x: 1920, width: 2880, height: 1620, primary: true);
final _laptop = _monitor('eDP-1', id: '2');
final _dp3 = _monitor('DP-3', id: '3', x: 1728, width: 2880, height: 1620);

/// A window manager model: the primary monitor's reported work area is the
/// panel, pushed down by our strut while it is set. [transients] are served
/// first for the primary monitor (reads taken mid-reconfiguration).
class _Wm implements DisplayProbe, DisplayEvents {
  _Wm(this.monitors);

  List<DisplayInfo> monitors;
  final List<DisplayInfo> transients = [];
  int? strutPx;
  void Function()? _onChange;

  /// When set, reads made with the strut released throw (probe failure after
  /// the reservation was dropped).
  bool failWhenReleased = false;
  int reads = 0;

  @override
  Future<List<DisplayInfo>> getAll() async {
    reads++;
    if (failWhenReleased && strutPx == null) {
      throw StateError('probe failed');
    }
    return [
      for (final m in monitors)
        if (!m.isPrimary)
          m
        else if (transients.isNotEmpty)
          transients.removeAt(0)
        else
          _applyStrut(m),
    ];
  }

  DisplayInfo _applyStrut(DisplayInfo m) {
    final strut = strutPx;
    if (strut == null) return m;
    // The WM reports whole logical px (115 px -> 58, 231 -> 116, 185 -> 93).
    final top = max(m.workAreaOrigin.dy, (strut / _dpr).ceilToDouble());
    return _withWorkArea(
        m,
        Rect.fromLTWH(m.workAreaOrigin.dx, top, m.size.width,
            m.monitorOrigin.dy + m.size.height - top));
  }

  void change(List<DisplayInfo> next,
      {List<DisplayInfo> transient = const []}) {
    monitors = next;
    transients
      ..clear()
      ..addAll(transient);
    _onChange?.call();
  }

  void poll() => _onChange?.call();

  @override
  void Function() subscribe(void Function() onChange) {
    _onChange = onChange;
    return () => _onChange = null;
  }
}

class _Dock extends LinuxDockWindowManager {
  _Dock(this.wm, this.log);
  final _Wm wm;
  final List<String> log;
  final List<int> heights = [];

  @override
  Future<bool> isDockable() async => true;

  @override
  Future<void> dock({required int height}) async {
    log.add('dock:$height');
    heights.add(height);
    wm.strutPx = height;
  }

  @override
  Future<void> undock() async {
    log.add('undock');
    wm.strutPx = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockWindowManager mockWM;
  late List<String> log;
  late _Wm wm;
  late _Dock dock;
  late DisplayService displayService;
  late LinuxWindowService service;
  late StripController controller;

  void stubWindow() {
    when(mockWM.getDevicePixelRatio()).thenReturn(_dpr);
    when(mockWM.getSize()).thenAnswer((_) async => Size.zero);
    var position = Offset.zero;
    when(mockWM.getPosition()).thenAnswer((_) async => position);
    when(mockWM.setPosition(any, animate: anyNamed('animate')))
        .thenAnswer((i) async {
      position = i.positionalArguments[0] as Offset;
      log.add('setPosition:${position.dx},${position.dy}');
    });
    when(mockWM.setSize(any, animate: anyNamed('animate')))
        .thenAnswer((i) async {
      log.add('setSize:${(i.positionalArguments[0] as Size).width}');
    });
  }

  Future<void> start(
    List<DisplayInfo> monitors, {
    List<DisplayInfo> transient = const [],
    Duration interval = const Duration(milliseconds: 10),
    Duration timeout = const Duration(milliseconds: 300),
  }) async {
    mockWM = MockWindowManager();
    log = [];
    stubWindow();
    wm = _Wm(monitors)..transients.addAll(transient);
    dock = _Dock(wm, log);
    displayService = DisplayService(probe: wm, events: wm, sleep: (_) async {});
    await displayService.initialize();
    service = LinuxWindowService(
      windowManager: mockWM,
      displayService: displayService,
      linuxDockWindowManager: dock,
      workAreaPollInterval: interval,
      workAreaTimeout: timeout,
    );
    controller = StripController(windowService: service);
    addTearDown(() {
      controller.dispose();
      service.dispose();
    });
    await service.initialize(
        initialFontSizePx: 16, initialWindowMode: WindowMode.reserved);
    log.clear();
    dock.heights.clear();
  }

  /// Long enough for the measurement (including its bounded timeout).
  Future<void> wait([int ms = 600]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  String lastMove() => log.lastWhere((e) => e.startsWith('setPosition'));

  /// Applies the change, then a later safety poll that sees the WM's answer to
  /// whatever strut we set.
  Future<void> replay(List<DisplayInfo> next,
      {required List<DisplayInfo> transient}) async {
    wm.change(next, transient: transient);
    await wait();
    wm.poll();
    await wait(100);
  }

  // 10:38:35.310 eDP-1 workArea (0,0 1920x1200): panel not applied yet.
  final unplugTransient =
      _withWorkArea(_laptop, const Rect.fromLTWH(0, 0, 1920, 1200));
  // 10:39:14.272 DP-3 workArea (1728,58 192x1142): stale laptop work area.
  final replugTransient =
      _withWorkArea(_dp3, const Rect.fromLTWH(1728, 58, 192, 1142));
  final laptopBelow = _monitor('eDP-1',
      id: '2', y: 540, width: 1728, height: 1080, panel: 0, primary: false);

  group('replay of the 2026-12-02 UAT sequences', () {
    test('(1) unplug to laptop only: transient (0,0) must not become the top',
        () async {
      await start([_dp1]);

      await replay([_laptop], transient: [unplugTransient]);

      expect(dock.heights, isNot(contains(115)), reason: 'baseTop=0 strut');
      expect(dock.heights.last, 185, reason: '(35 + 57.5) * 2');
      expect(lastMove(), 'setPosition:0.0,35.0');
    });

    test('(1b) the no-panel transient lasting two reads is still not trusted',
        () async {
      await start([_dp1]);

      await replay([_laptop],
          transient: [unplugTransient, unplugTransient, unplugTransient]);

      expect(dock.heights, isNot(contains(115)));
      expect(dock.heights.last, 185);
      expect(lastMove(), 'setPosition:0.0,35.0');
    });

    test('(2) replug: stale clipped (1728,58 192x1142) must not become the top',
        () async {
      await start([_laptop]);

      await replay([laptopBelow, _dp3], transient: [replugTransient]);

      expect(dock.heights, isNot(contains(231)), reason: 'baseTop=58 strut');
      expect(dock.heights.last, 185);
      expect(lastMove(), 'setPosition:1728.0,35.0');
    });

    test('(2b) the clipped read persisting is rejected as implausible',
        () async {
      await start([_laptop]);

      await replay([laptopBelow, _dp3],
          transient: List.filled(4, replugTransient));

      expect(dock.heights, isNot(contains(231)));
      expect(dock.heights.last, 185);
      expect(lastMove(), 'setPosition:1728.0,35.0');
    });
  });

  group('measurement rules', () {
    test('reassertAppBar repairs a wrong top', () async {
      // Startup read was stale (58); the real panel is 35.
      await start([
        _dp3
      ], transient: [
        _withWorkArea(_dp3, const Rect.fromLTWH(1728, 58, 2880, 1562))
      ]);
      expect(wm.strutPx, 231, reason: 'precondition: wrong top docked');

      await service.reassertAppBar();
      await wait(100);

      expect(dock.heights.last, 185);
      expect(lastMove(), 'setPosition:1728.0,35.0');
    });

    test('a genuinely panel-less primary is accepted once it persists',
        () async {
      await start([_dp1]);
      final noPanel = _monitor('eDP-1', id: '2', panel: 0);

      await replay([noPanel], transient: const []);

      expect(dock.heights.last, 115);
      expect(lastMove(), 'setPosition:0.0,0.0');
    });

    test('a work area stuck at our own strut falls back to the remembered top',
        () async {
      await start([_dp3]);
      expect(wm.strutPx, 185);

      // The WM never releases: every read still shows the strut bottom.
      wm.transients.addAll(List.filled(
          100, _withWorkArea(_dp3, const Rect.fromLTWH(1728, 93, 2880, 1527))));
      await service.reassertAppBar();
      await wait(100);

      expect(dock.heights.last, 185, reason: 'no creep to (93 + 57.5) * 2');
    });

    test('display change while hidden never docks; show uses the measured top',
        () async {
      await start([_dp1]);
      await controller.hide();
      log.clear();

      await replay([_laptop], transient: [unplugTransient]);
      expect(log.where((e) => e.startsWith('dock')), isEmpty);

      await controller.show();
      await wait(100);
      expect(dock.heights.last, 185);
    });

    test('double refresh releases and re-measures once, then docks', () async {
      await start([_dp1]);

      await Future.wait(
          [controller.refreshPlacement(), controller.refreshPlacement()]);
      await wait(100);

      expect(log.where((e) => e == 'undock'), hasLength(1));
      expect(dock.heights.last, 185);
    });

    test('reassertAppBar while hidden never docks', () async {
      await start([_dp1]);
      await controller.hide();
      log.clear();

      await service.reassertAppBar();
      await wait(100);

      expect(log.where((e) => e.startsWith('dock')), isEmpty);
    });

    test('a newer display change during the wait wins', () async {
      await start([_dp1], interval: const Duration(milliseconds: 40));

      wm.change([_laptop], transient: [unplugTransient]);
      await wait(20);
      wm.change([laptopBelow, _dp3]);
      await wait();

      final widths = log.where((e) => e.startsWith('setSize')).toSet();
      expect(widths, {'setSize:2880.0'},
          reason: 'the superseded laptop placement is never applied');
      expect(dock.heights.toSet(), {185});
      expect(lastMove(), 'setPosition:1728.0,35.0');
    });

    test('a state change during the measurement does not dock early', () async {
      await start([_dp1], interval: const Duration(milliseconds: 60));

      wm.change([_laptop], transient: [unplugTransient]);
      await wait(20);
      final expanding = controller.expand();
      await wait(20);
      expect(dock.heights, isEmpty, reason: 'strut stays released');

      await expanding;
      await wait();
      expect(dock.heights.toSet(), {185});
    });

    test('going back to the previous display during the wait still re-docks',
        () async {
      await start([_dp1], interval: const Duration(milliseconds: 40));

      wm.change([_laptop]);
      await wait(20);
      wm.change([_dp1]);
      await wait();

      expect(wm.strutPx, 185);
      expect(lastMove(), 'setPosition:1920.0,35.0');
    });

    test('one wrong read is not enough: two reads must agree', () async {
      await start([_laptop]);
      // Plausible and not suspect, so only the agreement rule rejects them. The
      // change refresh eats the first copy; the first two measurement reads
      // are non-null but differ from each other.
      final bad =
          _withWorkArea(_dp3, const Rect.fromLTWH(1728, 58, 2880, 1562));
      final worse =
          _withWorkArea(_dp3, const Rect.fromLTWH(1728, 70, 2880, 1550));

      await replay([_dp3], transient: [bad, bad, worse]);

      expect(dock.heights.last, 185);
      expect(lastMove(), 'setPosition:1728.0,35.0');
    });

    test(
        'a superseding change restarts the measurement with a fresh timeout, '
        'so its transient is not accepted on the old deadline', () async {
      await start([_dp1],
          interval: const Duration(milliseconds: 50),
          timeout: const Duration(milliseconds: 400));
      // A panel-less primary never converges early: it runs to the deadline.
      wm.change([_monitor('eDP-1', id: '2', panel: 0)]);
      await wait(320);

      final bare =
          _withWorkArea(_dp3, const Rect.fromLTWH(1728, 0, 2880, 1620));
      wm.change([_dp3], transient: [bare, bare, bare]);
      await wait(800);

      expect(dock.heights.toSet(), {185});
      expect(lastMove(), 'setPosition:1728.0,35.0');
    });

    test('dispose during the wait abandons the placement', () async {
      await start([_dp1], interval: const Duration(milliseconds: 40));
      wm.change([_laptop]);
      await wait(20);

      service.dispose();
      log.clear();
      final reads = wm.reads;
      await wait(300);

      expect(log.where((e) => e.startsWith('dock')), isEmpty);
      expect(log.where((e) => e.startsWith('setPosition')), isEmpty);
      expect(wm.reads, reads, reason: 'the measurement stopped reading');
    });
  });

  group('probe failure after the strut was released (F1)', () {
    final triggers = <String, Future<void> Function()>{
      'a display change': () async => wm.change([_dp3]),
      'a refresh': () => controller.refreshPlacement(),
    };
    for (final trigger in triggers.entries) {
      test('${trigger.key}: docks again, logs, and does not retry', () async {
        await start([_dp1]);
        final severe = <String>[];
        final sub = Logger.root.onRecord
            .where((r) => r.level >= Level.SEVERE)
            .listen((r) => severe.add(r.message));
        addTearDown(sub.cancel);
        wm.failWhenReleased = true;

        await trigger.value();
        await wait(200);

        expect(wm.strutPx, isNotNull, reason: 'strip must stay reserved');
        expect(severe, isNotEmpty);
        final reads = wm.reads;
        final docks = dock.heights.length;
        await wait(200);
        expect(wm.reads, reads, reason: 'no retry loop');
        expect(dock.heights.length, docks);
      });
    }

    test('hidden stays unreserved', () async {
      await start([_dp1]);
      await controller.hide();
      log.clear();
      wm.failWhenReleased = true;

      await controller.refreshPlacement();
      await wait(100);

      expect(log.where((e) => e.startsWith('dock')), isEmpty);
      expect(wm.strutPx, isNull);
    });

    test(
        'didChangeMetrics and mode changes during undock cannot dock or run a second mutator',
        () async {
      await start([_dp1], interval: const Duration(milliseconds: 40));
      final undockGate = Completer<void>();
      final trackingDock = _GatedDock(wm, log, undockGate);
      final gatedSvc = LinuxWindowService(
        windowManager: mockWM,
        displayService: displayService,
        linuxDockWindowManager: trackingDock,
        workAreaPollInterval: const Duration(milliseconds: 20),
        workAreaTimeout: const Duration(milliseconds: 100),
      );
      addTearDown(gatedSvc.dispose);
      await gatedSvc.initialize(
          initialFontSizePx: 16, initialWindowMode: WindowMode.reserved);
      log.clear();
      trackingDock.heights.clear();

      wm.change([_dp3]);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(trackingDock.inUndock, isTrue);

      // Fire metrics and a mode/state submission while undock is paused.
      gatedSvc.didChangeMetrics();
      gatedSvc.didChangeMetrics();
      final modeFuture = gatedSvc.setWindowMode(WindowMode.overlay);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(trackingDock.heights, isEmpty,
          reason: 'metrics during undock must never dock');
      expect(trackingDock.maxConcurrentOps, 1,
          reason: 'sole lane allows at most 1 mutator during undock');

      undockGate.complete();
      await modeFuture;
      await wait(200);
      expect(trackingDock.maxConcurrentOps, 1);
    });
  });
}

class _GatedDock extends _Dock {
  _GatedDock(super.wm, super.log, this.undockGate);
  final Completer<void> undockGate;
  bool inUndock = false;
  int _activeOps = 0;
  int maxConcurrentOps = 0;

  @override
  Future<void> dock({required int height}) async {
    _activeOps++;
    maxConcurrentOps = max(maxConcurrentOps, _activeOps);
    try {
      await super.dock(height: height);
    } finally {
      _activeOps--;
    }
  }

  @override
  Future<void> undock() async {
    _activeOps++;
    maxConcurrentOps = max(maxConcurrentOps, _activeOps);
    inUndock = true;
    try {
      if (!undockGate.isCompleted) await undockGate.future;
      await super.undock();
    } finally {
      inUndock = false;
      _activeOps--;
    }
  }
}
