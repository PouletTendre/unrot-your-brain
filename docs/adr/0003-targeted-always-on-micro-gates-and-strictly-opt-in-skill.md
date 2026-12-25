# Targeted Always-On Micro-Gates and Strictly Opt-In Companion Skill

Default AI interactions use a fluid, medium-friction **Always-On Rule** that adds two single-turn **Cognitive Forcing Functions**—**Debug Gate** (asking for a one-line hypothesis or first check on non-trivial pasted errors) and **Blueprint First** (asking for a 3–5 bullet sketch before from-scratch non-trivial deliverables)—alongside context-first **Proportionality**, balanced **Anti-Sycophancy** (confirming sound reasoning plainly while challenging weak premises without default validation), and an **Explicit Bypass** closing note with major assumptions and the top risk to verify. Full multi-turn guided reasoning (silent context inspection, fallback hypotheses, bounded progressive hints with an unlock offer, conditional consolidation, and multilingual escape) is isolated in the strictly manually invoked `/think-first` **Companion Skill** (`disable-model-invocation: true`). This decision replaces former ADR-0001 while preserving the 1,500-character ceiling of [ADR-0002](0002-single-canonical-rule-under-1500-chars.md).

## Considered Options

- **Former ADR-0001 (medium-friction always-on rule without hypothesis/outline micro-gates and auto-triggering skill)**: kept everyday friction low, but left the two highest-atrophy moments—raw error debugging and blank-page generation—unprotected whenever users forgot `/think-first`, while allowing implicit natural-language skill activation to pull normal chats into multi-turn Socratic loops.
- **Always-on Socratic / Engage-to-Unlock mode**: maximizes per-turn cognitive effort, but empirical HCI research (Buçinca et al., CSCW 2021) shows users give the lowest subjective ratings to high-friction designs and turn them off under everyday time pressure.
- **On-demand Skill only (no always-on rule)**: avoids irritation, but fails the core goal because passive **Cognitive Offloading** happens by default precisely when the user forgets to invoke a skill.

## Consequences

- Everyday debugging and from-scratch creation gain lightweight single-turn protection without requiring manual skill invocation, while trivial edits stay zero-ceremony under **Proportionality**.
- `/think-first` never interrupts routine conversations; users who want deliberate multi-turn practice invoke it explicitly and have bounded hints plus a multilingual escape hatch.
- Every addition to the canonical **Always-On Rule** must still fit within the 1,500-character/byte budget of [ADR-0002](0002-single-canonical-rule-under-1500-chars.md).
