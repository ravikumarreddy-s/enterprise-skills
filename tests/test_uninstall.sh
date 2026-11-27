# shellcheck shell=bash
# shellcheck disable=SC2154  # OUT, RC, REPO, SKILLS, ... are set by tests/lib/*.sh
# Uninstall tests.

test_uninstall_removes_only_target_skill() {
  setup_sandbox
  run install alpha beta
  mkdir -p "$SKILLS/personal"; echo mine > "$SKILLS/personal/SKILL.md"
  run uninstall alpha
  assert_rc 0
  assert_missing "$SKILLS/alpha"
  assert_dir "$SKILLS/beta"
  assert_eq "$(cat "$SKILLS/personal/SKILL.md")" "mine"
  assert_eq "$(mfield alpha 1)" ""
  assert_eq "$(mfield beta 1)" "beta"
}

test_uninstall_refuses_unmanaged_skill() {
  setup_sandbox
  mkdir -p "$SKILLS/alpha"; echo mine > "$SKILLS/alpha/SKILL.md"
  run uninstall alpha
  assert_rc 4
  assert_eq "$(cat "$SKILLS/alpha/SKILL.md")" "mine"
}

test_uninstall_all_keeps_personal_skills() {
  setup_sandbox
  run install --all
  mkdir -p "$SKILLS/personal"; echo mine > "$SKILLS/personal/SKILL.md"
  run uninstall --all
  assert_rc 0
  assert_missing "$SKILLS/alpha"
  assert_missing "$SKILLS/beta"
  assert_eq "$(cat "$SKILLS/personal/SKILL.md")" "mine"
}

test_uninstall_modified_requires_force() {
  setup_sandbox
  run install alpha
  echo tweak >> "$SKILLS/alpha/SKILL.md"
  run uninstall alpha </dev/null
  assert_rc 4
  assert_dir "$SKILLS/alpha"
  run uninstall --force alpha
  assert_rc 0
  assert_missing "$SKILLS/alpha"
}

test_uninstall_can_be_rolled_back() {
  setup_sandbox
  run install alpha
  run uninstall alpha
  run update --rollback alpha
  assert_rc 0
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
  assert_eq "$(mfield alpha 1)" "alpha"
}

test_uninstall_dry_run_changes_nothing() {
  setup_sandbox
  run install alpha
  local t
  t=$(tree_sum "$HOME/.claude")
  run uninstall --dry-run alpha
  assert_rc 0
  assert_eq "$(tree_sum "$HOME/.claude")" "$t"
}

test_uninstall_failure_rolls_back() {
  setup_sandbox
  run install alpha
  ES_TEST_FAIL_AT=manifest run uninstall alpha
  assert_rc 5
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
  assert_eq "$(mfield alpha 1)" "alpha"
}

test_uninstall_not_installed() {
  setup_sandbox
  run uninstall alpha
  assert_rc 4
  assert_contains "$OUT" "not installed"
}
