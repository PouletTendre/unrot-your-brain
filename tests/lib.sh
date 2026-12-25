#!/usr/bin/env bash
# Shared test helpers sourced by tests/test-*.sh suites (not a standalone test suite).

detect_utf8_locale() {
  if command -v locale >/dev/null 2>&1; then
    local avail_locales pat match
    avail_locales="$(locale -a 2>/dev/null || true)"
    for pat in '^C\.(utf-?8)$' '^en_US\.(utf-?8)$' '\.(utf-?8)$' '^UTF-8$'; do
      match="$(printf '%s\n' "$avail_locales" | grep -iE "$pat" | head -n 1 || true)"
      if [ -n "$match" ]; then
        printf '%s' "$match"
        return 0
      fi
    done
  fi
  return 1
}

count_utf8_chars() {
  local file_path="$1"
  local utf8_loc
  if utf8_loc="$(detect_utf8_locale)"; then
    LC_ALL="$utf8_loc" wc -m < "$file_path" | tr -d '[:space:]'
  else
    LC_ALL=C tr -d '\200-\277' < "$file_path" | LC_ALL=C wc -c | tr -d '[:space:]'
  fi
}

assert_passes() {
  local label="$1"
  shift
  if ! "$SELF_PATH" --validate "$@" >/dev/null 2>&1; then
    printf 'FAIL [%s]: expected validation to pass for %s\n' "$label" "$1" >&2
    "$SELF_PATH" --validate "$@" || true
    return 1
  fi
}

assert_fails() {
  local label="$1"
  local target="$2"
  local expected_err="${3:-}"
  shift 2
  if [ "$#" -gt 0 ]; then
    shift
  fi
  local err_out

  if err_out="$("$SELF_PATH" --validate "$target" "$@" 2>&1 >/dev/null)"; then
    printf 'FAIL [%s]: expected validation to fail for %s\n' "$label" "$target" >&2
    return 1
  fi

  if [ -n "$expected_err" ] && ! printf '%s\n' "$err_out" | grep -qF -- "$expected_err"; then
    printf 'FAIL [%s]: expected error containing "%s", got: %s\n' "$label" "$expected_err" "$err_out" >&2
    return 1
  fi
}

write_valid_rule_fixture() {
  local dest_path="$1"
  mkdir -p "$(dirname -- "$dest_path")"
  cat > "$dest_path" <<'EOF'
Apply thinking support across all domains (coding, writing, research, strategy).
Always respond in the user's language.
Inspect available context first; handle trivial, unambiguous requests and obvious errors with zero ceremony.
When ambiguity remains, list assumptions and possible interpretations and ask which is meant first.
When instructions rely on contradictions, confusion, or fragile premises, highlight them directly.
For consequential choices, lay out 2-3 concrete options with trade-offs and explicitly note when a simpler approach exists.
Avoid reflexive agreement, yet confirm plainly when reasoning holds; test weak reasoning, blind spots, and edge cases neutrally, critiquing reasoning rather than the person.
On complex or unfamiliar topics, avoid black-box replies by explaining root cause or mental model.
On non-trivial raw pasted errors without a hypothesis, pause the fix, pinpoint the key signal, and request a brief hypothesis or first check.
Before creating a new non-trivial script, module, memo, or plan without an outline, request a 3-5 bullet sketch (or a scaffold with 2-3 choices if unfamiliar), review it, then build.
Adapt style naturally; avoid rigid template headers.
If told "just do it", "mode rapide", or "skip questions", proceed immediately without blocking or lecturing, closing with one short line noting assumptions and the main risk to verify.
EOF
}

assert_no_avoided_glossary_terms() {
  local label="$1"
  local file_path="$2"
  shift 2
  python3 - "$label" "$file_path" "$@" <<'PY'
import re
import sys

label = sys.argv[1]
file_path = sys.argv[2]
args = sys.argv[3:]

strip_citations = False
exclude_blocks = []
i = 0
while i < len(args):
    if args[i] == "--strip-citations":
        strip_citations = True
        i += 1
    elif args[i] == "--exclude-block" and i + 1 < len(args):
        exclude_blocks.append(args[i + 1])
        i += 2
    else:
        print(f"ERROR: unknown argument to assert_no_avoided_glossary_terms: {args[i]}", file=sys.stderr)
        sys.exit(2)

with open(file_path, "r", encoding="utf-8") as f:
    text = f.read()

for block_name in exclude_blocks:
    begin_m = re.escape(f"<!-- BEGIN {block_name} -->")
    end_m = re.escape(f"<!-- END {block_name} -->")
    text = re.sub(rf"{begin_m}[\s\S]*?{end_m}", " ", text)

# Strip fenced code blocks, inline code spans, and URLs before checking prose.
prose = re.sub(r"(?:^|\n)[ \t]*```[\s\S]*?\n[ \t]*```[ \t]*(?=\n|\Z)", "\n", text)
prose = re.sub(r"`[^`\n]+`", " ", prose)
prose = re.sub(r"https?://\S+", " ", prose)
prose = re.sub(r"\s+", " ", prose).strip()

if strip_citations:
    cited_title_patterns = (
        r"Generative\s+AI\s+without\s+guardrails\s+can\s+harm\s+learning(?::\s*Evidence\s+from\s+high\s+school\s+mathematics)?",
        r"Your\s+Brain\s+on\s+ChatGPT:\s*Accumulation\s+of\s+Cognitive\s+Debt\s+when\s+Using\s+an\s+AI\s+Assistant\s+for\s+Essay\s+Writing\s+Task",
        r"How\s+AI\s+Impacts\s+Skill\s+Formation",
        r"How\s+AI\s+assistance\s+impacts\s+the\s+formation\s+of\s+coding\s+skills",
        r"The\s+Impact\s+of\s+Generative\s+AI\s+on\s+Critical\s+Thinking:\s*Self-Reported\s+Reductions\s+in\s+Cognitive\s+Effort\s+and\s+Confidence\s+Effects\s+From\s+a\s+Survey\s+of\s+Knowledge\s+Workers",
        r"AI\s+Tools\s+in\s+Society:\s*Impacts\s+on\s+Cognitive\s+Offloading\s+and\s+the\s+Future\s+of\s+Critical\s+Thinking",
        r"Thinking[—\-–]+Fast,\s*Slow,\s*and\s*Artificial:\s*How\s+AI\s+is\s+Reshaping\s+Human\s+Reasoning\s+and\s+the\s+Rise\s+of\s+Cognitive\s+Surrender",
        r"To\s+Trust\s+or\s+to\s+Think:\s*Cognitive\s+Forcing\s+Functions\s+Can\s+Reduce\s+Overreliance\s+on\s+AI\s+in\s+AI-Assisted\s+Decision-Making",
        r"Feeling\s+Right\s+vs\.\s*Being\s+Right:\s*How\s+AI\s+Sycophancy\s+Affects\s+Value-Laden\s+Deliberation",
        r"Who\s+Thinks\s+First\?\s*Designing\s+Productive\s+Friction\s+with\s+Engage-to-Unlock\s+GenAI",
        r'["“\']AI\s+Delegation["”\']',
    )
    for pat in cited_title_patterns:
        prose = re.sub(pat, " [CITED_LITERAL] ", prose, flags=re.IGNORECASE)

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
    if re.search(pat, prose, re.IGNORECASE):
        print(
            f"ERROR: {label} uses deprecated GLOSSARY.md _Avoid_ term '{term_label}' in prose",
            file=sys.stderr,
        )
        sys.exit(1)

if re.search(
    r"/think-first\s+(?:is|as|acts?\s+as|serves?\s+as|runs?\s+as)\s+(?:an?\s+)?always[- ]on\s+rule",
    prose,
    re.IGNORECASE,
):
    print(f"ERROR: {label} conflates /think-first Companion Skill with Always-On Rule", file=sys.stderr)
    sys.exit(1)
PY
}

assert_valid_relative_links() {
  local repo_dir="$1"
  shift
  python3 - "$repo_dir" "$@" <<'PY'
import os
import re
import sys

repo_dir = sys.argv[1]
args = sys.argv[2:]
repo_real = os.path.realpath(repo_dir)

files = []
required_targets = []
i = 0
while i < len(args):
    if args[i] == "--require" and i + 1 < len(args):
        required_targets.append(args[i + 1])
        i += 2
    else:
        files.append(args[i])
        i += 1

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

resolved_targets_by_file = {}
for src_file in files:
    if not os.path.isfile(src_file):
        print(
            f"ERROR: expected documentation file missing for link check: {os.path.relpath(src_file, repo_dir)}",
            file=sys.stderr,
        )
        sys.exit(1)
    with open(src_file, "r", encoding="utf-8") as df:
        src_text = df.read()
    src_dir = os.path.dirname(os.path.abspath(src_file))
    resolved_set = set()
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
        resolved_set.add(os.path.relpath(resolved, repo_real).replace(os.sep, "/"))
    resolved_targets_by_file[src_file] = resolved_set

if required_targets and files:
    for src_file in files:
        file_targets = resolved_targets_by_file[src_file]
        file_name = os.path.basename(src_file)
        for req_doc in required_targets:
            if req_doc not in file_targets:
                print(f"ERROR: {file_name} must contain a relative Markdown link to '{req_doc}'", file=sys.stderr)
                sys.exit(1)
PY
}

assert_no_stale_adr0001() {
  local label="$1"
  local file_path="$2"
  python3 - "$label" "$file_path" <<'PY'
import re
import sys

label, file_path = sys.argv[1], sys.argv[2]
with open(file_path, "r", encoding="utf-8") as f:
    content = f.read()

stale_re = re.compile(
    r"\bADR[- ]?0001\b|0001-medium-friction-always-on-plus-opt-in-socratic\.md",
    re.IGNORECASE,
)
if stale_re.search(content):
    print(
        f"ERROR: {label} contains stale reference to former ADR-0001 (use ADR-0003 instead)",
        file=sys.stderr,
    )
    sys.exit(1)
PY
}
