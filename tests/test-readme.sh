#!/usr/bin/env bash
set -euo pipefail

SELF_PATH="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")"
REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"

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

# Five pillars + Proportionality + Explicit Bypass + /think-first Companion Skill
require_prose(r"Surface\s+Assumptions", "must explain Pillar 1 (Surface Assumptions)")
require_prose(r"Flag\s+Confusion", "must explain Pillar 2 (Flag Confusion)")
require_prose(r"Present\s+Trade-?offs", "must explain Pillar 3 (Present Trade-offs)")
require_prose(r"simpler\s+(?:approach|option|alternative)", "must note calling out a simpler approach in Present Trade-offs")
require_prose(r"No\s+Black-Box\s+Answers", "must explain Pillar 5 (No Black-Box Answers)")
require_prose(r"zero\s+ceremony", "must explain Proportionality (zero ceremony on trivial tasks)")
require_prose(r"just\s+do\s+it", "must document Explicit Bypass trigger 'just do it'")
require_prose(r"mode\s+rapide", "must document Explicit Bypass trigger 'mode rapide'")
require_prose(r"skip\s+questions", "must document Explicit Bypass trigger 'skip questions'")
require_prose(r"/think-first", "must document the /think-first Companion Skill")
require_prose(r"show\s+me", "must document the 'show me' escape in /think-first")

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

# Relative Markdown link extraction & resolution
def extract_relative_links(md_text: str):
    stripped = re.sub(r"(?:^|\n)[ \t]*```[\s\S]*?\n[ \t]*```[ \t]*(?=\n|\Z)", "\n", md_text)
    stripped = re.sub(r"`[^`\n]+`", " ", stripped)
    links = []
    for m in re.finditer(r"!?\[[^\]]*\]\(([^)\n]+)\)", stripped):
        raw_target = m.group(1).strip()
        if not raw_target:
            continue
        if raw_target.startswith("<") and ">" in raw_target:
            raw_target = raw_target[1 : raw_target.index(">")].strip()
        else:
            raw_target = re.split(r"\s+", raw_target, maxsplit=1)[0]
        if re.match(r"^(?:[a-zA-Z][a-zA-Z0-9+.-]*:|//|#)", raw_target):
            continue
        path_part = raw_target.split("#", 1)[0].split("?", 1)[0]
        if path_part:
            links.append(path_part)
    return links

doc_files_to_check = [
    readme_path,
    os.path.join(repo_dir, "docs", "SCIENCE.md"),
    os.path.join(repo_dir, "docs", "EVALS.md"),
]

readme_resolved_targets = set()
for src_file in doc_files_to_check:
    if not os.path.isfile(src_file):
        print(f"ERROR: expected documentation file missing for link check: {os.path.relpath(src_file, repo_dir)}", file=sys.stderr)
        sys.exit(1)
    with open(src_file, "r", encoding="utf-8") as df:
        src_text = df.read()
    src_dir = os.path.dirname(os.path.abspath(src_file))
    for rel_target in extract_relative_links(src_text):
        resolved = os.path.realpath(os.path.join(src_dir, rel_target))
        if not (resolved == repo_real or resolved.startswith(repo_real + os.sep)):
            print(
                f"ERROR: relative link '{rel_target}' in {os.path.relpath(src_file, repo_dir)} escapes repository root",
                file=sys.stderr,
            )
            sys.exit(1)
        if not os.path.exists(resolved):
            print(
                f"ERROR: broken relative link '{rel_target}' in {os.path.relpath(src_file, repo_dir)}",
                file=sys.stderr,
            )
            sys.exit(1)
        if os.path.abspath(src_file) == os.path.abspath(readme_path):
            readme_resolved_targets.add(os.path.relpath(resolved, repo_real).replace(os.sep, "/"))

required_readme_doc_links = (
    "docs/SCIENCE.md",
    "docs/EVALS.md",
    "GLOSSARY.md",
    "docs/adr/0001-medium-friction-always-on-plus-opt-in-socratic.md",
    "docs/adr/0002-single-canonical-rule-under-1500-chars.md",
)
for req_doc in required_readme_doc_links:
    if req_doc not in readme_resolved_targets:
        print(f"ERROR: README.md must contain a relative Markdown link to '{req_doc}'", file=sys.stderr)
        sys.exit(1)

# Strip fenced code blocks, inline code spans, and URLs before checking deprecated GLOSSARY _Avoid_ prose terms
prose_only = re.sub(r"(?:^|\n)[ \t]*```[\s\S]*?\n[ \t]*```[ \t]*(?=\n|\Z)", "\n", outside_text)
prose_only = re.sub(r"`[^`\n]+`", " ", prose_only)
prose_only = re.sub(r"https?://\S+", " ", prose_only)
prose_only = re.sub(r"\s+", " ", prose_only).strip()

avoid_terms = (
    ("brainrot / brain rot", r"\bbrain\s*rot\b"),
    ("automation", r"\bautomation\b"),
    ("delegation", r"\bdelegation\b"),
    ("guardrail", r"\bguardrails?\b"),
    ("obstacle", r"\bobstacles?\b"),
    ("slow mode", r"\bslow\s+mode\b"),
    ("blocker", r"\bblockers?\b"),
    ("confirmation prompt", r"\bconfirmation\s+prompts?\b"),
    ("workflow", r"\bworkflows?\b"),
    ("system prompt", r"\bsystem\s+prompts?\b"),
    ("default mode", r"\bdefault\s+mode\b"),
    ("contrarianism", r"\bcontrarianism\b"),
    ("devil's advocate", r"\bdevil'?s\s+advocate\b"),
    ("pushback", r"\bpushback\b"),
    ("strict mode", r"\bstrict\s+mode\b"),
    ("uniform friction", r"\buniform\s+friction\b"),
    ("override", r"\boverrid(?:e|es|ing)\b"),
    ("disable", r"\bdisabl(?:e|ed|es|ing)\b"),
    ("silent skip", r"\bsilent\s+skip\b"),
    ("always-on skill", r"\balways[- ]on\s+skill\b"),
)
for term_label, pat in avoid_terms:
    if re.search(pat, prose_only, re.IGNORECASE):
        print(f"ERROR: README.md uses deprecated GLOSSARY.md _Avoid_ term '{term_label}' in prose", file=sys.stderr)
        sys.exit(1)

if re.search(r"/think-first\s+(?:is|as|acts?\s+as|serves?\s+as|runs?\s+as)\s+(?:an?\s+)?always[- ]on\s+rule", prose_only, re.IGNORECASE):
    print("ERROR: README.md conflates /think-first Companion Skill with Always-On Rule", file=sys.stderr)
    sys.exit(1)
PY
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

assert_passes() {
  local label="$1"
  local repo_dir="$2"
  if ! "$SELF_PATH" --validate "$repo_dir" >/dev/null 2>&1; then
    printf 'FAIL [%s]: expected README validation to pass for %s\n' "$label" "$repo_dir" >&2
    "$SELF_PATH" --validate "$repo_dir" || true
    return 1
  fi
}

assert_fails() {
  local label="$1"
  local repo_dir="$2"
  local expected_err="${3:-}"
  local err_out

  if err_out="$("$SELF_PATH" --validate "$repo_dir" 2>&1 >/dev/null)"; then
    printf 'FAIL [%s]: expected README validation to fail for %s\n' "$label" "$repo_dir" >&2
    return 1
  fi

  if [ -n "$expected_err" ] && ! printf '%s\n' "$err_out" | grep -qF "$expected_err"; then
    printf 'FAIL [%s]: expected error containing "%s", got: %s\n' "$label" "$expected_err" "$err_out" >&2
    return 1
  fi
}

make_valid_repo_fixture() {
  local dir="$1"
  mkdir -p "$dir/rules" "$dir/docs/adr"
  cat > "$dir/rules/AGENTS.md" <<'EOF'
# Fixture Thinking Baseline

Always respond in the user language across all fields.
Keep effort proportional to stakes: zero ceremony on simple requests.
EOF
  printf '# Glossary Fixture\n' > "$dir/GLOSSARY.md"
  printf '# ADR 0001 Fixture\n' > "$dir/docs/adr/0001-medium-friction-always-on-plus-opt-in-socratic.md"
  printf '# ADR 0002 Fixture\n' > "$dir/docs/adr/0002-single-canonical-rule-under-1500-chars.md"
  cat > "$dir/docs/SCIENCE.md" <<'EOF'
# Science Fixture
See [Glossary](../GLOSSARY.md) and [ADR-0001](adr/0001-medium-friction-always-on-plus-opt-in-socratic.md).
EOF
  cat > "$dir/docs/EVALS.md" <<'EOF'
# Evals Fixture
See [ADR-0002](adr/0002-single-canonical-rule-under-1500-chars.md).
EOF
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
**Productive Friction** uses calibrated **Cognitive Forcing Functions** across two layers: an **Always-On Rule** and the opt-in `/think-first` **Companion Skill** (with an immediate `show me` escape).

The baseline enforces five pillars and two controls:
- **Surface Assumptions** before guessing on ambiguous prompts.
- **Flag Confusion** instead of smoothing over contradictory premises.
- **Present Trade-offs** across options and name a simpler approach when available.
- **Anti-Sycophancy** to test weak reasoning neutrally.
- **No Black-Box Answers** by explaining the root cause on complex issues.
- **Proportionality** keeps trivial edits at zero ceremony.
- **Explicit Bypass** (`just do it`, `mode rapide`, `skip questions`) runs directly with a brief closing assumptions note.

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
- [ADR 0001](docs/adr/0001-medium-friction-always-on-plus-opt-in-socratic.md)
- [ADR 0002](docs/adr/0002-single-canonical-rule-under-1500-chars.md)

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

cp -r "$VALID_REPO" "$TMP_DIR/broken-science-link"
printf '\nSee [Missing ADR](adr/9999-missing.md).\n' >> "$TMP_DIR/broken-science-link/docs/SCIENCE.md"
assert_fails "broken relative link in docs/SCIENCE.md rejected" "$TMP_DIR/broken-science-link" "broken relative link 'adr/9999-missing.md' in docs/SCIENCE.md"

cp -r "$VALID_REPO" "$TMP_DIR/broken-evals-link"
printf '\nSee [Missing](../NOPE.md).\n' >> "$TMP_DIR/broken-evals-link/docs/EVALS.md"
assert_fails "broken relative link in docs/EVALS.md rejected" "$TMP_DIR/broken-evals-link" "broken relative link '../NOPE.md' in docs/EVALS.md"

# Live repository README validation
"$SELF_PATH" --validate "$REPO_ROOT"
