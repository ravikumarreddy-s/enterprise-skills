#!/usr/bin/env bash
# run-trivy.sh — run Trivy against a Gradle project and save the raw JSON report.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=_common.sh
. "$HERE/_common.sh"

usage() {
  cat <<'USAGE'
Usage: run-trivy.sh [--mode auto|lockfile|jar] [--output FILE] [project-dir]

Modes:
  lockfile  trivy fs on the project; requires gradle.lockfile files (Trivy reads Gradle
            dependencies from lockfiles, not from build.gradle).
  jar       trivy rootfs on built artifacts (build/libs/*.jar|*.war, including nested
            Spring Boot jars). Run ./gradlew assemble first. Covers runtime dependencies only.
  auto      lockfile if any gradle.lockfile exists, else jar if built artifacts exist,
            else fail with instructions (default).

Default output: <project>/.vuln-hunt/raw/trivy-<timestamp>.json
Trivy settings (DB mirror, cache dir, offline mode) can be passed with TRIVY_* environment
variables, e.g. TRIVY_DB_REPOSITORY, TRIVY_JAVA_DB_REPOSITORY, TRIVY_CACHE_DIR, TRIVY_SKIP_DB_UPDATE.
Prints the path of the report on success. Exit code is Trivy's exit code on failure.
USAGE
}

MODE=auto
OUT=""
PROJECT="."
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --mode) MODE=${2:-}; shift ;;
    --output) OUT=${2:-}; shift ;;
    -*) vh_die "unknown option $1" ;;
    *) PROJECT=$1 ;;
  esac
  shift
done
case "$MODE" in auto|lockfile|jar) ;; *) vh_die "invalid --mode '$MODE'" ;; esac

vh_require trivy
DIR=$(vh_project_dir "$PROJECT") || exit 1

has_lockfiles() {
  [ -n "$(find "$DIR" \( -name build -o -name .gradle -o -name .git \) -prune -o -type f -name gradle.lockfile -print | head -n 1)" ]
}
artifacts() {
  find "$DIR" \( -name .gradle -o -name .git -o -name node_modules \) -prune -o \
    -type f -path '*/build/libs/*' \( -name '*.jar' -o -name '*.war' \) ! -name '*-plain.jar' \
    ! -name '*-sources.jar' ! -name '*-javadoc.jar' -print
}

if [ "$MODE" = auto ]; then
  if has_lockfiles; then MODE=lockfile
  elif [ -n "$(artifacts | head -n 1)" ]; then MODE=jar
  else
    vh_die "nothing Trivy can scan in $DIR: no gradle.lockfile and no built jars under */build/libs.
  Option 1 (no file changes): ./gradlew assemble, then rerun with --mode jar.
  Option 2: enable Gradle dependency locking and write lockfiles (changes project files; ask the user first)."
  fi
fi

if [ -z "$OUT" ]; then
  mkdir -p "$DIR/.vuln-hunt/raw" || vh_die "cannot create $DIR/.vuln-hunt/raw"
  OUT="$DIR/.vuln-hunt/raw/trivy-$(date -u +%Y%m%dT%H%M%SZ).json"
fi

vh_info "$(trivy --version 2>/dev/null | head -n 1)"
vh_info "mode: $MODE"

rc=0
case "$MODE" in
  lockfile)
    has_lockfiles || vh_die "--mode lockfile: no gradle.lockfile found in $DIR"
    trivy fs --scanners vuln --format json --output "$OUT" \
      --skip-dirs "**/build" --skip-dirs "**/.gradle" --skip-dirs "**/node_modules" "$DIR" || rc=$?
    ;;
  jar)
    [ -n "$(artifacts | head -n 1)" ] || vh_die "--mode jar: no built artifacts under */build/libs; run ./gradlew assemble first"
    vh_info "artifacts:"; artifacts | sed 's/^/  /' >&2
    trivy rootfs --scanners vuln --format json --output "$OUT" \
      --skip-dirs "**/.gradle" --skip-dirs "**/node_modules" --skip-dirs "**/src" "$DIR" || rc=$?
    ;;
esac

if [ "$rc" -ne 0 ]; then
  vh_warn "trivy failed with exit code $rc; no results were produced. Do not report findings from this run."
  exit "$rc"
fi
[ -s "$OUT" ] || vh_die "trivy produced no output file"
printf '%s\n' "$OUT"
