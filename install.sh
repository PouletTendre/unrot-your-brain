#!/bin/sh
set -eu

REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
CANONICAL_RULE="$REPO_ROOT/rules/AGENTS.md"
CANONICAL_SKILL="$REPO_ROOT/skills/think-first/SKILL.md"
PLUGIN_MANIFEST="$REPO_ROOT/plugin.json"

print_usage() {
  cat <<'EOF'
Usage: install.sh [OPTIONS]

Install the canonical Always-On Rule (and /think-first Companion Skill where supported).
When run with no arguments, opens an interactive target chooser reading from stdin.

Targets:
  --antigravity-plugin       Install native plugin to ~/.gemini/config/plugins/unrot-your-brain/
  --antigravity-rule         Install always_on rule to ~/.gemini/config/rules/unrot-your-brain.md
  --claude                   Install rule section in ~/.claude/CLAUDE.md and /think-first skill
  --cursor                   Install .mdc rule in <workspace>/.cursor/rules/unrot-your-brain.mdc
  --codex                    Install rule section in ${CODEX_HOME:-~/.codex}/AGENTS.md
  --web, --export            Print raw canonical rule (<= 1,500 chars) to stdout

Options:
  --workspace <dir>          Workspace directory for --cursor (default: current directory)
  --copy                     Copy canonical rule to clipboard (with --web or --cursor)
  -h, --help                 Show this help message and exit
EOF
}

detect_utf8_locale() {
  if command -v locale >/dev/null 2>&1; then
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
  file_path="$1"
  if utf8_loc="$(detect_utf8_locale)"; then
    LC_ALL="$utf8_loc" wc -m < "$file_path" | tr -d '[:space:]'
  else
    LC_ALL=C tr -d '\200-\277' < "$file_path" | LC_ALL=C wc -c | tr -d '[:space:]'
  fi
}

require_repo_file() {
  file_path="$1"
  label="$2"
  if [ ! -f "$file_path" ] || [ ! -s "$file_path" ]; then
    printf 'ERROR: %s missing or empty: %s\n' "$label" "$file_path" >&2
    exit 1
  fi
}

check_rule_budget() {
  require_repo_file "$CANONICAL_RULE" "canonical rule"
  char_count="$(count_utf8_chars "$CANONICAL_RULE")"
  byte_count="$(LC_ALL=C wc -c < "$CANONICAL_RULE" | tr -d '[:space:]')"
  if [ "$char_count" -gt 1500 ]; then
    printf 'ERROR: canonical rule exceeds 1500 UTF-8 characters (%s > 1500): %s\n' "$char_count" "$CANONICAL_RULE" >&2
    exit 1
  fi
  if [ "$byte_count" -gt 1500 ]; then
    printf 'ERROR: canonical rule exceeds 1500 bytes (%s > 1500): %s\n' "$byte_count" "$CANONICAL_RULE" >&2
    exit 1
  fi
}

copy_file_atomic() {
  src="$1"
  dest="$2"
  dest_dir="$(dirname -- "$dest")"
  mkdir -p "$dest_dir"
  tmp_file="$(mktemp "${dest_dir}/.unrot-tmp.XXXXXX")"
  cp "$src" "$tmp_file"
  mv "$tmp_file" "$dest"
}

try_clipboard_cmd() {
  clip_file="$1"
  tool_name="$2"
  shift 2
  if command -v "$tool_name" >/dev/null 2>&1 && "$tool_name" "$@" < "$clip_file" >/dev/null 2>&1; then
    printf 'Copied canonical rule to clipboard via %s.\n' "$tool_name" >&2
    return 0
  fi
  return 1
}

copy_to_clipboard() {
  src_file="$1"
  if try_clipboard_cmd "$src_file" pbcopy; then return 0; fi
  if [ -n "${WAYLAND_DISPLAY:-}" ] && try_clipboard_cmd "$src_file" wl-copy; then return 0; fi
  if [ -n "${DISPLAY:-}" ]; then
    if try_clipboard_cmd "$src_file" xclip -selection clipboard; then return 0; fi
    if try_clipboard_cmd "$src_file" xsel --clipboard --input; then return 0; fi
  fi
  if try_clipboard_cmd "$src_file" clip.exe; then return 0; fi
  printf 'Note: clipboard unavailable in this environment; continuing without copying.\n' >&2
  return 0
}

RULE_DESCRIPTION="Calibrated productive friction across reasoning, coding, writing, and decision-making."

install_wrapped_rule() {
  dest_file="$1"
  shift
  dest_dir="$(dirname -- "$dest_file")"
  mkdir -p "$dest_dir"
  tmp_file="$(mktemp "${dest_dir}/.unrot-tmp.XXXXXX")"
  {
    printf -- '---\n'
    for fm_line in "$@"; do
      printf '%s\n' "$fm_line"
    done
    printf -- '---\n'
    cat "$CANONICAL_RULE"
  } > "$tmp_file"
  mv "$tmp_file" "$dest_file"
}

install_antigravity_plugin() {
  require_repo_file "$PLUGIN_MANIFEST" "plugin manifest"
  check_rule_budget
  require_repo_file "$CANONICAL_SKILL" "canonical skill"

  plugin_dest="${HOME}/.gemini/config/plugins/unrot-your-brain"
  copy_file_atomic "$PLUGIN_MANIFEST" "$plugin_dest/plugin.json"
  copy_file_atomic "$CANONICAL_RULE" "$plugin_dest/rules/AGENTS.md"
  copy_file_atomic "$CANONICAL_SKILL" "$plugin_dest/skills/think-first/SKILL.md"

  dual_rule="${HOME}/.gemini/config/rules/unrot-your-brain.md"
  if [ -e "$dual_rule" ]; then
    printf 'Warning: standalone Antigravity rule also exists at %s; remove it or keep only one Antigravity installation mode to prevent double injection.\n' "$dual_rule" >&2
  fi

  printf 'Installed Antigravity plugin to %s\n' "$plugin_dest"
}

install_antigravity_rule() {
  check_rule_budget

  rule_dest="${HOME}/.gemini/config/rules/unrot-your-brain.md"
  install_wrapped_rule "$rule_dest" \
    "trigger: always_on" \
    "description: \"$RULE_DESCRIPTION\""

  dual_plugin="${HOME}/.gemini/config/plugins/unrot-your-brain/plugin.json"
  if [ -e "$dual_plugin" ]; then
    printf 'Warning: Antigravity plugin also exists at %s; remove it or keep only one Antigravity installation mode to prevent double injection.\n' "$dual_plugin" >&2
  fi

  printf 'Installed Antigravity always_on rule to %s\n' "$rule_dest"
}

BEGIN_MARKER="<!-- BEGIN unrot-your-brain -->"
END_MARKER="<!-- END unrot-your-brain -->"

write_managed_block() {
  rule_file="$1"
  printf '%s\n' "$BEGIN_MARKER"
  cat "$rule_file"
  if [ "$(tail -c 1 "$rule_file" | wc -l | tr -d '[:space:]')" -eq 0 ]; then
    printf '\n'
  fi
  printf '%s\n' "$END_MARKER"
}

count_marker_positions() {
  target_file="$1"
  awk -v begin_marker="$BEGIN_MARKER" -v end_marker="$END_MARKER" '
    {
      line = $0
      sub(/\r$/, "", line)
    }
    line == begin_marker {
      begin_count++
      if (first_begin_line == 0) first_begin_line = NR
    }
    line == end_marker {
      end_count++
      if (first_end_line == 0) first_end_line = NR
    }
    END {
      printf "%d %d %d %d\n", begin_count + 0, end_count + 0, first_begin_line + 0, first_end_line + 0
    }
  ' "$target_file"
}

upsert_marker_section() {
  target_file="$1"
  rule_file="$2"
  target_dir="$(dirname -- "$target_file")"
  mkdir -p "$target_dir"

  tmp_file="$(mktemp "${target_dir}/.unrot-tmp.XXXXXX")"

  if [ ! -f "$target_file" ] || [ ! -s "$target_file" ]; then
    write_managed_block "$rule_file" > "$tmp_file"
    mv "$tmp_file" "$target_file"
    return 0
  fi

  marker_counts="$(count_marker_positions "$target_file")"
  set -- $marker_counts
  begin_count="$1"
  end_count="$2"
  begin_line="$3"
  end_line="$4"

  if [ "$begin_count" -eq 0 ] && [ "$end_count" -eq 0 ]; then
    {
      cat "$target_file"
      trailing_newlines_last_byte="$(tail -c 1 "$target_file" | wc -l | tr -d '[:space:]')"
      if [ "$trailing_newlines_last_byte" -eq 0 ]; then
        printf '\n\n'
      else
        trailing_newlines_last_two="$(tail -c 2 "$target_file" | wc -l | tr -d '[:space:]')"
        if [ "$trailing_newlines_last_two" -lt 2 ]; then
          printf '\n'
        fi
      fi
      write_managed_block "$rule_file"
    } > "$tmp_file"
    mv "$tmp_file" "$target_file"
    return 0
  fi

  if [ "$begin_count" -eq 1 ] && [ "$end_count" -eq 1 ] && [ "$begin_line" -lt "$end_line" ]; then
    {
      if [ "$begin_line" -gt 1 ]; then
        head -n "$((begin_line - 1))" "$target_file"
      fi
      write_managed_block "$rule_file"
      tail -n "+$((end_line + 1))" "$target_file"
    } > "$tmp_file"
    mv "$tmp_file" "$target_file"
    return 0
  fi

  rm -f "$tmp_file"
  printf 'ERROR: malformed or mismatched unrot-your-brain markers in %s (aborting without modifying file)\n' "$target_file" >&2
  exit 1
}

install_claude() {
  check_rule_budget
  require_repo_file "$CANONICAL_SKILL" "canonical skill"

  claude_rule_dest="${HOME}/.claude/CLAUDE.md"
  claude_skill_dest="${HOME}/.claude/skills/think-first/SKILL.md"

  upsert_marker_section "$claude_rule_dest" "$CANONICAL_RULE"
  copy_file_atomic "$CANONICAL_SKILL" "$claude_skill_dest"

  printf 'Installed Claude Code rule section to %s and /think-first skill to %s\n' "$claude_rule_dest" "$claude_skill_dest"
}

install_cursor() {
  workspace="$1"
  do_copy="$2"
  check_rule_budget

  cursor_dest="${workspace}/.cursor/rules/unrot-your-brain.mdc"
  install_wrapped_rule "$cursor_dest" \
    "description: \"$RULE_DESCRIPTION\"" \
    "globs:" \
    "alwaysApply: true"

  if [ "$do_copy" -eq 1 ]; then
    copy_to_clipboard "$CANONICAL_RULE"
  fi

  printf 'Installed Cursor workspace rule to %s\n' "$cursor_dest"
  printf 'Note: Cursor does not use ~/.cursor/rules/*.mdc for cross-workspace global rules.\n'
  printf 'For global User Rules across all workspaces, open Cursor Settings -> Customize -> Rules and paste the rule from: ./install.sh --web --copy\n'
}

install_codex() {
  check_rule_budget

  codex_dir="${CODEX_HOME:-${HOME}/.codex}"
  codex_rule_dest="${codex_dir}/AGENTS.md"
  upsert_marker_section "$codex_rule_dest" "$CANONICAL_RULE"

  override_file="${codex_dir}/AGENTS.override.md"
  if [ -e "$override_file" ]; then
    printf 'Warning: %s exists; Codex prioritizes AGENTS.override.md over AGENTS.md in the same directory.\n' "$override_file" >&2
  fi

  printf 'Installed Codex global rule section to %s\n' "$codex_rule_dest"
}

run_web_export() {
  do_copy="$1"
  check_rule_budget
  cat "$CANONICAL_RULE"
  if [ "$do_copy" -eq 1 ]; then
    copy_to_clipboard "$CANONICAL_RULE"
  fi
}

trim_ws() {
  printf '%s' "$1" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

run_interactive() {
  cat <<'EOF'
Unrot Your Brain — Cross-AI Installer
Select a target:
  1) Antigravity plugin (~/.gemini/config/plugins/unrot-your-brain/)
  2) Antigravity modular global rule (~/.gemini/config/rules/unrot-your-brain.md)
  3) Claude Code (~/.claude/CLAUDE.md + /think-first skill)
  4) Cursor (.cursor/rules/unrot-your-brain.mdc + User Rules guidance)
  5) Codex (${CODEX_HOME:-~/.codex}/AGENTS.md)
  6) Web chat export (print raw canonical rule <= 1,500 chars)
  q) Quit
EOF
  printf 'Enter choice [1-6, q]: '
  if ! IFS= read -r raw_choice; then
    printf '\nERROR: no selection provided on stdin\n' >&2
    exit 1
  fi
  choice="$(trim_ws "$raw_choice")"
  case "$choice" in
    1|antigravity-plugin)
      install_antigravity_plugin
      ;;
    2|antigravity-rule)
      install_antigravity_rule
      ;;
    3|claude)
      install_claude
      ;;
    4|cursor)
      printf 'Workspace directory [%s]: ' "$PWD"
      if ! IFS= read -r raw_ws; then
        raw_ws=""
      fi
      ws_choice="$(trim_ws "$raw_ws")"
      install_cursor "${ws_choice:-$PWD}" 0
      ;;
    5|codex)
      install_codex
      ;;
    6|web|export)
      run_web_export 0
      ;;
    q|Q|quit|0)
      printf 'Cancelled.\n'
      return 0
      ;;
    *)
      printf 'ERROR: invalid selection: %s\n' "$choice" >&2
      exit 1
      ;;
  esac
}

if [ "$#" -eq 0 ]; then
  run_interactive
  exit 0
fi

target_ag_plugin=0
target_ag_rule=0
target_claude=0
target_cursor=0
target_codex=0
target_web=0
opt_copy=0
has_workspace=0
cursor_workspace=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      print_usage
      exit 0
      ;;
    --antigravity-plugin)
      target_ag_plugin=1
      ;;
    --antigravity-rule)
      target_ag_rule=1
      ;;
    --claude)
      target_claude=1
      ;;
    --cursor)
      target_cursor=1
      ;;
    --codex)
      target_codex=1
      ;;
    --workspace)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        printf 'ERROR: --workspace requires a non-empty directory argument\n' >&2
        exit 2
      fi
      cursor_workspace="$2"
      has_workspace=1
      shift
      ;;
    --workspace=*)
      val="${1#--workspace=}"
      if [ -z "$val" ]; then
        printf 'ERROR: --workspace requires a non-empty directory argument\n' >&2
        exit 2
      fi
      cursor_workspace="$val"
      has_workspace=1
      ;;
    --web|--export)
      target_web=1
      ;;
    --copy)
      opt_copy=1
      ;;
    *)
      printf 'ERROR: unknown option: %s\n\n' "$1" >&2
      print_usage >&2
      exit 2
      ;;
  esac
  shift
done

if [ "$has_workspace" -eq 1 ] && [ "$target_cursor" -eq 0 ]; then
  printf 'ERROR: --workspace can only be used together with --cursor\n' >&2
  exit 2
fi

if [ "$opt_copy" -eq 1 ] && [ "$target_web" -eq 0 ] && [ "$target_cursor" -eq 0 ]; then
  printf 'ERROR: --copy can only be used together with --web/--export or --cursor\n' >&2
  exit 2
fi

install_count=$((target_ag_plugin + target_ag_rule + target_claude + target_cursor + target_codex))
if [ "$target_web" -eq 1 ] && [ "$install_count" -gt 0 ]; then
  printf 'ERROR: --web/--export cannot be combined with installation targets\n' >&2
  exit 2
fi

if [ "$target_web" -eq 0 ] && [ "$install_count" -eq 0 ]; then
  printf 'ERROR: no target selected\n\n' >&2
  print_usage >&2
  exit 2
fi

if [ "$target_web" -eq 1 ]; then
  run_web_export "$opt_copy"
  exit 0
fi

if [ "$target_ag_plugin" -eq 1 ]; then
  install_antigravity_plugin
fi

if [ "$target_ag_rule" -eq 1 ]; then
  install_antigravity_rule
fi

if [ "$target_claude" -eq 1 ]; then
  install_claude
fi

if [ "$target_cursor" -eq 1 ]; then
  install_cursor "${cursor_workspace:-$PWD}" "$opt_copy"
fi

if [ "$target_codex" -eq 1 ]; then
  install_codex
fi
