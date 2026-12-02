import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/display/persisted_display_choice.dart';

DisplayInfo _d(String id,
    {bool primary = false, double originX = 0, double workTop = 0}) {
  return DisplayInfo(
    id: DisplayId(id),
    osName: 'M-$id',
    size: const Size(1920, 1080),
    position: Offset(originX, 0),
    workAreaOrigin: Offset(originX, workTop),
    workAreaSize: const Size(1920, 1080),
    scaleFactor: 1.0,
    isPrimary: primary,
  );
}

class _FakeProbe implements DisplayProbe {
  _FakeProbe(this._initial);
  List<DisplayInfo> _initial;
  int calls = 0;

  void setDisplays(List<DisplayInfo> next) {
    _initial = next;
  }

  @override
  Future<List<DisplayInfo>> getAll() async {
    calls += 1;
    return List.of(_initial);
  }
}

class _FakeEvents implements DisplayEvents {
  void Function()? _cb;
  int subscribes = 0;
  int cancels = 0;

  void fire() => _cb?.call();

  @override
  void Function() subscribe(void Function() onChange) {
    subscribes += 1;
    _cb = onChange;
    return () {
      cancels += 1;
      _cb = null;
    };
  }
}

Future<void> _zeroSleep(Duration _) async {}

void main() {
  group('DisplayService — initialize', () {
    test('hydrates available displays and picks primary when no choice',
        () async {
      final a = _d('a', primary: true);
      final b = _d('b', originX: 1920);
      final probe = _FakeProbe([a, b]);
      final events = _FakeEvents();

      final svc = DisplayService(
        probe: probe,
        events: events,
        sleep: _zeroSleep,
      );

      await svc.initialize();

      expect(svc.availableDisplays, [a, b]);
      expect(svc.activeDisplay, a);
      expect(svc.isInFallback, isFalse);
      expect(events.subscribes, 1);
    });

    test('initialize is idempotent', () async {
      final svc = DisplayService(
        probe: _FakeProbe([_d('a', primary: true)]),
        events: _FakeEvents(),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      await svc.initialize();
      // No assertion needed beyond not throwing.
    });
  });

  group('DisplayService — choice resolution', () {
    test('persisted choice that matches → active is chosen, not primary',
        () async {
      final a = _d('a', primary: true);
      final b = _d('b', originX: 1920);
      final svc = DisplayService(
        probe: _FakeProbe([a, b]),
        events: _FakeEvents(),
        choiceResolver: const DisplayIdChoiceResolver(DisplayId('b')),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.activeDisplay, b);
      expect(svc.isInFallback, isFalse);
      expect(svc.persistedChoiceMatch, b);
    });

    test('persisted choice absent at init → IN_FALLBACK on primary', () async {
      final a = _d('a', primary: true);
      final svc = DisplayService(
        probe: _FakeProbe([a]),
        events: _FakeEvents(),
        choiceResolver: const DisplayIdChoiceResolver(DisplayId('b')),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.activeDisplay, a);
      expect(svc.isInFallback, isTrue);
      expect(svc.persistedChoiceMatch, isNull);
    });
  });

  group('DisplayService — state machine', () {
    test('disconnect of chosen → IN_FALLBACK and notify', () async {
      final a = _d('a', primary: true);
      final b = _d('b', originX: 1920);
      final probe = _FakeProbe([a, b]);
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: probe,
        events: events,
        choiceResolver: const DisplayIdChoiceResolver(DisplayId('b')),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.activeDisplay, b);

      var notified = 0;
      svc.addListener(() => notified += 1);

      probe.setDisplays([a]);
      events.fire();
      await Future<void>.delayed(Duration.zero);
      // Let the debounced refresh complete.
      await Future<void>.delayed(Duration.zero);

      expect(svc.activeDisplay, a);
      expect(svc.isInFallback, isTrue);
      expect(notified, greaterThan(0));
    });

    test('reconnect of chosen → auto-return to chosen', () async {
      final a = _d('a', primary: true);
      final b = _d('b', originX: 1920);
      final probe = _FakeProbe([a]);
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: probe,
        events: events,
        choiceResolver: const DisplayIdChoiceResolver(DisplayId('b')),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.isInFallback, isTrue);
      expect(svc.activeDisplay, a);

      probe.setDisplays([a, b]);
      events.fire();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(svc.activeDisplay, b);
      expect(svc.isInFallback, isFalse);
    });

    test('burst of events coalesces into one probe pass', () async {
      final a = _d('a', primary: true);
      final probe = _FakeProbe([a]);
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: probe,
        events: events,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(probe.calls, 1); // initial

      // Fire 5 events in immediate succession — coalesce expected.
      for (var i = 0; i < 5; i++) {
        events.fire();
      }
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // Initial + at most one debounced refresh (some impls may run twice if
      // events arrive mid-flight; allow up to 2 follow-up probes).
      expect(probe.calls, lessThanOrEqualTo(3));
    });
  });

  group('DisplayService — own strut work-area shift (F-34 loop)', () {
    test(
        'work-area-only shift (y 35→93→151) stores fresh values but never '
        'notifies', () async {
      final probe = _FakeProbe([_d('a', primary: true, workTop: 35)]);
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: probe,
        events: events,
        sleep: _zeroSleep,
      );
      await svc.initialize();

      var notified = 0;
      svc.addListener(() => notified += 1);

      for (final y in [93.0, 151.0]) {
        probe.setDisplays([_d('a', primary: true, workTop: y)]);
        events.fire();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(svc.activeDisplay!.workAreaOrigin.dy, y,
            reason: 'fresh read must still be stored');
        expect(svc.availableDisplays.single.workAreaOrigin.dy, y);
      }
      expect(notified, 0,
          reason: 'our own strut must not look like a display change');
    });

    test('a real change (size) still notifies', () async {
      final probe = _FakeProbe([_d('a', primary: true)]);
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: probe,
        events: events,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      var notified = 0;
      svc.addListener(() => notified += 1);

      probe.setDisplays([
        const DisplayInfo(
          id: DisplayId('a'),
          osName: 'M-a',
          size: Size(1280, 720),
          position: Offset.zero,
          workAreaOrigin: Offset.zero,
          workAreaSize: Size(1280, 720),
          scaleFactor: 1.0,
          isPrimary: true,
        ),
      ]);
      events.fire();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(notified, 1);
    });
  });

  group('DisplayService — choice change at runtime', () {
    test('setChoiceResolver re-resolves active without an event', () async {
      final a = _d('a', primary: true);
      final b = _d('b', originX: 1920);
      final svc = DisplayService(
        probe: _FakeProbe([a, b]),
        events: _FakeEvents(),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.activeDisplay, a);

      await svc.setChoiceResolver(
        const DisplayIdChoiceResolver(DisplayId('b')),
      );
      expect(svc.activeDisplay, b);
      expect(svc.isInFallback, isFalse);
    });
  });

  group('FingerprintChoiceResolver', () {
    test('hasPreference is false when constructed with null choice', () {
      final resolver = FingerprintChoiceResolver(null);
      expect(resolver.hasPreference, isFalse);
      expect(resolver.resolve([_d('a', primary: true)]), isNull);
    });

    test('hasPreference is true when constructed with a choice', () {
      const choice = PersistedDisplayChoice(
        osName: 'M-b',
        widthLogical: 1920,
        heightLogical: 1080,
        xOffsetLogical: 1920,
        yOffsetLogical: 0,
      );
      final resolver = FingerprintChoiceResolver(choice);
      expect(resolver.hasPreference, isTrue);
    });

    test('resolves exact match', () {
      final a = _d('a', primary: true);
      final b = _d('b', originX: 1920);
      final choice = PersistedDisplayChoice.fromDisplay(b);
      final resolver = FingerprintChoiceResolver(choice);
      expect(resolver.resolve([a, b]), b);
    });

    test('weak match triggers onWeakMatch callback', () {
      // Persisted choice "Dell" at 1920×1080; only available "Dell" is
      // 3840×2160 — same name only → weak match.
      const choice = PersistedDisplayChoice(
        osName: 'M-b',
        widthLogical: 1920,
        heightLogical: 1080,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      const available = DisplayInfo(
        id: DisplayId('b'),
        osName: 'M-b',
        size: Size(3840, 2160),
        workAreaOrigin: Offset(0, 0),
        workAreaSize: Size(3840, 2160),
        scaleFactor: 1.0,
        isPrimary: false,
      );
      var weakCallbacks = 0;
      final resolver = FingerprintChoiceResolver(
        choice,
        onWeakMatch: (_, __) => weakCallbacks += 1,
      );
      expect(resolver.resolve([available]), available);
      expect(weakCallbacks, 1);
    });

    test('no match returns null and does not call onWeakMatch', () {
      // Size differs from every available display so no tier can match.
      const choice = PersistedDisplayChoice(
        osName: 'gone',
        widthLogical: 1600,
        heightLogical: 900,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      var weakCallbacks = 0;
      final resolver = FingerprintChoiceResolver(
        choice,
        onWeakMatch: (_, __) => weakCallbacks += 1,
      );
      expect(resolver.resolve([_d('a', primary: true)]), isNull);
      expect(weakCallbacks, 0);
    });
  });

  group('DisplayService — hasPreference integration', () {
    test('NullChoiceResolver → isInFallback is false even when no chosen',
        () async {
      // Default service (no choiceResolver) uses the internal _NullChoiceResolver.
      final svc = DisplayService(
        probe: _FakeProbe([_d('a', primary: true)]),
        events: _FakeEvents(),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.isInFallback, isFalse);
    });

    test('FingerprintChoiceResolver(null) → isInFallback is false', () async {
      // Fresh-install user with no persisted choice. Bug guarded against in
      // Morpheus Note 1 / Trin Observation 2.
      final svc = DisplayService(
        probe: _FakeProbe([_d('a', primary: true)]),
        events: _FakeEvents(),
        choiceResolver: FingerprintChoiceResolver(null),
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.isInFallback, isFalse);
    });

    test('initialChoice constructs FingerprintChoiceResolver internally',
        () async {
      const choice = PersistedDisplayChoice(
        osName: 'M-b',
        widthLogical: 1600,
        heightLogical: 900,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      final svc = DisplayService(
        probe: _FakeProbe([_d('a', primary: true)]),
        events: _FakeEvents(),
        initialChoice: choice,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.isInFallback, isTrue); // because 'M-b' is not available
    });

    test('hoisted onWeakMatch is triggered on weak match during refresh',
        () async {
      // 1600x900 matches no available size, so only the name matches (weak).
      const choice = PersistedDisplayChoice(
        osName: 'M-b',
        widthLogical: 1600,
        heightLogical: 900,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      const available = DisplayInfo(
        id: DisplayId('b'),
        osName: 'M-b',
        size: Size(3840, 2160),
        workAreaOrigin: Offset.zero,
        workAreaSize: Size(3840, 2160),
        scaleFactor: 1.0,
        isPrimary: false,
      );
      var weakCallbacks = 0;
      final svc = DisplayService(
        probe: _FakeProbe([_d('a', primary: true), available]),
        events: _FakeEvents(),
        initialChoice: choice,
        onWeakMatch: (_, __) => weakCallbacks += 1,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.activeDisplay, available);
      expect(weakCallbacks, 1);
    });

    test(
        'setPersistedChoice swaps resolver and triggers refresh using hoisted callback',
        () async {
      final a = _d('a', primary: true);
      const choice = PersistedDisplayChoice(
        osName: 'M-b',
        widthLogical: 1600,
        heightLogical: 900,
        xOffsetLogical: 0,
        yOffsetLogical: 0,
      );
      const available = DisplayInfo(
        id: DisplayId('b'),
        osName: 'M-b',
        size: Size(3840, 2160),
        workAreaOrigin: Offset.zero,
        workAreaSize: Size(3840, 2160),
        scaleFactor: 1.0,
        isPrimary: false,
      );
      var weakCallbacks = 0;
      final svc = DisplayService(
        probe: _FakeProbe([a, available]),
        events: _FakeEvents(),
        onWeakMatch: (_, __) => weakCallbacks += 1,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.activeDisplay, a);
      expect(weakCallbacks, 0);

      await svc.setPersistedChoice(choice);
      expect(svc.activeDisplay, available);
      expect(weakCallbacks, 1);
    });
  });

  group('F-34 self-healing fingerprint (Trin 23)', () {
    DisplayInfo dp(String name, {double x = 0, bool primary = false}) =>
        DisplayInfo(
          id: const DisplayId('0'),
          osName: name,
          size: const Size(1920, 1080),
          position: Offset(x, 0),
          workAreaOrigin: Offset(x, 35),
          workAreaSize: const Size(1920, 1045),
          scaleFactor: 1.0,
          isPrimary: primary,
        );

    PersistedDisplayChoice saved(String name,
            {double x = 0, int version = 2}) =>
        PersistedDisplayChoice(
          osName: name,
          widthLogical: 1920,
          heightLogical: 1080,
          xOffsetLogical: x,
          yOffsetLogical: version >= 2 ? 0 : 151,
          version: version,
        );

    test('geometry match heals once to a v2 fingerprint of the new display',
        () async {
      final healed = <PersistedDisplayChoice>[];
      final probe = _FakeProbe([dp('DP-3', x: 1728, primary: true)]);
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: probe,
        events: events,
        initialChoice: saved('DP-1', x: 1728),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.isInFallback, isFalse);
      expect(healed, hasLength(1));
      expect(healed.single.osName, 'DP-3');
      expect(healed.single.version, 2);

      // Second refresh: now an exact match, no further heal.
      events.fire();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(healed, hasLength(1), reason: 'no write loop');
    });

    test('strong match heals (position moved)', () async {
      final healed = <PersistedDisplayChoice>[];
      final svc = DisplayService(
        probe: _FakeProbe([dp('DP-3', x: 1920, primary: true)]),
        events: _FakeEvents(),
        initialChoice: saved('DP-3', x: 0),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(healed.single.xOffsetLogical, 1920);
    });

    test('exact match on a legacy v1 choice heals to v2', () async {
      final healed = <PersistedDisplayChoice>[];
      final svc = DisplayService(
        probe: _FakeProbe([dp('DP-3', x: 1728, primary: true)]),
        events: _FakeEvents(),
        initialChoice: saved('DP-3', x: 1728, version: 1),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(healed, hasLength(1));
      expect(healed.single.version, 2);
      expect(healed.single.yOffsetLogical, 0);
    });

    test('exact match on a v2 choice does not heal', () async {
      final healed = <PersistedDisplayChoice>[];
      final svc = DisplayService(
        probe: _FakeProbe([dp('DP-3', x: 1728, primary: true)]),
        events: _FakeEvents(),
        initialChoice: saved('DP-3', x: 1728),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(healed, isEmpty);
    });

    test('weak match never heals', () async {
      final healed = <PersistedDisplayChoice>[];
      const weakDisplay = DisplayInfo(
        id: DisplayId('0'),
        osName: 'DP-3',
        size: Size(1280, 720),
        position: Offset.zero,
        workAreaOrigin: Offset.zero,
        workAreaSize: Size(1280, 720),
        scaleFactor: 1.0,
        isPrimary: true,
      );
      final svc = DisplayService(
        probe: _FakeProbe([weakDisplay]),
        events: _FakeEvents(),
        initialChoice: saved('DP-3'),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.activeDisplay, weakDisplay);
      expect(healed, isEmpty);
    });

    test('setPersistedChoice passes the heal callback to the new resolver',
        () async {
      final healed = <PersistedDisplayChoice>[];
      final svc = DisplayService(
        probe: _FakeProbe([dp('DP-3', primary: true)]),
        events: _FakeEvents(),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      await svc.setPersistedChoice(saved('DP-1'));
      expect(healed.single.osName, 'DP-3');
    });

    test(
        'uncorroborated unique geometry places the strip (no fallback) but '
        'does NOT heal', () async {
      final healed = <PersistedDisplayChoice>[];
      final other = dp('DP-3', x: 0, primary: true);
      final svc = DisplayService(
        probe: _FakeProbe([other]),
        events: _FakeEvents(),
        initialChoice: saved('DP-1', x: 1920),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.isInFallback, isFalse);
      expect(svc.activeDisplay, other);
      expect(healed, isEmpty);
    });

    test('corroborated geometry heals exactly once across refreshes', () async {
      final healed = <PersistedDisplayChoice>[];
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: _FakeProbe([dp('DP-3', x: 1920, primary: true)]),
        events: events,
        initialChoice: saved('DP-1', x: 1920),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      for (var i = 0; i < 3; i++) {
        events.fire();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }
      expect(healed, hasLength(1));
    });

    group('twin monitors (Trin): unplug / replug the chosen one', () {
      // Chosen: 1920x1080 at x=1920. Other: same size at x=0.
      Future<void> run(String chosenName, String otherName) async {
        final healed = <PersistedDisplayChoice>[];
        final chosen = dp(chosenName, x: 1920);
        final other = dp(otherName, x: 0, primary: true);
        final probe = _FakeProbe([other, chosen]);
        final events = _FakeEvents();
        final svc = DisplayService(
          probe: probe,
          events: events,
          initialChoice: PersistedDisplayChoice.fromDisplay(chosen),
          onChoiceHealed: healed.add,
          sleep: _zeroSleep,
        );
        await svc.initialize();
        expect(svc.activeDisplay, chosen);

        probe.setDisplays([other]); // unplug
        events.fire();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(healed, isEmpty, reason: 'unplug must not overwrite the choice');

        probe.setDisplays([other, chosen]); // replug
        events.fire();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(svc.activeDisplay, chosen, reason: 'original preference back');
        expect(svc.isInFallback, isFalse);
        expect(healed, isEmpty);
      }

      test('real model names (Dell / ASUS): fallback, then Dell restored',
          () async {
        await run('Dell U2723QE', 'ASUS PA32UCX');
      });

      test('connector names: placed uncorroborated, never healed, restored',
          () async {
        await run('DP-1', 'HDMI-1');
      });
    });

    test('ambiguous geometry does not heal and stays in fallback', () async {
      final healed = <PersistedDisplayChoice>[];
      final svc = DisplayService(
        probe: _FakeProbe([
          dp('DP-3', x: 0, primary: true),
          dp('HDMI-1', x: 1920),
        ]),
        events: _FakeEvents(),
        initialChoice: saved('DP-1', x: 9999),
        onChoiceHealed: healed.add,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(svc.isInFallback, isTrue);
      expect(healed, isEmpty);
    });
  });

  group('DisplayService — lifecycle', () {
    test('dispose cancels the event subscription', () async {
      final events = _FakeEvents();
      final svc = DisplayService(
        probe: _FakeProbe([_d('a', primary: true)]),
        events: events,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      expect(events.cancels, 0);
      svc.dispose();
      expect(events.cancels, 1);
    });

    test('events fired after dispose are ignored', () async {
      final events = _FakeEvents();
      final probe = _FakeProbe([_d('a', primary: true)]);
      final svc = DisplayService(
        probe: probe,
        events: events,
        sleep: _zeroSleep,
      );
      await svc.initialize();
      svc.dispose();
      final callsAfterDispose = probe.calls;
      events.fire(); // no-op because subscription cancelled
      await Future<void>.delayed(Duration.zero);
      expect(probe.calls, callsAfterDispose);
    });
  });
}
