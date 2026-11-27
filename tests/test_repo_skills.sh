# shellcheck shell=bash
# shellcheck disable=SC2154  # OUT, RC, REPO, SKILLS, ... are set by tests/lib/*.sh
# Validates every skill shipped in this repository (structure + SKILL.md frontmatter).

test_repository_skills_are_valid() {
  local name rc=0
  (
    # shellcheck disable=SC2034  # read by lib/common.sh
    ES_REPO_ROOT="$ROOT_DIR"
    # shellcheck source=../lib/common.sh
    . "$ROOT_DIR/lib/common.sh"
    for name in $(available_skills); do
      validate_source_skill "$name" || exit 1
      echo "valid: $name"
    done
  ) || rc=1
  return "$rc"
}

test_skill_md_is_concise() {
  local f lines
  for f in "$ROOT_DIR"/skills/*/SKILL.md; do
    lines=$(wc -l < "$f" | tr -d ' ')
    [ "$lines" -le 500 ] || _fail "$f has $lines lines (max 500); move detail into references/"
  done
}

test_skill_markdown_links_resolve() {
  local broken
  broken=$(find "$ROOT_DIR/skills" -name '*.md' | while IFS= read -r f; do
    dir=$(dirname "$f")
    grep -oE '\]\([^)#]+\)' "$f" | sed -E 's/^\]\(//; s/\)$//' | grep -vE '^(https?:|mailto:)' |
      while IFS= read -r link; do
        [ -e "$dir/$link" ] || echo "${f#"$ROOT_DIR"/}: $link"
      done
  done)
  [ -z "$broken" ] || _fail "broken links:"$'\n'"$broken"
}
