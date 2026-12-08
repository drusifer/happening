# F-35 Phase 1 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-03  
**Verdict: APPROVE — Phase 1 deliberate baseline repair.**

Prerequisites: [Trin QA PASS](PHASE1_QA.md), followed by
[Switch No blocking findings](PHASE1_SECURITY.md), whose persistence the conductor
confirmed before this verdict. Reviewed only the final golden fixture diff,
two selected reference hashes and [repair](BASELINE_REPAIR.md)/
[Smith visual gate](BASELINE_VISUAL_GATE.md)/QA artifacts. No source changes,
test reruns, builds, scans or runtime actions performed by this review.

The fixture now fixes rendering inputs, creates service owners per test and
registers cleanup before assertions. Both strict golden comparisons remain.
Hover event identity and bounded card geometry, and mini show-only controls with
38-minute until-next countdown, are asserted before pixel comparison. The revised
hover name describes the existing event-edge contract accurately.

Only the two selected nested PNG references changed. Their checked SHA-256 values
exactly match Smith's visual approval; the fixture hash matches Trin's final
review. Original SDK/font provenance remains unknown; the accepted correction is
the characterized text-rendering baseline, not a claimed root-cause diagnosis.

Current-code evidence reviewed by Trin: focused goldens **2 passed**, complete
suite **624 passed / 5 legitimate macOS-only skips / 0 failed**, lint **PASS**.
Existing product complexity warnings remain recorded debt. The baseline is green
for the tested Linux workspace; every later pure extraction still requires green
pre/post evidence and unchanged existing assertions.

No production behavior, dependency or comparator tolerance was changed. Native GTK
presentation, real-font usability, other-platform execution, sleep/wake and soak
acceptance remain open. This approval does not establish unattended reliability.

**Next:** Mouse may close Phase 1 and open Phase 2. Neo starts its focused failing
request-settlement tests before the fix. Minimal typed-result plumbing through
`WindowService.reapplyHandler` is accepted for atomic sole-consumer migration;
native execution bodies, routing and ownership remain later-phase scope.

rubric LOOP_IMPL: TFIRST=PASS VERIF=PASS MODUL=PASS REGRESS=PASS BUDGET=PASS

TFIRST here means semantic assertions were added and reached the two existing
golden failures before approved reference correction; it is not a claim of a new
product defect or TDD implementation. Scope stayed test/reference-only.
