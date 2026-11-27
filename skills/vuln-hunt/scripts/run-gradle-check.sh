#!/usr/bin/env bash
# run-gradle-check.sh — run the project's build and tests and record the real outcome.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=_common.sh
. "$HERE/_common.sh"

usage() {
  cat <<'USAGE'
Usage: run-gradle-check.sh [--label NAME] [--project DIR] [-- gradle-args...]

Runs ./gradlew <gradle-args> (default: build --continue) and writes:
  <project>/.vuln-hunt/verify/<label>.log    full console output
  <project>/.vuln-hunt/verify/<label>.json   command, exit code, timings, JUnit totals
Default label: build-<timestamp>. JUnit totals are summed from */build/test-results/**/*.xml
files written during this run. Exits with Gradle's exit code.
USAGE
}

LABEL="build-$(date -u +%Y%m%dT%H%M%SZ)"
PROJECT="."
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --label) LABEL=${2:-}; shift ;;
    --project) PROJECT=${2:-}; shift ;;
    --) shift; break ;;
    -*) vh_die "unknown option $1 (put Gradle arguments after --)" ;;
    *) vh_die "unexpected argument $1 (put Gradle arguments after --)" ;;
  esac
  shift
done
printf '%s' "$LABEL" | grep -Eq '^[A-Za-z0-9_.-]+$' || vh_die "invalid label '$LABEL'"
[ $# -gt 0 ] || set -- build --continue
CMD="./gradlew $*"
vh_require jq
DIR=$(vh_project_dir "$PROJECT") || exit 1
vh_require_wrapper "$DIR"

OUTDIR="$DIR/.vuln-hunt/verify"
mkdir -p "$OUTDIR" || vh_die "cannot create $OUTDIR"
LOG="$OUTDIR/$LABEL.log"
MARK="$OUTDIR/.$LABEL.start"
: > "$MARK"

STARTED=$(vh_now)
vh_info "running ./gradlew $* (log: $LOG)"
(cd "$DIR" && ./gradlew --console=plain "$@") > "$LOG" 2>&1
RC=$?
FINISHED=$(vh_now)

# Sum JUnit XML results newer than the start marker (i.e. produced by this run).
TOTALS=$(find "$DIR" \( -name .gradle -o -name .git -o -name node_modules \) -prune -o \
  -type f -path '*/build/test-results/*' -name '*.xml' -newer "$MARK" -print |
  while IFS= read -r f; do
    grep -m 1 -oE '<testsuite [^>]*' "$f"
  done | awk '
    function attr(s, name,   re, v) {
      re = name "=\"[0-9]+\""
      if (match(s, re)) { v = substr(s, RSTART + length(name) + 2, RLENGTH - length(name) - 3); return v + 0 }
      return 0
    }
    { suites++; t += attr($0, "tests"); f += attr($0, "failures"); e += attr($0, "errors"); s += attr($0, "skipped") }
    END { printf "%d %d %d %d %d\n", suites, t, f, e, s }')
rm -f "$MARK"
# shellcheck disable=SC2086
set -- $TOTALS

jq -n --arg cmd "$CMD" --argjson rc "$RC" \
  --arg started "$STARTED" --arg finished "$FINISHED" --arg log "$LOG" \
  --argjson suites "$1" --argjson tests "$2" --argjson failures "$3" --argjson errors "$4" --argjson skipped "$5" '
  { schema: "vuln-hunt/gradle-run@1", command: $cmd, exit_code: $rc, success: ($rc == 0),
    started_at: $started, finished_at: $finished, log: $log,
    junit: { suites: $suites, tests: $tests, failures: $failures, errors: $errors, skipped: $skipped,
             note: (if $suites == 0 then "no JUnit XML results were written during this run" else null end) } }' \
  > "$OUTDIR/$LABEL.json"
cat "$OUTDIR/$LABEL.json"
exit "$RC"
