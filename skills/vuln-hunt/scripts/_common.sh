# shellcheck shell=bash
# Shared helpers for vuln-hunt scripts. Bash 3.2 compatible.

vh_die() { printf 'vuln-hunt: error: %s\n' "$*" >&2; exit 1; }
vh_warn() { printf 'vuln-hunt: warning: %s\n' "$*" >&2; }
vh_info() { printf 'vuln-hunt: %s\n' "$*" >&2; }

vh_require() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || vh_die "'$cmd' is required but not installed (see the vuln-hunt README section on prerequisites)"
  done
}

vh_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# Resolve and validate a Gradle project directory; prints absolute path.
vh_project_dir() {
  local dir=${1:-.}
  [ -d "$dir" ] || vh_die "project directory not found: $dir"
  dir=$(cd "$dir" && pwd -P)
  if [ ! -f "$dir/settings.gradle" ] && [ ! -f "$dir/settings.gradle.kts" ] &&
     [ ! -f "$dir/build.gradle" ] && [ ! -f "$dir/build.gradle.kts" ]; then
    vh_die "$dir does not look like a Gradle project (no settings.gradle[.kts] or build.gradle[.kts])"
  fi
  printf '%s\n' "$dir"
}

vh_require_wrapper() {
  [ -x "$1/gradlew" ] || vh_die "$1/gradlew not found or not executable; vuln-hunt only runs the project's Gradle wrapper"
}

# Print Gradle project paths (":" for root, ":a", ":a:b") from settings.gradle[.kts].
# Handles include 'a', ':b' / include("a", "b") / include(":a:b") on one line each.
vh_modules() {
  local dir=$1 settings=""
  [ -f "$dir/settings.gradle.kts" ] && settings="$dir/settings.gradle.kts"
  [ -f "$dir/settings.gradle" ] && settings="$dir/settings.gradle"
  printf ':\n'
  [ -n "$settings" ] || return 0
  sed -e 's://.*$::' "$settings" | grep -E '^[[:space:]]*include[[:space:](]' |
    grep -oE "[\"'][^\"']+[\"']" | tr -d "\"'" |
    while IFS= read -r m; do
      case "$m" in :*) printf '%s\n' "$m" ;; *) printf ':%s\n' "$m" ;; esac
    done | LC_ALL=C sort -u
}
