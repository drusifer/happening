# F-35 Phase 2 QA: truthful request settlement

- **Reviewer / date:** Trin, 2026-12-03.
- **Verdict: PASS** for the Phase 2 request-settlement contract: all six acceptance criteria verified, no blocking QA findings.
- **Scope:** Tasks 2.1–2.2, F35-02 AC1–6 and architecture §5. Gate/controller/widget result propagation plus Morpheus-approved narrow `WindowService` callback/error plumbing: preserve typed results across the void boundary, latch the first placement-batch failure through existing compensation and consume background errors. Native command bodies/routing remain later scope.
- **Method:** Independent source/test review against the six criteria and [Neo's repair report](REQUEST_SETTLEMENT_REPAIR.md), followed by captured final frozen-code evidence review. Neo released serial make ownership after successful final checks; Trin reused that exact unchanged-code evidence and ran no tests/builds or production/native operations.

## Acceptance coverage to verify

| Criterion | Preconditions / review and test observation | Required observable outcome | Evidence / status |
| --- | --- | --- | --- |
| AC1 failure remains retryable | Make handler fail for value A, then submit A again; inspect success-cache assignment and error handling. | A new attempt runs after failure; failed/expired/obsolete work never enters the successful cache. | `a failed value remains retryable`, `partial failure invalidates the previous successful cache`, controller `failed expand keeps state and an identical retry executes`, and refresh retry cases. Gate clears the old cache when an attempt starts and writes it only after current successful settlement. Focused evidence green. |
| AC2 matching callers join real completion | Hold raw A in flight; submit matching active and pending requests; complete or fail the raw handler. | Joiners remain pending until their actual shared outcome; matching pending requests execute once and receive that outcome. | `a matching active caller waits for the raw handler`, `matching active callers share the eventual failure and request id`, `identical pending value is coalesced to one run`; source returns the same request future for each join. Focused evidence green. |
| AC3 distinct terminal outcomes | Queue B behind A, supersede B with C; exercise completion, failure and disposal. | Every waiter settles with a distinct typed outcome; no supersession/failure/disposal is converted into success by callers or wrappers. | `returning to an obsolete active value creates a fresh context` checks active/intermediate superseded outcomes and latest completion. Typed failure/disposed tests cover the other outcomes. `RequestSettlementException` carries noncompletion across the existing void callback path, then the owning gate preserves status/failure. Focused evidence green. |
| AC4 finite caller settlement and disposal | Dispose with both raw-active and queued callers; inject time around the documented 20-second submission deadline, including queued requests. | All waiters settle; expiry is explicit failure, not an indefinite future; timers are canceled when no longer needed. Same-isolate timers cannot interrupt synchronous blocked FFI. | `the deadline includes time waiting before handler start`, `20s timeout fences late work and quarantines raw occupancy`, queued/active-joined disposal cases, and controller `20s refresh timeout rejects retry until its raw attempt drains`. Source uses injected monotonic elapsed time, a submission timer and deadline-aware context. Focused evidence green. |
| AC5 late work cannot publish obsolete state | Submit newer intent or expire/dispose an active operation, then finish its held raw future; inspect token checks after asynchronous boundaries. | Invalid tokens prevent obsolete cache/logical-state publication or later controller-owned continuation. Timeout settles the caller while that gate's raw work remains quarantined until it drains; no overlap within that gate or automatic retry storm. | Gate timeout test measures max raw concurrency 1 and zero late publications. Controller cases cover obsolete raw apply, timeout, disposal and `timed-out refresh collapse cannot start a late placement`. `_apply` checks context/disposal after native await before `_state`/notification; refresh checks after collapse before starting placement. Focused evidence green. Native operations already in progress remain uncanceled. |
| AC6 preserve coalescing, force and hover grace; observable failure | Queue matching/nonmatching/forced values, force the active/settled value and exercise hover collapse/expand; inspect diagnostics and widget await continuations. | Last-wins behavior and hover grace retained. Forced request guarantees a subsequent run; failed results are logged and do not advance successful logical settlement or trigger success-only widget actions. | Existing last-wins/pending-coalescing/settled-force and four hover-grace cases retained; new `force while active guarantees another raw run`. Widget failed-collapse and failed-show retry cases pass in the final 12-case hide suite and full suite. Shared `reportRequest` logs failed outcomes. Focus direct-native paths unchanged. |

## Reproduction evidence

Neo's saved `build/f35-gate-red.out` runs `bobp make test FILE=test/core/window/async_gate_test.dart` against the old gate and added characterizations. Result: 9 passed / 3 failed. The three failures are exactly the targeted defects:

1. `a failed value remains retryable`: expected 2 handler calls, observed 1.
2. `a matching active caller waits for the raw handler`: expected incomplete caller, observed complete.
3. `dispose settles a queued waiter before raw work drains`: expected settled waiter, observed unsettled.

This establishes the defect trigger. Independent source review then traced each criterion above to final test assertions and code paths, rather than using test counts alone.

## Reviewed focused evidence and implementation details

| Saved Neo command / log | Result reviewed |
| --- | --- |
| `bobp make test FILE=test/core/window/async_gate_test.dart`; `build/f35-gate-green.out` | 19 passed |
| `bobp make test FILE=test/core/window/strip_controller_test.dart`; `build/f35-strip-green.out` | 23 passed |
| `bobp make test FILE=test/core/window`; `build/f35-window-green.out` | Final 173 passed, including reapply failure/compensation, coalesced-batch failure propagation and final deadline cases |
| `bobp make test FILE=test/features/timeline/timeline_strip_hide_test.dart`; `build/f35-hide-green.out` | Final 12 passed, including failed-show retry |
| `bobp make test FILE=test/features/timeline/timeline_focus_controller_test.dart`; `build/f35-focus-green.out` | 7 passed; unchanged native paths |
| `bobp make test`; `build/f35-request-tests.out` | Final frozen code: 648 passed / 5 existing macOS-only OAuth skips / 0 failed, including both Phase 1 goldens |
| `bobp make lint`; `build/f35-request-lint.out` | PASS: analysis 0 issues, no unused files, formatting 114 files / 0 changes. New nonfatal `AsyncGate.send` complexity warning (25) and two existing strip-builder warnings recorded. |

`AsyncGate` keeps at most one raw active and one queued request, with shared futures for joins. Supersession revokes the active token immediately while retaining its timer to bound raw occupancy. Expiry fails the caller, fails any queued request as unavailable and rejects new submissions until the original raw handler drains. Normal terminal/disposed outcomes cancel their timers. A force submission matching an active request receives a fresh subsequent run; matching already-queued work shares that upcoming run. No background retry is created after expiry.

Controller state/cache publication is conditional on the current context. Its private refresh gate bounds the existing `_refreshing` workflow independently, always using force for a new explicit refresh. These are two scoped gates; this phase does not create a single owner of every native operation.

The placement lane retains the first error and stack for its entire coalesced batch. Existing one-shot compensation and a later successful pass do not change that batch to success; a new explicit batch resets the latch and can retry. Named tests prove both properties. Display/metrics fire-and-forget paths consume and log the now-propagated errors. The platform placement/native command bodies and ordering assertions remain intact.

Widget awaited refresh/collapse/hide/show paths inspect `isCompleted` and mounting before their following success action; fire-and-forget transitions use the shared reporting helper. The preexisting widget visibility/animation authority and its later consolidation are not certified by these narrow checks.

The conductor identified one final bounded deadline correction: hover's 250ms grace must consume part of the 20-second caller budget, rather than precede it. Trin reviewed the frozen delta: the controller shares one monotonic clock, captures the hover deadline before grace and submits the remaining budget. The gate caps that budget at its normal timeout and rejects an already-expired submission before creating its request/timer or invoking a handler. New tests `the 20s deadline includes the hover grace period` and `an expired submission starts neither handler nor timer` assert the required behavior; final window/full-suite execution passes. Earlier standalone gate/controller logs above precede these last two cases; the final directory/full-suite runs cover them. No unchanged-code test was rerun by Trin.

The five skips retain the Phase 1 source guards in `test/features/auth/oauth_redirect_handler_test.dart`: macOS ASWebAuth start redirect, successful callback, user cancellation, unrelated platform failure and no-op cancel, each using `skip: !_isMacOS` on Linux. No new skip or macOS/Windows execution is claimed.

## Results and handoff

**6 acceptance criteria PASS; 0 FAIL; 0 BLOCKED.** Final full suite is 648 passed / 5 skipped / 0 failed; both baseline goldens remain green. Lint passes without disabling checks or thresholds. The new nonfatal complexity warning in `AsyncGate.send` (25) is a maintainability note for Morpheus: the reviewed branching implements covered deadline, join, force, disposal and quarantine decisions; no unresolved behavioral failure was found. The two strip-builder warnings are preexisting. This review does not claim lint is warning-free.

Handoff: `@Switch *sec review Phase2`, followed by Morpheus lead review before Mouse opens Phase 3. Trin changed only this QA report, Trin state and protocol chat/derived diagram; preserved existing diagnostic, product, golden and other persona edits. No runtime/source-control/deployment action occurred. Codex is not covered by `trace-annotate`; no numeric TES is claimed.

## Scope and interpretation

`RequestResult.completed` means handler settlement. It does not mean native geometry readback or physical presentation. The focus controller currently uses direct native methods rather than this gate; migration to a sole native lane belongs to a later phase. Phase 2 must preserve those boundaries and restrict `WindowService` changes to approved callback signature/result propagation, alongside prior incident edits.

Fresh native readback, native command/execution/observation budgets, global native ownership and confirmed geometry/pixel health remain later-phase contracts. Native GTK presentation, sleep/wake, unattended-use acceptance and macOS/Windows execution remain unverified. PID 237798 and incident evidence remain untouched.
