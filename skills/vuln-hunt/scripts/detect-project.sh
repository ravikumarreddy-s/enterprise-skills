#!/usr/bin/env bash
# detect-project.sh — discover Gradle / Java / Spring Boot facts from build files.
# Static analysis only: prints evidence with file and line so every value is traceable.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=_common.sh
. "$HERE/_common.sh"

usage() {
  cat <<'USAGE'
Usage: detect-project.sh [project-dir]

Prints JSON describing the Gradle project: wrapper version, DSL, modules, version
catalogs, lockfiles, and evidence for Java and Spring Boot versions (file:line:text).
Confirm runtime versions with `./gradlew --version` — this script does not run Gradle.
USAGE
}
case "${1:-}" in -h|--help) usage; exit 0 ;; esac
vh_require jq
DIR=$(vh_project_dir "${1:-.}") || exit 1
cd "$DIR" || exit 1

# Collect build files (excluding build output and caches).
BUILD_FILES=$(find . \( -name build -o -name .gradle -o -name .git -o -name node_modules -o -name .vuln-hunt \) -prune -o \
  -type f \( -name '*.gradle' -o -name '*.gradle.kts' -o -name '*.versions.toml' -o -name 'gradle.properties' \) -print |
  sed 's#^\./##' | LC_ALL=C sort)

# evidence <kind> <extended-regex>  -> TSV: kind \t file \t line \t text
evidence() {
  local kind=$1 re=$2 f
  for f in $BUILD_FILES; do
    grep -nE "$re" "$f" 2>/dev/null | while IFS= read -r hit; do
      printf '%s\t%s\t%s\t%s\n' "$kind" "$f" "${hit%%:*}" "$(printf '%s' "${hit#*:}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | tr -d '\t')"
    done
  done
}

EVIDENCE=$( {
  evidence spring_boot "org\.springframework\.boot['\"]?\)?[[:space:]]+version|springBootVersion|spring[-_.]?[Bb]oot[[:space:]]*=|spring-boot-dependencies|spring\.boot|springBoot"
  evidence spring_dependency_management "io\.spring\.dependency-management|dependencyManagement[[:space:]]*\{|platform\(.*spring-boot-dependencies"
  evidence java "languageVersion|JavaLanguageVersion|jvmToolchain|sourceCompatibility|targetCompatibility|JavaVersion\.VERSION_|options\.release|javaVersion"
  evidence kotlin "org\.jetbrains\.kotlin|kotlin\(\"jvm\"\)|kotlin[[:space:]]*="
  evidence dependency_locking "dependencyLocking|lockAllConfigurations"
  evidence resolution_strategy "resolutionStrategy|eachDependency|force[[:space:]]*\(?['\"]"
  evidence constraints "constraints[[:space:]]*\{"
} )

WRAPPER_PROPS="gradle/wrapper/gradle-wrapper.properties"
GRADLE_VERSION=""
if [ -f "$WRAPPER_PROPS" ]; then
  GRADLE_VERSION=$(grep -E '^distributionUrl' "$WRAPPER_PROPS" | sed -E 's#.*gradle-([0-9][^-]*)-(bin|all)\.zip.*#\1#' | head -n 1)
fi

DSL=none
groovy=$(printf '%s\n' "$BUILD_FILES" | grep -cE '\.gradle$' || true)
kotlin=$(printf '%s\n' "$BUILD_FILES" | grep -cE '\.gradle\.kts$' || true)
if [ "$groovy" -gt 0 ] && [ "$kotlin" -gt 0 ]; then DSL=mixed
elif [ "$kotlin" -gt 0 ]; then DSL=kotlin
elif [ "$groovy" -gt 0 ]; then DSL=groovy; fi

SETTINGS=""
[ -f settings.gradle ] && SETTINGS=settings.gradle
[ -f settings.gradle.kts ] && SETTINGS=settings.gradle.kts

LOCKFILES=$(find . \( -name build -o -name .gradle -o -name .git \) -prune -o -type f -name 'gradle.lockfile' -print | sed 's#^\./##' | LC_ALL=C sort)
CATALOGS=$(printf '%s\n' "$BUILD_FILES" | grep -E '\.versions\.toml$' || true)

jq -n \
  --arg root "$DIR" \
  --arg generated_at "$(vh_now)" \
  --arg gradle_version "$GRADLE_VERSION" \
  --arg dsl "$DSL" \
  --arg settings "$SETTINGS" \
  --argjson wrapper "$([ -x gradlew ] && echo true || echo false)" \
  --arg modules "$(vh_modules "$DIR")" \
  --arg catalogs "$CATALOGS" \
  --arg lockfiles "$LOCKFILES" \
  --arg build_files "$BUILD_FILES" \
  --arg evidence "$EVIDENCE" '
  def lines: split("\n") | map(select(length > 0));
  {
    schema: "vuln-hunt/project@1",
    root: $root,
    generated_at: $generated_at,
    gradle: {
      wrapper_present: $wrapper,
      wrapper_version: (if $gradle_version == "" then null else $gradle_version end),
      dsl: $dsl,
      settings_file: (if $settings == "" then null else $settings end)
    },
    modules: ($modules | lines),
    version_catalogs: ($catalogs | lines),
    lockfiles: ($lockfiles | lines),
    build_files: ($build_files | lines),
    evidence: (
      $evidence | lines | map(split("\t") | {kind: .[0], file: .[1], line: (.[2] | tonumber), text: .[3]})
      | group_by(.kind) | map({key: .[0].kind, value: map(del(.kind))}) | from_entries
    ),
    notes: [
      "Values are evidence from build files, not resolved versions. Confirm with ./gradlew --version and dependencyInsight.",
      "Multi-line include(...) statements in settings files are not parsed; verify the module list with ./gradlew projects."
    ]
  }'
