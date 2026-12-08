import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/window/async_gate.dart';
import 'package:happening/core/window/request_result.dart';

void main() {
  group('AsyncGate', () {
    testWidgets('an expired submission starts neither handler nor timer',
        (tester) async {
      var runs = 0;
      final gate = AsyncGate<int>((value, context) async => runs++)..start();
      addTearDown(gate.dispose);
      final result = await gate.send(1, remainingBudget: Duration.zero);
      expect(result.failure, RequestFailure.deadline);
      expect(runs, 0);
    });

    test('matching active callers share the eventual failure and request id',
        () async {
      final release = Completer<void>();
      var runs = 0;
      final gate = AsyncGate<int>((value, context) async {
        runs++;
        await release.future;
        throw StateError('handler failed');
      })
        ..start();
      addTearDown(gate.dispose);
      final first = gate.send(1);
      final joined = gate.send(1);
      release.complete();
      final results = await Future.wait([first, joined]);
      expect(runs, 1);
      expect(results.map((r) => r.status), everyElement(RequestStatus.failed));
      expect(results.first.requestId, results.last.requestId);
    });

    test('force while active guarantees another raw run', () async {
      final release = Completer<void>();
      var runs = 0;
      final gate = AsyncGate<int>((value, context) async {
        if (++runs == 1) await release.future;
      })
        ..start();
      addTearDown(gate.dispose);
      final active = gate.send(1);
      final forced = gate.send(1, force: true);
      expect((await active).status, RequestStatus.superseded);
      release.complete();
      expect((await forced).status, RequestStatus.completed);
      expect(runs, 2);
    });

    test('returning to an obsolete active value creates a fresh context',
        () async {
      final release = Completer<void>();
      final contexts = <RequestContext>[];
      final seen = <int>[];
      final gate = AsyncGate<int>((value, context) async {
        contexts.add(context);
        seen.add(value);
        if (contexts.length == 1) await release.future;
      })
        ..start();
      addTearDown(gate.dispose);
      final first = gate.send(1);
      final intermediate = gate.send(2);
      final latest = gate.send(1);
      expect(contexts.single.isCurrent, isFalse);
      expect((await first).status, RequestStatus.superseded);
      expect((await intermediate).status, RequestStatus.superseded);
      release.complete();
      final result = await latest;
      expect(result.status, RequestStatus.completed);
      expect(result.requestId, isNot(contexts.first.requestId));
      expect(seen, [1, 1]);
    });

    test('partial failure invalidates the previous successful cache', () async {
      final seen = <int>[];
      final gate = AsyncGate<int>((value, context) async {
        seen.add(value);
        if (value == 2) throw StateError('partially changed external state');
      })
        ..start();
      addTearDown(gate.dispose);
      await gate.send(1);
      expect((await gate.send(2)).status, RequestStatus.failed);
      await gate.send(1);
      expect(seen, [1, 2, 1]);
    });

    testWidgets('20s timeout fences late work and quarantines raw occupancy',
        (tester) async {
      var elapsed = Duration.zero;
      final release = Completer<void>();
      var runs = 0;
      var active = 0;
      var maxActive = 0;
      var publications = 0;
      final gate = AsyncGate<int>((value, context) async {
        runs++;
        active++;
        if (active > maxActive) maxActive = active;
        if (runs == 1) await release.future;
        if (context.isCurrent) publications++;
        active--;
      }, elapsed: () => elapsed)
        ..start();
      addTearDown(gate.dispose);
      RequestResult? outcome;
      gate.send(1).then((r) => outcome = r);
      elapsed = const Duration(seconds: 19);
      await tester.pump(elapsed);
      expect(outcome, isNull);
      elapsed = const Duration(seconds: 20);
      await tester.pump(const Duration(seconds: 1));
      expect(outcome!.status, RequestStatus.failed);
      expect(outcome!.failure, RequestFailure.deadline);
      expect((await gate.send(2)).failure, RequestFailure.unavailable);
      expect(runs, 1);
      release.complete();
      await tester.pump();
      expect(publications, 0);
      expect((await gate.send(1)).status, RequestStatus.completed);
      expect(runs, 2);
      expect(maxActive, 1);
      expect(publications, 1);
    });

    testWidgets('the deadline includes time waiting before handler start',
        (tester) async {
      var elapsed = Duration.zero;
      final release = Completer<void>();
      final gate = AsyncGate<int>((value, context) => release.future,
          elapsed: () => elapsed);
      addTearDown(gate.dispose);
      RequestResult? outcome;
      gate.send(1).then((r) => outcome = r);
      elapsed = const Duration(seconds: 19);
      await tester.pump(elapsed);
      gate.start();
      elapsed = const Duration(seconds: 20);
      await tester.pump(const Duration(seconds: 1));
      expect(outcome!.failure, RequestFailure.deadline);
      release.complete();
      await tester.pump();
    });

    test('dispose settles joined active waiters and revokes late publication',
        () async {
      final release = Completer<void>();
      var published = false;
      final gate = AsyncGate<int>((value, context) async {
        await release.future;
        if (context.isCurrent) published = true;
      })
        ..start();
      final first = gate.send(1);
      final joined = gate.send(1);
      gate.dispose();
      expect((await first).status, RequestStatus.disposed);
      expect((await joined).status, RequestStatus.disposed);
      release.complete();
      await Future<void>.delayed(Duration.zero);
      expect(published, isFalse);
    });

    test('a failed value remains retryable', () async {
      var attempts = 0;
      final gate = AsyncGate<int>((value, context) async {
        attempts++;
        if (attempts == 1) throw StateError('first attempt failed');
      })
        ..start();
      addTearDown(gate.dispose);

      final failed = await gate.send(1);
      expect(failed.status, RequestStatus.failed);
      expect(failed.failure, RequestFailure.handler);
      await gate.send(1);

      expect(attempts, 2);
    });

    test('a matching active caller waits for the raw handler', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      final gate = AsyncGate<int>((value, context) async {
        started.complete();
        await release.future;
      })
        ..start();
      addTearDown(gate.dispose);
      final first = gate.send(1);
      await started.future;
      var joinedSettled = false;
      final joined = gate.send(1).then((_) => joinedSettled = true);
      await Future<void>.delayed(Duration.zero);
      try {
        expect(joinedSettled, isFalse);
      } finally {
        release.complete();
        await Future.wait([first, joined]);
      }
    });

    test('dispose settles a queued waiter before raw work drains', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      final gate = AsyncGate<int>((value, context) async {
        started.complete();
        await release.future;
      })
        ..start();
      final first = gate.send(1);
      await started.future;
      var queuedSettled = false;
      gate.send(2).then((_) => queuedSettled = true);
      gate.dispose();
      await Future<void>.delayed(Duration.zero);
      try {
        expect(queuedSettled, isTrue);
      } finally {
        release.complete();
        await first;
      }
    });

    test('runs a single value through the handler', () async {
      final seen = <int>[];
      final gate = AsyncGate<int>((v, context) async => seen.add(v))..start();

      await gate.send(1);

      expect(seen, [1]);
    });

    test('runs values serially in order when not overlapping', () async {
      final seen = <int>[];
      final gate = AsyncGate<int>((v, context) async => seen.add(v))..start();

      await gate.send(1);
      await gate.send(2);
      await gate.send(3);

      expect(seen, [1, 2, 3]);
    });

    test('last-wins: a value queued while another runs supersedes intermediate',
        () async {
      final seen = <int>[];
      final running = Completer<void>();
      final release = Completer<void>();
      final gate = AsyncGate<int>((v, context) async {
        seen.add(v);
        if (v == 1) {
          running.complete();
          await release.future; // hold the first run open
        }
      })
        ..start();

      final f1 = gate.send(1);
      await running.future; // 1 is now in-flight

      // While 1 runs, queue 2 then 3 — 2 must be superseded by 3.
      final f2 = gate.send(2);
      final f3 = gate.send(3);

      release.complete();
      await Future.wait([f1, f2, f3]);

      expect(seen, [1, 3]); // 2 never ran
    });

    test('superseded request future still completes (no dangle)', () async {
      final running = Completer<void>();
      final release = Completer<void>();
      final gate = AsyncGate<int>((v, context) async {
        if (v == 1) {
          running.complete();
          await release.future;
        }
      })
        ..start();

      gate.send(1);
      await running.future;

      final superseded = gate.send(2);
      gate.send(3); // supersedes 2

      // The superseded future must resolve rather than hang.
      await superseded.timeout(const Duration(seconds: 1));
      release.complete();
    });

    test('identical pending value is coalesced to one run', () async {
      var runs = 0;
      final running = Completer<void>();
      final release = Completer<void>();
      final gate = AsyncGate<int>((v, context) async {
        runs++;
        if (runs == 1) {
          running.complete();
          await release.future;
        }
      })
        ..start();

      gate.send(1);
      await running.future;

      final a = gate.send(2);
      final b = gate.send(2); // same value → same pending slot

      release.complete();
      await Future.wait([a, b]);

      expect(runs, 2); // first(1) + one(2), not two 2-runs
    });

    test('value equal to settled with empty queue is dropped', () async {
      var runs = 0;
      final gate = AsyncGate<int>((v, context) async => runs++)..start();

      await gate.send(7);
      await gate.send(7); // already settled, nothing queued → dropped

      expect(runs, 1);
    });

    test('force re-runs a value equal to settled', () async {
      var runs = 0;
      final gate = AsyncGate<int>((v, context) async => runs++)..start();

      await gate.send(7);
      await gate.send(7, force: true);

      expect(runs, 2);
    });

    test('handler error is a typed failure and the loop survives', () async {
      var attempt = 0;
      final gate = AsyncGate<int>((v, context) async {
        attempt++;
        if (v == 1) throw StateError('boom');
      })
        ..start();

      expect((await gate.send(1)).status, RequestStatus.failed);

      // Loop must keep working after a failed run.
      await gate.send(2);
      expect(attempt, 2);
    });

    test('send after dispose returns disposed without running', () async {
      var runs = 0;
      final gate = AsyncGate<int>((v, context) async => runs++)..start();
      gate.dispose();

      expect((await gate.send(1)).status, RequestStatus.disposed);
      expect(runs, 0);
    });
  });
}
