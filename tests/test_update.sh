# shellcheck shell=bash
# shellcheck disable=SC2154  # OUT, RC, REPO, SKILLS, ... are set by tests/lib/*.sh
# Update, local-modification detection and rollback tests.

test_update_installs_new_release_and_backs_up() {
  setup_sandbox
  run install alpha; assert_rc 0
  echo "v1.1 line" >> "$REPO/skills/alpha/SKILL.md"
  release 1.1.0
  run update alpha
  assert_rc 0
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
  assert_eq "$(mfield alpha 2)" "1.1.0"
  assert_eq "$(mfield alpha 5)" "v1.1.0"
  local b
  b=$(ls "$STATE/backups/alpha")
  assert_not_contains "$(cat "$STATE/backups/alpha/$b/alpha/SKILL.md")" "v1.1 line"
}

test_update_up_to_date_is_noop() {
  setup_sandbox
  run install alpha
  run update alpha
  assert_rc 0
  assert_contains "$OUT" "up to date"
  assert_missing "$STATE/backups/alpha"
}

test_update_refuses_unmanaged_skill() {
  setup_sandbox
  mkdir -p "$SKILLS/alpha"; echo mine > "$SKILLS/alpha/SKILL.md"
  run update alpha
  assert_rc 4
  assert_eq "$(cat "$SKILLS/alpha/SKILL.md")" "mine"
}

test_update_refuses_locally_modified_skill() {
  setup_sandbox
  run install alpha
  echo "my local tweak" >> "$SKILLS/alpha/SKILL.md"
  echo "upstream" >> "$REPO/skills/alpha/SKILL.md"; release 1.1.0
  run update alpha </dev/null
  assert_rc 4
  assert_contains "$OUT" "local modifications"
  assert_contains "$(cat "$SKILLS/alpha/SKILL.md")" "my local tweak"
  assert_eq "$(mfield alpha 2)" "1.0.0"
}

test_update_force_overrides_and_preserves_modification_in_backup() {
  setup_sandbox
  run install alpha
  echo "my local tweak" >> "$SKILLS/alpha/SKILL.md"
  echo "upstream" >> "$REPO/skills/alpha/SKILL.md"; release 1.1.0
  run update --force alpha
  assert_rc 0
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
  local b
  b=$(ls "$STATE/backups/alpha")
  assert_contains "$(cat "$STATE/backups/alpha/$b/alpha/SKILL.md")" "my local tweak"
}

test_update_all_only_touches_managed() {
  setup_sandbox
  run install alpha
  mkdir -p "$SKILLS/beta"; echo mine > "$SKILLS/beta/SKILL.md"
  echo "upstream" >> "$REPO/skills/alpha/SKILL.md"
  echo "upstream" >> "$REPO/skills/beta/SKILL.md"
  release 1.1.0
  run update --all
  assert_rc 0
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
  assert_eq "$(cat "$SKILLS/beta/SKILL.md")" "mine"
}

test_update_reinstalls_missing_managed_skill() {
  setup_sandbox
  run install alpha
  rm -rf "$SKILLS/alpha"
  run update alpha
  assert_rc 0
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
}

test_update_dry_run_changes_nothing() {
  setup_sandbox
  run install alpha
  echo "upstream" >> "$REPO/skills/alpha/SKILL.md"; release 1.1.0
  local t
  t=$(tree_sum "$HOME/.claude")
  run update --dry-run --all
  assert_rc 0
  assert_contains "$OUT" "would update alpha"
  assert_eq "$(tree_sum "$HOME/.claude")" "$t"
}

_assert_failed_update_rolled_back() {  # fail-point
  setup_sandbox
  run install alpha
  local t m
  t=$(tree_sum "$SKILLS/alpha"); m=$(cksum < "$MANIFEST")
  echo "upstream" >> "$REPO/skills/alpha/SKILL.md"; release 1.1.0
  ES_TEST_FAIL_AT=$1 run update alpha
  assert_rc 5
  assert_contains "$OUT" "rolling back"
  assert_eq "$(tree_sum "$SKILLS/alpha")" "$t" "installed skill not restored"
  assert_eq "$(cksum < "$MANIFEST")" "$m" "manifest not restored"
  assert_eq "$(find "$SKILLS" -maxdepth 1 -name '.es-staging*' | wc -l | tr -d ' ')" "0" "staging left behind"
  assert_missing "$STATE/.lock"
}

test_failure_during_copy_rolls_back()     { _assert_failed_update_rolled_back copy; }
test_failure_during_swap_rolls_back()     { _assert_failed_update_rolled_back swap; }
test_failure_during_manifest_rolls_back() { _assert_failed_update_rolled_back manifest; }

test_failed_fresh_install_leaves_nothing() {
  setup_sandbox
  ES_TEST_FAIL_AT=manifest run install alpha
  assert_rc 5
  assert_missing "$SKILLS/alpha"
  assert_eq "$(mfield alpha 1)" ""
}

test_failed_install_over_personal_skill_restores_it() {
  setup_sandbox
  mkdir -p "$SKILLS/alpha"; echo mine > "$SKILLS/alpha/SKILL.md"
  ES_TEST_FAIL_AT=manifest run install --force alpha
  assert_rc 5
  assert_eq "$(cat "$SKILLS/alpha/SKILL.md")" "mine"
  assert_eq "$(mfield alpha 1)" ""
}

test_rollback_command_restores_previous_version() {
  setup_sandbox
  run install alpha
  local v1
  v1=$(tree_sum "$SKILLS/alpha")
  echo "upstream" >> "$REPO/skills/alpha/SKILL.md"; release 1.1.0
  run update alpha; assert_rc 0
  run update --rollback alpha
  assert_rc 0
  assert_eq "$(tree_sum "$SKILLS/alpha")" "$v1"
  assert_eq "$(mfield alpha 2)" "1.0.0"
  run install --status
  assert_contains "$OUT" "update-available"
  # Rolling back again returns to 1.1.0 (the rollback itself was backed up).
  run update --rollback alpha
  assert_rc 0
  assert_eq "$(mfield alpha 2)" "1.1.0"
}

test_rollback_without_backup_fails() {
  setup_sandbox
  run install alpha
  run update --rollback alpha
  assert_rc 1
  assert_contains "$OUT" "no backup"
}

test_backups_are_pruned() {
  setup_sandbox
  run install alpha
  local i
  for i in 1 2 3 4 5 6 7; do
    echo "change $i" >> "$REPO/skills/alpha/SKILL.md"; release "1.$i.0"
    run update alpha; assert_rc 0
  done
  assert_eq "$(ls "$STATE/backups/alpha" | wc -l | tr -d ' ')" "5"
}
