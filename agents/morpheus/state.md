# Morpheus Agent State — F-34 Linux Display-Change Fix

## Context
- 2026-12-02: User approved `*fix` of the Linux display-change bug (loop, no events, connector rename, dropped events).
- Design delivered: `docs/sprints/F-34-display-change/DISPLAY_CHANGE_FIX_ARCH_2026-12-02.md` (+ DEC-012 in `docs/DECISIONS.md`).
- Key decisions: identity ignores work area (`isSameMonitorAs`); Linux base-top range rule from strut memo; fingerprint v2 stores clean monitor origin; geometry match tier above weak + self-heal; Linux-only metrics+5s-poll refresh; pending-flag queue; `onDisplayChangedExtra` only waits for position settle (applyState owns dock/undock); native x-range change evidence-gated.

## Current Task
- **Status:** Round 2 review 2026-12-02: APPROVE (see bottom)
- **Assigned to:** @Neo `*swe fix` follow-up (geometry-tier guards, heal gating, revert pubspec.lock); Trin verify in parallel

## Next Steps
- Neo implements tasks 1-8, live check (10); Trin `*qa verify`; Morpheus final review after.
- Prior work (legacy.dart removal refactor, 2026-11-12) is complete and approved.

- 2026-12-02 review: loop fix verified by trace; accepted both Neo deviations; twin/rename mitigation = unstable-name gate + weak-beats-uncorroborated-geometry + heal only when position-corroborated. After Neo follow-up: Trin re-verify, then live run (task 10); task 9 only if x=1729 persists.

## Review round 2 (2026-12-02): APPROVE
- Final design = DEC-012 amendment 2 (items 11-15) and arch doc section 11. Docs amended (DECISIONS, ARCH AOQ-10); app/ untouched.
- Memo-in-reassert deviation reversal accepted (now re-measures). Native inset accepted as workaround; no Switch review.
- Next: Trin verify, user live Linux UAT, real Windows/macOS check of refresh. Optional follow-ups in section 11. Commit only on request.

