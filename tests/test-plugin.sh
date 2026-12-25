#!/usr/bin/env bash
set -euo pipefail

SELF_PATH="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")"
REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"

# shellcheck source=tests/lib.sh
. "$(dirname -- "$SELF_PATH")/lib.sh"

validate_manifest() {
  local plugin_dir="$1"
  local manifest_path="$plugin_dir/plugin.json"

  if [ ! -f "$manifest_path" ]; then
    printf 'ERROR: plugin manifest does not exist: %s\n' "$manifest_path" >&2
    return 1
  fi

  if [ ! -s "$manifest_path" ]; then
    printf 'ERROR: plugin manifest is empty: %s\n' "$manifest_path" >&2
    return 1
  fi

  python3 - "$plugin_dir" "$manifest_path" <<'PY'
import json
import os
import re
import sys

plugin_dir, manifest_path = sys.argv[1], sys.argv[2]

try:
    with open(manifest_path, "r", encoding="utf-8") as f:
        data = json.load(f)
except json.JSONDecodeError as exc:
    print(f"ERROR: invalid JSON in plugin manifest ({exc}): {manifest_path}", file=sys.stderr)
    sys.exit(1)

if not isinstance(data, dict):
    print(f"ERROR: plugin manifest root must be a JSON object: {manifest_path}", file=sys.stderr)
    sys.exit(1)

allowed_keys = {
    "$schema",
    "name",
    "displayName",
    "description",
    "version",
    "disabled",
    "logo",
    "suggestedPrompts",
    "skills",
    "author",
    "homepage",
    "repository",
    "license",
    "keywords",
    "extensions",
}

extra_keys = sorted(set(data.keys()) - allowed_keys)
if extra_keys:
    print(f"ERROR: unrecognized plugin manifest field(s) (additionalProperties: false): {', '.join(extra_keys)}", file=sys.stderr)
    sys.exit(1)

if "$schema" in data:
    if not isinstance(data["$schema"], str) or not data["$schema"].strip():
        print("ERROR: plugin manifest $schema must be a non-empty string", file=sys.stderr)
        sys.exit(1)
    if data["$schema"] != "https://antigravity.google/schemas/v1/plugin.json":
        print(f"ERROR: plugin manifest $schema must be https://antigravity.google/schemas/v1/plugin.json, got {data['$schema']!r}", file=sys.stderr)
        sys.exit(1)

name = data.get("name")
if not isinstance(name, str) or not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name):
    print(f"ERROR: plugin manifest 'name' must be lowercase kebab-case matching ^[a-z0-9]+(-[a-z0-9]+)*$: {name!r}", file=sys.stderr)
    sys.exit(1)

reserved_prefixes = ("antigravity-", "gemini-", "claude-", "cursor-")
if name.startswith(reserved_prefixes):
    print(f"ERROR: plugin manifest 'name' must not start with platform brand prefix: {name!r}", file=sys.stderr)
    sys.exit(1)

if "displayName" in data:
    dn = data["displayName"]
    if not isinstance(dn, str) or not dn.strip():
        print("ERROR: plugin manifest 'displayName' must be a non-empty string", file=sys.stderr)
        sys.exit(1)
    dn_lower = dn.strip().lower()
    if dn_lower.startswith(("antigravity", "gemini", "claude", "cursor")) or dn_lower.endswith(("plugin", "mcp")):
        print(f"ERROR: plugin manifest 'displayName' must not include brand prefixes or Plugin/MCP suffixes: {dn!r}", file=sys.stderr)
        sys.exit(1)

desc = data.get("description")
if not isinstance(desc, str) or not desc.strip():
    print("ERROR: plugin manifest 'description' must be a non-empty string", file=sys.stderr)
    sys.exit(1)

if "version" in data:
    ver = data["version"]
    if not isinstance(ver, str) or not re.fullmatch(r"\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?", ver):
        print(f"ERROR: plugin manifest 'version' must be a SemVer string: {ver!r}", file=sys.stderr)
        sys.exit(1)

if "disabled" in data and not isinstance(data["disabled"], bool):
    print("ERROR: plugin manifest 'disabled' must be a boolean", file=sys.stderr)
    sys.exit(1)

if "logo" in data:
    logo = data["logo"]
    if not isinstance(logo, str) or not logo.strip():
        print("ERROR: plugin manifest 'logo' must be a non-empty relative path string", file=sys.stderr)
        sys.exit(1)
    logo_path = os.path.join(plugin_dir, logo)
    if not os.path.isfile(logo_path):
        print(f"ERROR: plugin manifest 'logo' path does not exist: {logo}", file=sys.stderr)
        sys.exit(1)

if "suggestedPrompts" in data:
    sp = data["suggestedPrompts"]
    if not isinstance(sp, list) or len(sp) > 3 or any(not isinstance(item, str) or not re.search(r"\S", item) for item in sp):
        print("ERROR: plugin manifest 'suggestedPrompts' must be an array of at most 3 non-empty strings", file=sys.stderr)
        sys.exit(1)

if "skills" in data:
    sk = data["skills"]
    valid_str = isinstance(sk, str) and bool(re.search(r"\S", sk))
    valid_arr = isinstance(sk, list) and all(isinstance(item, str) and bool(re.search(r"\S", item)) for item in sk)
    if not (valid_str or valid_arr):
        print("ERROR: plugin manifest 'skills' must be a non-empty string or array of non-empty strings", file=sys.stderr)
        sys.exit(1)

if "author" in data:
    author = data["author"]
    if isinstance(author, str):
        if not author.strip():
            print("ERROR: plugin manifest 'author' string must be non-empty", file=sys.stderr)
            sys.exit(1)
    elif isinstance(author, dict):
        author_allowed = {"name", "email", "url"}
        extra_author = sorted(set(author.keys()) - author_allowed)
        if extra_author:
            print(f"ERROR: unrecognized 'author' field(s): {', '.join(extra_author)}", file=sys.stderr)
            sys.exit(1)
        for k, v in author.items():
            if not isinstance(v, str) or not v.strip():
                print(f"ERROR: plugin manifest 'author.{k}' must be a non-empty string", file=sys.stderr)
                sys.exit(1)
        if "url" in author and not author["url"].startswith("https://"):
            print("ERROR: plugin manifest 'author.url' must use https://", file=sys.stderr)
            sys.exit(1)
    else:
        print("ERROR: plugin manifest 'author' must be a string or object", file=sys.stderr)
        sys.exit(1)

if "homepage" in data:
    hp = data["homepage"]
    if not isinstance(hp, str) or not hp.startswith("https://"):
        print("ERROR: plugin manifest 'homepage' must be an https:// URL string", file=sys.stderr)
        sys.exit(1)

repo = data.get("repository")
if not isinstance(repo, str) or not repo.startswith("https://"):
    print(f"ERROR: plugin manifest 'repository' must be a plain https:// string: {repo!r}", file=sys.stderr)
    sys.exit(1)

if "license" in data:
    lic = data["license"]
    if not isinstance(lic, str) or not lic.strip():
        print("ERROR: plugin manifest 'license' must be a non-empty string", file=sys.stderr)
        sys.exit(1)
    has_license_file = any(
        fname.upper().startswith(("LICENSE", "COPYING"))
        for fname in os.listdir(plugin_dir)
        if os.path.isfile(os.path.join(plugin_dir, fname))
    )
    if not has_license_file:
        print("ERROR: plugin manifest declares 'license' without a LICENSE file in plugin root", file=sys.stderr)
        sys.exit(1)

if "keywords" in data:
    kw = data["keywords"]
    if not isinstance(kw, list) or any(not isinstance(item, str) or not item.strip() or item != item.lower() for item in kw):
        print("ERROR: plugin manifest 'keywords' must be an array of non-empty lowercase strings", file=sys.stderr)
        sys.exit(1)

if "extensions" in data:
    ext = data["extensions"]
    if not isinstance(ext, dict) or any(not isinstance(v, dict) for v in ext.values()):
        print("ERROR: plugin manifest 'extensions' must be an object of objects", file=sys.stderr)
        sys.exit(1)
PY
}

validate_rule_and_zero_duplication() {
  local plugin_dir="$1"
  local rule_path="$plugin_dir/rules/AGENTS.md"
  local rule_validator="$REPO_ROOT/tests/test-rule.sh"

  if [ -L "$rule_path" ]; then
    printf 'ERROR: canonical rule must be a regular file, not a symlink: %s\n' "$rule_path" >&2
    return 1
  fi

  if [ ! -f "$rule_path" ]; then
    printf 'ERROR: missing canonical plugin rule at rules/AGENTS.md: %s\n' "$rule_path" >&2
    return 1
  fi

  if ! "$rule_validator" --validate "$rule_path" >/dev/null 2>&1; then
    printf 'ERROR: rules/AGENTS.md fails canonical rule validation:\n' >&2
    "$rule_validator" --validate "$rule_path" >&2 || true
    return 1
  fi

  python3 - "$plugin_dir" "$rule_path" <<'PY'
import os
import re
import sys

plugin_dir, rule_path = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
rules_dir = os.path.join(plugin_dir, "rules")

for root, dirs, files in os.walk(rules_dir):
    for d in dirs:
        full_d = os.path.join(root, d)
        if os.path.islink(full_d):
            print(f"ERROR: symlink not allowed in rules/: {full_d}", file=sys.stderr)
            sys.exit(1)
        print(f"ERROR: unexpected subdirectory in rules/ (zero-duplication requires single rules/AGENTS.md): {full_d}", file=sys.stderr)
        sys.exit(1)
    for f in files:
        full_f = os.path.join(root, f)
        if os.path.islink(full_f):
            print(f"ERROR: symlink not allowed in rules/: {full_f}", file=sys.stderr)
            sys.exit(1)
        if os.path.abspath(full_f) != rule_path:
            print(f"ERROR: extra rule file detected in rules/ (duplicated or non-canonical rule): {os.path.relpath(full_f, plugin_dir)}", file=sys.stderr)
            sys.exit(1)

with open(rule_path, "r", encoding="utf-8") as rf:
    canonical_text = rf.read()

def normalize_body(text: str) -> str:
    stripped = text.replace("\r\n", "\n").lstrip("\n")
    if stripped.startswith("---\n"):
        end_idx = stripped.find("\n---\n", 4)
        if end_idx != -1:
            stripped = stripped[end_idx + 5:]
    return re.sub(r"\s+", " ", stripped).strip()

canonical_norm = normalize_body(canonical_text)

skip_dirs = {".git", "docs", "tests", "node_modules"}
for root, dirs, files in os.walk(plugin_dir):
    rel_root = os.path.relpath(root, plugin_dir)
    if rel_root == ".":
        dirs[:] = [d for d in dirs if d not in skip_dirs]
    for f in files:
        full_f = os.path.join(root, f)
        if os.path.abspath(full_f) == rule_path:
            continue
        if not f.endswith((".md", ".mdc")):
            continue
        if os.path.islink(full_f):
            rel = os.path.relpath(full_f, plugin_dir)
            if rel.startswith(("rules" + os.sep, "skills" + os.sep)):
                print(f"ERROR: symlink not allowed under plugin components: {rel}", file=sys.stderr)
                sys.exit(1)
            continue
        try:
            with open(full_f, "r", encoding="utf-8") as cf:
                content = cf.read()
        except UnicodeDecodeError:
            continue

        rel = os.path.relpath(full_f, plugin_dir)
        if normalize_body(content) == canonical_norm:
            print(f"ERROR: duplicated Always-On Rule file detected: {rel}", file=sys.stderr)
            sys.exit(1)

        if rel != "README.md":
            lower = content.lower()
            has_heading = "# productive friction" in lower
            has_rule_bundle = (
                "surface assumptions" in lower
                and "flag confusion" in lower
                and "just do it" in lower
            )
            if has_heading or has_rule_bundle:
                print(f"ERROR: duplicated Always-On Rule content detected in {rel}", file=sys.stderr)
                sys.exit(1)
PY
}

validate_skills() {
  local plugin_dir="$1"
  local skills_dir="$plugin_dir/skills"
  local required_skill="$skills_dir/think-first/SKILL.md"

  if [ ! -d "$skills_dir" ]; then
    printf 'ERROR: missing skills/ directory: %s\n' "$skills_dir" >&2
    return 1
  fi

  if [ -L "$required_skill" ]; then
    printf 'ERROR: skill file must be a regular file, not a symlink: %s\n' "$required_skill" >&2
    return 1
  fi

  if [ ! -f "$required_skill" ]; then
    printf 'ERROR: missing required skill: skills/think-first/SKILL.md in %s\n' "$plugin_dir" >&2
    return 1
  fi

  local glossary_tmp
  glossary_tmp="$(mktemp)"
  local py_rc=0
  python3 - "$skills_dir" "$glossary_tmp" <<'PY' || py_rc=$?
import os
import re
import sys

skills_dir, glossary_tmp = sys.argv[1], sys.argv[2]

entries = sorted(os.listdir(skills_dir))
skill_dirs = [e for e in entries if os.path.isdir(os.path.join(skills_dir, e))]
if not skill_dirs:
    print(f"ERROR: no skill subdirectories found in {skills_dir}", file=sys.stderr)
    sys.exit(1)

def parse_frontmatter(text: str, path: str):
    norm = text.replace("\r\n", "\n")
    lines = norm.split("\n")
    if not lines or lines[0].strip() != "---":
        print(f"ERROR: SKILL.md must start with YAML frontmatter '---': {path}", file=sys.stderr)
        sys.exit(1)
    end_idx = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end_idx = i
            break
    if end_idx is None:
        print(f"ERROR: unclosed YAML frontmatter in SKILL.md: {path}", file=sys.stderr)
        sys.exit(1)

    fm_lines = lines[1:end_idx]
    scannable_fm = "\n".join(
        line
        for line in fm_lines
        if not re.match(r"^disable-model-invocation:\s*(?:true|false)\s*$", line, re.IGNORECASE)
    )
    body = "\n".join(lines[end_idx + 1:]).strip()

    fields = {}
    i = 0
    while i < len(fm_lines):
        raw = fm_lines[i]
        if not raw.strip() or raw.lstrip().startswith("#"):
            i += 1
            continue
        m = re.match(r"^([A-Za-z0-9_-]+):(.*)$", raw)
        if not m:
            print(f"ERROR: unsupported or malformed YAML frontmatter line {i+2} in {path}: {raw!r}", file=sys.stderr)
            sys.exit(1)
        key = m.group(1)
        val_part = m.group(2).strip()
        if val_part in (">", ">-", "|", "|-"):
            block_lines = []
            i += 1
            while i < len(fm_lines) and (fm_lines[i].startswith((" ", "\t")) or fm_lines[i].strip() == ""):
                block_lines.append(fm_lines[i].lstrip())
                i += 1
            if val_part.startswith(">"):
                fields[key] = " ".join(part for part in (line.strip() for line in block_lines) if part).strip()
            else:
                fields[key] = "\n".join(block_lines).strip()
            continue
        if (val_part.startswith('"') and val_part.endswith('"') and len(val_part) >= 2) or (
            val_part.startswith("'") and val_part.endswith("'") and len(val_part) >= 2
        ):
            val_part = val_part[1:-1]
        fields[key] = val_part
        i += 1

    return fields, body, scannable_fm

for sdir in skill_dirs:
    dir_path = os.path.join(skills_dir, sdir)
    if os.path.islink(dir_path):
        print(f"ERROR: symlink skill directory not allowed: {dir_path}", file=sys.stderr)
        sys.exit(1)
    skill_md = os.path.join(dir_path, "SKILL.md")
    if not os.path.isfile(skill_md) or os.path.islink(skill_md):
        print(f"ERROR: missing regular SKILL.md inside skills/{sdir}/", file=sys.stderr)
        sys.exit(1)

    with open(skill_md, "r", encoding="utf-8") as f:
        content = f.read()

    if not content.strip():
        print(f"ERROR: SKILL.md is empty: {skill_md}", file=sys.stderr)
        sys.exit(1)

    fields, body, scannable_fm = parse_frontmatter(content, skill_md)

    name = fields.get("name", "")
    if not name or not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) or len(name) > 64:
        print(f"ERROR: SKILL.md frontmatter 'name' must be 1-64 char lowercase kebab-case: {name!r}", file=sys.stderr)
        sys.exit(1)

    if name in ("synced", "anthropic-skills"):
        print(f"ERROR: SKILL.md frontmatter 'name' uses reserved name: {name!r}", file=sys.stderr)
        sys.exit(1)

    if name != sdir:
        print(f"ERROR: SKILL.md frontmatter name {name!r} does not match parent directory {sdir!r}", file=sys.stderr)
        sys.exit(1)

    desc = fields.get("description", "")
    if not desc or not desc.strip():
        print(f"ERROR: SKILL.md frontmatter 'description' must be non-empty: {skill_md}", file=sys.stderr)
        sys.exit(1)

    if len(desc) > 1024:
        print(f"ERROR: SKILL.md frontmatter 'description' exceeds 1024 characters ({len(desc)} > 1024)", file=sys.stderr)
        sys.exit(1)

    if re.search(r"\b(?:I|me|my|mine|we|us|our|ours)\b", desc) or re.search(r"\b(?:you|your|yours)\b", desc, re.IGNORECASE):
        print(f"ERROR: SKILL.md frontmatter 'description' must be written in third-person: {desc!r}", file=sys.stderr)
        sys.exit(1)

    if not re.search(r"\b(?:when|trigger|invok|ask)\b", desc, re.IGNORECASE):
        print(f"ERROR: SKILL.md frontmatter 'description' must explain when to trigger the skill: {desc!r}", file=sys.stderr)
        sys.exit(1)

    if "disable-model-invocation" in fields:
        dmi = fields["disable-model-invocation"].lower()
        if dmi not in ("true", "false"):
            print(f"ERROR: SKILL.md 'disable-model-invocation' must be boolean true/false, got {fields['disable-model-invocation']!r}", file=sys.stderr)
            sys.exit(1)

    if not body:
        print(f"ERROR: SKILL.md body after frontmatter must be non-empty: {skill_md}", file=sys.stderr)
        sys.exit(1)

    if name == "think-first":
        if fields.get("disable-model-invocation", "").lower() != "true":
            print("ERROR: think-first SKILL.md frontmatter must set disable-model-invocation: true", file=sys.stderr)
            sys.exit(1)

        if not re.search(r"/think-first\b", desc):
            print("ERROR: think-first SKILL.md frontmatter 'description' must document explicit /think-first invocation", file=sys.stderr)
            sys.exit(1)

        collapsed = re.sub(r"\s+", " ", body)

        if not re.search(r"(?:reply|respond|answer)[^.]*(?:user'?s?[^.]*language|language of the (?:user|prompt))", collapsed, re.IGNORECASE):
            print("ERROR: think-first SKILL.md must instruct replying in the user's language", file=sys.stderr)
            sys.exit(1)

        has_phase1_cue = bool(re.search(r"phase\s*1|before\s+(?:answering|revealing|giving)", collapsed, re.IGNORECASE))
        has_attempt_cue = (
            bool(re.search(r"hypothesis", collapsed, re.IGNORECASE))
            and bool(re.search(r"rough\s+sketch|sketch", collapsed, re.IGNORECASE))
            and bool(re.search(r"mental\s+model", collapsed, re.IGNORECASE))
        )
        has_length_cue = bool(re.search(r"(?:2\s*[-–]\s*3|two\s+to\s+three)\s+sentences", collapsed, re.IGNORECASE))
        has_withhold_cue = bool(
            re.search(r"before\s+(?:revealing|giving|providing|sharing)[^.]*(?:solution|answer)|withhold[^.]*(?:solution|answer)", collapsed, re.IGNORECASE)
        )
        if not (has_phase1_cue and has_attempt_cue and has_length_cue and has_withhold_cue):
            print("ERROR: think-first SKILL.md must implement Phase 1 (ask for hypothesis, rough sketch, or mental model in 2-3 sentences before revealing full solution)", file=sys.stderr)
            sys.exit(1)

        has_silent_inspect = bool(
            re.search(
                r"(?:silent(?:ly)?[^.!?]*(?:inspect|check|read|review|gather)[^.!?]*(?:context|code|files?|repo)|(?:inspect|check|read|review|gather)[^.!?]*(?:context|code|files?|repo)[^.!?]*silent(?:ly)?|(?:inspect|check|read|review|gather)[^.!?]*silent(?:ly)?[^.!?]*(?:context|code|files?|repo))",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_silent_inspect:
            print("ERROR: think-first SKILL.md Phase 1 must inspect needed context or code silently", file=sys.stderr)
            sys.exit(1)

        has_no_diagnosis_spoiler = bool(
            re.search(
                r"(?:without|never|not|avoid)[^.!?]*(?:expos|reveal|disclos|spoil|stat|leak|giv|shar)\w*[^.!?]*(?:diagnos\w*|root\s+cause|finding)",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_no_diagnosis_spoiler:
            print("ERROR: think-first SKILL.md Phase 1 must avoid exposing the diagnosis upfront", file=sys.stderr)
            sys.exit(1)

        has_skip_to_phase2 = bool(
            re.search(
                r"(?:skip|jump|move|go)[^.!?]*phase\s*2[^.!?]*(?:already|includes?|provides?|presents?|supplied|offers?|given)|(?:already|if)[^.!?]*(?:attempt|hypothesis|sketch|model)[^.!?]*(?:skip|jump|move|go)[^.!?]*phase\s*2",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_skip_to_phase2:
            print("ERROR: think-first SKILL.md Phase 1 must skip to Phase 2 when an attempt is already provided", file=sys.stderr)
            sys.exit(1)

        has_hypotheses_fallback = bool(
            re.search(
                r"(?:(?:no\s+(?:starting\s+)?idea|no\s+clue|blank|don'?t\s+know|unsure|cannot\s+start|can'?t\s+start)[^.!?]*(?:2\s*[-–]\s*3|two\s+to\s+three)[^.!?]*hypothes[ei]s|(?:2\s*[-–]\s*3|two\s+to\s+three)[^.!?]*hypothes[ei]s[^.!?]*(?:no\s+(?:starting\s+)?idea|no\s+clue|blank|don'?t\s+know|unsure))",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_hypotheses_fallback:
            print("ERROR: think-first SKILL.md Phase 1 must offer 2-3 plausible hypotheses fallback when the user has no starting idea", file=sys.stderr)
            sys.exit(1)

        has_phase2_cue = bool(re.search(r"phase\s*2|guided\s+reasoning", collapsed, re.IGNORECASE))
        has_challenge_cue = bool(re.search(r"challeng[^.]*weak|test[^.]*weak|weak\s*(?:points?|spots?|reasoning)", collapsed, re.IGNORECASE))
        has_blindspots_cue = bool(re.search(r"blind\s*spots?", collapsed, re.IGNORECASE))
        has_hints_cue = bool(re.search(r"progressive\s+hints?", collapsed, re.IGNORECASE)) and bool(
            re.search(r"(?:rather\s+than|instead\s+of|without)\s+(?:dumping|giving|revealing|handing)|not\s+(?:dumping|giving)\s+the\s+(?:complete|full)\s+(?:answer|solution)", collapsed, re.IGNORECASE)
        )
        if not (has_phase2_cue and has_challenge_cue and has_blindspots_cue and has_hints_cue):
            print("ERROR: think-first SKILL.md must implement Phase 2 (challenge weak points, highlight blind spots, offer progressive hints instead of dumping complete answer)", file=sys.stderr)
            sys.exit(1)

        has_neutral_eval = bool(
            re.search(
                r"(?:evaluat|assess|critiqu|review)\w*[^.!?]*(?:neutral(?:ly)?|anti[- ]sycophancy)|(?:neutral(?:ly)?|anti[- ]sycophancy)[^.!?]*(?:evaluat|assess|critiqu|confirm|challeng)\w*",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_neutral_eval:
            print("ERROR: think-first SKILL.md Phase 2 must evaluate neutrally with Anti-Sycophancy", file=sys.stderr)
            sys.exit(1)

        has_hint_shape = (
            bool(re.search(r"open\s+question", collapsed, re.IGNORECASE))
            and bool(re.search(r"counter[- ]?example", collapsed, re.IGNORECASE))
        )
        if not has_hint_shape:
            print("ERROR: think-first SKILL.md Phase 2 hints must specify one targeted open question or concrete counter-example", file=sys.stderr)
            sys.exit(1)

        has_hint_len_cap = bool(
            re.search(
                r"(?:max(?:imum)?|at\s+most|up\s+to|no\s+more\s+than|capped?\s+at|limit(?:ed)?\s+to|within|≤|<=)\s*(?:2|two)\s+sentences?|(?:2|two)\s+sentences?\s+(?:max(?:imum)?|at\s+most|limit|cap)",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_hint_len_cap:
            print("ERROR: think-first SKILL.md Phase 2 must cap each progressive hint to at most 2 sentences", file=sys.stderr)
            sys.exit(1)

        has_no_spoiler = bool(
            re.search(
                r"(?:without|never|not|avoid)[^.!?]*spoil\w*[^.!?]*(?:pattern|answer|solution|fix)",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_no_spoiler:
            print("ERROR: think-first SKILL.md Phase 2 hints must avoid spoiling the final pattern or answer", file=sys.stderr)
            sys.exit(1)

        has_three_hint_offer = any(
            re.search(r"(?:after|following|once|if|when)\b[^.!?]*\b(?:3|three)\s+(?:progressive\s+)?hints?\b|\b(?:3|three)\s+(?:progressive\s+)?hints?\b[^.!?]*\b(?:after|following|once|if|when)\b", sent, re.IGNORECASE)
            and re.search(r"(?:without|no)\s+progress|still\s+stuck", sent, re.IGNORECASE)
            and re.search(r"\b(?:offer|ask)\b[^.!?]*\b(?:unlock|reveal|give|show)\b", sent, re.IGNORECASE)
            for sent in re.split(r"[.!?]+", collapsed)
        )
        if not has_three_hint_offer:
            print("ERROR: think-first SKILL.md Phase 2 must offer to unlock after 3 hints without progress", file=sys.stderr)
            sys.exit(1)

        has_advance_gate = bool(
            re.search(
                r"(?:advance|move\s+on|proceed|continue)[^.!?]*(?:only\s+)?(?:once|when|after)[^.!?]*(?:articulat|explain|stat|identif|describ)\w*[^.!?]*(?:mechanism|fix|cause|solution)|only\s+(?:once|when|after)[^.!?]*(?:articulat|explain|stat|identif|describ)\w*[^.!?]*(?:mechanism|fix|cause|solution)[^.!?]*(?:advance|move\s+on|proceed|continue)",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_advance_gate:
            print("ERROR: think-first SKILL.md Phase 2 must advance only once the user articulates the core mechanism or fix", file=sys.stderr)
            sys.exit(1)

        has_phase3_cue = bool(re.search(r"phase\s*3|consolidat", collapsed, re.IGNORECASE))
        has_reached_cue = bool(
            re.search(r"(?:once|when|after)[^.]*(?:solution|answer)[^.]*reached|reach(?:es|ed)[^.]*(?:solution|answer)", collapsed, re.IGNORECASE)
        )
        has_transfer_q = bool(
            re.search(r"(?:one|single)\s+(?:short|brief|focused)[^.]*(?:synthesis|transfer)[^.]*question", collapsed, re.IGNORECASE)
        )
        has_failure_example = bool(re.search(r"fail|break|edge\s+case|transfer", collapsed, re.IGNORECASE))
        if not (has_phase3_cue and has_reached_cue and has_transfer_q and has_failure_example):
            print("ERROR: think-first SKILL.md must implement Phase 3 (once solution is reached, ask one short synthesis or transfer question such as what could make it fail)", file=sys.stderr)
            sys.exit(1)

        has_conditional_phase3 = bool(
            re.search(
                r"(?:synthesis|transfer)[^.!?]*question[^.!?]*(?:when|if)\s+(?:helpful|useful|appropriate|valuable)|(?:when|if)\s+(?:helpful|useful|appropriate|valuable)[^.!?]*(?:synthesis|transfer)[^.!?]*question",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_conditional_phase3:
            print("ERROR: think-first SKILL.md Phase 3 must ask the synthesis or transfer question conditionally when helpful", file=sys.stderr)
            sys.exit(1)

        has_reply_eval = bool(
            re.search(
                r"(?:if|when)[^.!?]*(?:repl(?:y|ies)|answers?|responds?)[^.!?]*(?:evaluat|review|assess|check)\w*[^.!?]*(?:conclud|clos|wrap|finish)|(?:evaluat|review|assess|check)\w*[^.!?]*(?:reply|answer|response)[^.!?]*(?:conclud|clos|wrap|finish)",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_reply_eval:
            print("ERROR: think-first SKILL.md Phase 3 must briefly evaluate the user's reply before concluding", file=sys.stderr)
            sys.exit(1)

        has_show_me = bool(re.search(r"show\s+me", collapsed, re.IGNORECASE))
        has_immediate_direct = bool(
            re.search(r"immediate(?:ly)?[^.]*(?:unlock|reveal|give|deliver|provide)[^.]*(?:direct|complete|full)\s+(?:answer|solution)|(?:unlock|reveal|give|deliver|provide)[^.]*(?:direct|complete|full)\s+(?:answer|solution)[^.]*immediate(?:ly)?", collapsed, re.IGNORECASE)
        )
        has_no_lecture = bool(
            re.search(r"(?:without|no|zero)\s+(?:lectur|scold|friction|delay|further\s+(?:questions|gating))", collapsed, re.IGNORECASE)
        )
        if not (has_show_me and has_immediate_direct and has_no_lecture):
            print("ERROR: think-first SKILL.md must support immediate 'show me' escape revealing direct answer without lecturing or friction", file=sys.stderr)
            sys.exit(1)

        has_multilingual_escape = (
            bool(
                re.search(
                    r"(?:natural\s+)?equivalents?[^.!?]*(?:user'?s?\s+language|any\s+language|other\s+languages?)|(?:user'?s?\s+language|any\s+language|other\s+languages?)[^.!?]*(?:natural\s+)?equivalents?",
                    collapsed,
                    re.IGNORECASE,
                )
            )
            and bool(re.search(r"montre[- ]moi|donne(?:\s+moi)?\s+la\s+r[eé]ponse", collapsed, re.IGNORECASE))
        )
        if not has_multilingual_escape:
            print("ERROR: think-first SKILL.md escape hatch must recognize natural equivalents of 'show me' in the user's language (including French examples)", file=sys.stderr)
            sys.exit(1)

        has_escape_reasoning = bool(
            re.search(
                r"(?:brief|short|concise)[^.!?]*(?:explanation|reasoning|rationale|why)",
                collapsed,
                re.IGNORECASE,
            )
        )
        if not has_escape_reasoning:
            print("ERROR: think-first SKILL.md escape hatch must include brief reasoning or explanation with the direct answer", file=sys.stderr)
            sys.exit(1)

        if re.search(r"\$ARGUMENTS|\$\{CLAUDE_SKILL_DIR\}|^\s*!\s*`|\binvoke_subagent\b|\brun_command\b", body, re.MULTILINE):
            print("ERROR: think-first SKILL.md must remain portable across Antigravity and Claude Code without platform-specific tool syntax", file=sys.stderr)
            sys.exit(1)

        with open(glossary_tmp, "w", encoding="utf-8") as gf:
            gf.write(f"{scannable_fm}\n\n{body}\n")
PY
  if [ "$py_rc" -ne 0 ]; then
    rm -f "$glossary_tmp"
    return "$py_rc"
  fi
  local glossary_rc=0
  assert_no_avoided_glossary_terms "skills/think-first/SKILL.md" "$glossary_tmp" || glossary_rc=$?
  rm -f "$glossary_tmp"
  return "$glossary_rc"
}

validate_plugin() {
  local plugin_dir="$1"

  if [ ! -d "$plugin_dir" ]; then
    printf 'ERROR: plugin directory does not exist: %s\n' "$plugin_dir" >&2
    return 1
  fi

  validate_manifest "$plugin_dir"
  validate_rule_and_zero_duplication "$plugin_dir"
  validate_skills "$plugin_dir"
}

if [ "${1:-}" = "--validate" ]; then
  if [ "$#" -ne 2 ]; then
    printf 'Usage: %s --validate <plugin-dir>\n' "$0" >&2
    exit 2
  fi
  validate_plugin "$2"
  exit $?
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

make_valid_plugin() {
  local dir="$1"
  mkdir -p "$dir/rules" "$dir/skills/think-first"
  cat > "$dir/plugin.json" <<'EOF'
{
  "$schema": "https://antigravity.google/schemas/v1/plugin.json",
  "name": "sample-friction",
  "displayName": "Sample Friction",
  "version": "1.0.0",
  "description": "Independent fixture plugin for validating manifest schema constraints.",
  "repository": "https://github.com/example/sample-friction"
}
EOF
  write_valid_rule_fixture "$dir/rules/AGENTS.md"
  cat > "$dir/skills/think-first/SKILL.md" <<'EOF'
---
name: think-first
description: >-
  Guides deliberate problem-solving by prompting an initial user attempt before revealing solutions.
  Trigger when invoked explicitly with /think-first.
disable-model-invocation: true
---

# Think First Fixture

Always respond in the user's language.

## Phase 1: Initial Attempt

Silently read relevant files or context before replying, without revealing the root diagnosis.
Before giving a full solution, invite the user to share their own hypothesis, rough sketch, or mental model in 2-3 sentences.
If the prompt already includes a concrete attempt, jump directly to Phase 2.
If the user has no clue where to start, present 2-3 plausible hypotheses to compare.

## Phase 2: Guided Reasoning

Assess the attempt neutrally with anti-sycophancy, confirming sound parts, challenging weak points, and highlighting blind spots.
When the user gets stuck, provide progressive hints instead of handing over the complete answer right away.
Keep each hint to one focused open question or concrete counter-example, capped at 2 sentences without spoiling the answer pattern.
If 3 hints bring no progress, offer to unlock the full answer.
Move on only after the user explains the core mechanism or fix.

## Phase 3: Consolidation

After the solution is reached, ask one brief synthesis or transfer question when useful—for example, what conditions could cause this approach to fail.
If they respond, briefly assess their answer before wrapping up.

## Escape Hatch

If the user types `show me` or a natural equivalent in any language (such as `montre-moi` or `donne la réponse`) at any stage, immediately reveal the direct solution with brief reasoning, with zero lecturing or extra friction.
EOF
}

# Slice 1 fixture checks
VALID_DIR="$TMP_DIR/valid-plugin"
make_valid_plugin "$VALID_DIR"
assert_passes "independent valid plugin accepted" "$VALID_DIR"

mkdir -p "$TMP_DIR/missing-manifest"
assert_fails "missing plugin.json rejected" "$TMP_DIR/missing-manifest" "does not exist"

mkdir -p "$TMP_DIR/invalid-json"
printf '{not valid json' > "$TMP_DIR/invalid-json/plugin.json"
assert_fails "invalid JSON rejected" "$TMP_DIR/invalid-json" "invalid JSON"

cp -r "$VALID_DIR" "$TMP_DIR/extra-field"
jq '. + {"unexpectedField": true}' "$VALID_DIR/plugin.json" > "$TMP_DIR/extra-field/plugin.json"
assert_fails "unrecognized plugin.json field rejected" "$TMP_DIR/extra-field" "additionalProperties: false"

cp -r "$VALID_DIR" "$TMP_DIR/bad-name"
jq '.name = "Bad_Name"' "$VALID_DIR/plugin.json" > "$TMP_DIR/bad-name/plugin.json"
assert_fails "non-kebab-case plugin name rejected" "$TMP_DIR/bad-name" "lowercase kebab-case"

cp -r "$VALID_DIR" "$TMP_DIR/object-repo"
jq '.repository = {"type": "git", "url": "https://github.com/example/sample-friction"}' "$VALID_DIR/plugin.json" > "$TMP_DIR/object-repo/plugin.json"
assert_fails "object repository field rejected" "$TMP_DIR/object-repo" "plain https:// string"

cp -r "$VALID_DIR" "$TMP_DIR/invented-license"
jq '. + {"license": "MIT"}' "$VALID_DIR/plugin.json" > "$TMP_DIR/invented-license/plugin.json"
assert_fails "invented license without LICENSE file rejected" "$TMP_DIR/invented-license" "without a LICENSE file"

cp -r "$VALID_DIR" "$TMP_DIR/missing-desc"
jq 'del(.description)' "$VALID_DIR/plugin.json" > "$TMP_DIR/missing-desc/plugin.json"
assert_fails "missing description rejected" "$TMP_DIR/missing-desc" "description"

cp -r "$VALID_DIR" "$TMP_DIR/bad-semver"
jq '.version = "v0.2"' "$VALID_DIR/plugin.json" > "$TMP_DIR/bad-semver/plugin.json"
assert_fails "invalid SemVer plugin version rejected" "$TMP_DIR/bad-semver" "SemVer"

# Slice 2 fixture checks: canonical rule & zero-duplication integrity
cp -r "$VALID_DIR" "$TMP_DIR/missing-rule"
rm -f "$TMP_DIR/missing-rule/rules/AGENTS.md"
assert_fails "missing rules/AGENTS.md rejected" "$TMP_DIR/missing-rule" "missing canonical plugin rule"

cp -r "$VALID_DIR" "$TMP_DIR/symlink-rule"
mv "$TMP_DIR/symlink-rule/rules/AGENTS.md" "$TMP_DIR/symlink-rule/RULE.md"
ln -s ../RULE.md "$TMP_DIR/symlink-rule/rules/AGENTS.md"
assert_fails "symlinked rules/AGENTS.md rejected" "$TMP_DIR/symlink-rule" "not a symlink"

cp -r "$VALID_DIR" "$TMP_DIR/extra-rule-in-rules"
cp "$VALID_DIR/rules/AGENTS.md" "$TMP_DIR/extra-rule-in-rules/rules/GEMINI.md"
assert_fails "extra rule file in rules/ rejected" "$TMP_DIR/extra-rule-in-rules" "extra rule file detected"

cp -r "$VALID_DIR" "$TMP_DIR/dup-root-rule"
cp "$VALID_DIR/rules/AGENTS.md" "$TMP_DIR/dup-root-rule/RULE.md"
assert_fails "duplicated rule file at root rejected" "$TMP_DIR/dup-root-rule" "duplicated Always-On Rule"

cp -r "$VALID_DIR" "$TMP_DIR/dup-wrapped-mdc"
mkdir -p "$TMP_DIR/dup-wrapped-mdc/.cursor/rules"
{
  printf -- '---\ndescription: copy\nalwaysApply: true\n---\n'
  cat "$VALID_DIR/rules/AGENTS.md"
} > "$TMP_DIR/dup-wrapped-mdc/.cursor/rules/unrot-your-brain.mdc"
assert_fails "frontmatter-wrapped duplicate .mdc rule rejected" "$TMP_DIR/dup-wrapped-mdc" "duplicated Always-On Rule"

cp -r "$VALID_DIR" "$TMP_DIR/dup-root-agents"
printf '# Productive Friction\nApply across all domains.\n' > "$TMP_DIR/dup-root-agents/AGENTS.md"
assert_fails "root AGENTS.md duplicating Always-On Rule rejected" "$TMP_DIR/dup-root-agents" "duplicated Always-On Rule content"

# Slice 3 fixture checks: skill directory and YAML frontmatter
cp -r "$VALID_DIR" "$TMP_DIR/missing-skill"
rm -rf "$TMP_DIR/missing-skill/skills"
assert_fails "missing skills/ directory rejected" "$TMP_DIR/missing-skill" "missing skills/"

cp -r "$VALID_DIR" "$TMP_DIR/mismatched-skill-name"
sed 's/^name: think-first$/name: wrong-skill-name/' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/mismatched-skill-name/skills/think-first/SKILL.md"
assert_fails "mismatched skill name vs directory rejected" "$TMP_DIR/mismatched-skill-name" "does not match parent directory"

cp -r "$VALID_DIR" "$TMP_DIR/mismatched-skill-dir"
mkdir -p "$TMP_DIR/mismatched-skill-dir/skills/think-second"
cp "$VALID_DIR/skills/think-first/SKILL.md" "$TMP_DIR/mismatched-skill-dir/skills/think-second/SKILL.md"
assert_fails "extra mismatched skill folder rejected" "$TMP_DIR/mismatched-skill-dir" "does not match parent directory"

cp -r "$VALID_DIR" "$TMP_DIR/missing-frontmatter"
printf '# Think First\nNo frontmatter here.\n' > "$TMP_DIR/missing-frontmatter/skills/think-first/SKILL.md"
assert_fails "SKILL.md missing YAML frontmatter rejected" "$TMP_DIR/missing-frontmatter" "must start with YAML frontmatter"

cp -r "$VALID_DIR" "$TMP_DIR/long-skill-desc"
long_desc="$(python3 -c 'print("Triggers when the user asks " + "a" * 1010)')"
cat > "$TMP_DIR/long-skill-desc/skills/think-first/SKILL.md" <<EOF
---
name: think-first
description: "$long_desc"
---
# Think First
Body
EOF
assert_fails "skill description exceeding 1024 chars rejected" "$TMP_DIR/long-skill-desc" "exceeds 1024 characters"

cp -r "$VALID_DIR" "$TMP_DIR/first-person-desc"
cat > "$TMP_DIR/first-person-desc/skills/think-first/SKILL.md" <<'EOF'
---
name: think-first
description: "I help you think through problems when you ask me."
---
# Think First
Body
EOF
assert_fails "first/second-person skill description rejected" "$TMP_DIR/first-person-desc" "third-person"

cp -r "$VALID_DIR" "$TMP_DIR/missing-dmi"
grep -v "^disable-model-invocation:" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-dmi/skills/think-first/SKILL.md"
assert_fails "skill missing disable-model-invocation rejected" "$TMP_DIR/missing-dmi" "disable-model-invocation: true"

cp -r "$VALID_DIR" "$TMP_DIR/false-dmi"
sed 's/^disable-model-invocation: true$/disable-model-invocation: false/' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/false-dmi/skills/think-first/SKILL.md"
assert_fails "skill with disable-model-invocation: false rejected" "$TMP_DIR/false-dmi" "disable-model-invocation: true"

cp -r "$VALID_DIR" "$TMP_DIR/missing-trigger-name"
sed 's|with /think-first\.|on explicit request.|' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-trigger-name/skills/think-first/SKILL.md"
assert_fails "skill description missing /think-first rejected" "$TMP_DIR/missing-trigger-name" "explicit /think-first"

cp -r "$VALID_DIR" "$TMP_DIR/avoid-term-in-body"
printf '\nAvoid acting as a guardrail.\n' >> "$TMP_DIR/avoid-term-in-body/skills/think-first/SKILL.md"
assert_fails "skill body with deprecated glossary term rejected" "$TMP_DIR/avoid-term-in-body" "deprecated GLOSSARY.md _Avoid_ term"

cp -r "$VALID_DIR" "$TMP_DIR/avoid-term-in-desc"
sed 's/deliberate problem-solving/problem-solving guardrail/' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/avoid-term-in-desc/skills/think-first/SKILL.md"
assert_fails "skill description with deprecated glossary term rejected" "$TMP_DIR/avoid-term-in-desc" "deprecated GLOSSARY.md _Avoid_ term"

# Slice 4 fixture checks: user-language and Phase 1 attempt-first
cp -r "$VALID_DIR" "$TMP_DIR/missing-skill-lang"
grep -v "user's language" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-skill-lang/skills/think-first/SKILL.md"
assert_fails "skill missing user-language instruction rejected" "$TMP_DIR/missing-skill-lang" "user's language"

cp -r "$VALID_DIR" "$TMP_DIR/missing-phase1"
grep -v "hypothesis" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-phase1/skills/think-first/SKILL.md"
assert_fails "skill missing Phase 1 attempt-first rejected" "$TMP_DIR/missing-phase1" "Phase 1"

cp -r "$VALID_DIR" "$TMP_DIR/missing-silent-inspect"
grep -v "Silently read" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-silent-inspect/skills/think-first/SKILL.md"
assert_fails "skill missing silent context inspection rejected" "$TMP_DIR/missing-silent-inspect" "silently"

cp -r "$VALID_DIR" "$TMP_DIR/missing-diagnosis-guard"
sed 's/, without revealing the root diagnosis//' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-diagnosis-guard/skills/think-first/SKILL.md"
assert_fails "skill missing diagnosis withholding rejected" "$TMP_DIR/missing-diagnosis-guard" "diagnosis"

cp -r "$VALID_DIR" "$TMP_DIR/missing-phase1-skip"
grep -v "jump directly to Phase 2" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-phase1-skip/skills/think-first/SKILL.md"
assert_fails "skill missing skip to Phase 2 rejected" "$TMP_DIR/missing-phase1-skip" "skip to Phase 2"

cp -r "$VALID_DIR" "$TMP_DIR/missing-hypotheses-fallback"
grep -v "plausible hypotheses" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-hypotheses-fallback/skills/think-first/SKILL.md"
assert_fails "skill missing 2-3 hypotheses fallback rejected" "$TMP_DIR/missing-hypotheses-fallback" "2-3 plausible hypotheses"

# Slice 5 fixture checks: Phase 2 guided reasoning & Phase 3 consolidation
cp -r "$VALID_DIR" "$TMP_DIR/missing-phase2"
grep -v "progressive hints" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-phase2/skills/think-first/SKILL.md"
assert_fails "skill missing Phase 2 progressive hints rejected" "$TMP_DIR/missing-phase2" "Phase 2"

cp -r "$VALID_DIR" "$TMP_DIR/missing-neutral-eval"
sed 's/Assess the attempt neutrally with anti-sycophancy, confirming sound parts, /Review the attempt, /' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-neutral-eval/skills/think-first/SKILL.md"
assert_fails "skill missing neutral Anti-Sycophancy evaluation rejected" "$TMP_DIR/missing-neutral-eval" "Anti-Sycophancy"

cp -r "$VALID_DIR" "$TMP_DIR/missing-hint-shape"
sed 's/one focused open question or concrete counter-example/one short nudge/' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-hint-shape/skills/think-first/SKILL.md"
assert_fails "skill missing hint shape rejected" "$TMP_DIR/missing-hint-shape" "open question or concrete counter-example"

cp -r "$VALID_DIR" "$TMP_DIR/missing-hint-cap"
sed 's/, capped at 2 sentences//' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-hint-cap/skills/think-first/SKILL.md"
assert_fails "skill missing 2-sentence hint cap rejected" "$TMP_DIR/missing-hint-cap" "at most 2 sentences"

cp -r "$VALID_DIR" "$TMP_DIR/missing-hint-no-spoiler"
sed 's/ without spoiling the answer pattern//' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-hint-no-spoiler/skills/think-first/SKILL.md"
assert_fails "skill missing hint no-spoiler guard rejected" "$TMP_DIR/missing-hint-no-spoiler" "spoiling"

cp -r "$VALID_DIR" "$TMP_DIR/missing-three-hint-offer"
grep -v "3 hints" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-three-hint-offer/skills/think-first/SKILL.md"
assert_fails "skill missing 3-hint unlock offer rejected" "$TMP_DIR/missing-three-hint-offer" "3 hints"

cp -r "$VALID_DIR" "$TMP_DIR/three-hint-offer-no-progress"
sed 's/If 3 hints bring no progress,/If 3 hints are given,/' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/three-hint-offer-no-progress/skills/think-first/SKILL.md"
assert_fails "skill 3-hint offer missing 'no progress' condition rejected" "$TMP_DIR/three-hint-offer-no-progress" "without progress"

cp -r "$VALID_DIR" "$TMP_DIR/missing-advance-gate"
grep -v "core mechanism or fix" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-advance-gate/skills/think-first/SKILL.md"
assert_fails "skill missing Phase 2 articulation gate rejected" "$TMP_DIR/missing-advance-gate" "articulates the core mechanism"

cp -r "$VALID_DIR" "$TMP_DIR/missing-phase3"
grep -v "transfer question" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-phase3/skills/think-first/SKILL.md"
assert_fails "skill missing Phase 3 consolidation question rejected" "$TMP_DIR/missing-phase3" "Phase 3"

cp -r "$VALID_DIR" "$TMP_DIR/missing-phase3-conditional"
sed 's/ when useful//' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-phase3-conditional/skills/think-first/SKILL.md"
assert_fails "skill missing conditional Phase 3 question rejected" "$TMP_DIR/missing-phase3-conditional" "conditionally when helpful"

cp -r "$VALID_DIR" "$TMP_DIR/missing-phase3-eval"
grep -v "briefly assess their answer" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-phase3-eval/skills/think-first/SKILL.md"
assert_fails "skill missing Phase 3 reply evaluation rejected" "$TMP_DIR/missing-phase3-eval" "evaluate the user's reply"

# Slice 6 fixture checks: show me escape & cross-platform portability
cp -r "$VALID_DIR" "$TMP_DIR/missing-show-me"
grep -v "show me" "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-show-me/skills/think-first/SKILL.md"
assert_fails "skill missing 'show me' escape rejected" "$TMP_DIR/missing-show-me" "show me"

cp -r "$VALID_DIR" "$TMP_DIR/lecturing-escape"
sed 's/with zero lecturing or extra friction/after a brief reminder/' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/lecturing-escape/skills/think-first/SKILL.md"
assert_fails "skill escape without zero-lecturing rule rejected" "$TMP_DIR/lecturing-escape" "without lecturing"

cp -r "$VALID_DIR" "$TMP_DIR/missing-multilingual-escape"
sed 's/ or a natural equivalent in any language (such as `montre-moi` or `donne la réponse`)//' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-multilingual-escape/skills/think-first/SKILL.md"
assert_fails "skill escape without multilingual equivalents rejected" "$TMP_DIR/missing-multilingual-escape" "natural equivalents"

cp -r "$VALID_DIR" "$TMP_DIR/missing-escape-reasoning"
sed 's/ with brief reasoning,//' "$VALID_DIR/skills/think-first/SKILL.md" > "$TMP_DIR/missing-escape-reasoning/skills/think-first/SKILL.md"
assert_fails "skill escape without brief reasoning rejected" "$TMP_DIR/missing-escape-reasoning" "brief reasoning"

cp -r "$VALID_DIR" "$TMP_DIR/non-portable-skill"
printf '\nTopic: $ARGUMENTS\n' >> "$TMP_DIR/non-portable-skill/skills/think-first/SKILL.md"
assert_fails "skill with platform-specific syntax rejected" "$TMP_DIR/non-portable-skill" "portable"

# Real repo plugin check (must have name == unrot-your-brain and version == 0.2.0)
"$SELF_PATH" --validate "$REPO_ROOT"
repo_plugin_name="$(jq -r '.name' "$REPO_ROOT/plugin.json")"
if [ "$repo_plugin_name" != "unrot-your-brain" ]; then
  printf 'ERROR: repo plugin.json name must be "unrot-your-brain", got %s\n' "$repo_plugin_name" >&2
  exit 1
fi
repo_plugin_version="$(jq -r '.version' "$REPO_ROOT/plugin.json")"
if [ "$repo_plugin_version" != "0.2.0" ]; then
  printf 'ERROR: repo plugin.json version must be "0.2.0", got %s\n' "$repo_plugin_version" >&2
  exit 1
fi
