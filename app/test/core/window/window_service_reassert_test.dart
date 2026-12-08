// F-34: refresh-button re-placement on macOS / base (no reservation) and the
// StripController sequencing shared by all platforms. Windows and Linux
// specifics live in windows_window_service_test.dart and
// window_service_workarea_measure_test.dart.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/window/macos_window_service.dart';
import 'package:happening/core/window/request_result.dart';
import 'package:happening/core/window/strip_controller.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:mockito/mockito.dart';

// MockWindowManager is generated for window_service_test.dart.
import 'window_service_test.mocks.dart';

DisplayInfo _d({double width = 1920, double x = 0}) => DisplayInfo(
      id: const DisplayId('1'),
      osName: 'Built-in',
      size: Size(width, 1080),
      position: Offset(x, 0),
      workAreaOrigin: Offset(x, 25),
      workAreaSize: Size(width, 1055),
      scaleFactor: 1.0,
      isPrimary: true,
    );

class _Probe implements DisplayProbe {
  List<DisplayInfo> displays = [_d()];
  @override
  Future<List<DisplayInfo>> getAll() async => List.of(displays);
}

class _SilentEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) => () {};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockWindowManager mockWM;
  late _Probe probe;
  late MacOSWindowService service;
  late StripController controller;
  late List<String> log;
  Completer<void>? gate;

  setUp(() async {
    mockWM = MockWindowManager();
    log = [];
    gate = null;
    when(mockWM.getDevicePixelRatio()).thenReturn(1.0);
    when(mockWM.getSize()).thenAnswer((_) async => Size.zero);
    when(mockWM.getPosition()).thenAnswer((_) async => Offset.zero);
    when(mockWM.setPosition(any, animate: anyNamed('animate')))
        .thenAnswer((i) async {
      final o = i.positionalArguments[0] as Offset;
      log.add('setPosition:${o.dx},${o.dy}');
      await gate?.future;
    });
    when(mockWM.setSize(any, animate: anyNamed('animate')))
        .thenAnswer((i) async {
      final s = i.positionalArguments[0] as Size;
      log.add('setSize:${s.width}x${s.height}');
    });

    probe = _Probe();
    final displayService = DisplayService(
      probe: probe,
      events: _SilentEvents(),
      sleep: (_) async {},
    );
    await displayService.initialize();
    service = MacOSWindowService(
      windowManager: mockWM,
      displayService: displayService,
    );
    controller = StripController(windowService: service);
    addTearDown(() {
      controller.dispose();
      service.dispose();
    });
    await service.initialize();
    log.clear();
  });

  group('macOS refresh re-placement', () {
    test('manual refresh returns a failed reapply even after compensation',
        () async {
      probe.displays = [_d(width: 1280, x: 100)];
      var reapplyResizes = 0;
      when(mockWM.setSize(any, animate: anyNamed('animate')))
          .thenAnswer((i) async {
        final s = i.positionalArguments[0] as Size;
        log.add('setSize:${s.width}x${s.height}');
        if (s.width == 1280) {
          reapplyResizes++;
          if (reapplyResizes == 1) {
            throw const RequestSettlementException(
              RequestResult(RequestStatus.failed,
                  failure: RequestFailure.deadline),
            );
          }
        }
      });

      final failed = await controller.refreshPlacement();
      expect(failed.status, RequestStatus.failed);
      expect(failed.failure, RequestFailure.deadline);
      expect(reapplyResizes, 2,
          reason: 'the existing one-shot recovery still ran');
      expect((await controller.refreshPlacement()).status,
          RequestStatus.completed);
      expect(reapplyResizes, 4,
          reason: 'retry runs pre-collapse and reassert at the 1280px width');
    });

    test('all batch joiners retain an earlier error after coalesced success',
        () async {
      var reapplyResizes = 0;
      when(mockWM.setSize(any, animate: anyNamed('animate')))
          .thenAnswer((i) async {
        final s = i.positionalArguments[0] as Size;
        log.add('setSize:${s.width}x${s.height}');
        reapplyResizes++;
        if (reapplyResizes == 1) {
          throw const RequestSettlementException(
            RequestResult(RequestStatus.failed,
                failure: RequestFailure.handler),
          );
        }
      });
      gate = Completer<void>();
      final first = service.reassertAppBar();
      await Future<void>.delayed(Duration.zero);
      final second = service.reassertAppBar();
      final firstCheck =
          expectLater(first, throwsA(isA<RequestSettlementException>()));
      final secondCheck =
          expectLater(second, throwsA(isA<RequestSettlementException>()));
      gate!.complete();
      await Future.wait([firstCheck, secondCheck]);
      expect(reapplyResizes, 3,
          reason: 'failed pass, compensation, then coalesced success');
      gate = null;
      await service.reassertAppBar();
      expect(reapplyResizes, 4,
          reason: 'the next lane resets its failure latch');
    });

    test('re-reads displays, moves, and re-applies the collapsed strip',
        () async {
      probe.displays = [_d(width: 1280, x: 100)]; // no event fires

      await controller.refreshPlacement();

      // (The earlier positions are the collapse step, before the re-read.)
      expect(log.lastWhere((e) => e.startsWith('setPosition')),
          'setPosition:100.0,25.0');
      expect(log, contains('setSize:1280.0x${service.getCollapsedHeight()}'));
    });

    test('expanded: refresh from the controller collapses first', () async {
      await controller.expand();

      await controller.refreshPlacement();

      expect(controller.state, StripState.collapsedShown);
      expect(log.last, startsWith('setSize:1920.0x'));
      expect(log.last, 'setSize:1920.0x${service.getCollapsedHeight()}');
    });

    test('hidden stays a mini pill on the re-read display', () async {
      await controller.hide();
      probe.displays = [_d(width: 1280, x: 100)];
      log.clear();

      await controller.refreshPlacement();

      expect(controller.state, StripState.hidden);
      expect(log, contains('setPosition:100.0,25.0'));
      expect(log.where((e) => e.startsWith('setSize:1280')), isEmpty);
    });

    test('concurrent reasserts never overlap', () async {
      gate = Completer<void>();

      final first = service.reassertAppBar();
      final second = service.reassertAppBar();
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(log.where((e) => e.startsWith('setPosition')), hasLength(1),
          reason: 'the second waits for the first to finish');

      gate!.complete();
      await Future.wait([first, second]);
    });
  });
}
