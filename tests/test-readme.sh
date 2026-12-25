#!/usr/bin/env bash
set -euo pipefail

SELF_PATH="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")"
REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"

# shellcheck source=tests/lib.sh
. "$(dirname -- "$SELF_PATH")/lib.sh"

validate_repo_readme() {
  local repo_dir="$1"
  local readme_path="$repo_dir/README.md"
  local rule_path="$repo_dir/rules/AGENTS.md"
  local installer_path="$repo_dir/install.sh"

  if [ ! -d "$repo_dir" ]; then
    printf 'ERROR: repository directory does not exist: %s\n' "$repo_dir" >&2
    return 1
  fi

  if [ -L "$readme_path" ]; then
    printf 'ERROR: README.md must be a regular file, not a symlink: %s\n' "$readme_path" >&2
    return 1
  fi

  if [ ! -f "$readme_path" ]; then
    printf 'ERROR: missing README.md: %s\n' "$readme_path" >&2
    return 1
  fi

  if [ ! -s "$readme_path" ]; then
    printf 'ERROR: README.md is empty: %s\n' "$readme_path" >&2
    return 1
  fi

  if [ ! -f "$rule_path" ] || [ ! -s "$rule_path" ]; then
    printf 'ERROR: canonical rule missing or empty: %s\n' "$rule_path" >&2
    return 1
  fi

  if [ ! -x "$installer_path" ]; then
    printf 'ERROR: install.sh missing or not executable: %s\n' "$installer_path" >&2
    return 1
  fi

  python3 - "$repo_dir" "$readme_path" "$rule_path" "$installer_path" <<'PY'
import os
import re
import subprocess
import sys

repo_dir, readme_path, rule_path, installer_path = sys.argv[1:5]
repo_real = os.path.realpath(repo_dir)

with open(readme_path, "rb") as f:
    readme_raw = f.read()
with open(rule_path, "rb") as f:
    rule_raw = f.read()

try:
    readme_text = readme_raw.decode("utf-8")
    rule_text = rule_raw.decode("utf-8")
except UnicodeDecodeError as exc:
    print(f"ERROR: invalid UTF-8 encoding: {exc}", file=sys.stderr)
    sys.exit(1)

if not readme_text.strip():
    print(f"ERROR: README.md contains only whitespace: {readme_path}", file=sys.stderr)
    sys.exit(1)

begin_marker = "<!-- BEGIN canonical-rule -->"
end_marker = "<!-- END canonical-rule -->"

begin_positions = [m.start() for m in re.finditer(re.escape(begin_marker), readme_text)]
end_positions = [m.start() for m in re.finditer(re.escape(end_marker), readme_text)]

if len(begin_positions) != 1 or len(end_positions) != 1 or begin_positions[0] >= end_positions[0]:
    print(
        f"ERROR: README.md must contain exactly one valid {begin_marker} ... {end_marker} block",
        file=sys.stderr,
    )
    sys.exit(1)

block_start = begin_positions[0] + len(begin_marker)
block_end = end_positions[0]
inner_block = readme_text[block_start:block_end]

fence_matches = list(
    re.finditer(
        r"(?:^|\n)[ \t]*```[^\n]*\n([\s\S]*?)\n```[ \t]*(?:\n|\Z)",
        inner_block,
    )
)
if len(fence_matches) != 1:
    print(
        "ERROR: canonical-rule marker block in README.md must contain exactly one fenced code block",
        file=sys.stderr,
    )
    sys.exit(1)

extracted_body = fence_matches[0].group(1) + ("\n" if rule_text.endswith("\n") else "")
outside_text = readme_text[: begin_positions[0]] + readme_text[end_positions[0] + len(end_marker) :]

if len(extracted_body) > 1500 or len(extracted_body.encode("utf-8")) > 1500:
    print(
        f"ERROR: canonical rule block in README.md exceeds 1500 characters/bytes ({len(extracted_body)})",
        file=sys.stderr,
    )
    sys.exit(1)

if extracted_body.encode("utf-8") != rule_raw:
    print(
        "ERROR: copy-paste canonical rule block in README.md drifted from rules/AGENTS.md",
        file=sys.stderr,
    )
    sys.exit(1)

rule_norm = re.sub(r"\s+", " ", rule_text).strip()
outside_norm = re.sub(r"\s+", " ", outside_text).strip()
if rule_norm and rule_norm in outside_norm:
    print(
        "ERROR: README.md contains a duplicate copy of rules/AGENTS.md outside canonical-rule markers",
        file=sys.stderr,
    )
    sys.exit(1)

rule_char_count = len(rule_text)
outside_prose_for_counts = re.sub(r"\[([^\]]*)\]\([^)]+\)", r"\1", outside_text)
outside_prose_for_counts = re.sub(r"`[^`\n]+`", " ", outside_prose_for_counts)
for cm in re.finditer(r"(\b\d[\d,]*\b)\s*(?:-|\s+)?char(?:acter)?s?\b", outside_prose_for_counts, re.IGNORECASE):
    raw_num = cm.group(1)
    num_val = int(raw_num.replace(",", ""))
    prefix_ctx = outside_prose_for_counts[max(0, cm.start() - 40) : cm.start()]
    suffix_ctx = outside_prose_for_counts[cm.end() : cm.end() + 40]
    is_limit_phrase = bool(
        re.search(
            r"(?:under|below|within|<=|≤|<|at\s+or\s+below|at\s+most|up\s+to|caps?(?:\s+\w+){0,3}\s+at|enforces?\s+a|max(?:imum)?(?:\s+of)?)\s*$",
            prefix_ctx,
            re.IGNORECASE,
        )
        or re.match(
            r"^\s*(?:limit|cap|ceiling|budget|Custom\s+Instructions\s+limit)\b",
            suffix_ctx,
            re.IGNORECASE,
        )
    )
    if is_limit_phrase and num_val in (1500, 3000, 5000, 8000):
        continue
    if num_val != rule_char_count:
        print(
            f"ERROR: README.md embeds stale character count '{raw_num}' mismatching rules/AGENTS.md ({rule_char_count} characters)",
            file=sys.stderr,
        )
        sys.exit(1)

def require_prose(pattern: str, msg: str) -> None:
    if not re.search(pattern, outside_norm, re.IGNORECASE):
        print(f"ERROR: README.md {msg}", file=sys.stderr)
        sys.exit(1)

# Problem framing: Cognitive Offloading hurting human skill retention and AI output quality
require_prose(
    r"skill\s+(?:retention|erosion|atrophy|formation)|critical\s+thinking",
    "must explain how passive Cognitive Offloading harms human skill retention",
)
require_prose(
    r"(?:output|answer|solution)\s+quality|wrong\s+problem|misaligned|over[- ]engineer",
    "must explain how passive Cognitive Offloading degrades AI output quality",
)

# Canonical GLOSSARY.md terms in README prose
required_glossary_terms = (
    "Cognitive Offloading",
    "Productive Friction",
    "Cognitive Forcing Function",
    "Always-On Rule",
    "Companion Skill",
    "Anti-Sycophancy",
    "Proportionality",
    "Explicit Bypass",
)
for term in required_glossary_terms:
    if not re.search(rf"\b{re.escape(term)}s?\b", outside_norm, re.IGNORECASE):
        print(f"ERROR: README.md must use canonical GLOSSARY.md term '{term}'", file=sys.stderr)
        sys.exit(1)

# Seven pillars + Proportionality + Explicit Bypass + /think-first Companion Skill
require_prose(r"Surface\s+Assumptions", "must explain Pillar 1 (Surface Assumptions)")
require_prose(r"Flag\s+Confusion", "must explain Pillar 2 (Flag Confusion)")
require_prose(r"Present\s+Trade-?offs", "must explain Pillar 3 (Present Trade-offs)")
require_prose(r"simpler\s+(?:approach|option|alternative)", "must note calling out a simpler approach in Present Trade-offs")
require_prose(
    r"Anti-Sycophancy[^.]*(?:(?:confirm|acknowledge|state)\w*[^.]*(?:plainly|directly|simply)[^.]*(?:sound|solid|holds|valid)|(?:sound|solid|holds|valid)[^.]*(?:confirm|acknowledge|state)\w*[^.]*(?:plainly|directly|simply))",
    "must explain balanced Anti-Sycophancy (confirm plainly when sound)",
)
require_prose(r"No\s+Black-Box\s+Answers", "must explain Pillar 5 (No Black-Box Answers)")
require_prose(r"Debug\s+Gate", "must explain Pillar 6 (Debug Gate)")
require_prose(
    r"Debug\s+Gate[^.]*(?:pasted|raw)[^.]*(?:errors?|tracebacks?|logs?)",
    "must describe Debug Gate for non-trivial pasted errors",
)
require_prose(
    r"Debug\s+Gate[^.]*(?:withhold|pause|hold\s+back)[^.]*(?:fix|patch|solution)",
    "must describe Debug Gate withholding the immediate fix",
)
require_prose(
    r"Debug\s+Gate[^.]*(?:isolat|pinpoint|extract|highlight)\w*[^.]*(?:key\s+)?signal",
    "must describe Debug Gate isolating the key error signal",
)
require_prose(
    r"Debug\s+Gate[^.]*(?:hypothesis|first\s+check)",
    "must describe Debug Gate asking for a hypothesis or first check",
)
require_prose(r"Blueprint\s+First", "must explain Pillar 7 (Blueprint First)")
require_prose(
    r"Blueprint\s+First[^.]*(?:from[- ]scratch|new|blank[- ]page)[^.]*(?:deliverable|module|script|doc|plan|artifact)",
    "must describe Blueprint First for from-scratch non-trivial deliverables",
)
require_prose(
    r"Blueprint\s+First[^.]*(?:3\s*[-–]\s*5|three\s+to\s+five)[^.]*(?:bullet|point|line)[^.]*(?:sketch|outline|plan)",
    "must describe Blueprint First asking for a 3-5 bullet sketch",
)
require_prose(
    r"Blueprint\s+First[^.]*(?:(?:skeleton|scaffold)[^.]*(?:2\s*[-–]\s*3|two\s+to\s+three)[^.]*(?:choices?|options?)[^.]*unfamiliar|unfamiliar[^.]*(?:skeleton|scaffold)[^.]*(?:2\s*[-–]\s*3|two\s+to\s+three)[^.]*(?:choices?|options?))",
    "must describe Blueprint First skeleton with 2-3 choices fallback when unfamiliar",
)
require_prose(
    r"Blueprint\s+First[^.]*(?:critiqu|review|assess)\w*[^.]*(?:then|before)[^.]*(?:build|writ|draft|implement|generat)\w*",
    "must describe Blueprint First critiquing before building",
)
require_prose(r"zero\s+ceremony", "must explain Proportionality (zero ceremony on trivial tasks)")
require_prose(
    r"Proportionality[^.]*(?:check|inspect|read|review|consult)\w*[^.]*context|context[- ]first[^.]*Proportionality",
    "must document context-first Proportionality",
)
require_prose(r"just\s+do\s+it", "must document Explicit Bypass trigger 'just do it'")
require_prose(r"mode\s+rapide", "must document Explicit Bypass trigger 'mode rapide'")
require_prose(r"skip\s+questions", "must document Explicit Bypass trigger 'skip questions'")
require_prose(
    r"Explicit\s+Bypass[^.]*(?:executes?|runs?|proceeds?)[^.]*(?:immediately|directly)[^.]*(?:without|no|zero)[^.]*(?:lectur|scold)",
    "must document non-lecturing immediate Explicit Bypass execution",
)
require_prose(
    r"Explicit\s+Bypass[^.]*(?:top|main|key|highest|primary)\s+risk[^.]*(?:verify|check|review)",
    "must document top risk to verify in Explicit Bypass closing note",
)
require_prose(r"/think-first", "must document the /think-first Companion Skill")

# Extract the /think-first Companion Skill block so behavioral checks stay scoped to it.
tf_blocks = [
    blk
    for blk in re.split(r"\n[ \t]*\n|(?=^#+\s)", outside_text, flags=re.MULTILINE)
    if "/think-first" in blk
]
tf_section = ""
for blk in tf_blocks:
    if re.search(r"Companion\s+Skill", blk, re.IGNORECASE):
        tf_section = blk
        break
if not tf_section and tf_blocks:
    tf_section = tf_blocks[0]
tf_norm = re.sub(r"\s+", " ", tf_section).strip()

def require_tf(pattern: str, msg: str) -> None:
    if not re.search(pattern, tf_norm, re.IGNORECASE):
        print(f"ERROR: README.md {msg}", file=sys.stderr)
        sys.exit(1)

require_tf(
    r"(?:manual(?:ly)?|explicit(?:ly)?)[- ]invoc\w*|disable-model-invocation:\s*true",
    "must document strict manual invocation for /think-first",
)
require_tf(
    r"(?:never|not|no)\s+auto[- ]?trigger\w*",
    "must note /think-first does not auto-trigger implicitly",
)
require_tf(
    r"(?:silent(?:ly)?[^.!?]*(?:inspect|check|read|review)\w*[^.!?]*(?:context|code)|(?:inspect|check|read|review)\w*[^.!?]*(?:context|code)[^.!?]*silent(?:ly)?)",
    "must document silent context inspection in /think-first",
)
require_tf(
    r"(?:without|never|not|avoid)[^.!?]*(?:expos|reveal|disclos|spoil)\w*[^.!?]*(?:diagnos\w*|root\s+cause)",
    "must note /think-first avoids exposing the diagnosis upfront",
)
require_tf(
    r"(?:(?:no\s+(?:starting\s+)?idea|no\s+clue|don'?t\s+know|unsure)[^.!?]*(?:2\s*[-–]\s*3|two\s+to\s+three)[^.!?]*hypothes[ei]s|(?:2\s*[-–]\s*3|two\s+to\s+three)[^.!?]*hypothes[ei]s[^.!?]*(?:no\s+(?:starting\s+)?idea|no\s+clue|don'?t\s+know|unsure))",
    "must document 2-3 plausible hypotheses fallback in /think-first",
)
require_tf(
    r"(?:max(?:imum)?|at\s+most|up\s+to|no\s+more\s+than|capped?\s+at|limit(?:ed)?\s+to|<=|≤)\s*(?:2|two)\s+sentences?|(?:2|two)\s+sentences?\s+(?:max(?:imum)?|at\s+most|cap|limit)",
    "must document 2-sentence progressive hint bound in /think-first",
)
require_tf(
    r"(?:after|following|once)[^.!?]*(?:3|three)\s+(?:progressive\s+)?hints?[^.!?]*(?:offer|ask)[^.!?]*(?:unlock|reveal|give|show)",
    "must document 3-hint offer to unlock in /think-first",
)
require_tf(
    r"(?:synthesis|transfer)[^.!?]*question[^.!?]*(?:when|if)\s+(?:helpful|useful|appropriate)|(?:when|if)\s+(?:helpful|useful|appropriate)[^.!?]*(?:synthesis|transfer)[^.!?]*question",
    "must document conditional Phase 3 synthesis/transfer question in /think-first",
)
require_tf(
    r"(?:briefly\s+)?evaluat\w*[^.!?]*(?:reply|answer|response)[^.!?]*(?:before\s+conclud|conclud)",
    "must document brief evaluation of Phase 3 reply in /think-first",
)
require_tf(r"show\s+me", "must document the 'show me' escape in /think-first")
require_tf(
    r"show\s+me[^.!?]*(?:equivalent|any\s+language|your\s+language|multilingual|montre-moi|donne\s+la\s+r[ée]ponse)",
    "must document multilingual equivalents for the 'show me' escape in /think-first",
)

# CLI flag cross-check against ./install.sh --help
help_proc = subprocess.run(
    [installer_path, "--help"],
    capture_output=True,
    text=True,
    check=False,
)
if help_proc.returncode != 0:
    print(f"ERROR: install.sh --help failed with exit code {help_proc.returncode}", file=sys.stderr)
    sys.exit(1)

help_text = help_proc.stdout
help_flags = set(re.findall(r"(?<![A-Za-z0-9_-])--?[A-Za-z0-9][A-Za-z0-9-]*", help_text))

command_snippets = []
for fence_m in re.finditer(
    r"(?:^|\n)[ \t]*```(?:sh|bash|shell|zsh|console)?[ \t]*\n([\s\S]*?)\n[ \t]*```[ \t]*(?=\n|\Z)",
    outside_text,
):
    for line in fence_m.group(1).splitlines():
        if "install.sh" in line:
            command_snippets.append(line)
for span_m in re.finditer(r"`([^`\n]+)`", outside_text):
    if "install.sh" in span_m.group(1):
        command_snippets.append(span_m.group(1))

for snippet in command_snippets:
    idx = snippet.find("install.sh")
    after = snippet[idx + len("install.sh") :]
    after = re.split(r"\s*(?:&&|\|\||;|\||#)\s*", after, maxsplit=1)[0]
    for tok in after.split():
        cleaned = tok.strip("\"'()[]{}.,;`")
        if not cleaned.startswith("-") or cleaned in ("-", "--"):
            continue
        flag_name = cleaned.split("=", 1)[0]
        if flag_name not in help_flags:
            print(
                f"ERROR: README.md references unknown install.sh CLI flag '{flag_name}' (not in install.sh --help)",
                file=sys.stderr,
            )
            sys.exit(1)

for required_flag in (
    "--antigravity-plugin",
    "--antigravity-rule",
    "--claude",
    "--cursor",
    "--workspace",
    "--codex",
    "--web",
    "--copy",
):
    if required_flag not in outside_text:
        print(f"ERROR: README.md must document installer flag '{required_flag}'", file=sys.stderr)
        sys.exit(1)

# CLI/IDE platform coverage and documented platform caveats
require_prose(r"Antigravity", "must include an Antigravity setup section")
require_prose(r"ON/OFF\s+toggle|toggle\s+ON/OFF|Customizations\s*>\s*Installed", "must mention Antigravity GUI ON/OFF toggle for plugin mode")
require_prose(
    r"(?:pick|choose|keep|use)\s+(?:only\s+)?one[^.]{0,120}(?:duplicate|double)\s+(?:rule\s+)?injection|(?:duplicate|double)\s+(?:rule\s+)?injection",
    "must warn to pick one Antigravity installation mode to avoid duplicate injection",
)
require_prose(r"Claude\s+Code", "must include a Claude Code setup section")
require_prose(r"\.claude/CLAUDE\.md", "must document Claude Code ~/.claude/CLAUDE.md target")
require_prose(r"\.claude/skills/think-first/SKILL\.md", "must document Claude Code skill target")
require_prose(r"Cursor", "must include a Cursor setup section")
require_prose(r"\.cursor/rules/unrot-your-brain\.mdc", "must document Cursor .mdc rule path")
require_prose(r"Settings\s*->\s*Customize\s*->\s*Rules", "must document Cursor global User Rules path (Settings -> Customize -> Rules)")
require_prose(r"Codex", "must include a Codex setup section")
require_prose(r"AGENTS\.override\.md", "must document Codex AGENTS.override.md precedence note")

# Web chat platform coverage (check prose without link URL targets so filenames like under-1500-chars.md don't mask missing notes)
outside_no_urls = re.sub(r"\[([^\]]*)\]\([^)]+\)", r"\1", outside_norm)
def require_web(pattern: str, msg: str) -> None:
    if not re.search(pattern, outside_no_urls, re.IGNORECASE):
        print(f"ERROR: README.md {msg}", file=sys.stderr)
        sys.exit(1)

require_web(r"ChatGPT", "must include a ChatGPT web setup section")
require_web(r"ChatGPT.{0,350}\b1,?500\b|\b1,?500[- ]char", "must document ChatGPT Free/Go 1,500-character limit")
require_web(r"ChatGPT.{0,350}\bFree\b", "must cover ChatGPT Free/Go tier")
require_web(r"ChatGPT.{0,350}\b(?:Plus|Paid)\b", "must cover ChatGPT Paid tier")
require_web(r"Custom\s+Instructions|Customize\s+ChatGPT", "must document ChatGPT Custom Instructions setting path")
require_web(r"Claude\s+web|Claude\s*\(Web", "must include a Claude web setup section")
require_web(r"Settings\s*->\s*Your\s+Claude\s*->\s*Instructions", "must document Claude web Settings -> Your Claude -> Instructions path")
require_web(r"Gemini", "must include a Gemini web setup section")
require_web(r"Saved\s+info|Instructions\s+for\s+Gemini", "must document Gemini Saved info / Instructions for Gemini setting")
require_web(r"\bGems?\b", "must document Gemini Gems setup for /think-first")
PY

  assert_valid_relative_links "$repo_dir" "$readme_path" \
    --require "docs/SCIENCE.md" \
    --require "docs/EVALS.md" \
    --require "GLOSSARY.md" \
    --require "docs/adr/0002-single-canonical-rule-under-1500-chars.md" \
    --require "docs/adr/0003-targeted-always-on-micro-gates-and-strictly-opt-in-skill.md"

  assert_no_stale_adr0001 "README.md" "$readme_path"
  assert_no_avoided_glossary_terms "README.md" "$readme_path" --exclude-block "canonical-rule"
}

if [ "${1:-}" = "--validate" ]; then
  if [ "$#" -ne 2 ]; then
    printf 'Usage: %s --validate <repo-dir>\n' "$0" >&2
    exit 2
  fi
  validate_repo_readme "$2"
  exit $?
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

make_valid_repo_fixture() {
  local dir="$1"
  mkdir -p "$dir/rules" "$dir/docs/adr"
  cat > "$dir/rules/AGENTS.md" <<'EOF'
# Fixture Thinking Baseline

Always respond in the user language across all fields.
Keep effort proportional to stakes: zero ceremony on simple requests.
EOF
  printf '# Glossary Fixture\n' > "$dir/GLOSSARY.md"
  printf '# ADR 0002 Fixture\n' > "$dir/docs/adr/0002-single-canonical-rule-under-1500-chars.md"
  printf '# ADR 0003 Fixture\n' > "$dir/docs/adr/0003-targeted-always-on-micro-gates-and-strictly-opt-in-skill.md"
  printf '# Science Fixture\n' > "$dir/docs/SCIENCE.md"
  printf '# Evals Fixture\n' > "$dir/docs/EVALS.md"
  cat > "$dir/install.sh" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
  cat <<'USAGE'
Usage: install.sh [OPTIONS]
  --antigravity-plugin
  --antigravity-rule
  --claude
  --cursor
  --codex
  --web, --export
  --workspace <dir>
  --copy
  -h, --help
USAGE
  exit 0
fi
exit 0
EOF
  chmod +x "$dir/install.sh"
  {
    cat <<'EOF'
# Fixture Project

Passive **Cognitive Offloading** erodes human skill retention and degrades AI output quality through silent assumptions and over-engineered outputs.
**Productive Friction** uses calibrated **Cognitive Forcing Functions** across two layers: an **Always-On Rule** and the opt-in `/think-first` **Companion Skill** (manual invocation only via `disable-model-invocation: true`, never auto-triggers from casual chat).
In `/think-first`, it reads context silently without revealing the root cause, offers two to three plausible hypotheses when you have no clue, caps progressive hints at 2 sentences max, following 3 hints offers to reveal the solution, asks a transfer question if useful and evaluates the response before concluding, and accepts `show me` or any language equivalent (`montre-moi`).

The baseline enforces seven pillars and two controls:
- **Surface Assumptions** before guessing on ambiguous prompts.
- **Flag Confusion** instead of smoothing over contradictory premises.
- **Present Trade-offs** across options and name a simpler approach when available.
- **Anti-Sycophancy** tests weak reasoning neutrally and acknowledges directly when a proposal is valid.
- **No Black-Box Answers** by explaining the root cause on complex issues.
- **Debug Gate** pauses the patch on non-trivial raw pasted errors, pinpoints the key signal, and asks for a brief hypothesis or first check.
- **Blueprint First** asks for a three to five bullet outline (or scaffold with 2-3 options if unfamiliar) before a new non-trivial script or plan, reviews it before writing.
- **Proportionality** checks context first and keeps trivial edits at zero ceremony.
- **Explicit Bypass** (`just do it`, `mode rapide`, `skip questions`) proceeds immediately with no lecturing and notes assumptions plus the main risk to check.

## Quick Install

- Interactive: `./install.sh`
- Antigravity: run `./install.sh --antigravity-plugin` (supports GUI ON/OFF toggle in Customizations > Installed) or `./install.sh --antigravity-rule`; pick only one mode to avoid duplicate injection.
- Claude Code: run `./install.sh --claude` (`~/.claude/CLAUDE.md` and `~/.claude/skills/think-first/SKILL.md`).
- Cursor: run `./install.sh --cursor --workspace <dir>` (`.cursor/rules/unrot-your-brain.mdc`) and paste into `Settings -> Customize -> Rules` for global User Rules.
- Codex: run `./install.sh --codex` (`~/.codex/AGENTS.md`); note `AGENTS.override.md` takes precedence if present.
- Web raw export: `./install.sh --web --copy` or `./install.sh --export`.

## Web Chat Setup

- ChatGPT: open `Settings -> Personalization -> Custom Instructions` (or `Customize ChatGPT`). Free/Go caps instructions at 1,500 characters; Paid tiers (Plus and above) allow up to 5,000 characters.
- Claude web: open `Settings -> Your Claude -> Instructions` and paste the canonical rule.
- Gemini web: open `Settings -> Saved info` (or `Instructions for Gemini`) for the always-on baseline, and create a dedicated Gem via Gems for `/think-first`.

## Docs

- [Science](docs/SCIENCE.md)
- [Evals](docs/EVALS.md)
- [Glossary](GLOSSARY.md)
- [ADR 0002](docs/adr/0002-single-canonical-rule-under-1500-chars.md)
- [ADR 0003](docs/adr/0003-targeted-always-on-micro-gates-and-strictly-opt-in-skill.md)

EOF
    printf '<!-- BEGIN canonical-rule -->\n'
    printf '```markdown\n'
    cat "$dir/rules/AGENTS.md"
    printf '```\n'
    printf '<!-- END canonical-rule -->\n'
  } > "$dir/README.md"
}

VALID_REPO="$TMP_DIR/valid-repo"
make_valid_repo_fixture "$VALID_REPO"
assert_passes "valid fixture README accepted" "$VALID_REPO"

# Slice 1 negative fixtures
cp -r "$VALID_REPO" "$TMP_DIR/missing-readme"
rm -f "$TMP_DIR/missing-readme/README.md"
assert_fails "missing README.md rejected" "$TMP_DIR/missing-readme" "missing README.md"

cp -r "$VALID_REPO" "$TMP_DIR/empty-readme"
: > "$TMP_DIR/empty-readme/README.md"
assert_fails "empty README.md rejected" "$TMP_DIR/empty-readme" "is empty"

cp -r "$VALID_REPO" "$TMP_DIR/symlink-readme"
mv "$TMP_DIR/symlink-readme/README.md" "$TMP_DIR/symlink-readme/README.src.md"
ln -s README.src.md "$TMP_DIR/symlink-readme/README.md"
assert_fails "symlinked README.md rejected" "$TMP_DIR/symlink-readme" "not a symlink"

cp -r "$VALID_REPO" "$TMP_DIR/missing-markers"
grep -v 'canonical-rule' "$VALID_REPO/README.md" > "$TMP_DIR/missing-markers/README.md"
assert_fails "missing canonical-rule markers rejected" "$TMP_DIR/missing-markers" "canonical-rule"

cp -r "$VALID_REPO" "$TMP_DIR/dup-markers"
cat "$VALID_REPO/README.md" >> "$TMP_DIR/dup-markers/README.md"
assert_fails "duplicate canonical-rule marker blocks rejected" "$TMP_DIR/dup-markers" "canonical-rule"

cp -r "$VALID_REPO" "$TMP_DIR/char-drift"
sed 's/zero ceremony on simple requests/no ceremony on simple requests/' "$VALID_REPO/README.md" > "$TMP_DIR/char-drift/README.md"
assert_fails "character drift in copy-paste canonical block rejected" "$TMP_DIR/char-drift" "drifted from rules/AGENTS.md"

cp -r "$VALID_REPO" "$TMP_DIR/rule-updated-only"
printf 'Extra line in rule.\n' >> "$TMP_DIR/rule-updated-only/rules/AGENTS.md"
assert_fails "stale README when rules/AGENTS.md changes rejected" "$TMP_DIR/rule-updated-only" "drifted from rules/AGENTS.md"

cp -r "$VALID_REPO" "$TMP_DIR/stale-char-count"
sed 's/and the opt-in/and (1,462 characters) the opt-in/' "$VALID_REPO/README.md" > "$TMP_DIR/stale-char-count/README.md"
assert_fails "stale hardcoded rule character count in README.md rejected" "$TMP_DIR/stale-char-count" "stale character count"

cp -r "$VALID_REPO" "$TMP_DIR/dup-outside-markers"
{
  cat "$VALID_REPO/README.md"
  printf '\n'
  cat "$VALID_REPO/rules/AGENTS.md"
} > "$TMP_DIR/dup-outside-markers/README.md"
assert_fails "duplicate rule copy outside markers rejected" "$TMP_DIR/dup-outside-markers" "duplicate copy"

# Slice 2 negative fixtures: concepts, pillars, escape/bypass, glossary discipline
cp -r "$VALID_REPO" "$TMP_DIR/missing-quality-rationale"
sed 's/and degrades AI output quality through silent assumptions and over-engineered outputs//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-quality-rationale/README.md"
assert_fails "missing AI output quality rationale rejected" "$TMP_DIR/missing-quality-rationale" "output quality"

cp -r "$VALID_REPO" "$TMP_DIR/missing-glossary-term"
sed 's/Cognitive Forcing Functions/controls/g' "$VALID_REPO/README.md" > "$TMP_DIR/missing-glossary-term/README.md"
assert_fails "missing canonical glossary term rejected" "$TMP_DIR/missing-glossary-term" "Cognitive Forcing Function"

cp -r "$VALID_REPO" "$TMP_DIR/missing-pillar"
grep -v 'No Black-Box Answers' "$VALID_REPO/README.md" > "$TMP_DIR/missing-pillar/README.md"
assert_fails "missing pillar No Black-Box Answers rejected" "$TMP_DIR/missing-pillar" "No Black-Box Answers"

cp -r "$VALID_REPO" "$TMP_DIR/missing-bypass"
sed 's/mode rapide/fast mode/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-bypass/README.md"
assert_fails "missing mode rapide bypass trigger rejected" "$TMP_DIR/missing-bypass" "mode rapide"

cp -r "$VALID_REPO" "$TMP_DIR/missing-show-me"
sed 's/show me/reveal/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-show-me/README.md"
assert_fails "missing show me escape rejected" "$TMP_DIR/missing-show-me" "show me"

cp -r "$VALID_REPO" "$TMP_DIR/avoid-guardrail"
printf '\nUse this guardrail in daily work.\n' >> "$TMP_DIR/avoid-guardrail/README.md"
assert_fails "deprecated glossary term guardrail rejected" "$TMP_DIR/avoid-guardrail" "guardrail"

cp -r "$VALID_REPO" "$TMP_DIR/avoid-pushback"
printf '\nExpect pushback on flawed claims.\n' >> "$TMP_DIR/avoid-pushback/README.md"
assert_fails "deprecated glossary term pushback rejected" "$TMP_DIR/avoid-pushback" "pushback"

cp -r "$VALID_REPO" "$TMP_DIR/avoid-override"
printf '\nUsers can override the rule.\n' >> "$TMP_DIR/avoid-override/README.md"
assert_fails "deprecated glossary term override rejected" "$TMP_DIR/avoid-override" "override"

cp -r "$VALID_REPO" "$TMP_DIR/avoid-disable"
printf '\nYou can disable the plugin anytime.\n' >> "$TMP_DIR/avoid-disable/README.md"
assert_fails "deprecated glossary term disable rejected" "$TMP_DIR/avoid-disable" "disable"

cp -r "$VALID_REPO" "$TMP_DIR/conflated-skill"
printf '\nRun /think-first as an always-on rule.\n' >> "$TMP_DIR/conflated-skill/README.md"
assert_fails "conflating /think-first with Always-On Rule rejected" "$TMP_DIR/conflated-skill" "conflates /think-first"

# Slice 3 negative fixtures: CLI flags and CLI/IDE platform coverage
cp -r "$VALID_REPO" "$TMP_DIR/unknown-cli-flag"
printf '\nRun `./install.sh --cursor-global`.\n' >> "$TMP_DIR/unknown-cli-flag/README.md"
assert_fails "unknown install.sh CLI flag rejected" "$TMP_DIR/unknown-cli-flag" "unknown install.sh CLI flag '--cursor-global'"

cp -r "$VALID_REPO" "$TMP_DIR/missing-ag-dedup-note"
sed 's/pick only one mode to avoid duplicate injection//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-ag-dedup-note/README.md"
assert_fails "missing Antigravity duplicate-injection note rejected" "$TMP_DIR/missing-ag-dedup-note" "duplicate injection"

cp -r "$VALID_REPO" "$TMP_DIR/missing-cursor-user-rules"
sed 's/Settings -> Customize -> Rules/global settings/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-cursor-user-rules/README.md"
assert_fails "missing Cursor Settings -> Customize -> Rules note rejected" "$TMP_DIR/missing-cursor-user-rules" "Settings -> Customize -> Rules"

cp -r "$VALID_REPO" "$TMP_DIR/missing-codex-override-note"
sed 's/AGENTS\.override\.md/alt config/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-codex-override-note/README.md"
assert_fails "missing Codex AGENTS.override.md note rejected" "$TMP_DIR/missing-codex-override-note" "AGENTS.override.md"

cp -r "$VALID_REPO" "$TMP_DIR/missing-claude-section"
sed 's/Claude Code/Other CLI/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-claude-section/README.md"
assert_fails "missing Claude Code section rejected" "$TMP_DIR/missing-claude-section" "Claude Code"

# Slice 4 negative fixtures: Web chats and relative internal links
cp -r "$VALID_REPO" "$TMP_DIR/missing-chatgpt-limit"
sed 's/1,500 characters/a character cap/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-chatgpt-limit/README.md"
assert_fails "missing ChatGPT 1,500-char limit rejected" "$TMP_DIR/missing-chatgpt-limit" "1,500-character limit"

cp -r "$VALID_REPO" "$TMP_DIR/missing-claude-web"
sed 's/Settings -> Your Claude -> Instructions/web settings/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-claude-web/README.md"
assert_fails "missing Claude web instructions path rejected" "$TMP_DIR/missing-claude-web" "Your Claude -> Instructions"

cp -r "$VALID_REPO" "$TMP_DIR/missing-gemini-gems"
sed 's/a dedicated Gem via Gems/chat prefs/' "$VALID_REPO/README.md" > "$TMP_DIR/missing-gemini-gems/README.md"
assert_fails "missing Gemini Gems note rejected" "$TMP_DIR/missing-gemini-gems" "Gemini Gems"

cp -r "$VALID_REPO" "$TMP_DIR/missing-doc-link"
grep -v 'docs/SCIENCE.md' "$VALID_REPO/README.md" > "$TMP_DIR/missing-doc-link/README.md"
assert_fails "missing link to docs/SCIENCE.md rejected" "$TMP_DIR/missing-doc-link" "docs/SCIENCE.md"

cp -r "$VALID_REPO" "$TMP_DIR/broken-readme-link"
printf '\nSee [Broken](docs/MISSING.md).\n' >> "$TMP_DIR/broken-readme-link/README.md"
assert_fails "broken relative link in README.md rejected" "$TMP_DIR/broken-readme-link" "broken relative link 'docs/MISSING.md' in README.md"

cp -r "$VALID_REPO" "$TMP_DIR/missing-adr-0003-link"
grep -v '0003-targeted-always-on-micro-gates-and-strictly-opt-in-skill.md' "$VALID_REPO/README.md" > "$TMP_DIR/missing-adr-0003-link/README.md"
assert_fails "missing link to ADR-0003 rejected" "$TMP_DIR/missing-adr-0003-link" "docs/adr/0003-targeted-always-on-micro-gates-and-strictly-opt-in-skill.md"

cp -r "$VALID_REPO" "$TMP_DIR/stale-adr-0001-link"
printf '# Old ADR 0001\n' > "$TMP_DIR/stale-adr-0001-link/docs/adr/0001-medium-friction-always-on-plus-opt-in-socratic.md"
printf '\nSee [ADR 0001](docs/adr/0001-medium-friction-always-on-plus-opt-in-socratic.md).\n' >> "$TMP_DIR/stale-adr-0001-link/README.md"
assert_fails "stale ADR-0001 link rejected" "$TMP_DIR/stale-adr-0001-link" "stale reference to former ADR-0001"

cp -r "$VALID_REPO" "$TMP_DIR/stale-adr-0001-ref"
printf '\nSee ADR-0001 for history.\n' >> "$TMP_DIR/stale-adr-0001-ref/README.md"
assert_fails "stale ADR-0001 prose reference rejected" "$TMP_DIR/stale-adr-0001-ref" "stale reference to former ADR-0001"

cp -r "$VALID_REPO" "$TMP_DIR/stale-adr-0001-space"
printf '\nSee ADR 0001 for history.\n' >> "$TMP_DIR/stale-adr-0001-space/README.md"
assert_fails "stale ADR 0001 prose reference rejected" "$TMP_DIR/stale-adr-0001-space" "stale reference to former ADR-0001"

# Slice 5 negative fixtures: v0.2.0 micro-gates, balanced Anti-Sycophancy, Bypass top risk, /think-first
cp -r "$VALID_REPO" "$TMP_DIR/missing-debug-gate"
grep -v 'Debug Gate' "$VALID_REPO/README.md" > "$TMP_DIR/missing-debug-gate/README.md"
assert_fails "missing Debug Gate rejected" "$TMP_DIR/missing-debug-gate" "Debug Gate"

cp -r "$VALID_REPO" "$TMP_DIR/missing-blueprint-first"
grep -v 'Blueprint First' "$VALID_REPO/README.md" > "$TMP_DIR/missing-blueprint-first/README.md"
assert_fails "missing Blueprint First rejected" "$TMP_DIR/missing-blueprint-first" "Blueprint First"

cp -r "$VALID_REPO" "$TMP_DIR/missing-blueprint-unfamiliar"
sed 's/ if unfamiliar//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-blueprint-unfamiliar/README.md"
assert_fails "Blueprint First missing unfamiliar fallback rejected" "$TMP_DIR/missing-blueprint-unfamiliar" "when unfamiliar"

cp -r "$VALID_REPO" "$TMP_DIR/missing-context-first-prop"
sed 's/checks context first and //' "$VALID_REPO/README.md" > "$TMP_DIR/missing-context-first-prop/README.md"
assert_fails "missing context-first Proportionality rejected" "$TMP_DIR/missing-context-first-prop" "context-first Proportionality"

cp -r "$VALID_REPO" "$TMP_DIR/missing-balanced-anti-syc"
sed 's/ and acknowledges directly when a proposal is valid//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-balanced-anti-syc/README.md"
assert_fails "missing balanced Anti-Sycophancy rejected" "$TMP_DIR/missing-balanced-anti-syc" "confirm plainly when sound"

cp -r "$VALID_REPO" "$TMP_DIR/missing-bypass-top-risk"
sed 's/ plus the main risk to check//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-bypass-top-risk/README.md"
assert_fails "missing top risk in Explicit Bypass rejected" "$TMP_DIR/missing-bypass-top-risk" "top risk to verify"

cp -r "$VALID_REPO" "$TMP_DIR/missing-bypass-non-lecturing"
sed 's/with no lecturing //' "$VALID_REPO/README.md" > "$TMP_DIR/missing-bypass-non-lecturing/README.md"
assert_fails "missing non-lecturing Explicit Bypass rejected" "$TMP_DIR/missing-bypass-non-lecturing" "non-lecturing immediate Explicit Bypass"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-manual-invocation"
sed 's/manual invocation only via `disable-model-invocation: true`, //' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-manual-invocation/README.md"
assert_fails "missing /think-first manual invocation rejected" "$TMP_DIR/missing-skill-manual-invocation" "strict manual invocation"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-no-autotrigger"
sed 's/, never auto-triggers from casual chat//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-no-autotrigger/README.md"
assert_fails "missing /think-first no auto-trigger rejected" "$TMP_DIR/missing-skill-no-autotrigger" "does not auto-trigger"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-silent-inspect"
sed 's/reads context silently //' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-silent-inspect/README.md"
assert_fails "missing /think-first silent context inspection rejected" "$TMP_DIR/missing-skill-silent-inspect" "silent context inspection"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-hypotheses-fallback"
sed 's/offers two to three plausible hypotheses when you have no clue, //' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-hypotheses-fallback/README.md"
assert_fails "missing /think-first hypotheses fallback rejected" "$TMP_DIR/missing-skill-hypotheses-fallback" "2-3 plausible hypotheses fallback"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-hint-bound"
sed 's/at 2 sentences max//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-hint-bound/README.md"
assert_fails "missing /think-first 2-sentence hint bound rejected" "$TMP_DIR/missing-skill-hint-bound" "2-sentence progressive hint bound"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-three-hint-unlock"
sed 's/, following 3 hints offers to reveal the solution//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-three-hint-unlock/README.md"
assert_fails "missing /think-first 3-hint unlock offer rejected" "$TMP_DIR/missing-skill-three-hint-unlock" "3-hint offer to unlock"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-conditional-phase3"
sed 's/if useful //' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-conditional-phase3/README.md"
assert_fails "missing conditional Phase 3 question rejected" "$TMP_DIR/missing-skill-conditional-phase3" "conditional Phase 3"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-phase3-eval"
sed 's/and evaluates the response before concluding, //' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-phase3-eval/README.md"
assert_fails "missing Phase 3 reply evaluation rejected" "$TMP_DIR/missing-skill-phase3-eval" "Phase 3 reply"

cp -r "$VALID_REPO" "$TMP_DIR/missing-skill-multilingual-escape"
sed 's/ or any language equivalent (`montre-moi`)//' "$VALID_REPO/README.md" > "$TMP_DIR/missing-skill-multilingual-escape/README.md"
assert_fails "missing multilingual show me escape rejected" "$TMP_DIR/missing-skill-multilingual-escape" "multilingual equivalents"

# Live repository README validation
"$SELF_PATH" --validate "$REPO_ROOT"
