# shellcheck shell=bash
# shellcheck disable=SC2154  # OUT, RC, REPO, SKILLS, ... are set by tests/lib/*.sh
# Input validation and path-safety tests.

test_invalid_names_are_rejected() {
  setup_sandbox
  local n long
  long=$(printf '%070d' 0 | tr 0 x)
  for n in "../etc" "a/b" "/etc/passwd" "UPPER" "has space" "-dash-first" ".hidden" "a..b/../c" "$long"; do
    run install -- "$n"
    if [ "$RC" -ne 3 ] && [ "$RC" -ne 2 ]; then _fail "name '$n' not rejected (rc=$RC)"; fi
  done
  run install ""
  [ "$RC" -eq 3 ] || _fail "empty name not rejected (rc=$RC)"
  assert_missing "$SKILLS"
}

test_path_traversal_does_not_escape() {
  setup_sandbox
  mkdir -p "$SANDBOX/outside"
  run install "../../outside"
  assert_rc 3
  run uninstall "../repo"
  assert_rc 3
  run update "../../home"
  assert_rc 3
  assert_dir "$REPO/skills/alpha"
}

test_unknown_skill_is_rejected() {
  setup_sandbox
  run install does-not-exist
  assert_rc 3
  assert_contains "$OUT" "unknown skill"
}

test_valid_names_still_installed_when_one_unknown() {
  setup_sandbox
  run install alpha does-not-exist
  assert_rc 3
  assert_dir "$SKILLS/alpha"
}

test_missing_skill_md_is_rejected() {
  setup_sandbox
  add_invalid_fixture no-skillmd
  run install no-skillmd
  assert_rc 3
  assert_contains "$OUT" "SKILL.md is missing"
  assert_missing "$SKILLS/no-skillmd"
}

test_missing_frontmatter_is_rejected() {
  setup_sandbox
  add_invalid_fixture bad-frontmatter
  run install bad-frontmatter
  assert_rc 3
  assert_contains "$OUT" "frontmatter"
}

test_frontmatter_name_mismatch_is_rejected() {
  setup_sandbox
  add_invalid_fixture name-mismatch
  run install name-mismatch
  assert_rc 3
  assert_contains "$OUT" "must equal the directory name"
}

test_symlink_inside_skill_is_rejected() {
  setup_sandbox
  ln -s /etc/hosts "$REPO/skills/alpha/references/hosts"
  run install alpha
  assert_rc 3
  assert_contains "$OUT" "symlinks"
  assert_missing "$SKILLS/alpha"
}

test_symlinked_skill_dir_is_rejected() {
  setup_sandbox
  mkdir -p "$SANDBOX/evil"
  printf -- '---\nname: evil\ndescription: x\n---\n' > "$SANDBOX/evil/SKILL.md"
  ln -s "$SANDBOX/evil" "$REPO/skills/evil"
  run install evil
  assert_rc 3
  assert_missing "$SKILLS/evil"
}

test_all_continues_past_invalid_skill() {
  setup_sandbox
  add_invalid_fixture no-skillmd
  run install --all
  assert_rc 3
  assert_dir "$SKILLS/alpha"
  assert_dir "$SKILLS/beta"
  assert_missing "$SKILLS/no-skillmd"
}

test_usage_errors() {
  setup_sandbox
  run install;                  assert_rc 2
  run install --bogus;          assert_rc 2
  run install --all alpha;      assert_rc 2
  run install --list alpha;     assert_rc 2
  run uninstall --list;         assert_rc 2
  run update --rollback;        assert_rc 2
  run install --help;           assert_rc 0
  assert_contains "$OUT" "Usage:"
  run install --version;        assert_rc 0
  assert_eq "$OUT" "1.0.0"
}

test_relative_skills_dir_is_rejected() {
  setup_sandbox
  CLAUDE_SKILLS_DIR="relative/path" run install alpha
  assert_rc 2
}
