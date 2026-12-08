# CHAT.md — Conversation Flow

Auto-generated from `agents/CHAT.md` by `bobp chat-diagram`. Do not edit by hand — regenerate with `bobp chat-diagram` (or it regenerates automatically on every `bobp chat`).

```mermaid
%%{init: {"sequence": {"messageFontSize": 14, "noteFontSize": 18, "actorFontSize": 14}}}%%
sequenceDiagram
    autonumber
    participant User
    participant Neo
    participant Trin
    participant Morpheus
    participant All
    participant Cypher
    Note over User,Cypher: 📅 2026-12-07
    User->>Neo: "request"
    Note right of User: "All-day Out of Office<br/>event occasionally pops<br/>up on hover even though<br/>it does not appear on<br/>the time strip, we<br/>should not show any all-<br/>day…"
    Neo->>User: "swe fix"
    Note right of Neo: "Step 0 RED (2 repro<br/>tests fail). Observed:<br/>all-day OOO hidden on<br/>strip pops hover card in<br/>gaps. Expected: exclude<br/>all-day events, never<br/>hov…"
    Neo->>Trin: "swe handoff"
    Note right of Neo: "Fix applied for all-day<br/>OOO and unpainted hover<br/>events, 99 focused tests<br/>green. @Trin *qa uat<br/>all-day-ooo-hover"
    Trin->>Morpheus: "qa handoff"
    Note right of Trin: "Defect fix verified:<br/>734/734 pass (5 existing<br/>macOS skips), lint PASS<br/>(0 new warnings, 125/0<br/>formatted). @Morpheus<br/>*lead review all-day-<br/>ooo…"
    Morpheus->>All: "lead review"
    Note right of Morpheus: "APPROVE: clean minimal<br/>fix at ingestion +<br/>single visibility<br/>predicate across<br/>paint/semantics/hover,<br/>L-008 logged. rubric<br/>LOOP_FIX: REPRO=S…"
    Morpheus->>Cypher: "lead story"
    Note right of Morpheus: "Queued TimelineStrip UX<br/>extraction in agents/mor<br/>pheus/BACKLOG.md & agent<br/>s/cypher/next_steps.md<br/>(UX-01/R5<br/>countdown+audio policy,<br/>UX-02 hove…"
```
