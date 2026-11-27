# shellcheck shell=bash
# Minimal assertion helpers for the plain-bash test runner.

_fail() { printf '    FAIL: %s\n' "$*" >&2; return 1; }

# run <cmd...> : captures combined output in $OUT and exit code in $RC (never aborts).
run() { if OUT=$("$@" 2>&1); then RC=0; else RC=$?; fi; }

assert_eq()        { [ "$1" = "$2" ] || _fail "${3:-values differ}: expected '$2', got '$1'"; }
assert_rc()        { [ "$RC" -eq "$1" ] || _fail "expected exit code $1, got $RC. Output:"$'\n'"$OUT"; }
assert_contains()  { case "$1" in *"$2"*) return 0 ;; esac; _fail "expected output to contain '$2'. Output:"$'\n'"$1"; }
assert_not_contains() { case "$1" in *"$2"*) _fail "expected output NOT to contain '$2'"; return 1 ;; esac; return 0; }
assert_file()      { [ -f "$1" ] || _fail "expected file $1"; }
assert_dir()       { [ -d "$1" ] || _fail "expected directory $1"; }
assert_missing()   { { [ ! -e "$1" ] && [ ! -L "$1" ]; } || _fail "expected $1 not to exist"; }
assert_exec()      { [ -x "$1" ] || _fail "expected $1 to be executable"; }
assert_same_tree() { diff -r "$1" "$2" >/dev/null 2>&1 || _fail "directories differ: $1 vs $2"; }

# Checksum of every file below a directory (for "nothing changed" assertions).
tree_sum() {
  if [ ! -d "$1" ]; then echo "absent"; return; fi
  (cd "$1" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do
     printf '%s %s\n' "$f" "$(cksum < "$f")"
   done) | cksum
}
