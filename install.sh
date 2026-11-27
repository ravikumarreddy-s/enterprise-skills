#!/usr/bin/env bash
# install.sh — install enterprise Claude Code skills into ~/.claude/skills.
set -uo pipefail

ES_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/common.sh
. "$ES_REPO_ROOT/lib/common.sh"

es_usage() {
  cat <<'USAGE'
Usage: ./install.sh [options] <skill>... | --all | --list | --status

Install enterprise skills from this checkout into ~/.claude/skills.

Commands:
  <skill>...       Install one or more skills
  --all            Install every available skill
  --list           List available skills and their install state
  --status         Show managed skills, versions and state

Options:
  -n, --dry-run    Show what would happen without changing anything
  -f, --force      Approve replacing an existing personal (unmanaged) skill
                   (it is always backed up first); alias: --yes
  --require-tag    Fail unless HEAD is a release tag with no local changes
  -V, --version    Print the repository version
  -h, --help       Show this help

Environment:
  CLAUDE_SKILLS_DIR             Target directory (default: ~/.claude/skills)
  ENTERPRISE_SKILLS_STATE_DIR   Manifest/backup directory (default: ~/.claude/enterprise-skills)

Exit codes: 0 ok, 1 failure, 2 usage, 3 validation, 4 needs approval, 5 rolled back
USAGE
}

es_parse_args "list status all" "$@"
es_check_env

case "$ACTION" in
  list)   es_load_source_info 2>/dev/null; list_skills; exit 0 ;;
  status) es_load_source_info 2>/dev/null; show_status; exit 0 ;;
esac

es_load_source_info
if [ "$ALL" -eq 1 ]; then
  NAMES=$(available_skills | tr '\n' ' ')
  [ -n "$NAMES" ] || die "$ES_ERR" "no skills found in $ES_SOURCE_DIR"
fi
es_install_traps
es_acquire_lock
es_for_each install_skill "$NAMES"
exit $?
