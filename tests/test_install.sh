# shellcheck shell=bash
# shellcheck disable=SC2154  # OUT, RC, REPO, SKILLS, ... are set by tests/lib/*.sh
# Installation tests. Each test_* function runs in its own sandbox.

test_list_shows_available_skills() {
  setup_sandbox
  run install --list
  assert_rc 0
  assert_contains "$OUT" "alpha"
  assert_contains "$OUT" "Fixture skill alpha"
  assert_contains "$OUT" "Fixture skill beta using a folded description."
  assert_contains "$OUT" "not-installed"
  assert_missing "$HOME/.claude"
}

test_install_single_skill() {
  setup_sandbox
  run install alpha
  assert_rc 0
  assert_file "$SKILLS/alpha/SKILL.md"
  assert_missing "$SKILLS/beta"
  assert_eq "$(mfield alpha 1)" "alpha"
  assert_eq "$(mfield alpha 2)" "1.0.0"
  assert_eq "$(mfield alpha 5)" "v1.0.0"
}

test_install_copies_supporting_files_and_exec_bit() {
  setup_sandbox
  run install alpha
  assert_rc 0
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
  assert_exec "$SKILLS/alpha/scripts/run.sh"
  assert_file "$SKILLS/alpha/references/a.md"
}

test_install_multiple_skills() {
  setup_sandbox
  run install alpha beta
  assert_rc 0
  assert_file "$SKILLS/alpha/SKILL.md"
  assert_file "$SKILLS/beta/SKILL.md"
  assert_eq "$(grep -vc '^#' "$MANIFEST")" "2"
}

test_install_all() {
  setup_sandbox
  run install --all
  assert_rc 0
  assert_dir "$SKILLS/alpha"
  assert_dir "$SKILLS/beta"
}

test_repeated_install_is_idempotent() {
  setup_sandbox
  run install --all
  assert_rc 0
  local m1 t1
  m1=$(cksum < "$MANIFEST"); t1=$(tree_sum "$SKILLS")
  run install --all
  assert_rc 0
  assert_contains "$OUT" "already installed and up to date"
  assert_eq "$(cksum < "$MANIFEST")" "$m1" "manifest changed"
  assert_eq "$(tree_sum "$SKILLS")" "$t1" "skills changed"
  assert_missing "$STATE/backups/alpha"
}

test_dry_run_changes_nothing() {
  setup_sandbox
  run install --dry-run --all
  assert_rc 0
  assert_contains "$OUT" "[dry-run] would install alpha"
  assert_missing "$HOME/.claude"
}

test_status_reports_versions_and_state() {
  setup_sandbox
  run install alpha
  run install --status
  assert_rc 0
  assert_contains "$OUT" "alpha"
  assert_contains "$OUT" "v1.0.0"
  assert_contains "$OUT" "up-to-date"
  echo "local edit" >> "$SKILLS/alpha/SKILL.md"
  run install --status
  assert_contains "$OUT" "modified"
}

test_existing_unmanaged_skill_is_protected() {
  setup_sandbox
  mkdir -p "$SKILLS/alpha"
  echo "my personal skill" > "$SKILLS/alpha/SKILL.md"
  run install alpha </dev/null
  assert_rc 4
  assert_contains "$OUT" "not managed"
  assert_eq "$(cat "$SKILLS/alpha/SKILL.md")" "my personal skill"
  assert_eq "$(mfield alpha 1)" ""
}

test_unmanaged_skill_replaced_only_with_force_and_backed_up() {
  setup_sandbox
  mkdir -p "$SKILLS/alpha"
  echo "my personal skill" > "$SKILLS/alpha/SKILL.md"
  run install --force alpha
  assert_rc 0
  assert_same_tree "$REPO/skills/alpha" "$SKILLS/alpha"
  local b
  b=$(ls "$STATE/backups/alpha")
  assert_eq "$(cat "$STATE/backups/alpha/$b/alpha/SKILL.md")" "my personal skill"
}

test_unmanaged_symlinked_skill_is_protected() {
  setup_sandbox
  mkdir -p "$SKILLS" "$SANDBOX/elsewhere"
  echo keep > "$SANDBOX/elsewhere/SKILL.md"
  ln -s "$SANDBOX/elsewhere" "$SKILLS/alpha"
  run install alpha </dev/null
  assert_rc 4
  assert_eq "$(cat "$SANDBOX/elsewhere/SKILL.md")" "keep"
  [ -L "$SKILLS/alpha" ]
}

test_managed_skill_with_new_release_requires_update() {
  setup_sandbox
  run install alpha
  echo "v2 content" >> "$REPO/skills/alpha/SKILL.md"
  release 1.1.0
  run install alpha
  assert_rc 4
  assert_contains "$OUT" "update.sh"
}

test_records_source_without_credentials() {
  setup_sandbox
  (cd "$REPO" && git remote add origin "https://user:s3cr3t@git.example.com/org/enterprise-skills.git")
  run install alpha
  assert_rc 0
  assert_eq "$(mfield alpha 4)" "https://git.example.com/org/enterprise-skills.git"
  assert_not_contains "$(cat "$MANIFEST")" "s3cr3t"
  assert_eq "$(mfield alpha 6)" "$(cd "$REPO" && git rev-parse HEAD)"
}

test_require_tag_rejects_untagged_checkout() {
  setup_sandbox
  echo "change" >> "$REPO/skills/beta/SKILL.md"
  (cd "$REPO" && _git commit -qam "untagged") >/dev/null
  run install --require-tag alpha
  assert_rc 3
  assert_missing "$SKILLS/alpha"
  run install alpha
  assert_rc 0
  assert_contains "$OUT" "not from a release tag"
}

test_require_tag_rejects_dirty_skills() {
  setup_sandbox
  echo "uncommitted" >> "$REPO/skills/alpha/SKILL.md"
  run install --require-tag alpha
  assert_rc 3
  run install alpha
  assert_rc 0
  case "$(mfield alpha 5)" in *+dirty) ;; *) _fail "expected +dirty ref" ;; esac
}

test_unrelated_claude_files_untouched() {
  setup_sandbox
  mkdir -p "$HOME/.claude/skills/personal" "$HOME/.claude/agents"
  echo '{"theme":"dark"}' > "$HOME/.claude/settings.json"
  echo "# my rules" > "$HOME/.claude/CLAUDE.md"
  echo "x" > "$HOME/.claude/agents/a.md"
  printf -- '---\nname: personal\ndescription: mine\n---\n' > "$HOME/.claude/skills/personal/SKILL.md"
  local before
  before=$(cd "$HOME/.claude" && cksum settings.json CLAUDE.md agents/a.md skills/personal/SKILL.md)
  run install --all;          assert_rc 0
  echo "new" >> "$REPO/skills/alpha/SKILL.md"; release 1.1.0
  run update --all;           assert_rc 0
  run uninstall --all;        assert_rc 0
  assert_eq "$(cd "$HOME/.claude" && cksum settings.json CLAUDE.md agents/a.md skills/personal/SKILL.md)" "$before"
}

test_concurrent_run_is_blocked_by_lock() {
  setup_sandbox
  mkdir -p "$STATE/.lock"
  sleep 30 & local pid=$!
  echo "$pid" > "$STATE/.lock/pid"
  run install alpha
  kill "$pid" 2>/dev/null || true
  assert_rc 1
  assert_contains "$OUT" "in progress"
}

test_stale_lock_is_recovered() {
  setup_sandbox
  mkdir -p "$STATE/.lock"
  echo "999999" > "$STATE/.lock/pid"
  run install alpha
  assert_rc 0
  assert_missing "$STATE/.lock"
}

test_refuses_root() {
  setup_sandbox
  [ "$(id -u)" -eq 0 ] || return 0   # only meaningful when tests run as root
  run install alpha
  assert_rc 2
}
