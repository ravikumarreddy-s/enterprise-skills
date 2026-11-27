#!/usr/bin/env bash
# dependency-insight.sh — run Gradle dependencyInsight for one artifact across modules.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=_common.sh
. "$HERE/_common.sh"

usage() {
  cat <<'USAGE'
Usage: dependency-insight.sh [--configuration NAME] [--module :path]... [--project DIR] GROUP:ARTIFACT

Runs ./gradlew <module>:dependencyInsight --dependency GROUP:ARTIFACT --configuration NAME
for each module (default: all modules from settings.gradle[.kts], plus root) and saves the
output to <project>/.vuln-hunt/insight/<artifact>/<module>.txt.
Default configuration: runtimeClasspath. Prints a TSV summary: module, exit code, result, file.
A non-zero exit for a module usually means it lacks the configuration (e.g. a BOM/platform module).
USAGE
}

CONF=runtimeClasspath
MODULES=""
PROJECT="."
DEP=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --configuration) CONF=${2:-}; shift ;;
    --module) MODULES="$MODULES ${2:-}"; shift ;;
    --project) PROJECT=${2:-}; shift ;;
    -*) vh_die "unknown option $1" ;;
    *) DEP=$1 ;;
  esac
  shift
done
[ -n "$DEP" ] || { usage >&2; exit 2; }
printf '%s' "$DEP" | grep -Eq '^[A-Za-z0-9_.-]+(:[A-Za-z0-9_.-]+)?$' || vh_die "invalid dependency '$DEP' (expected group:artifact)"
printf '%s' "$CONF" | grep -Eq '^[A-Za-z0-9_]+$' || vh_die "invalid configuration '$CONF'"

DIR=$(vh_project_dir "$PROJECT") || exit 1
vh_require_wrapper "$DIR"
[ -n "$MODULES" ] || MODULES=$(vh_modules "$DIR" | tr '\n' ' ')

OUTDIR="$DIR/.vuln-hunt/insight/$(printf '%s' "$DEP" | tr ':' '_')"
mkdir -p "$OUTDIR" || vh_die "cannot create $OUTDIR"

printf 'module\texit_code\tresult\tfile\n'
for m in $MODULES; do
  printf '%s' "$m" | grep -Eq '^:([A-Za-z0-9_.-]+(:[A-Za-z0-9_.-]+)*)?$' || { vh_warn "skipping invalid module path '$m'"; continue; }
  if [ "$m" = ":" ]; then task=":dependencyInsight"; fname="root"; else task="$m:dependencyInsight"; fname=$(printf '%s' "${m#:}" | tr ':' '_'); fi
  out="$OUTDIR/$fname.txt"
  (cd "$DIR" && ./gradlew --console=plain -q "$task" --dependency "$DEP" --configuration "$CONF") > "$out" 2>&1
  rc=$?
  if [ "$rc" -ne 0 ]; then result="gradle-failed"
  elif grep -q "No dependencies matching" "$out"; then result="not-present"
  else result="present"; fi
  printf '%s\t%s\t%s\t%s\n' "$m" "$rc" "$result" "$out"
done
