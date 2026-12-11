#!/usr/bin/env bash
set -euo pipefail

SELF_PATH="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")"
REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
CANONICAL_RULE="$REPO_ROOT/rules/AGENTS.md"

detect_utf8_locale() {
  if command -v locale >/dev/null 2>&1; then
    if locale -a 2>/dev/null | grep -qiE '^C\.(utf-?8)$'; then
      printf 'C.UTF-8'
      return
    fi
    if locale -a 2>/dev/null | grep -qiE '^en_US\.(utf-?8)$'; then
      printf 'en_US.UTF-8'
      return
    fi
  fi
  printf 'UTF-8'
}

UTF8_LOC="$(detect_utf8_locale)"

validate_rule_file() {
  local file_path="$1"
  local first_line
  local char_count
  local byte_count

  if [ ! -f "$file_path" ]; then
    printf 'ERROR: rule file does not exist: %s\n' "$file_path" >&2
    return 1
  fi

  if [ ! -s "$file_path" ]; then
    printf 'ERROR: rule file is empty: %s\n' "$file_path" >&2
    return 1
  fi

  first_line="$(head -n 1 "$file_path" | tr -d '\r')"
  if printf '%s\n' "$first_line" | grep -qE '^---[[:space:]]*$'; then
    printf 'ERROR: rule file must not start with YAML frontmatter: %s\n' "$file_path" >&2
    return 1
  fi

  if grep -qE '^(trigger|alwaysApply|globs|applyTo):|^</?rule([[:space:]>]|$)' "$file_path"; then
    printf 'ERROR: rule file contains proprietary rule syntax: %s\n' "$file_path" >&2
    return 1
  fi

  char_count="$(LC_ALL="$UTF8_LOC" wc -m < "$file_path" | tr -d '[:space:]')"
  byte_count="$(LC_ALL=C wc -c < "$file_path" | tr -d '[:space:]')"

  if [ "$char_count" -gt 1500 ]; then
    printf 'ERROR: rule file exceeds 1500 UTF-8 characters (%s > 1500): %s\n' "$char_count" "$file_path" >&2
    return 1
  fi

  if [ "$byte_count" -gt 1500 ]; then
    printf 'ERROR: rule file exceeds 1500 bytes (%s > 1500): %s\n' "$byte_count" "$file_path" >&2
    return 1
  fi

  local collapsed
  collapsed="$(tr '\n' ' ' < "$file_path")"

  if ! printf '%s\n' "$collapsed" | grep -qiE '(all|every)[[:space:]]+domains?|domains?[[:space:]]+of[[:space:]]+thought'; then
    printf 'ERROR: rule file must apply across all domains of thought: %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE 'coding' || ! printf '%s\n' "$collapsed" | grep -qiE 'writing|strategy|research|learning|decision'; then
    printf 'ERROR: rule file must span coding and non-coding domains: %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE "(reply|respond|answer)[^.]*(user'?s?[^.]*language|language of the (user|prompt))"; then
    printf 'ERROR: rule file must instruct replying in the user language: %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE 'ambig|underspecif' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'assumptions?' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'interpretations?' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'ask|clarif'; then
    printf 'ERROR: rule file must cover Pillar 1 (Surface Assumptions on ambiguity): %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE 'confus|contradict|conflict|inconsisten' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'flag|point out|call out|highlight|surface'; then
    printf 'ERROR: rule file must cover Pillar 2 (Flag Confusion/contradictions): %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE '2-3|2–3|two to three|two or three' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'options?|alternatives?|approaches?' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'trade-?offs?' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'simpl(er|est)'; then
    printf 'ERROR: rule file must cover Pillar 3 (Present 2-3 trade-offs + simpler option): %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE 'anti-?sycophancy|reflexive agreement|validate[^.]*default|agree by default' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'blind spots?|edge cases?|weak reasoning' \
     || ! printf '%s\n' "$collapsed" | grep -qiE '(target|critiqu|address|challeng|evaluat)[^.]*reasoning[^.]*(rather than|not|never)[^.]*person'; then
    printf 'ERROR: rule file must cover Pillar 4 (Anti-Sycophancy targeting reasoning, not person): %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE 'black-?box' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'root cause|mental model' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'complex|unfamiliar|errors?|debug'; then
    printf 'ERROR: rule file must cover Pillar 5 (No Black-Box Answers): %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE 'trivial|routine|unambiguous' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'zero ceremony|no ceremony|without ceremony'; then
    printf 'ERROR: rule file must enforce Proportionality (zero ceremony on trivial tasks): %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE 'natural(ly)?|adaptive|conversational' \
     || ! printf '%s\n' "$collapsed" | grep -qiE 'template|headers?|boilerplate'; then
    printf 'ERROR: rule file must require natural adaptive formatting without forced templates: %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiF 'just do it' \
     || ! printf '%s\n' "$collapsed" | grep -qiF 'mode rapide' \
     || ! printf '%s\n' "$collapsed" | grep -qiF 'skip questions'; then
    printf 'ERROR: rule file must include Explicit Bypass phrases (just do it, mode rapide, skip questions): %s\n' "$file_path" >&2
    return 1
  fi

  if ! printf '%s\n' "$collapsed" | grep -qiE '(execute|act|proceed)[^.]*(immediately|directly)[^.]*(without blocking|no blocking)' \
     || ! printf '%s\n' "$collapsed" | grep -qiE '(clos(e|ing)|end)[^.]*(one-?line|one (brief|short) line|single line)[^.]*assumptions?'; then
    printf 'ERROR: rule file must specify immediate bypass execution and a one-line closing assumptions note: %s\n' "$file_path" >&2
    return 1
  fi

  if printf '%s\n' "$collapsed" | grep -qiE 'et al\.|(^|[^[:alnum:]_])(CSCW|CHI|PNAS|ACL|NEJM|ICML|NeurIPS)([^[:alnum:]_]|$)|\((19|20)[0-9]{2}\)|doi:|arXiv:|https?://|Bu[cç]inca|MIT Media Lab|Tamkin|Bastani|Gerlich|Bjork'; then
    printf 'ERROR: rule file must not contain academic citations, study references, or URLs: %s\n' "$file_path" >&2
    return 1
  fi

  if grep -qE '^[[:space:]]*(```|~~~)' "$file_path" \
     || grep -qiE '^[[:space:]]*(#*[[:space:]]*)?(Extended[[:space:]]+)?Examples?:|^[[:space:]]*(User|Assistant|Human|AI):' "$file_path"; then
    printf 'ERROR: rule file must not contain extended examples or code/dialogue blocks: %s\n' "$file_path" >&2
    return 1
  fi

  return 0
}

if [ "${1:-}" = "--validate" ]; then
  if [ "$#" -ne 2 ]; then
    printf 'Usage: %s --validate <file>\n' "$0" >&2
    exit 2
  fi
  validate_rule_file "$2"
  exit $?
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

assert_passes() {
  local label="$1"
  local file_path="$2"
  if ! "$SELF_PATH" --validate "$file_path" >/dev/null 2>&1; then
    printf 'FAIL [%s]: expected validation to pass for %s\n' "$label" "$file_path" >&2
    return 1
  fi
}

assert_fails() {
  local label="$1"
  local file_path="$2"
  local expected_err="${3:-}"
  local err_out

  if err_out="$("$SELF_PATH" --validate "$file_path" 2>&1 >/dev/null)"; then
    printf 'FAIL [%s]: expected validation to fail for %s\n' "$label" "$file_path" >&2
    return 1
  fi

  if [ -n "$expected_err" ] && ! printf '%s\n' "$err_out" | grep -qF "$expected_err"; then
    printf 'FAIL [%s]: expected error containing "%s", got: %s\n' "$label" "$expected_err" "$err_out" >&2
    return 1
  fi
}

# Slice 1 & 2 fixture checks
: > "$TMP_DIR/empty.md"
printf 'Non-empty rule stub.\n' > "$TMP_DIR/nonempty.md"

assert_fails "missing file rejected" "$TMP_DIR/does-not-exist.md" "does not exist"
assert_fails "empty file rejected" "$TMP_DIR/empty.md" "is empty"
assert_fails "minimal stub missing contracts rejected" "$TMP_DIR/nonempty.md" "all domains of thought"

cat > "$TMP_DIR/frontmatter.md" <<'EOF'
---
trigger: always_on
---
# Productive Friction
EOF
assert_fails "YAML frontmatter rejected" "$TMP_DIR/frontmatter.md" "YAML frontmatter"

printf 'alwaysApply: true\n# Productive Friction\n' > "$TMP_DIR/always_apply.md"
assert_fails "Cursor alwaysApply syntax rejected" "$TMP_DIR/always_apply.md" "proprietary rule syntax"

printf 'globs: **/*.ts\n# Productive Friction\n' > "$TMP_DIR/globs.md"
assert_fails "proprietary globs syntax rejected" "$TMP_DIR/globs.md" "proprietary rule syntax"

# Independent valid baseline fixture (distinct wording from rules/AGENTS.md)
cat > "$TMP_DIR/valid_baseline.md" <<'EOF'
Apply calibrated thinking support across all domains including coding, writing, strategy, research, learning, and decision-making.
Always respond in the user's language.
Keep effort proportional to stakes and ambiguity: handle trivial, unambiguous requests directly with zero ceremony.
When a prompt is ambiguous or underspecified, list your assumptions and possible interpretations and ask which one is meant before proceeding.
When instructions conflict or premises contain contradictions or confusion, highlight them directly rather than glossing over them.
For consequential choices, lay out 2-3 concrete options with their trade-offs and explicitly state when a simpler approach is available.
Avoid reflexive agreement: test weak reasoning, blind spots, and edge cases neutrally, critiquing the reasoning rather than the person.
On complex or unfamiliar topics and errors, avoid black-box replies by briefly explaining the root cause or mental model.
Adapt style naturally in prose or short bullets; avoid rigid template headers on every reply.
If told "just do it", "mode rapide", or "skip questions", proceed immediately without blocking or lecturing, closing with one short line noting key assumptions made.
EOF
assert_passes "independent valid baseline accepted" "$TMP_DIR/valid_baseline.md"

# Boundary tests extending the valid baseline
cp "$TMP_DIR/valid_baseline.md" "$TMP_DIR/exact_1500.md"
base_bytes="$(LC_ALL=C wc -c < "$TMP_DIR/exact_1500.md" | tr -d '[:space:]')"
pad_len=$((1500 - base_bytes))
printf '%*s' "$pad_len" '' | tr ' ' 'x' >> "$TMP_DIR/exact_1500.md"
assert_passes "exact 1500-char ASCII boundary accepted" "$TMP_DIR/exact_1500.md"

cp "$TMP_DIR/exact_1500.md" "$TMP_DIR/over_1501_chars.md"
printf 'x' >> "$TMP_DIR/over_1501_chars.md"
assert_fails "1501-char overflow rejected" "$TMP_DIR/over_1501_chars.md" "exceeds 1500 UTF-8 characters"

cp "$TMP_DIR/valid_baseline.md" "$TMP_DIR/over_1501_bytes.md"
pad_utf8=$((1499 - base_bytes))
printf '%*s' "$pad_utf8" '' | tr ' ' 'x' >> "$TMP_DIR/over_1501_bytes.md"
printf '\303\251' >> "$TMP_DIR/over_1501_bytes.md"
assert_fails "1500-char 1501-byte UTF-8 overflow rejected" "$TMP_DIR/over_1501_bytes.md" "exceeds 1500 bytes"

# Slice 3 negative fixtures: domain scope & user-language rule
sed '/across all domains/c\Apply calibrated thinking support only to software engineering tasks.' "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/coding_only.md"
assert_fails "coding-only scope rejected" "$TMP_DIR/coding_only.md" "all domains of thought"

grep -v "user's language" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/no_language_rule.md"
assert_fails "missing user-language reply rule rejected" "$TMP_DIR/no_language_rule.md" "user language"

# Slice 4 negative fixtures: Pillar 1 & Pillar 2
grep -v "ambiguous or underspecified" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_assumptions.md"
assert_fails "missing Surface Assumptions pillar rejected" "$TMP_DIR/missing_assumptions.md" "Pillar 1"

grep -v "contradictions or confusion" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_confusion.md"
assert_fails "missing Flag Confusion pillar rejected" "$TMP_DIR/missing_confusion.md" "Pillar 2"

# Slice 5 negative fixtures: Pillars 3, 4, & 5
grep -v "2-3 concrete options" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_tradeoffs.md"
assert_fails "missing Present Trade-offs pillar rejected" "$TMP_DIR/missing_tradeoffs.md" "Pillar 3"

sed 's/ and explicitly state when a simpler approach is available//' "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_simpler_option.md"
assert_fails "missing simpler alternative callout rejected" "$TMP_DIR/missing_simpler_option.md" "Pillar 3"

grep -v "reflexive agreement" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_anti_sycophancy.md"
assert_fails "missing Anti-Sycophancy pillar rejected" "$TMP_DIR/missing_anti_sycophancy.md" "Pillar 4"

grep -v "black-box replies" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_no_blackbox.md"
assert_fails "missing No Black-Box Answers pillar rejected" "$TMP_DIR/missing_no_blackbox.md" "Pillar 5"

# Slice 6 negative fixtures: Proportionality, Natural Formatting, Explicit Bypass
grep -v "zero ceremony" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_proportionality.md"
assert_fails "missing Proportionality rejected" "$TMP_DIR/missing_proportionality.md" "Proportionality"

grep -v "rigid template headers" "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_natural_formatting.md"
assert_fails "missing natural adaptive formatting rejected" "$TMP_DIR/missing_natural_formatting.md" "natural adaptive formatting"

sed 's/"just do it", //' "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_just_do_it.md"
assert_fails "missing bypass phrase 'just do it' rejected" "$TMP_DIR/missing_just_do_it.md" "Explicit Bypass phrases"

sed 's/"mode rapide", //' "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_mode_rapide.md"
assert_fails "missing bypass phrase 'mode rapide' rejected" "$TMP_DIR/missing_mode_rapide.md" "Explicit Bypass phrases"

sed 's/or "skip questions"//' "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_skip_questions.md"
assert_fails "missing bypass phrase 'skip questions' rejected" "$TMP_DIR/missing_skip_questions.md" "Explicit Bypass phrases"

sed 's/, closing with one short line noting key assumptions made//' "$TMP_DIR/valid_baseline.md" > "$TMP_DIR/missing_closing_note.md"
assert_fails "missing bypass closing assumptions note rejected" "$TMP_DIR/missing_closing_note.md" "closing assumptions note"

# Slice 7 negative fixtures: academic citations, URLs, and extended examples
cp "$TMP_DIR/valid_baseline.md" "$TMP_DIR/with_citation_et_al.md"
printf 'See (Bucinca et al., CSCW 2021) for details.\n' >> "$TMP_DIR/with_citation_et_al.md"
assert_fails "academic citation (et al. / venue) rejected" "$TMP_DIR/with_citation_et_al.md" "academic citations"

cp "$TMP_DIR/valid_baseline.md" "$TMP_DIR/with_study_ref.md"
printf 'Grounded in MIT Media Lab (2025) EEG findings.\n' >> "$TMP_DIR/with_study_ref.md"
assert_fails "study institution/year reference rejected" "$TMP_DIR/with_study_ref.md" "academic citations"

cp "$TMP_DIR/valid_baseline.md" "$TMP_DIR/with_url.md"
printf 'See https://example.org/science for proof.\n' >> "$TMP_DIR/with_url.md"
assert_fails "external citation URL rejected" "$TMP_DIR/with_url.md" "academic citations"

cp "$TMP_DIR/valid_baseline.md" "$TMP_DIR/with_code_example.md"
printf '```text\nSample output\n```\n' >> "$TMP_DIR/with_code_example.md"
assert_fails "fenced code block extended example rejected" "$TMP_DIR/with_code_example.md" "extended examples"

cp "$TMP_DIR/valid_baseline.md" "$TMP_DIR/with_dialogue_example.md"
printf 'Example:\nUser: Fix my app.\nAssistant: Which part?\n' >> "$TMP_DIR/with_dialogue_example.md"
assert_fails "multi-line dialogue example rejected" "$TMP_DIR/with_dialogue_example.md" "extended examples"

# Real canonical rule contract check
"$SELF_PATH" --validate "$CANONICAL_RULE"
