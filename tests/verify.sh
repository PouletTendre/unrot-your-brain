#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

found=0
failed=0

for test_script in "$SCRIPT_DIR"/test-*.sh; do
  [ -e "$test_script" ] || continue
  found=$((found + 1))
  printf '==> Running %s\n' "$(basename -- "$test_script")"
  if "$test_script"; then
    printf 'PASS: %s\n' "$(basename -- "$test_script")"
  else
    printf 'FAIL: %s\n' "$(basename -- "$test_script")" >&2
    failed=$((failed + 1))
  fi
done

if [ "$found" -eq 0 ]; then
  printf 'FAIL: no test-*.sh scripts found in %s\n' "$SCRIPT_DIR" >&2
  exit 1
fi

if [ "$failed" -gt 0 ]; then
  printf 'FAIL: %d test suite(s) failed\n' "$failed" >&2
  exit 1
fi

printf 'ALL %d SUITE(S) PASSED\n' "$found"
