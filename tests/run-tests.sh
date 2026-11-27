#!/usr/bin/env bash
# run-tests.sh — run all test suites (or the given ones) in isolated sandboxes.
# Usage: tests/run-tests.sh [tests/test_install.sh ...] [-k name-filter]
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REAL_HOME="$HOME"
REAL_SKILLS="$(cd "$REAL_HOME/.claude/skills" 2>/dev/null && pwd -P || echo "$REAL_HOME/.claude/skills")"

FILTER=""
SUITES=""
while [ $# -gt 0 ]; do
  case "$1" in
    -k) FILTER=${2:-}; shift ;;
    *) SUITES="$SUITES $1" ;;
  esac
  shift
done
[ -n "$SUITES" ] || SUITES=$(ls "$TESTS_DIR"/test_*.sh)

# Safety: snapshot the real skills directory and verify it is unchanged afterwards.
real_sum() { (cd "$REAL_SKILLS" 2>/dev/null && find . -type f -exec cksum {} + 2>/dev/null | LC_ALL=C sort | cksum) || echo none; }
BEFORE=$(real_sum)

PASS=0; FAIL=0; SKIP=0; FAILED=""
echo "bash $BASH_VERSION on $(uname -s)"
for suite in $SUITES; do
  echo "== $(basename "$suite")"
  for t in $(bash -c ". '$TESTS_DIR/lib/assert.sh'; . '$TESTS_DIR/lib/setup.sh'; . '$suite'; declare -F" | awk '{print $3}' | grep '^test_'); do
    if [ -n "$FILTER" ]; then case "$t" in *"$FILTER"*) ;; *) continue ;; esac; fi
    out=$(
      # shellcheck disable=SC1090,SC1091
      . "$TESTS_DIR/lib/assert.sh"; . "$TESTS_DIR/lib/setup.sh"; . "$suite"
      trap teardown_sandbox EXIT
      set -e
      "$t"
    ) 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then PASS=$((PASS + 1)); echo "  ok   $t"
    elif [ "$rc" -eq 77 ]; then SKIP=$((SKIP + 1)); echo "  skip $t ${out:+($out)}"
    else FAIL=$((FAIL + 1)); FAILED="$FAILED $t"; echo "  FAIL $t"; printf '%s\n' "$out" | sed 's/^/       /'; fi
  done
done

AFTER=$(real_sum)
if [ "$BEFORE" != "$AFTER" ]; then
  echo "FATAL: the real skills directory $REAL_SKILLS changed during the test run" >&2
  exit 1
fi
echo
echo "passed: $PASS  failed: $FAIL  skipped: $SKIP"
[ "$FAIL" -eq 0 ] || { echo "failed:$FAILED"; exit 1; }
