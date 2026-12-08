# F35-03 Phase 3: scoped calendar knowledge and bounded refresh

## Confirmed defects and scope

The tests-first reproduction showed a hung primary preventing a selected source
from starting, and a refresh failure deleting a previously known appointment.
The controller serialized all sources and converted failed fetches to empty lists
before replacing its single merged cache. `build/f35-calendar-red.out` preserves
the two expected failures (14 passed, two failed).

This is the Phase 3 calendar/account-isolation fix. Full snapshot consumption and
freshness/details/retry UI remain Phase 4. Native coordination, calendar identity,
reminder/audio policy, provider translation and persistence are unchanged.

## Implemented contract

- `ScheduleSnapshot` atomically publishes an immutable account epoch, source
  generation, revision, requested coverage, ordered source map and merged events.
  Each source retains immutable last-good events, their requested coverage,
  last-success time, latest attempt, pending flag and sanitized outcome category.
  Success, including successful empty, replaces only that source. Failure,
  deadline and capacity rejection retain its prior knowledge and success facts.
- Unknown coverage, latest partial/all failure, accepted knowledge and pending
  are independent facts. No merged last-success timestamp or age policy exists.
  Requested coverage is not a completeness guarantee: the existing Google service
  still fetches one page without following pagination tokens.
- Query coverage is captured once per scope and passed explicitly to every source:
  local midnight converted to UTC, plus 48 elapsed hours. The optional service
  argument preserves direct `fetchTodayEvents` behavior and event translation,
  filtering, timezone conversion, metadata defaults and event types.
- Results require the current owner, source generation, current source attempt
  and an unexpired publication token. Scope changes retire old logical attempts;
  selection removal excludes its knowledge synchronously through the existing
  settings notifier. Account retirement/disposal clears knowledge immediately.
  Retired raw callbacks cannot restore removed/old-account data.
- Sources start concurrently under a shared app-lifetime `CalendarFetchBudget`:
  at most two outstanding raw futures per opaque account epoch/source and eight
  across every current and retired controller. Permits return only when their
  original raw future completes/errors. Error handlers attach immediately.
  Neither timeout nor disposal returns a raw permit or closes OAuth transport.
- Per-source expiry defaults to 15 seconds, with injected duration and monotonic
  elapsed time (default `Stopwatch`). Timer expiry settles logical work; elapsed
  eligibility is checked again before result publication, so a late completion
  microtask cannot beat a delayed timer event. An accepted cycle waits only for
  these logical attempts and settles at 15 seconds in deterministic tests, within
  the 16-second acceptance budget. Same-isolate timers cannot interrupt blocked
  synchronous code.
- At capacity, sources receive unavailable immediately; no work queue or retry
  storm accumulates. Admission rotates by eight sources per cycle, while published
  events retain primary-then-selected order and first bare-provider-ID dedup.
- `app.dart` owns the shared budget and opaque account epoch. Sign-out retires
  publication, clears visible account data and selection before awaiting auth
  cleanup. Late auth/startup continuations require mounted/current epoch.
  Authentication protocols, endpoints and auth client ownership are unchanged.

## Transitional consumer boundary

Phase 3 retains a nullable list projection until Phase 4 migrates the app to
snapshots. `null` means no accepted knowledge, while `[]` means the projection has
accepted empty knowledge. Neither list alone describes every selected source's
freshness; consumers need the snapshot to interpret partial failure/unknown data.
In particular, no accepted knowledge after failure currently renders the existing
loading view; retained stale knowledge still lacks its Phase 4 visible status.
This intermediate UI is not completion of F35-03 AC4.

The list `StreamBuilder` is keyed only by account epoch. A nullable publication
clears a removed last-known source while preserving the existing `TimelineStrip`
state, hidden/visible state, focus and mute ownership within an account. The
integration regression proves primary unknown + secondary known, then secondary
removed: appointment cleared, knowledge remains unknown, same strip State remains
hidden. Selection/coverage generation is deliberately not a widget key.

## Verification evidence

- `build/f35-calendar-red.out`: original two behavioral failures.
- `build/f35-calendar-elapsed-red.out`: late raw success was incorrectly accepted
  before delayed timer delivery. The permanent regression injects elapsed time;
  no real-time wait is needed.
- `bobp make test FILE=test/features/calendar`: 89 passed; final focused log
  `build/f35-calendar-green.out`. Covers retention, successful-empty, partial/all
  failure with/without knowledge, immutable atomic revisions, coverage rollover,
  same-generation older attempts, selection/disposal/account fences, 15-second
  expiry, two/source and eight/global raw caps across retired owners, capacity
  admission/fairness beyond eight sources, exact provider query and metadata hang.
- `bobp make test FILE=test/features/timeline/app_integration_test.dart`: six
  passed; `build/f35-calendar-app-green.out`. Covers pre-await sign-out, removed
  last-known-source hidden-state preservation, retired-epoch late sign-in and
  disposed-app late restore, plus the two existing app integration cases.
- `bobp make test`: 667 passed, five existing macOS OAuth skips, zero failures;
  `build/f35-calendar-tests.out`.
- `bobp make lint`: passed; analysis zero issues, no unused files, format 116
  files with zero changes. Existing AsyncGate.send and two TimelineStrip metrics
  warnings remain; no new calendar warnings. `build/f35-calendar-lint.out`.
  The first lint found guard braces and two import-order infos; these were fixed
  without behavioral changes, then the complete lint target passed.

No runtime process, installed app, native diagnostics, release metadata, auth
client ownership or source-control publication was changed. PID237798 remains
untouched. Indefinite recovery from permanently hung transport, provider-wide
completeness, native physical presentation and freshness UI are not established
by these deterministic tests.
