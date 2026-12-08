import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/window/request_result.dart';
import 'package:happening/core/window/strip_controller.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/strip_visibility_port.dart';
import 'package:happening/core/window/window_service.dart';

// Reuse the generated mocks from the WindowService suite.
import 'window_service_test.mocks.dart';

class _StubProbe implements DisplayProbe {
  @override
  Future<List<DisplayInfo>> getAll() async => const [];
}

class _StubEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) => () {};
}

/// WindowService whose transitions are recorded and (optionally) held open, so
/// the controller's serialisation/last-wins behaviour can be observed. The
/// controller dispatches `→hidden` to [hideStrip], `hidden→shown` to [showStrip],
/// and `shown→shown` to [applyState]; all three record their target state so the
/// observed sequence reflects the logical transitions regardless of the path.
class _FakeWindowService extends WindowService {
  _FakeWindowService({
    required super.windowManager,
    required super.displayService,
  });

  final List<StripState> applied = [];
  Completer<void>? blockOn;
  bool failNext = false;

  Future<void> _record(StripState state) async {
    if (blockOn != null) await blockOn!.future;
    if (failNext) {
      failNext = false;
      throw StateError('apply failed');
    }
    applied.add(state);
  }

  @override
  Future<void> applyState(StripState state) => _record(state);

  @override
  Future<void> hideStrip() => _record(StripState.hidden);

  @override
  Future<void> showStrip() => _record(StripState.collapsedShown);

  /// States applied before each re-placement.
  final List<List<StripState>> reasserts = [];
  Completer<void>? reassertBlock;
  Object? reassertError;

  @override
  Future<void> reassertAppBar() async {
    reasserts.add(List.of(applied));
    await reassertBlock?.future;
    if (reassertError != null) throw reassertError!;
  }
}

class _OrderedWindowService extends _FakeWindowService {
  _OrderedWindowService({
    required super.windowManager,
    required super.displayService,
    required this.events,
  });

  final List<String> events;

  @override
  Future<void> applyState(StripState state) async {
    await super.applyState(state);
    events.add('apply:${state.name}');
  }

  @override
  Future<void> hideStrip() async {
    await super.hideStrip();
    events.add('apply:${StripState.hidden.name}');
  }

  @override
  Future<void> showStrip() async {
    await super.showStrip();
    events.add('apply:${StripState.collapsedShown.name}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeWindowService windowService;
  late StripController controller;

  setUp(() async {
    final displayService = DisplayService(
      probe: _StubProbe(),
      events: _StubEvents(),
      sleep: (_) async {},
    );
    await displayService.initialize();

    windowService = _FakeWindowService(
      windowManager: MockWindowManager(),
      displayService: displayService,
    );
    controller = StripController(
      windowService: windowService,
      hoverCollapseDelay: const Duration(milliseconds: 30),
    );
  });

  tearDown(() => controller.dispose());

  group('mini footprint', () {
    test('shown intent only stores the allocation for a later hide', () async {
      await controller.updateMiniFootprint(15, 300);
      expect(windowService.getMiniWidth(15), 300);
      expect(windowService.applied, isEmpty);
    });

    test('hidden intent reapplies once per effective width change', () async {
      await controller.hide();
      windowService.applied.clear();
      await controller.updateMiniFootprint(15, 300);
      await controller.updateMiniFootprint(15, 300);
      expect(windowService.applied, [StripState.hidden]);
    });

    test('a newer show is never followed by an obsolete hidden reapply',
        () async {
      await controller.hide();
      final show = controller.show();
      await controller.updateMiniFootprint(15, 300);
      await show;
      expect(controller.state, StripState.collapsedShown);
      expect(windowService.applied.last, StripState.collapsedShown);
    });

    test('never narrows below the original formula or crosses fonts', () {
      expect(windowService.setMiniFootprint(15, 100), isFalse);
      expect(windowService.getMiniWidth(15), 15 * 9 + 70);
      expect(windowService.setMiniFootprint(15, 300), isTrue);
      expect(windowService.getMiniWidth(22), 22 * 9 + 70);
      expect(windowService.setMiniFootprint(15, double.nan), isFalse);
      expect(windowService.getMiniWidth(15), 300);
    });
  });

  group('refreshPlacement (refresh button)', () {
    testWidgets(
        '20s refresh timeout rejects retry until its raw attempt drains',
        (tester) async {
      controller.dispose();
      var elapsed = Duration.zero;
      controller =
          StripController(windowService: windowService, elapsed: () => elapsed);
      await controller.hide();
      final release = Completer<void>();
      windowService.reassertBlock = release;
      final refresh = controller.refreshPlacement();
      elapsed = const Duration(seconds: 20);
      await tester.pump(elapsed);
      expect((await refresh).failure, RequestFailure.deadline);
      expect((await controller.refreshPlacement()).failure,
          RequestFailure.unavailable);
      expect(windowService.reasserts, hasLength(1));
      windowService.reassertBlock = null;
      release.complete();
      await tester.pump();
      expect((await controller.refreshPlacement()).status,
          RequestStatus.completed);
      expect(windowService.reasserts, hasLength(2));
      expect(controller.state, StripState.hidden);
    });

    testWidgets('timed-out refresh collapse cannot start a late placement',
        (tester) async {
      controller.dispose();
      var elapsed = Duration.zero;
      controller =
          StripController(windowService: windowService, elapsed: () => elapsed);
      await controller.expand();
      final release = Completer<void>();
      windowService.blockOn = release;
      final refresh = controller.refreshPlacement();
      elapsed = const Duration(seconds: 20);
      await tester.pump(elapsed);
      expect((await refresh).failure, RequestFailure.deadline);
      windowService.blockOn = null;
      release.complete();
      await tester.pump();
      expect(windowService.reasserts, isEmpty);
      expect(controller.state, StripState.expandedShown);
    });

    test('failed collapse stops placement and the same refresh can retry',
        () async {
      await controller.expand();
      windowService.failNext = true;
      final failed = await controller.refreshPlacement();
      expect(failed.status, RequestStatus.failed);
      expect(windowService.reasserts, isEmpty);
      expect(controller.state, StripState.expandedShown);
      expect((await controller.refreshPlacement()).status,
          RequestStatus.completed);
      expect(windowService.reasserts, hasLength(1));
    });

    test('placement preserves a typed reapply failure for the caller',
        () async {
      const failure = RequestResult(RequestStatus.failed,
          requestId: 42, failure: RequestFailure.deadline);
      windowService.reassertError = const RequestSettlementException(failure);
      final result = await controller.refreshPlacement();
      expect(result.status, failure.status);
      expect(result.failure, failure.failure);
      windowService.reassertError = null;
      expect((await controller.refreshPlacement()).status,
          RequestStatus.completed);
    });

    test('collapses through the gate BEFORE re-placing', () async {
      await controller.expand();
      windowService.applied.clear();

      await controller.refreshPlacement();

      expect(windowService.reasserts, [
        [StripState.collapsedShown]
      ]);
      expect(controller.state, StripState.collapsedShown);
    });

    test('waits for an in-flight collapse before re-placing', () async {
      await controller.expand();
      windowService.applied.clear();
      final release = Completer<void>();
      windowService.blockOn = release;

      final collapsing = controller.collapse();
      await Future<void>.delayed(Duration.zero);
      final refresh = controller.refreshPlacement();
      await Future<void>.delayed(Duration.zero);
      expect(windowService.reasserts, isEmpty);

      windowService.blockOn = null;
      release.complete();
      await Future.wait([collapsing, refresh]);
      expect(windowService.reasserts, hasLength(1));
    });

    test('a double click shares one re-placement', () async {
      final release = Completer<void>();
      windowService.reassertBlock = release;

      final first = controller.refreshPlacement();
      await Future<void>.delayed(Duration.zero);
      final second = controller.refreshPlacement();
      release.complete();
      await Future.wait([first, second]);

      expect(windowService.reasserts, hasLength(1));

      await controller.refreshPlacement();
      expect(windowService.reasserts, hasLength(2),
          reason: 'a later click runs again');
    });

    test('while hidden, stays hidden and still re-places', () async {
      await controller.hide();
      windowService.applied.clear();

      await controller.refreshPlacement();

      expect(controller.state, StripState.hidden);
      expect(windowService.applied, isNot(contains(StripState.collapsedShown)));
      expect(windowService.reasserts, hasLength(1));
    });
  });

  test('starts in collapsedShown', () {
    expect(controller.state, StripState.collapsedShown);
  });

  test('expand() applies expandedShown and updates state', () async {
    await controller.expand();

    expect(windowService.applied, [StripState.expandedShown]);
    expect(controller.state, StripState.expandedShown);
  });

  test('hide() applies hidden; show() returns to collapsedShown', () async {
    await controller.hide();
    expect(controller.state, StripState.hidden);

    await controller.show();
    expect(controller.state, StripState.collapsedShown);
    expect(
        windowService.applied, [StripState.hidden, StripState.collapsedShown]);
  });

  test('notifies listeners only when the settled state actually changes',
      () async {
    var notifications = 0;
    controller.addListener(() => notifications++);

    await controller.expand(); // collapsed → expanded : notify
    await controller.expand(); // already expanded : dropped, no notify
    await controller.collapse(); // expanded → collapsed : notify

    expect(notifications, 2);
  });

  test('an obsolete raw apply cannot publish after newer intent', () async {
    final release = Completer<void>();
    windowService.blockOn = release;
    final published = <StripState>[];
    controller.addListener(() => published.add(controller.state));
    final expanding = controller.expand();
    await Future<void>.delayed(Duration.zero);
    final hiding = controller.hide();
    windowService.blockOn = null;
    release.complete();
    await Future.wait([expanding, hiding]);

    expect(published, [StripState.hidden]);
  });

  test('failed expand keeps state and an identical retry executes', () async {
    windowService.failNext = true;
    expect((await controller.expand()).status, RequestStatus.failed);
    expect(controller.state, StripState.collapsedShown);
    expect((await controller.expand()).status, RequestStatus.completed);
    expect(controller.state, StripState.expandedShown);
  });

  testWidgets('timed-out apply cannot publish and raw work stays quarantined',
      (tester) async {
    controller.dispose();
    var elapsed = Duration.zero;
    controller = StripController(
        windowService: windowService,
        requestTimeout: const Duration(seconds: 2),
        elapsed: () => elapsed);
    final release = Completer<void>();
    windowService.blockOn = release;
    final expanding = controller.expand();
    elapsed = const Duration(seconds: 2);
    await tester.pump(elapsed);
    expect((await expanding).failure, RequestFailure.deadline);
    expect(controller.state, StripState.collapsedShown);
    expect((await controller.hide()).failure, RequestFailure.unavailable);
    windowService.blockOn = null;
    release.complete();
    await tester.pump();
    expect(controller.state, StripState.collapsedShown);
    expect((await controller.hide()).status, RequestStatus.completed);
    expect(controller.state, StripState.hidden);
  });

  test('dispose settles active work without a late state notification',
      () async {
    var notifications = 0;
    controller.addListener(() => notifications++);
    final release = Completer<void>();
    windowService.blockOn = release;
    final expanding = controller.expand();
    final retired = controller;
    retired.dispose();
    controller = StripController(windowService: windowService);
    expect((await expanding).status, RequestStatus.disposed);
    windowService.blockOn = null;
    release.complete();
    await Future<void>.delayed(Duration.zero);
    expect(retired.state, StripState.collapsedShown);
    expect(notifications, 0);
  });

  test(
      'last-wins: intermediate transition is superseded while one is in-flight',
      () async {
    // Let the first transition run and settle.
    await controller.collapse();
    windowService.applied.clear();

    // Hold the next apply open, then fire a burst.
    final release = Completer<void>();
    windowService.blockOn = release;

    final fExpand = controller.expand(); // begins running, then blocks
    await Future.delayed(Duration.zero); // let the loop pick it up
    final fHide = controller.hide(); // queued
    final fShow = controller.show(); // supersedes hide (collapsedShown)

    windowService.blockOn = null;
    release.complete();
    await Future.wait([fExpand, fHide, fShow]);

    // expanded ran (was in-flight), hidden was superseded, collapsed ran last.
    expect(windowService.applied,
        [StripState.expandedShown, StripState.collapsedShown]);
    expect(controller.state, StripState.collapsedShown);
  });

  test('reapply() re-applies the current state even when unchanged', () async {
    await controller.expand();
    windowService.applied.clear();

    await controller.reapply();

    expect(windowService.applied, [StripState.expandedShown]);
    expect(controller.state, StripState.expandedShown);
  });

  test('collapse/expand/collapseFromHover are ignored while hidden', () async {
    await controller.hide();
    windowService.applied.clear();

    await controller.collapse();
    await controller.expand();
    await controller.collapseFromHover();

    expect(windowService.applied, isEmpty);
    expect(controller.state, StripState.hidden);

    await controller.show();
    expect(controller.state, StripState.collapsedShown);
  });

  group('collapseFromHover', () {
    testWidgets('the 20s deadline includes the hover grace period',
        (tester) async {
      controller.dispose();
      var elapsed = Duration.zero;
      controller =
          StripController(windowService: windowService, elapsed: () => elapsed);
      await controller.expand();
      final release = Completer<void>();
      windowService.blockOn = release;
      final hovering = controller.collapseFromHover();
      elapsed = const Duration(milliseconds: 250);
      await tester.pump(elapsed);
      elapsed = const Duration(seconds: 20);
      await tester.pump(const Duration(milliseconds: 19750));
      expect((await hovering).failure, RequestFailure.deadline);
      expect(controller.state, StripState.expandedShown);
      windowService.blockOn = null;
      release.complete();
      await tester.pump();
      expect(controller.state, StripState.expandedShown);
    });

    test('defers the expanded → collapsed resize by the grace period',
        () async {
      await controller.expand();
      windowService.applied.clear();

      final done = controller.collapseFromHover();
      await Future.delayed(const Duration(milliseconds: 10));
      expect(windowService.applied, isEmpty);

      await done;
      expect(windowService.applied, [StripState.collapsedShown]);
      expect(controller.state, StripState.collapsedShown);
    });

    test('re-expanding within the grace period cancels the collapse', () async {
      await controller.expand();
      windowService.applied.clear();

      final done = controller.collapseFromHover();
      await controller.expand();
      await done; // superseded → completes without applying
      await Future.delayed(const Duration(milliseconds: 50));

      expect(windowService.applied, isEmpty);
      expect(controller.state, StripState.expandedShown);
    });

    test('repeated hover calls do not restart the grace period', () async {
      await controller.expand();
      windowService.applied.clear();

      final first = controller.collapseFromHover();
      await Future.delayed(const Duration(milliseconds: 20));
      final second = controller.collapseFromHover();
      await Future.wait([first, second]);

      expect(windowService.applied, [StripState.collapsedShown]);
    });

    test('explicit collapse() stays immediate and cancels a pending one',
        () async {
      await controller.expand();
      windowService.applied.clear();

      final hover = controller.collapseFromHover();
      await controller.collapse();
      await hover;
      await Future.delayed(const Duration(milliseconds: 50));

      expect(windowService.applied, [StripState.collapsedShown]);
    });

    testWidgets(
        'default hoverCollapseDelay is 250ms (holds at 249ms, collapses at 250ms)',
        (tester) async {
      final defaultController = StripController(windowService: windowService);
      addTearDown(defaultController.dispose);
      expect(defaultController.hoverCollapseDelay,
          const Duration(milliseconds: 250));

      await defaultController.expand();
      windowService.applied.clear();

      final pending = defaultController.collapseFromHover();
      await tester.pump(const Duration(milliseconds: 249));
      expect(windowService.applied, isEmpty);

      await tester.pump(const Duration(milliseconds: 1));
      expect((await pending).status, RequestStatus.completed);
      expect(windowService.applied, [StripState.collapsedShown]);
    });
  });

  group('hideStrip / showStrip orchestration via StripVisibilityPort', () {
    late List<String> events;
    late _OrderedWindowService orderedWindowService;
    late bool mounted;
    late bool sentToBack;
    late StripController orchestrated;

    setUp(() async {
      events = [];
      final displayService = DisplayService(
        probe: _StubProbe(),
        events: _StubEvents(),
        sleep: (_) async {},
      );
      await displayService.initialize();
      orderedWindowService = _OrderedWindowService(
        windowManager: MockWindowManager(),
        displayService: displayService,
        events: events,
      );
      mounted = true;
      sentToBack = false;
      orchestrated = StripController(
        windowService: orderedWindowService,
        visibilityPort: StripVisibilityPort(
          isMounted: () => mounted,
          isSentToBack: () => sentToBack,
          restoreToFront: () async {
            sentToBack = false;
            events.add('restoreToFront');
          },
          sendToBack: () async {
            sentToBack = true;
            events.add('sendToBack');
          },
          prepareHideCollapse: () => events.add('prepareHideCollapse'),
          prepareShowContent: () => events.add('prepareShowContent'),
          animateToHidden: () async => events.add('animateToHidden'),
          animateToShown: () async => events.add('animateToShown'),
        ),
      );
    });

    tearDown(() => orchestrated.dispose());

    test('sequences hideStrip and showStrip with pre-hide z-order restoration',
        () async {
      await orchestrated.expand();
      events.clear();
      sentToBack = true;
      var lastMini = orchestrated.isMiniRendered;
      orchestrated.addListener(() {
        if (orchestrated.isMiniRendered != lastMini) {
          lastMini = orchestrated.isMiniRendered;
          events.add('mini=$lastMini');
        }
      });

      final hidden = await orchestrated.hideStrip();
      expect(hidden.isCompleted, isTrue);
      expect(orchestrated.isMiniRendered, isTrue);
      expect(orchestrated.state, StripState.hidden);
      expect(events, [
        'restoreToFront',
        'prepareHideCollapse',
        'apply:collapsedShown',
        'mini=true',
        'animateToHidden',
        'apply:hidden',
      ]);

      events.clear();
      final shown = await orchestrated.showStrip();
      expect(shown.isCompleted, isTrue);
      expect(orchestrated.isMiniRendered, isFalse);
      expect(orchestrated.state, StripState.collapsedShown);
      expect(sentToBack, isTrue);
      expect(events, [
        'prepareShowContent',
        'apply:collapsedShown',
        'animateToShown',
        'mini=false',
        'sendToBack',
      ]);
    });

    test('aborts hideStrip when pre-hide collapse fails without switching mini',
        () async {
      await orchestrated.expand();
      events.clear();
      orderedWindowService.failNext = true;

      final result = await orchestrated.hideStrip();
      expect(result.isCompleted, isFalse);
      expect(orchestrated.isMiniRendered, isFalse);
      expect(events, ['prepareHideCollapse']);
    });

    test(
        'preserves pre-hide sentToBack across failed showStrip until retry succeeds',
        () async {
      sentToBack = true;
      expect((await orchestrated.hideStrip()).isCompleted, isTrue);
      expect(sentToBack, isFalse);

      events.clear();
      orderedWindowService.failNext = true;
      final failed = await orchestrated.showStrip();
      expect(failed.isCompleted, isFalse);
      expect(events, ['prepareShowContent']);
      expect(sentToBack, isFalse);

      events.clear();
      final retried = await orchestrated.showStrip();
      expect(retried.isCompleted, isTrue);
      expect(sentToBack, isTrue);
      expect(events, [
        'prepareShowContent',
        'apply:collapsedShown',
        'animateToShown',
        'sendToBack',
      ]);
    });
  });

  group('Phase 6 — authoritative intent, cancellation, disposal & refresh', () {
    late List<String> events;
    late _OrderedWindowService orderedWindowService;
    late bool mounted;
    late bool sentToBack;
    late Completer<void>? hideAnimBlock;
    late Completer<void>? showAnimBlock;
    late StripController orchestrated;

    setUp(() async {
      events = [];
      final displayService = DisplayService(
        probe: _StubProbe(),
        events: _StubEvents(),
        sleep: (_) async {},
      );
      await displayService.initialize();
      orderedWindowService = _OrderedWindowService(
        windowManager: MockWindowManager(),
        displayService: displayService,
        events: events,
      );
      mounted = true;
      sentToBack = false;
      hideAnimBlock = null;
      showAnimBlock = null;
      orchestrated = StripController(
        windowService: orderedWindowService,
        visibilityPort: StripVisibilityPort(
          isMounted: () => mounted,
          isSentToBack: () => sentToBack,
          restoreToFront: () async {
            sentToBack = false;
            events.add('restoreToFront');
          },
          sendToBack: () async {
            sentToBack = true;
            events.add('sendToBack');
          },
          prepareHideCollapse: () => events.add('prepareHideCollapse'),
          prepareShowContent: () => events.add('prepareShowContent'),
          animateToHidden: () async {
            events.add('animateToHidden:start');
            await hideAnimBlock?.future;
            events.add('animateToHidden:done');
          },
          animateToShown: () async {
            events.add('animateToShown:start');
            await showAnimBlock?.future;
            events.add('animateToShown:done');
          },
          cancelAnimation: () => events.add('cancelAnimation'),
          snapAnimationToState: (s) => events.add('snap:${s.name}'),
        ),
      );
    });

    tearDown(() => orchestrated.dispose());

    test(
        'hideStrip interrupted mid-fade by showStrip settles hide as superseded and does not hide window',
        () async {
      final animGate = Completer<void>();
      hideAnimBlock = animGate;

      final hideFuture = orchestrated.hideStrip();
      await Future<void>.delayed(Duration.zero);
      expect(events, contains('animateToHidden:start'));

      final showFuture = orchestrated.showStrip();
      final hideResult = await hideFuture;
      animGate.complete();
      final showResult = await showFuture;

      expect(hideResult.status, RequestStatus.superseded);
      expect(showResult.isCompleted, isTrue);
      expect(orderedWindowService.applied, isNot(contains(StripState.hidden)));
      expect(orchestrated.state, StripState.collapsedShown);
      expect(orchestrated.shouldRenderMini, isFalse);
      expect(events, contains('cancelAnimation'));
    });

    test(
        'showStrip interrupted mid-fade by hideStrip settles show as superseded and preserves pre-hide sentToBack',
        () async {
      sentToBack = true;
      expect((await orchestrated.hideStrip()).isCompleted, isTrue);
      expect(sentToBack, isFalse);

      events.clear();
      final showGate = Completer<void>();
      showAnimBlock = showGate;
      final showFuture = orchestrated.showStrip();
      await Future<void>.delayed(Duration.zero);
      expect(events, contains('animateToShown:start'));

      showAnimBlock = null;
      final hideFuture = orchestrated.hideStrip();
      final interruptedShow = await showFuture;
      showGate.complete();
      final hideResult = await hideFuture;

      expect(interruptedShow.status, RequestStatus.superseded);
      expect(hideResult.isCompleted, isTrue);
      expect(events, isNot(contains('sendToBack')));
      expect(sentToBack, isFalse);
      expect(orchestrated.state, StripState.hidden);

      final finalShow = await orchestrated.showStrip();
      expect(finalShow.isCompleted, isTrue);
      expect(sentToBack, isTrue);
    });

    test(
        'dispose during in-flight animation settles waiter immediately without late hide or notifications',
        () async {
      final animGate = Completer<void>();
      hideAnimBlock = animGate;
      var postDisposeNotifications = 0;

      final hideFuture = orchestrated.hideStrip();
      await Future<void>.delayed(Duration.zero);
      orchestrated.addListener(() => postDisposeNotifications++);

      orchestrated.dispose();
      final result =
          await hideFuture.timeout(const Duration(milliseconds: 200));
      expect(result.status, RequestStatus.disposed);

      animGate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(orderedWindowService.applied, isNot(contains(StripState.hidden)));
      expect(postDisposeNotifications, 0);
    });

    test(
        'refreshPlacement waits for in-flight showStrip instead of superseding show()',
        () async {
      await orchestrated.hideStrip();
      orderedWindowService.applied.clear();
      orderedWindowService.reasserts.clear();

      final applyGate = Completer<void>();
      orderedWindowService.blockOn = applyGate;

      final showFuture = orchestrated.showStrip();
      await Future<void>.delayed(Duration.zero);
      final refreshFuture = orchestrated.refreshPlacement();
      await Future<void>.delayed(Duration.zero);

      expect(orderedWindowService.reasserts, isEmpty);
      orderedWindowService.blockOn = null;
      applyGate.complete();

      final showResult = await showFuture;
      final refreshResult = await refreshFuture;
      expect(showResult.isCompleted, isTrue);
      expect(refreshResult.isCompleted, isTrue);
      expect(orderedWindowService.reasserts, hasLength(1));
      expect(orchestrated.state, StripState.collapsedShown);
    });

    test('refreshPlacement waits for in-flight hideStrip fade and stays hidden',
        () async {
      final animGate = Completer<void>();
      hideAnimBlock = animGate;
      orderedWindowService.applied.clear();
      orderedWindowService.reasserts.clear();

      final hideFuture = orchestrated.hideStrip();
      await Future<void>.delayed(Duration.zero);
      final refreshFuture = orchestrated.refreshPlacement();
      await Future<void>.delayed(Duration.zero);

      expect(orderedWindowService.reasserts, isEmpty);
      animGate.complete();

      final hideResult = await hideFuture;
      final refreshResult = await refreshFuture;
      expect(hideResult.isCompleted, isTrue);
      expect(refreshResult.isCompleted, isTrue);
      expect(orchestrated.state, StripState.hidden);
      expect(orderedWindowService.reasserts, hasLength(1));
      expect(orderedWindowService.applied,
          [StripState.collapsedShown, StripState.hidden]);
    });

    test(
        'failed show() keeps strip hidden so incidental expand() cannot inflate mini pill',
        () async {
      await orchestrated.hideStrip();
      orderedWindowService.applied.clear();
      orderedWindowService.failNext = true;

      final failedShow = await orchestrated.showStrip();
      expect(failedShow.status, RequestStatus.failed);
      expect(orchestrated.state, StripState.hidden);

      final expandResult = await orchestrated.expand();
      expect(expandResult.isCompleted, isFalse);
      expect(orderedWindowService.applied, isEmpty);
      expect(orchestrated.state, StripState.hidden);

      final retryShow = await orchestrated.showStrip();
      expect(retryShow.isCompleted, isTrue);
      expect(orchestrated.state, StripState.collapsedShown);
    });

    test(
        'incidental expand() and collapseFromHover() are ignored while hideStrip fade is in-flight',
        () async {
      await orchestrated.expand();
      orderedWindowService.applied.clear();
      final animGate = Completer<void>();
      hideAnimBlock = animGate;

      final hideFuture = orchestrated.hideStrip();
      await Future<void>.delayed(Duration.zero);

      final expandResult = await orchestrated.expand();
      final hoverCollapse = await orchestrated.collapseFromHover();
      expect(expandResult.status, RequestStatus.superseded);
      expect(hoverCollapse.status, RequestStatus.superseded);

      animGate.complete();
      expect((await hideFuture).isCompleted, isTrue);
      expect(orchestrated.state, StripState.hidden);
      expect(orderedWindowService.applied, [
        StripState.collapsedShown,
        StripState.hidden,
      ]);
    });

    test(
        'failed hide() reverts shouldRenderMini, retains confirmed collapsedShown, and permits retry & hover expand',
        () async {
      await orchestrated.expand();
      await orchestrated.collapse();
      orderedWindowService.applied.clear();
      var animCount = 0;
      StripState? snappedTo;
      final failingHideController = StripController(
        windowService: orderedWindowService,
        visibilityPort: StripVisibilityPort(
          isMounted: () => mounted,
          isSentToBack: () => sentToBack,
          restoreToFront: () async {},
          sendToBack: () async {},
          prepareHideCollapse: () {},
          prepareShowContent: () {},
          animateToHidden: () async {
            animCount++;
            if (animCount == 1) orderedWindowService.failNext = true;
          },
          animateToShown: () async {},
          snapAnimationToState: (s) => snappedTo = s,
        ),
      );
      addTearDown(failingHideController.dispose);

      final failedHide = await failingHideController.hideStrip();
      expect(animCount, 1);
      expect(failedHide.status, RequestStatus.failed);
      expect(failingHideController.state, StripState.collapsedShown);
      expect(failingHideController.presentationState.desiredState,
          StripState.hidden);
      expect(failingHideController.shouldRenderMini, isFalse);
      expect(snappedTo, StripState.collapsedShown);

      // Still-shown strip accepts hover expand, and identical hideStrip retry succeeds.
      expect((await failingHideController.expand()).isCompleted, isTrue);
      expect(failingHideController.state, StripState.expandedShown);
      expect((await failingHideController.hideStrip()).isCompleted, isTrue);
      expect(failingHideController.state, StripState.hidden);
    });

    testWidgets(
        '1s animationTimeout stops hung hideStrip fade, snaps view back, and settles deadline failure',
        (tester) async {
      final neverCompletes = Completer<void>();
      hideAnimBlock = neverCompletes;

      expect(orchestrated.animationTimeout, const Duration(seconds: 1));
      final hideFuture = orchestrated.hideStrip();
      await tester.pump();
      expect(orchestrated.shouldRenderMini, isTrue);

      await tester.pump(const Duration(milliseconds: 999));
      expect(events, isNot(contains('cancelAnimation')));

      await tester.pump(const Duration(milliseconds: 1));
      final result = await hideFuture;
      expect(result.status, RequestStatus.failed);
      expect(result.failure, RequestFailure.deadline);
      expect(orchestrated.state, StripState.collapsedShown);
      expect(orchestrated.shouldRenderMini, isFalse);
      expect(orderedWindowService.applied, isNot(contains(StripState.hidden)));
      expect(events,
          containsAllInOrder(['cancelAnimation', 'snap:collapsedShown']));
    });

    testWidgets(
        '1s animationTimeout stops hung showStrip fade before sendToBack and snaps to collapsedShown',
        (tester) async {
      sentToBack = true;
      expect((await orchestrated.hideStrip()).isCompleted, isTrue);
      events.clear();
      final neverCompletes = Completer<void>();
      showAnimBlock = neverCompletes;

      final showFuture = orchestrated.showStrip();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final result = await showFuture;
      expect(result.status, RequestStatus.failed);
      expect(result.failure, RequestFailure.deadline);
      expect(orchestrated.state, StripState.collapsedShown);
      expect(orchestrated.shouldRenderMini, isFalse);
      expect(events, isNot(contains('sendToBack')));
      expect(events,
          containsAllInOrder(['cancelAnimation', 'snap:collapsedShown']));
    });

    test(
        'native no-op (verifyState returning false) retains confirmed state, preserves desiredState, and retries',
        () async {
      var acceptNative = false;
      StripState? snappedTo;
      final verified = StripController(
        windowService: orderedWindowService,
        verifyState: (_) async => acceptNative,
        visibilityPort: StripVisibilityPort(
          isMounted: () => mounted,
          isSentToBack: () => sentToBack,
          restoreToFront: () async {},
          sendToBack: () async {},
          prepareHideCollapse: () {},
          prepareShowContent: () {},
          animateToHidden: () async {},
          animateToShown: () async {},
          snapAnimationToState: (s) => snappedTo = s,
        ),
      );
      addTearDown(verified.dispose);

      // No-op on expand retains collapsedShown & keeps desiredState=expandedShown.
      final noopExpand = await verified.expand();
      expect(noopExpand.status, RequestStatus.failed);
      expect(verified.state, StripState.collapsedShown);
      expect(verified.presentationState.desiredState, StripState.expandedShown);

      // Identical retry executes once native confirms.
      acceptNative = true;
      expect((await verified.expand()).isCompleted, isTrue);
      expect(verified.state, StripState.expandedShown);

      // Succeed into hidden, then fail showStrip via native no-op.
      expect((await verified.hideStrip()).isCompleted, isTrue);
      expect(verified.state, StripState.hidden);

      acceptNative = false;
      snappedTo = null;
      final noopShow = await verified.showStrip();
      expect(noopShow.status, RequestStatus.failed);
      expect(verified.state, StripState.hidden);
      expect(
          verified.presentationState.desiredState, StripState.collapsedShown);
      expect(verified.shouldRenderMini, isTrue);
      expect(snappedTo, StripState.hidden);

      // Incidental expand still ignored while confirmedState == hidden.
      expect((await verified.expand()).status, RequestStatus.superseded);
      expect(verified.state, StripState.hidden);

      // Retry showStrip succeeds when native accepts.
      acceptNative = true;
      expect((await verified.showStrip()).isCompleted, isTrue);
      expect(verified.state, StripState.collapsedShown);
      expect(verified.shouldRenderMini, isFalse);
    });
  });
}
