# F35-02 request settlement repair

Neo · 2026-12-03 · Implementation/self-validation complete; independent Phase 2 gates pending.

## Confirmed defects

Tests added before the fix reproduced three gate failures: retrying a failed
value ran only once; a matching active caller completed before its handler;
disposing with a queued request left its waiter unresolved. A controller test
also reproduced stale publication: an obsolete expansion notified listeners
before the newer hidden intent. Saved expected-red runs:
`build/f35-gate-red.out` (9 pass, 3 expected failures) and
`build/f35-strip-red.out` (15 pass, 1 expected failure).

## Changed contract

`RequestResult` distinguishes completed, superseded, failed and disposed; failure
categories distinguish handler failure, deadline and unavailable raw occupancy.
Accepted gate runs carry request IDs. Owner-declined actions have no accepted
gate ID. Completion means a current handler returned, not that native geometry
or visible pixels were independently confirmed. `RequestContext.isCurrent`
provides a cooperative publication fence.

The gate joins matching current active and pending requests, retains forced
subsequent runs and last-wins coalescing, and caches only successful current
settlement. Starting an attempt invalidates the previous success cache because a
partial failure could have changed external state. A -> B -> A cannot revive
the first A's invalidated context; a new run is required.

The default caller deadline is 20 seconds from submission, using monotonic elapsed
time and injectable clocks/budgets. Queue time counts. A nonpositive remaining
budget returns a deadline failure without starting a handler or timer. The
controller passes the hover request's remaining budget after its existing 250ms
grace, so the grace counts toward that deadline. Matching hover waiters retain
the first grace period; cancellation returns superseded and disposal returns
disposed.

Timeout invalidates publication and settles callers; it does not cancel raw
work. A timed-out raw handler keeps the gate quarantined until it actually
drains. New requests fail unavailable during quarantine; an explicit retry can
run afterward. No second raw handler starts early, no late success is cached,
and disposed/superseded/timed-out controller work cannot publish state/listener
notifications after its await. Timers are cleared at settlement/drain/disposal;
an active superseded run retains its bounded raw-occupancy deadline until drain.

## Caller migration and approved service boundary

Strip transitions and reapply callbacks now carry typed results. Widget
hide/show/refresh paths inspect them and stop unsuccessful continuations;
fire-and-forget strip transitions use the shared result-reporting helper.
Direct focus/native operations retain their existing Phase 8 ownership.

A private gate bounds refresh's existing collapse-then-reassert workflow and
retains shared double-click behavior. Forced sends prevent caching refresh
success. It serializes **refresh attempts only**; it is not the future global
native executor. Its context is checked between awaits and both private gates
are disposed with the controller. A timed-out collapse cannot later start a
reassert; a timed-out raw refresh blocks another raw refresh until it drains.

Morpheus explicitly approved the minimal legacy `WindowService` plumbing:
typed reapply failures cross the existing void boundary in a result-carrying
exception. The existing placement drain retains its first error/stack locally,
preserves native order/flags/one-shot compensation, and completes its shared
batch with that error after draining. Later coalesced success does not erase
earlier failure. All lane joiners conservatively receive the batch failure;
this is not a per-request attribution claim. The next lane resets the latch.
Both existing background display/metrics submissions consume/log lane errors.
Refresh preserves typed carrier status/category and maps other handler errors
to failed outcomes.

## Verification and limits

Regression coverage includes same-value retry, active/pending joins, force,
supersession/disposal, A -> B -> A context identity, cache invalidation after
partial failure, submission/hover/refresh deadlines, late completion and raw
quarantine. Controller/widget tests cover stopped continuation and successful
explicit retry; service tests retain compensation and batch-failure semantics.

| Final check | Result | Saved log |
| --- | --- | --- |
| `bobp make test FILE=test/core/window` | 173 passed, including all gate/controller and placement regressions | `build/f35-window-green.out` |
| `bobp make test FILE=test/features/timeline/timeline_strip_hide_test.dart` | 12 passed | `build/f35-hide-green.out` |
| `bobp make test FILE=test/features/timeline/timeline_focus_controller_test.dart` | 7 passed | `build/f35-focus-green.out` |
| `bobp make test` | 648 passed, 5 skipped, 0 failed; both Phase 1 goldens retained and passing | `build/f35-request-tests.out` |
| `bobp make lint` | PASS: analysis has zero issues, no unused files, formatting 114 files/zero changes | `build/f35-request-lint.out` |

Lint metrics report a new nonfatal cyclomatic-complexity warning for
`AsyncGate.send` (25) alongside the two existing strip builder warnings. No lint
check or threshold was disabled. An initial doc-comment markup issue was fixed
before these final runs; formatting changed only six owned Dart files.
Whitespace diff checks pass.

The five skips remain `oauth_redirect_handler_test.dart` macOS ASWebAuth cases,
gated by `skip: !_isMacOS` on Linux (redirect start, successful callback,
cancellation, unrelated failure, no-op cancel). No new skip was introduced.
Existing diagnostic source
edits, Phase 1 goldens and live PID237798 are preserved. No restart, dependency,
native runner, executor routing, deployment, version or source-control publication
change was made. Legacy native method bodies can still continue after a caller
times out; they do not yet accept this cooperative token. Global native ownership,
per-command observation/deadlines and native presentation acceptance remain later
phases. Same-isolate timers cannot interrupt blocked synchronous native calls.
