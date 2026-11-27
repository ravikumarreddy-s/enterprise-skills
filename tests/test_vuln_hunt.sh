# shellcheck shell=bash
# shellcheck disable=SC2154  # OUT, RC, REPO, SKILLS, ... are set by tests/lib/*.sh
# Tests for the vuln-hunt skill's helper scripts (static fixtures, no network, no Gradle run).

VH="$ROOT_DIR/skills/vuln-hunt/scripts"
VHF="$FIXTURES/vuln-hunt"

_need_jq() { command -v jq >/dev/null 2>&1 || { echo "jq not installed"; exit 77; }; }

test_normalize_trivy() {
  _need_jq; setup_sandbox
  run "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/trivy-before.json"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -r .source.tool)" "trivy"
  assert_eq "$(printf '%s' "$OUT" | jq -c .summary.by_severity)" '{"CRITICAL":0,"HIGH":2,"MEDIUM":1,"LOW":0,"UNKNOWN":0}'
  assert_eq "$(printf '%s' "$OUT" | jq -c '.findings[] | select(.id=="CVE-2024-38816") | .fixed_versions')" '["5.3.40","6.0.24","6.1.13"]'
  assert_eq "$(printf '%s' "$OUT" | jq -r '.findings[] | select(.id=="CVE-2022-1471") | .cvss')" "9.8"
}

test_normalize_mend_formats() {
  _need_jq; setup_sandbox
  run "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/mend-api.json"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -r '.findings[0].package + "@" + .findings[0].installed_version')" "org.apache.logging.log4j:log4j-core@2.14.1"
  assert_eq "$(printf '%s' "$OUT" | jq -c '.findings[0].fixed_versions')" '["2.15.0"]'
  run "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/mend-agent.json"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -r '.summary.total')" "1"
  assert_eq "$(printf '%s' "$OUT" | jq -c '.findings[0].fixed_versions')" '["2.13.4.2"]'
}

test_normalize_nexusiq_formats() {
  _need_jq; setup_sandbox
  run "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/nexusiq-raw.json"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -r '[.findings[].package] | join(",")')" "org.apache.commons:commons-text,com.google.guava:guava"
  assert_eq "$(printf '%s' "$OUT" | jq -c '.findings[0].fixed_versions')" '[]'
  run "$BASH" "$VH/normalize-findings.sh" --format nexusiq "$VHF/reports/nexusiq-policy.json"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -r '.findings | length')" "1"
  assert_eq "$(printf '%s' "$OUT" | jq -r '.findings[0].id')" "CVE-2022-1471"
}

test_normalize_rejects_unknown_format() {
  _need_jq; setup_sandbox
  run "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/unknown.json"
  assert_rc 3
  echo "not json" > "$SANDBOX/bad.json"
  run "$BASH" "$VH/normalize-findings.sh" "$SANDBOX/bad.json"
  assert_rc 1
}

test_compare_findings() {
  _need_jq; setup_sandbox
  "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/trivy-before.json" > "$SANDBOX/b.json"
  "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/trivy-after.json" > "$SANDBOX/a.json"
  run "$BASH" "$VH/compare-findings.sh" "$SANDBOX/b.json" "$SANDBOX/a.json"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -c '[.summary.fixed, .summary.remaining, .summary.new]')" "[2,1,1]"
  run "$BASH" "$VH/compare-findings.sh" --format md "$SANDBOX/b.json" "$SANDBOX/a.json"
  assert_rc 0
  assert_contains "$OUT" "| Fixed | 2 |"
}

test_compare_refuses_mixed_tools() {
  _need_jq; setup_sandbox
  "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/trivy-before.json" > "$SANDBOX/b.json"
  "$BASH" "$VH/normalize-findings.sh" "$VHF/reports/mend-api.json" > "$SANDBOX/m.json"
  run "$BASH" "$VH/compare-findings.sh" "$SANDBOX/b.json" "$SANDBOX/m.json"
  assert_rc 1
  run "$BASH" "$VH/compare-findings.sh" --allow-mixed-sources "$SANDBOX/b.json" "$SANDBOX/m.json"
  assert_rc 0
  run "$BASH" "$VH/compare-findings.sh" "$SANDBOX/b.json" "$VHF/reports/trivy-before.json"
  assert_rc 1
}

test_detect_groovy_project() {
  _need_jq; setup_sandbox
  run "$BASH" "$VH/detect-project.sh" "$VHF/projects/groovy-single"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -r .gradle.dsl)" "groovy"
  assert_eq "$(printf '%s' "$OUT" | jq -r .gradle.wrapper_version)" "8.7"
  assert_contains "$(printf '%s' "$OUT" | jq -r '.evidence.spring_boot[].text')" "3.2.4"
  assert_contains "$(printf '%s' "$OUT" | jq -r '.evidence.java[].text')" "JavaLanguageVersion.of(17)"
}

test_detect_kotlin_multimodule_with_catalog() {
  _need_jq; setup_sandbox
  run "$BASH" "$VH/detect-project.sh" "$VHF/projects/kotlin-multi"
  assert_rc 0
  assert_eq "$(printf '%s' "$OUT" | jq -r .gradle.dsl)" "kotlin"
  assert_eq "$(printf '%s' "$OUT" | jq -c .modules)" '[":",":app",":libs:core"]'
  assert_eq "$(printf '%s' "$OUT" | jq -c .version_catalogs)" '["gradle/libs.versions.toml"]'
  assert_contains "$(printf '%s' "$OUT" | jq -r '.evidence.spring_boot[].text')" 'springBoot = "3.3.1"'
  assert_contains "$(printf '%s' "$OUT" | jq -r '.evidence.java[].text')" "jvmToolchain(21)"
}

test_detect_rejects_non_gradle_dir() {
  _need_jq; setup_sandbox
  run "$BASH" "$VH/detect-project.sh" "$SANDBOX"
  assert_rc 1
}

test_scripts_have_help() {
  setup_sandbox
  local s
  for s in detect-project run-trivy normalize-findings compare-findings dependency-insight run-gradle-check; do
    run "$BASH" "$VH/$s.sh" --help
    assert_rc 0
    assert_contains "$OUT" "Usage:"
  done
}

test_dependency_insight_requires_wrapper() {
  setup_sandbox
  run "$BASH" "$VH/dependency-insight.sh" --project "$VHF/projects/groovy-single" org.yaml:snakeyaml
  assert_rc 1
  assert_contains "$OUT" "gradlew"
  run "$BASH" "$VH/dependency-insight.sh" --project "$VHF/projects/groovy-single" 'bad;rm -rf'
  assert_rc 1
}
