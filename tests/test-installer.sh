#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
INSTALLER="$REPO_ROOT/install.sh"

SANDBOX_ROOT="$(mktemp -d)"
trap 'rm -rf "$SANDBOX_ROOT"' EXIT

# Block python3 and jq in PATH for install.sh invocations to enforce zero external runtime deps.
FORBIDDEN_BIN="$SANDBOX_ROOT/forbidden-bin"
mkdir -p "$FORBIDDEN_BIN"
for tool in python3 python jq node perl ruby; do
  cat > "$FORBIDDEN_BIN/$tool" <<EOF
#!/usr/bin/env sh
printf 'ERROR: forbidden external runtime invoked by install.sh: %s\n' "$tool" >&2
exit 99
EOF
  chmod +x "$FORBIDDEN_BIN/$tool"
done
RESTRICTED_PATH="$FORBIDDEN_BIN:$PATH"

new_sandbox() {
  local var_name="${1:-box}"
  local base
  base="$(mktemp -d "$SANDBOX_ROOT/case.XXXXXX")"
  mkdir -p "$base/home" "$base/workspace"
  printf -v "$var_name" '%s' "$base"
  TEST_HOME="$base/home"
  TEST_WORKSPACE="$base/workspace"
  TEST_INSTALLER="$INSTALLER"
}

run_installer() {
  (
    cd "${TEST_WORKSPACE:?TEST_WORKSPACE must be set}"
    env -u CODEX_HOME -u DISPLAY -u WAYLAND_DISPLAY \
      HOME="${TEST_HOME:?TEST_HOME must be set}" \
      PATH="$RESTRICTED_PATH" \
      "${TEST_INSTALLER:-$INSTALLER}" "$@"
  )
}

assert_contains() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  if ! printf '%s' "$haystack" | grep -qF -- "$needle"; then
    printf 'FAIL [%s]: expected output to contain "%s"\nActual output:\n%s\n' "$label" "$needle" "$haystack" >&2
    return 1
  fi
}

# --- Slice 1: Executable, --help / -h, unknown flags ---
if [ ! -x "$INSTALLER" ]; then
  printf 'FAIL [executable check]: install.sh missing or not executable: %s\n' "$INSTALLER" >&2
  exit 1
fi

new_sandbox
help_out="$(run_installer --help 2>"$box/help.err")"
if [ -s "$box/help.err" ]; then
  printf 'FAIL [--help stderr]: expected empty stderr, got: %s\n' "$(cat "$box/help.err")" >&2
  exit 1
fi
assert_contains "--help mentions usage" "$help_out" "Usage:"
assert_contains "--help lists --antigravity-plugin" "$help_out" "--antigravity-plugin"
assert_contains "--help lists --antigravity-rule" "$help_out" "--antigravity-rule"
assert_contains "--help lists --claude" "$help_out" "--claude"
assert_contains "--help lists --cursor" "$help_out" "--cursor"
assert_contains "--help lists --codex" "$help_out" "--codex"
assert_contains "--help lists --web" "$help_out" "--web"
assert_contains "--help clarifies --copy scope" "$help_out" "(with --web or --cursor)"

short_help_out="$(run_installer -h)"
if [ "$short_help_out" != "$help_out" ]; then
  printf 'FAIL [-h]: expected -h output to match --help\n' >&2
  exit 1
fi

set +e
run_installer --does-not-exist >"$box/bad.out" 2>"$box/bad.err"
bad_rc=$?
set -e
if [ "$bad_rc" -eq 0 ]; then
  printf 'FAIL [unknown flag]: expected non-zero exit code for --does-not-exist\n' >&2
  exit 1
fi
if [ -s "$box/bad.out" ]; then
  printf 'FAIL [unknown flag]: expected no stdout on error, got: %s\n' "$(cat "$box/bad.out")" >&2
  exit 1
fi
assert_contains "unknown flag stderr has usage" "$(cat "$box/bad.err")" "Usage:"

copy_temp_repo() {
  local dest="$1"
  mkdir -p "$dest/rules" "$dest/skills/think-first"
  cp "$REPO_ROOT/install.sh" "$dest/install.sh"
  cp "$REPO_ROOT/plugin.json" "$dest/plugin.json"
  cp "$REPO_ROOT/rules/AGENTS.md" "$dest/rules/AGENTS.md"
  cp "$REPO_ROOT/skills/think-first/SKILL.md" "$dest/skills/think-first/SKILL.md"
  chmod +x "$dest/install.sh"
}

# --- Slice 2: --web, --export, --copy headless safety, <= 1500 char ceiling ---
new_sandbox
run_installer --web >"$box/web.out" 2>"$box/web.err"
if [ -s "$box/web.err" ]; then
  printf 'FAIL [--web stderr]: expected empty stderr, got: %s\n' "$(cat "$box/web.err")" >&2
  exit 1
fi
if ! cmp -s "$box/web.out" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--web]: stdout does not match canonical rules/AGENTS.md byte-for-byte\n' >&2
  exit 1
fi
web_chars="$(LC_ALL=C.UTF-8 wc -m < "$box/web.out" | tr -d '[:space:]')"
if [ "$web_chars" -gt 1500 ] || [ "$web_chars" -eq 0 ]; then
  printf 'FAIL [--web]: invalid canonical char count %s\n' "$web_chars" >&2
  exit 1
fi

run_installer --export >"$box/export.out" 2>"$box/export.err"
if ! cmp -s "$box/export.out" "$box/web.out"; then
  printf 'FAIL [--export]: stdout does not match --web\n' >&2
  exit 1
fi

# Headless --web --copy: stub xclip MUST NOT be called when DISPLAY is unset; stdout remains pure rule
mkdir -p "$box/stub-bin"
cat > "$box/stub-bin/xclip" <<'EOF'
#!/usr/bin/env sh
printf 'ERROR: xclip was invoked without DISPLAY\n' >&2
exit 77
EOF
chmod +x "$box/stub-bin/xclip"

(
  cd "$box/workspace"
  env -u CODEX_HOME -u DISPLAY -u WAYLAND_DISPLAY \
    HOME="$box/home" \
    PATH="$box/stub-bin:$RESTRICTED_PATH" \
    "$INSTALLER" --web --copy >"$box/web-copy.out" 2>"$box/web-copy.err"
)
if ! cmp -s "$box/web-copy.out" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--web --copy headless]: stdout modified from canonical rule\n' >&2
  exit 1
fi

# Active DISPLAY --web --copy: stub xclip captures copied rule cleanly while stdout remains pure rule
cat > "$box/stub-bin/xclip" <<EOF
#!/usr/bin/env sh
cat > "$box/xclip-captured.txt"
EOF
chmod +x "$box/stub-bin/xclip"
(
  cd "$box/workspace"
  env -u CODEX_HOME -u WAYLAND_DISPLAY \
    DISPLAY=":99" \
    HOME="$box/home" \
    PATH="$box/stub-bin:$RESTRICTED_PATH" \
    "$INSTALLER" --web --copy >"$box/web-x11.out" 2>"$box/web-x11.err"
)
if ! cmp -s "$box/web-x11.out" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--web --copy X11]: stdout modified from canonical rule\n' >&2
  exit 1
fi
if ! cmp -s "$box/xclip-captured.txt" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--web --copy X11]: xclip did not receive exact canonical rule\n' >&2
  exit 1
fi

# Active WAYLAND_DISPLAY --web --copy: stub wl-copy captures copied rule cleanly
cat > "$box/stub-bin/wl-copy" <<EOF
#!/usr/bin/env sh
cat > "$box/wlcopy-captured.txt"
EOF
chmod +x "$box/stub-bin/wl-copy"
(
  cd "$box/workspace"
  env -u CODEX_HOME -u DISPLAY \
    WAYLAND_DISPLAY="wayland-0" \
    HOME="$box/home" \
    PATH="$box/stub-bin:$RESTRICTED_PATH" \
    "$INSTALLER" --export --copy >"$box/web-wl.out" 2>"$box/web-wl.err"
)
if ! cmp -s "$box/wlcopy-captured.txt" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--export --copy Wayland]: wl-copy did not receive exact canonical rule\n' >&2
  exit 1
fi

# Temp repo dynamic rule read + >1500 char failure
copy_temp_repo "$box/repo"
printf '# Custom Short Rule\nReply in user language.\n' > "$box/repo/rules/AGENTS.md"
TEST_INSTALLER="$box/repo/install.sh"
run_installer --web >"$box/custom-web.out"
if ! cmp -s "$box/custom-web.out" "$box/repo/rules/AGENTS.md"; then
  printf 'FAIL [--web dynamic read]: did not read modified temp repo rules/AGENTS.md\n' >&2
  exit 1
fi

printf '%1501s\n' '' | tr ' ' 'a' > "$box/repo/rules/AGENTS.md"
set +e
run_installer --web >"$box/over.out" 2>"$box/over.err"
over_rc=$?
set -e
if [ "$over_rc" -eq 0 ]; then
  printf 'FAIL [--web >1500 chars]: expected non-zero exit code when rule exceeds 1500 chars\n' >&2
  exit 1
fi
if [ -s "$box/over.out" ]; then
  printf 'FAIL [--web >1500 chars]: expected empty stdout when rule exceeds 1500 chars\n' >&2
  exit 1
fi
assert_contains "--web >1500 chars error mentions 1500" "$(cat "$box/over.err")" "1500"

for budget_target in --antigravity-plugin --antigravity-rule --claude --cursor --codex; do
  new_sandbox box_over
  set +e
  TEST_INSTALLER="$box/repo/install.sh" run_installer "$budget_target" >"$box_over/over.out" 2>"$box_over/over.err"
  target_over_rc=$?
  set -e
  if [ "$target_over_rc" -eq 0 ]; then
    printf 'FAIL [%s >1500 chars]: expected non-zero exit code when rule exceeds 1500 chars\n' "$budget_target" >&2
    exit 1
  fi
  if [ -s "$box_over/over.out" ]; then
    printf 'FAIL [%s >1500 chars]: expected empty stdout on budget error\n' "$budget_target" >&2
    exit 1
  fi
  assert_contains "$budget_target >1500 chars error mentions 1500" "$(cat "$box_over/over.err")" "1500"
  if [ -e "$box_over/home/.claude" ] || [ -e "$box_over/home/.gemini" ] || [ -e "$box_over/home/.codex" ] || [ -e "$box_over/workspace/.cursor" ]; then
    printf 'FAIL [%s >1500 chars]: target files must not be created when rule exceeds budget\n' "$budget_target" >&2
    exit 1
  fi
done

# 1500 UTF-8 characters but 1501 bytes must fail on --web and install targets
printf '%1499s' '' | tr ' ' 'a' > "$box/repo/rules/AGENTS.md"
printf '\303\251' >> "$box/repo/rules/AGENTS.md"
for byte_target in --web --claude --antigravity-rule; do
  new_sandbox box_byte
  set +e
  TEST_INSTALLER="$box/repo/install.sh" run_installer "$byte_target" >"$box_byte/byte.out" 2>"$box_byte/byte.err"
  byte_rc=$?
  set -e
  if [ "$byte_rc" -eq 0 ]; then
    printf 'FAIL [%s >1500 bytes]: expected non-zero exit code for 1500-char 1501-byte UTF-8 rule\n' "$byte_target" >&2
    exit 1
  fi
  assert_contains "$byte_target >1500 bytes error mentions 1500" "$(cat "$box_byte/byte.err")" "1500"
done

# Missing UTF-8 locale fallback: stub locale reporting only C/POSIX must not fail or warn on valid 1500-byte UTF-8 rule
mkdir -p "$box/no-utf8-locale-bin"
cat > "$box/no-utf8-locale-bin/locale" <<'EOF'
#!/usr/bin/env sh
printf 'C\nPOSIX\n'
EOF
chmod +x "$box/no-utf8-locale-bin/locale"
printf '%1498s' '' | tr ' ' 'a' > "$box/repo/rules/AGENTS.md"
printf '\303\251' >> "$box/repo/rules/AGENTS.md"
new_sandbox box_noloc
(
  cd "$box_noloc/workspace"
  env -u CODEX_HOME -u DISPLAY -u WAYLAND_DISPLAY \
    HOME="$box_noloc/home" \
    PATH="$box/no-utf8-locale-bin:$RESTRICTED_PATH" \
    "$box/repo/install.sh" --claude >"$box_noloc/noloc.out" 2>"$box_noloc/noloc.err"
)
if [ -s "$box_noloc/noloc.err" ]; then
  printf 'FAIL [no-UTF-8-locale fallback]: unexpected stderr: %s\n' "$(cat "$box_noloc/noloc.err")" >&2
  exit 1
fi

new_sandbox box_copy_only
set +e
run_installer --copy >"$box_copy_only/copy-only.out" 2>"$box_copy_only/copy-only.err"
copy_only_rc=$?
set -e
if [ "$copy_only_rc" -eq 0 ]; then
  printf 'FAIL [--copy standalone]: expected non-zero exit code when --copy passed without target\n' >&2
  exit 1
fi

for bad_copy_target in --claude --antigravity-plugin --antigravity-rule --codex; do
  new_sandbox box_bad_copy
  set +e
  run_installer "$bad_copy_target" --copy >"$box_bad_copy/out" 2>"$box_bad_copy/err"
  bad_copy_rc=$?
  set -e
  if [ "$bad_copy_rc" -eq 0 ]; then
    printf 'FAIL [%s --copy]: expected non-zero exit code when --copy used with unsupported target\n' "$bad_copy_target" >&2
    exit 1
  fi
  if [ -s "$box_bad_copy/out" ]; then
    printf 'FAIL [%s --copy]: expected empty stdout on error\n' "$bad_copy_target" >&2
    exit 1
  fi
  assert_contains "$bad_copy_target --copy error mentions --copy" "$(cat "$box_bad_copy/err")" "--copy"
  if [ -e "$box_bad_copy/home/.claude" ] || [ -e "$box_bad_copy/home/.gemini" ] || [ -e "$box_bad_copy/home/.codex" ]; then
    printf 'FAIL [%s --copy]: should not create target files when --copy is rejected\n' "$bad_copy_target" >&2
    exit 1
  fi
done

# --- Slice 3: --antigravity-plugin ---
new_sandbox
mkdir -p "$box/home/.gemini/config"
printf '{"plugins":{"unrot-your-brain":{"enabled":false},"other-plugin":{"enabled":true}}}\n' > "$box/home/.gemini/config/config.json"
cp "$box/home/.gemini/config/config.json" "$box/config.before"

run_installer --antigravity-plugin >"$box/agp.out" 2>"$box/agp.err"
plugin_dest="$box/home/.gemini/config/plugins/unrot-your-brain"

if ! cmp -s "$plugin_dest/plugin.json" "$REPO_ROOT/plugin.json"; then
  printf 'FAIL [--antigravity-plugin]: plugin.json does not match repo plugin.json\n' >&2
  exit 1
fi
if ! cmp -s "$plugin_dest/rules/AGENTS.md" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--antigravity-plugin]: rules/AGENTS.md does not match canonical rule\n' >&2
  exit 1
fi
if ! cmp -s "$plugin_dest/skills/think-first/SKILL.md" "$REPO_ROOT/skills/think-first/SKILL.md"; then
  printf 'FAIL [--antigravity-plugin]: skills/think-first/SKILL.md does not match canonical skill\n' >&2
  exit 1
fi
if ! cmp -s "$box/home/.gemini/config/config.json" "$box/config.before"; then
  printf 'FAIL [--antigravity-plugin]: existing config.json was modified\n' >&2
  exit 1
fi
if [ -s "$box/agp.err" ]; then
  printf 'FAIL [--antigravity-plugin]: unexpected stderr warning when modular rule absent: %s\n' "$(cat "$box/agp.err")" >&2
  exit 1
fi
if ! "$REPO_ROOT/tests/test-plugin.sh" --validate "$plugin_dest" >/dev/null 2>&1; then
  printf 'FAIL [--antigravity-plugin]: installed plugin directory failed test-plugin.sh --validate\n' >&2
  exit 1
fi

# Idempotency check on repeat run
cp "$plugin_dest/rules/AGENTS.md" "$box/rule.run1"
run_installer --antigravity-plugin >/dev/null 2>"$box/agp2.err"
if ! cmp -s "$plugin_dest/rules/AGENTS.md" "$box/rule.run1"; then
  printf 'FAIL [--antigravity-plugin idempotency]: repeated run changed rules/AGENTS.md\n' >&2
  exit 1
fi

# Double-injection warning when modular rule exists
mkdir -p "$box/home/.gemini/config/rules"
printf -- '---\ntrigger: always_on\n---\nexisting\n' > "$box/home/.gemini/config/rules/unrot-your-brain.md"
run_installer --antigravity-plugin >"$box/agp-warn.out" 2>"$box/agp-warn.err"
assert_contains "--antigravity-plugin warns on dual rule" "$(cat "$box/agp-warn.err")" "unrot-your-brain.md"

set +e
run_installer --web --antigravity-plugin >"$box/mix.out" 2>"$box/mix.err"
mix_rc=$?
set -e
if [ "$mix_rc" -eq 0 ]; then
  printf 'FAIL [--web --antigravity-plugin]: expected non-zero exit code when mixing --web with install target\n' >&2
  exit 1
fi

# Temp repo update-in-place without touching config.json when absent
new_sandbox box_upd
copy_temp_repo "$box_upd/repo"
TEST_INSTALLER="$box_upd/repo/install.sh"
run_installer --antigravity-plugin >/dev/null
if [ -e "$box_upd/home/.gemini/config/config.json" ]; then
  printf 'FAIL [--antigravity-plugin]: should not create config.json when absent\n' >&2
  exit 1
fi
printf '# Updated Canonical Rule\nAll domains.\n' > "$box_upd/repo/rules/AGENTS.md"
run_installer --antigravity-plugin >/dev/null
if ! cmp -s "$box_upd/home/.gemini/config/plugins/unrot-your-brain/rules/AGENTS.md" "$box_upd/repo/rules/AGENTS.md"; then
  printf 'FAIL [--antigravity-plugin update]: did not update installed plugin rule from temp repo\n' >&2
  exit 1
fi

strip_frontmatter() {
  awk 'BEGIN{sep=0} /^---[[:space:]]*$/ && sep<2 {sep++; next} sep>=2 {print}' "$1"
}

extract_frontmatter() {
  awk 'BEGIN{sep=0} /^---[[:space:]]*$/ {sep++; if (sep==2) exit; next} sep==1 {print}' "$1"
}

# --- Slice 4: --antigravity-rule ---
new_sandbox
mkdir -p "$box/home/.gemini/config/rules"
printf '# My Custom Rule\nKeep tests fast.\n' > "$box/home/.gemini/config/rules/custom.md"
cp "$box/home/.gemini/config/rules/custom.md" "$box/custom.before"

run_installer --antigravity-rule >"$box/agr.out" 2>"$box/agr.err"
ag_rule_dest="$box/home/.gemini/config/rules/unrot-your-brain.md"

if [ ! -f "$ag_rule_dest" ]; then
  printf 'FAIL [--antigravity-rule]: rule file not created at %s\n' "$ag_rule_dest" >&2
  exit 1
fi
if [ -s "$box/agr.err" ]; then
  printf 'FAIL [--antigravity-rule]: unexpected stderr when plugin absent: %s\n' "$(cat "$box/agr.err")" >&2
  exit 1
fi

first_line="$(head -n 1 "$ag_rule_dest")"
if [ "$first_line" != "---" ]; then
  printf 'FAIL [--antigravity-rule]: expected YAML frontmatter opening ---, got %s\n' "$first_line" >&2
  exit 1
fi
ag_fm="$(extract_frontmatter "$ag_rule_dest")"
assert_contains "--antigravity-rule frontmatter has trigger: always_on" "$ag_fm" "trigger: always_on"
assert_contains "--antigravity-rule frontmatter has description" "$ag_fm" "description:"

strip_frontmatter "$ag_rule_dest" > "$box/agr.body"
if ! cmp -s "$box/agr.body" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--antigravity-rule]: body after frontmatter does not match canonical rules/AGENTS.md\n' >&2
  exit 1
fi
if ! cmp -s "$box/home/.gemini/config/rules/custom.md" "$box/custom.before"; then
  printf 'FAIL [--antigravity-rule]: pre-existing sibling rule custom.md was modified\n' >&2
  exit 1
fi

# Idempotency check
cp "$ag_rule_dest" "$box/agr.run1"
run_installer --antigravity-rule >/dev/null 2>"$box/agr2.err"
if ! cmp -s "$ag_rule_dest" "$box/agr.run1"; then
  printf 'FAIL [--antigravity-rule idempotency]: repeated run changed output\n' >&2
  exit 1
fi

# Double-injection warning when plugin already exists
mkdir -p "$box/home/.gemini/config/plugins/unrot-your-brain"
printf '{"name":"unrot-your-brain"}\n' > "$box/home/.gemini/config/plugins/unrot-your-brain/plugin.json"
run_installer --antigravity-rule >"$box/agr-warn.out" 2>"$box/agr-warn.err"
assert_contains "--antigravity-rule warns when plugin exists" "$(cat "$box/agr-warn.err")" "plugin.json"

# Temp repo update-in-place
new_sandbox box_upd
copy_temp_repo "$box_upd/repo"
TEST_INSTALLER="$box_upd/repo/install.sh"
run_installer --antigravity-rule >/dev/null
printf '# Updated Modular Rule\nSecond revision.\n' > "$box_upd/repo/rules/AGENTS.md"
run_installer --antigravity-rule >/dev/null
strip_frontmatter "$box_upd/home/.gemini/config/rules/unrot-your-brain.md" > "$box_upd/agr.updated"
if ! cmp -s "$box_upd/agr.updated" "$box_upd/repo/rules/AGENTS.md"; then
  printf 'FAIL [--antigravity-rule update]: did not regenerate rule from updated temp repo\n' >&2
  exit 1
fi

extract_marker_body() {
  awk '
    /^<!-- BEGIN unrot-your-brain -->$/ { inside=1; next }
    /^<!-- END unrot-your-brain -->$/ { inside=0; exit }
    inside { print }
  ' "$1"
}

# --- Slice 5: --claude ---
# 1. Fresh home + strict idempotency
new_sandbox
run_installer --claude >"$box/claude.out" 2>"$box/claude.err"
claude_md="$box/home/.claude/CLAUDE.md"
claude_skill="$box/home/.claude/skills/think-first/SKILL.md"

if [ ! -f "$claude_md" ]; then
  printf 'FAIL [--claude]: CLAUDE.md not created\n' >&2
  exit 1
fi
if ! cmp -s "$claude_skill" "$REPO_ROOT/skills/think-first/SKILL.md"; then
  printf 'FAIL [--claude]: installed skill does not match canonical SKILL.md\n' >&2
  exit 1
fi
extract_marker_body "$claude_md" > "$box/claude.body"
if ! cmp -s "$box/claude.body" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--claude]: marker body in CLAUDE.md does not match canonical rule\n' >&2
  exit 1
fi

cp "$claude_md" "$box/claude.run1"
run_installer --claude >/dev/null
if ! cmp -s "$claude_md" "$box/claude.run1"; then
  printf 'FAIL [--claude idempotency]: repeated run changed CLAUDE.md\n' >&2
  exit 1
fi

# 2. Pre-existing CLAUDE.md (without trailing newline) + sibling files preserved
new_sandbox box_pre
mkdir -p "$box_pre/home/.claude/skills/my-other-skill"
printf '{"theme":"dark"}\n' > "$box_pre/home/.claude/settings.json"
printf '# Other Skill\n' > "$box_pre/home/.claude/skills/my-other-skill/SKILL.md"
printf '# Existing User Rules\nNever use tabs.' > "$box_pre/home/.claude/CLAUDE.md"

run_installer --claude >/dev/null
assert_contains "--claude preserves existing header" "$(cat "$box_pre/home/.claude/CLAUDE.md")" "# Existing User Rules"
assert_contains "--claude preserves existing line" "$(cat "$box_pre/home/.claude/CLAUDE.md")" "Never use tabs."
if [ "$(grep -c '^<!-- BEGIN unrot-your-brain -->$' "$box_pre/home/.claude/CLAUDE.md")" -ne 1 ]; then
  printf 'FAIL [--claude]: expected single BEGIN marker\n' >&2
  exit 1
fi
if [ "$(grep -c '^<!-- END unrot-your-brain -->$' "$box_pre/home/.claude/CLAUDE.md")" -ne 1 ]; then
  printf 'FAIL [--claude]: expected single END marker\n' >&2
  exit 1
fi
extract_marker_body "$box_pre/home/.claude/CLAUDE.md" > "$box_pre/claude.body"
if ! cmp -s "$box_pre/claude.body" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--claude pre-existing]: marker body does not match canonical rule\n' >&2
  exit 1
fi
if ! cmp -s <(printf '{"theme":"dark"}\n') "$box_pre/home/.claude/settings.json"; then
  printf 'FAIL [--claude]: settings.json modified\n' >&2
  exit 1
fi
if [ ! -f "$box_pre/home/.claude/skills/my-other-skill/SKILL.md" ]; then
  printf 'FAIL [--claude]: sibling skill removed\n' >&2
  exit 1
fi

cp "$box_pre/home/.claude/CLAUDE.md" "$box_pre/claude.run1"
run_installer --claude >/dev/null
if ! cmp -s "$box_pre/home/.claude/CLAUDE.md" "$box_pre/claude.run1"; then
  printf 'FAIL [--claude pre-existing idempotency]: repeated run changed CLAUDE.md\n' >&2
  exit 1
fi

# 3. Update-in-place preserving BOTH prefix and suffix user notes when repo updates
new_sandbox box_upd
copy_temp_repo "$box_upd/repo"
mkdir -p "$box_upd/home/.claude"
cat > "$box_upd/home/.claude/CLAUDE.md" <<'EOF'
# Prefix User Rule
Keep functions small.

<!-- BEGIN unrot-your-brain -->
Old stale rule text
<!-- END unrot-your-brain -->

# Suffix User Rule
Always write tests.
EOF

printf '# Updated Claude Rule\nFresh rule line.\n' > "$box_upd/repo/rules/AGENTS.md"
printf -- '---\nname: think-first\ndescription: Updated.\n---\n# Updated Skill\n' > "$box_upd/repo/skills/think-first/SKILL.md"
TEST_INSTALLER="$box_upd/repo/install.sh" run_installer --claude >/dev/null

updated_claude="$(cat "$box_upd/home/.claude/CLAUDE.md")"
assert_contains "--claude update preserves prefix" "$updated_claude" "# Prefix User Rule"
assert_contains "--claude update preserves suffix" "$updated_claude" "# Suffix User Rule"
assert_contains "--claude update preserves suffix line" "$updated_claude" "Always write tests."
if printf '%s' "$updated_claude" | grep -qF "Old stale rule text"; then
  printf 'FAIL [--claude update]: stale rule text remained inside markers\n' >&2
  exit 1
fi
extract_marker_body "$box_upd/home/.claude/CLAUDE.md" > "$box_upd/claude.updated"
if ! cmp -s "$box_upd/claude.updated" "$box_upd/repo/rules/AGENTS.md"; then
  printf 'FAIL [--claude update]: marker body did not update to modified repo rule\n' >&2
  exit 1
fi
if ! cmp -s "$box_upd/home/.claude/skills/think-first/SKILL.md" "$box_upd/repo/skills/think-first/SKILL.md"; then
  printf 'FAIL [--claude update]: skill did not update from modified temp repo\n' >&2
  exit 1
fi

# 4. Malformed unclosed marker fails non-zero without clobbering file
new_sandbox box_bad
mkdir -p "$box_bad/home/.claude"
printf '# Important\n<!-- BEGIN unrot-your-brain -->\nUser text\n' > "$box_bad/home/.claude/CLAUDE.md"
cp "$box_bad/home/.claude/CLAUDE.md" "$box_bad/claude.before"
set +e
run_installer --claude >"$box_bad/bad.out" 2>"$box_bad/bad.err"
bad_marker_rc=$?
set -e
if [ "$bad_marker_rc" -eq 0 ]; then
  printf 'FAIL [--claude malformed markers]: expected non-zero exit code\n' >&2
  exit 1
fi
if ! cmp -s "$box_bad/home/.claude/CLAUDE.md" "$box_bad/claude.before"; then
  printf 'FAIL [--claude malformed markers]: existing CLAUDE.md was modified on error\n' >&2
  exit 1
fi

# 5. CRLF-formatted pre-existing CLAUDE.md updates in place without duplicating blocks and stays idempotent
new_sandbox box_crlf
mkdir -p "$box_crlf/home/.claude"
printf '# Prefix CRLF\r\nKeep lines clean.\r\n\r\n<!-- BEGIN unrot-your-brain -->\r\nOld CRLF rule text\r\n<!-- END unrot-your-brain -->\r\n\r\n# Suffix CRLF\r\nStay thorough.\r\n' > "$box_crlf/home/.claude/CLAUDE.md"

run_installer --claude >/dev/null
crlf_claude="$(cat "$box_crlf/home/.claude/CLAUDE.md")"
assert_contains "--claude CRLF preserves prefix" "$crlf_claude" "# Prefix CRLF"
assert_contains "--claude CRLF preserves suffix" "$crlf_claude" "# Suffix CRLF"
if printf '%s' "$crlf_claude" | grep -qF "Old CRLF rule text"; then
  printf 'FAIL [--claude CRLF]: stale CRLF rule text remained instead of updating in place\n' >&2
  exit 1
fi
if [ "$(tr -d '\r' < "$box_crlf/home/.claude/CLAUDE.md" | grep -c '^<!-- BEGIN unrot-your-brain -->$')" -ne 1 ]; then
  printf 'FAIL [--claude CRLF]: expected exactly 1 BEGIN marker (duplicated block detected)\n' >&2
  exit 1
fi
if [ "$(tr -d '\r' < "$box_crlf/home/.claude/CLAUDE.md" | grep -c '^<!-- END unrot-your-brain -->$')" -ne 1 ]; then
  printf 'FAIL [--claude CRLF]: expected exactly 1 END marker (duplicated block detected)\n' >&2
  exit 1
fi
extract_marker_body "$box_crlf/home/.claude/CLAUDE.md" > "$box_crlf/claude.body"
if ! cmp -s "$box_crlf/claude.body" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--claude CRLF]: updated marker body does not match canonical rule\n' >&2
  exit 1
fi

cp "$box_crlf/home/.claude/CLAUDE.md" "$box_crlf/claude.run1"
run_installer --claude >/dev/null
if ! cmp -s "$box_crlf/home/.claude/CLAUDE.md" "$box_crlf/claude.run1"; then
  printf 'FAIL [--claude CRLF idempotency]: repeated run changed CRLF CLAUDE.md\n' >&2
  exit 1
fi

# --- Slice 6: --cursor and --workspace ---
# 1. Default workspace ($PWD), .mdc frontmatter, exact body derivation, User Rules guidance, never ~/.cursor/rules
new_sandbox
run_installer --cursor >"$box/cursor.out" 2>"$box/cursor.err"
mdc_dest="$box/workspace/.cursor/rules/unrot-your-brain.mdc"

if [ ! -f "$mdc_dest" ]; then
  printf 'FAIL [--cursor]: .mdc rule not created at default workspace %s\n' "$mdc_dest" >&2
  exit 1
fi
if [ -e "$box/home/.cursor" ]; then
  printf 'FAIL [--cursor]: must never write misleading ~/.cursor directory\n' >&2
  exit 1
fi

cursor_fm="$(extract_frontmatter "$mdc_dest")"
assert_contains "--cursor frontmatter has description:" "$cursor_fm" "description:"
assert_contains "--cursor frontmatter has globs:" "$cursor_fm" "globs:"
assert_contains "--cursor frontmatter has alwaysApply: true" "$cursor_fm" "alwaysApply: true"

strip_frontmatter "$mdc_dest" > "$box/cursor.body"
if ! cmp -s "$box/cursor.body" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--cursor]: body after .mdc frontmatter does not match canonical rules/AGENTS.md\n' >&2
  exit 1
fi
assert_contains "--cursor guidance mentions Settings -> Customize -> Rules" "$(cat "$box/cursor.out")" "Settings -> Customize -> Rules"

# Idempotency check
cp "$mdc_dest" "$box/cursor.run1"
run_installer --cursor >/dev/null
if ! cmp -s "$mdc_dest" "$box/cursor.run1"; then
  printf 'FAIL [--cursor idempotency]: repeated run changed .mdc output\n' >&2
  exit 1
fi

# 2. Error cases: --workspace without value, --workspace without --cursor
set +e
run_installer --cursor --workspace >"$box/ws-missing.out" 2>"$box/ws-missing.err"
ws_missing_rc=$?
set -e
if [ "$ws_missing_rc" -eq 0 ]; then
  printf 'FAIL [--cursor --workspace missing value]: expected non-zero exit code\n' >&2
  exit 1
fi

set +e
run_installer --claude --workspace "$box/workspace" >"$box/ws-orphan.out" 2>"$box/ws-orphan.err"
ws_orphan_rc=$?
set -e
if [ "$ws_orphan_rc" -eq 0 ]; then
  printf 'FAIL [--workspace without --cursor]: expected non-zero exit code\n' >&2
  exit 1
fi

# 3. Explicit --workspace <dir> + temp repo update-in-place (including --workspace before --cursor)
new_sandbox box_ws
copy_temp_repo "$box_ws/repo"
mkdir -p "$box_ws/custom-project"
TEST_INSTALLER="$box_ws/repo/install.sh"
run_installer --workspace "$box_ws/custom-project" --cursor >/dev/null
ws_mdc="$box_ws/custom-project/.cursor/rules/unrot-your-brain.mdc"
if [ ! -f "$ws_mdc" ]; then
  printf 'FAIL [--cursor --workspace]: rule not created in explicit workspace\n' >&2
  exit 1
fi
if [ -e "$box_ws/workspace/.cursor" ] || [ -e "$box_ws/home/.cursor" ]; then
  printf 'FAIL [--cursor --workspace]: wrote outside target workspace\n' >&2
  exit 1
fi

printf '# Updated Cursor Rule\nBe critical.\n' > "$box_ws/repo/rules/AGENTS.md"
run_installer --cursor --workspace "$box_ws/custom-project" >/dev/null
strip_frontmatter "$ws_mdc" > "$box_ws/cursor.updated"
if ! cmp -s "$box_ws/cursor.updated" "$box_ws/repo/rules/AGENTS.md"; then
  printf 'FAIL [--cursor update]: did not regenerate .mdc from updated temp repo\n' >&2
  exit 1
fi

# --- Slice 7: --codex ---
# 1. Default ${HOME}/.codex/AGENTS.md + strict idempotency + no warning without override
new_sandbox
run_installer --codex >"$box/codex.out" 2>"$box/codex.err"
codex_file="$box/home/.codex/AGENTS.md"
if [ ! -f "$codex_file" ]; then
  printf 'FAIL [--codex]: default AGENTS.md not created at %s\n' "$codex_file" >&2
  exit 1
fi
if [ -s "$box/codex.err" ]; then
  printf 'FAIL [--codex]: unexpected stderr when AGENTS.override.md absent: %s\n' "$(cat "$box/codex.err")" >&2
  exit 1
fi
extract_marker_body "$codex_file" > "$box/codex.body"
if ! cmp -s "$box/codex.body" "$REPO_ROOT/rules/AGENTS.md"; then
  printf 'FAIL [--codex]: marker body does not match canonical rule\n' >&2
  exit 1
fi
cp "$codex_file" "$box/codex.run1"
run_installer --codex >/dev/null
if ! cmp -s "$codex_file" "$box/codex.run1"; then
  printf 'FAIL [--codex idempotency]: repeated run changed AGENTS.md\n' >&2
  exit 1
fi

# 2. Custom CODEX_HOME + pre-existing rules preserved + AGENTS.override.md warning + update-in-place
new_sandbox box_ch
copy_temp_repo "$box_ch/repo"
custom_codex="$box_ch/custom-codex"
mkdir -p "$custom_codex"
printf '# Existing Codex Rules\nPrefer pure functions.\n' > "$custom_codex/AGENTS.md"
printf '# Override\nShadowing rules.\n' > "$custom_codex/AGENTS.override.md"

(
  cd "$box_ch/workspace"
  env -u DISPLAY -u WAYLAND_DISPLAY \
    CODEX_HOME="$custom_codex" \
    HOME="$box_ch/home" \
    PATH="$RESTRICTED_PATH" \
    "$box_ch/repo/install.sh" --codex >"$box_ch/ch.out" 2>"$box_ch/ch.err"
)
if [ -e "$box_ch/home/.codex" ]; then
  printf 'FAIL [--codex CODEX_HOME]: wrote to ~/.codex instead of CODEX_HOME\n' >&2
  exit 1
fi
assert_contains "--codex warns on AGENTS.override.md" "$(cat "$box_ch/ch.err")" "AGENTS.override.md"
assert_contains "--codex preserves existing header" "$(cat "$custom_codex/AGENTS.md")" "# Existing Codex Rules"
assert_contains "--codex preserves existing rule" "$(cat "$custom_codex/AGENTS.md")" "Prefer pure functions."

printf '# Updated Codex Rule\nVerify assumptions.\n' > "$box_ch/repo/rules/AGENTS.md"
(
  cd "$box_ch/workspace"
  env -u DISPLAY -u WAYLAND_DISPLAY \
    CODEX_HOME="$custom_codex" \
    HOME="$box_ch/home" \
    PATH="$RESTRICTED_PATH" \
    "$box_ch/repo/install.sh" --codex >/dev/null 2>"$box_ch/ch2.err"
)
extract_marker_body "$custom_codex/AGENTS.md" > "$box_ch/codex.updated"
if ! cmp -s "$box_ch/codex.updated" "$box_ch/repo/rules/AGENTS.md"; then
  printf 'FAIL [--codex update]: marker body did not update from temp repo\n' >&2
  exit 1
fi
assert_contains "--codex update preserves existing rules" "$(cat "$custom_codex/AGENTS.md")" "Prefer pure functions."

# --- Slice 8: Interactive mode (no args), POSIX sh portability, zero copied rule text ---
# 1. Interactive choice for Claude Code (option 3) via piped stdin
new_sandbox box_int
printf '3\n' | run_installer >"$box_int/int.out" 2>"$box_int/int.err"
int_menu="$(cat "$box_int/int.out")"
assert_contains "interactive menu shows Antigravity" "$int_menu" "Antigravity"
assert_contains "interactive menu shows Claude" "$int_menu" "Claude"
assert_contains "interactive menu shows Cursor" "$int_menu" "Cursor"
assert_contains "interactive menu shows Codex" "$int_menu" "Codex"
assert_contains "interactive menu shows Web" "$int_menu" "Web"
if [ ! -f "$box_int/home/.claude/CLAUDE.md" ] || [ ! -f "$box_int/home/.claude/skills/think-first/SKILL.md" ]; then
  printf 'FAIL [interactive choice 3]: did not install Claude target\n' >&2
  exit 1
fi

# 2. Interactive choice for Cursor (option 4) defaulting to PWD on EOF/blank second line
new_sandbox box_int_cur
printf '4\n' | run_installer >"$box_int_cur/int-cur.out" 2>"$box_int_cur/int-cur.err"
if [ ! -f "$box_int_cur/workspace/.cursor/rules/unrot-your-brain.mdc" ]; then
  printf 'FAIL [interactive choice 4]: did not install Cursor rule in PWD\n' >&2
  exit 1
fi

# 3. Interactive quit ('q') exits 0 without installing anything
new_sandbox box_int_q
printf 'q\n' | run_installer >"$box_int_q/int-q.out" 2>"$box_int_q/int-q.err"
if [ -e "$box_int_q/home/.claude" ] || [ -e "$box_int_q/home/.gemini" ] || [ -e "$box_int_q/home/.codex" ]; then
  printf 'FAIL [interactive quit]: should not create target files on quit\n' >&2
  exit 1
fi

# 4. Interactive invalid choice fails non-zero
new_sandbox box_int_bad
set +e
printf '99\n' | run_installer >"$box_int_bad/int-bad.out" 2>"$box_int_bad/int-bad.err"
int_bad_rc=$?
set -e
if [ "$int_bad_rc" -eq 0 ]; then
  printf 'FAIL [interactive invalid choice]: expected non-zero exit code\n' >&2
  exit 1
fi

# 5. Direct POSIX sh (dash) execution without bash
new_sandbox box_sh
(
  cd "$box_sh/workspace"
  env -u CODEX_HOME -u DISPLAY -u WAYLAND_DISPLAY \
    HOME="$box_sh/home" \
    PATH="$RESTRICTED_PATH" \
    sh "$INSTALLER" --codex >/dev/null
)
if [ ! -f "$box_sh/home/.codex/AGENTS.md" ]; then
  printf 'FAIL [POSIX sh compatibility]: sh install.sh --codex failed\n' >&2
  exit 1
fi

# 6. Zero copied canonical rule text inside install.sh
if grep -qiE 'Apply calibrated friction|Surface assumptions|mode rapide|just do it' "$INSTALLER"; then
  printf 'FAIL [zero duplication]: install.sh appears to contain embedded canonical rule text\n' >&2
  exit 1
fi

# 7. Paths containing spaces in HOME and --workspace
new_sandbox box_sp
mkdir -p "$box_sp/my home" "$box_sp/my workspace"
TEST_HOME="$box_sp/my home" run_installer --claude --cursor --workspace "$box_sp/my workspace" >/dev/null
if [ ! -f "$box_sp/my home/.claude/CLAUDE.md" ] || [ ! -f "$box_sp/my workspace/.cursor/rules/unrot-your-brain.mdc" ]; then
  printf 'FAIL [paths with spaces]: failed when HOME or --workspace contains spaces\n' >&2
  exit 1
fi

# 8. Interactive choice 6 outputs canonical rule
new_sandbox box_int_web
printf '6\n' | run_installer >"$box_int_web/int-web.out"
assert_contains "interactive choice 6 includes canonical heading" "$(cat "$box_int_web/int-web.out")" "# Productive Friction"
