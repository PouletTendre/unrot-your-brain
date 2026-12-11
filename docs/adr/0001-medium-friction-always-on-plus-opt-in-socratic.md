# Medium-Friction Always-On Rule Plus Opt-In Socratic Skill

Default AI interactions use a fluid, medium-friction **Always-On Rule** (blocking only on ambiguity, contradictions, or real trade-offs, while explaining the "why" on non-trivial answers), and delegate strict "think before you see the answer" enforcement to an opt-in **Companion Skill** (`/think-first`).

## Considered Options

- **Always-on Socratic / Engage-to-Unlock mode**: maximizes per-turn cognitive effort, but empirical HCI research (Buçinca et al., CSCW 2021) shows users give the lowest subjective ratings to high-friction designs and disable them under everyday time pressure.
- **On-demand Skill only (no always-on rule)**: avoids irritation, but fails the core goal because passive **Cognitive Offloading** happens by default precisely when the user forgets to invoke a skill.

## Consequences

- Daily usage remains sustainable and low-ceremony on trivial tasks, keeping the rule enabled long-term.
- Users who want deliberate deep practice (retrieval practice and attempt-first reasoning) must explicitly invoke `/think-first`.
