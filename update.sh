#!/usr/bin/env bash
# update.sh — update managed enterprise skills from this checkout.
set -uo pipefail

ES_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/common.sh
. "$ES_REPO_ROOT/lib/common.sh"

es_usage() {
  cat <<'USAGE'
Usage: ./update.sh [options] <skill>... | --all
       ./update.sh --rollback <skill>...

Update skills previously installed by ./install.sh to the version in this checkout.
Only managed skills are touched. The current version is backed up before replacement.

Commands:
  <skill>...       Update one or more managed skills
  --all            Update every managed skill
  --rollback       Restore the most recent backup of the given skill(s)
  --status         Show managed skills, versions and state

Options:
  -n, --dry-run    Show what would happen without changing anything
  -f, --force      Approve discarding local modifications (backed up first); alias: --yes
  --require-tag    Fail unless HEAD is a release tag with no local changes
  -V, --version    Print the repository version
  -h, --help       Show this help

Exit codes: 0 ok, 1 failure, 2 usage, 3 validation, 4 needs approval, 5 rolled back
USAGE
}

es_parse_args "all rollback status" "$@"
es_check_env

case "$ACTION" in
  status) es_load_source_info 2>/dev/null; show_status; exit 0 ;;
  rollback)
    es_install_traps
    es_acquire_lock
    es_for_each rollback_skill "$NAMES"
    exit $? ;;
esac

es_load_source_info
if [ "$ALL" -eq 1 ]; then
  NAMES=""
  for n in $(manifest_names); do
    if [ -d "$ES_SOURCE_DIR/$n" ]; then
      NAMES="${NAMES:+$NAMES }$n"
    else
      warn "$n is managed but no longer exists in this release; leaving it as is (use ./uninstall.sh $n)"
    fi
  done
  if [ -z "$NAMES" ]; then info "no managed skills to update"; exit 0; fi
fi
es_install_traps
es_acquire_lock
es_for_each update_skill "$NAMES"
exit $?
