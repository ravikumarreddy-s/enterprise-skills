#!/usr/bin/env bash
# uninstall.sh — remove managed enterprise skills. Personal skills are never removed.
set -uo pipefail

ES_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/common.sh
. "$ES_REPO_ROOT/lib/common.sh"

es_usage() {
  cat <<'USAGE'
Usage: ./uninstall.sh [options] <skill>... | --all

Remove skills installed by ./install.sh. A backup is kept and can be restored
with ./update.sh --rollback <skill>. Unmanaged (personal) skills are never removed.

Commands:
  <skill>...       Uninstall one or more managed skills
  --all            Uninstall every managed skill

Options:
  -n, --dry-run    Show what would happen without changing anything
  -f, --force      Approve removing a locally modified managed skill; alias: --yes
  -V, --version    Print the repository version
  -h, --help       Show this help

Exit codes: 0 ok, 1 failure, 2 usage, 3 validation, 4 needs approval, 5 rolled back
USAGE
}

es_parse_args "all" "$@"
es_check_env

if [ "$ALL" -eq 1 ]; then
  NAMES=$(manifest_names | tr '\n' ' ')
  if [ -z "$NAMES" ]; then info "no managed skills installed"; exit 0; fi
fi
es_install_traps
es_acquire_lock
es_for_each uninstall_skill "$NAMES"
exit $?
