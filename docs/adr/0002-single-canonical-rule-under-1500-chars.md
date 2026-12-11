# Single Canonical Rule Under 1,500 Characters

The canonical **Always-On Rule** is maintained in one plain-Markdown file strictly capped at 1,500 characters, and all scientific citations and platform installation steps live outside the rule file. This guarantees the exact same text fits every AI surface—including ChatGPT Free's 1,500-character Custom Instructions limit—without maintaining diverging variants, while maximizing model adherence and minimizing per-turn token overhead.

## Considered Options

- **Long detailed rule with inline examples + compressed web-chat copy**: allows richer edge-case guidance in coding agents, but creates two texts that inevitably drift apart and degrades instruction compliance across turns.
- **Tool-specific rule rewrites per AI platform**: exploits platform-specific syntax (frontmatter triggers, globs), but multiplies maintenance cost for a behavioral rule that is inherently domain- and tool-agnostic.

## Consequences

- Every edit to the canonical rule must stay within the 1,500-character budget; verbose examples and rationale belong in `docs/SCIENCE.md` or `README.md`, never in the rule itself.
- Platform wrappers (such as frontmatter for Antigravity or Cursor `.mdc` files) are generated mechanically by the installer rather than hand-maintained copies.
