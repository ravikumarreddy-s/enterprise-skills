# shellcheck shell=bash
# shellcheck disable=SC2034  # variables are used by the sourcing test files
# Creates an isolated sandbox: a throw-away git checkout of the framework with fixture
# skills, and a fake HOME. The real ~/.claude is never touched.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
FIXTURES="$ROOT_DIR/tests/fixtures"

_git() { git -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }

# setup_sandbox [skill-fixture-names...]  (default: alpha beta)
setup_sandbox() {
  SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/es-test.XXXXXX") || exit 1
  SANDBOX=$(cd "$SANDBOX" && pwd -P)
  REPO="$SANDBOX/repo"
  export HOME="$SANDBOX/home"
  export CLAUDE_SKILLS_DIR="$HOME/.claude/skills"
  export ENTERPRISE_SKILLS_STATE_DIR="$HOME/.claude/enterprise-skills"
  export NO_COLOR=1
  export GIT_CONFIG_NOSYSTEM=1
  unset ES_TEST_FAIL_AT
  SKILLS="$CLAUDE_SKILLS_DIR"
  STATE="$ENTERPRISE_SKILLS_STATE_DIR"
  MANIFEST="$STATE/manifest.tsv"

  case "$CLAUDE_SKILLS_DIR" in
    "$SANDBOX"/*) ;;
    *) echo "refusing to run: CLAUDE_SKILLS_DIR outside sandbox" >&2; exit 99 ;;
  esac

  mkdir -p "$HOME" "$REPO/skills"
  cp -R "$ROOT_DIR/install.sh" "$ROOT_DIR/update.sh" "$ROOT_DIR/uninstall.sh" "$ROOT_DIR/lib" "$REPO/"
  echo "1.0.0" > "$REPO/VERSION"
  local s
  if [ $# -eq 0 ]; then set -- alpha beta; fi
  for s in "$@"; do cp -R "$FIXTURES/skills/$s" "$REPO/skills/$s"; done
  (cd "$REPO" && _git init -q && _git add -A && _git commit -q -m init && _git tag v1.0.0) >/dev/null 2>&1 ||
    { echo "failed to create sandbox repo" >&2; exit 99; }
}

teardown_sandbox() {
  if [ -n "${SANDBOX:-}" ]; then
    case "$SANDBOX" in */es-test.*) rm -rf "$SANDBOX" ;; esac
  fi
  return 0
}

# Commit changes in the sandbox repo and tag a new release.
release() {  # version
  echo "$1" > "$REPO/VERSION"
  (cd "$REPO" && _git add -A && _git commit -q -m "release $1" && _git tag "v$1") >/dev/null 2>&1
}

add_invalid_fixture() {  # fixture-name
  cp -R "$FIXTURES/invalid-skills/$1" "$REPO/skills/$1"
  (cd "$REPO" && _git add -A && _git commit -q -m "add $1") >/dev/null 2>&1
}

install()   { "$BASH" "$REPO/install.sh" "$@"; }
update()    { "$BASH" "$REPO/update.sh" "$@"; }
uninstall() { "$BASH" "$REPO/uninstall.sh" "$@"; }
mfield()    { awk -F'\t' -v n="$1" '!/^#/ && $1 == n { print $'"$2"' }' "$MANIFEST" 2>/dev/null; }
