#!/usr/bin/env bash
# compare-findings.sh — compare normalized findings before and after remediation.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=_common.sh
. "$HERE/_common.sh"

usage() {
  cat <<'USAGE'
Usage: compare-findings.sh [--format json|md] [--allow-mixed-sources] BEFORE.json AFTER.json

Both inputs must be normalize-findings.sh output. A finding is identified by
(vulnerability id, package); the installed version is expected to change.
  fixed      in BEFORE, not in AFTER
  remaining  in both (shows before/after versions)
  new        only in AFTER (e.g. introduced by an upgrade)
Comparing reports from different tools is refused unless --allow-mixed-sources is given,
because tool coverage differs and the diff would be misleading.
USAGE
}

FORMAT=json
MIXED=0
FILES=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --format) FORMAT=${2:-}; shift ;;
    --allow-mixed-sources) MIXED=1 ;;
    -*) vh_die "unknown option $1" ;;
    *) FILES="$FILES $1" ;;
  esac
  shift
done
vh_require jq
# shellcheck disable=SC2086
set -- $FILES
[ $# -eq 2 ] || { usage >&2; exit 2; }
BEFORE=$1; AFTER=$2
for f in "$BEFORE" "$AFTER"; do
  [ -f "$f" ] || vh_die "not found: $f"
  [ "$(jq -r '.schema // empty' "$f" 2>/dev/null)" = "vuln-hunt/findings@1" ] ||
    vh_die "$f is not a vuln-hunt findings file (run normalize-findings.sh first)"
done
TB=$(jq -r .source.tool "$BEFORE"); TA=$(jq -r .source.tool "$AFTER")
if [ "$TB" != "$TA" ] && [ "$MIXED" -eq 0 ]; then
  vh_die "before ($TB) and after ($TA) come from different tools; rescan with the same tool or pass --allow-mixed-sources"
fi

RESULT=$(jq -n --slurpfile b "$BEFORE" --slurpfile a "$AFTER" --arg bf "$BEFORE" --arg af "$AFTER" '
  def key: "\(.id)|\(.package)";
  def idx: reduce .[] as $f ({}; .[$f | key] += [$f]);
  def sevcount: reduce .[] as $x ({CRITICAL:0,HIGH:0,MEDIUM:0,LOW:0,UNKNOWN:0}; .[$x.severity] += 1);
  ($b[0].findings) as $B | ($a[0].findings) as $A
  | ($B | idx) as $bi | ($A | idx) as $ai
  | {
      schema: "vuln-hunt/comparison@1",
      before: { file: $bf, source: $b[0].source },
      after:  { file: $af, source: $a[0].source },
      fixed:     [ $bi | to_entries[] | select($ai[.key] == null) | .value[0]
                   | {id, package, severity, before_version: .installed_version} ],
      remaining: [ $bi | to_entries[] | select($ai[.key] != null) | .key as $k | .value[0]
                   | {id, package, severity, before_version: .installed_version,
                      after_version: ($ai[$k][0].installed_version), fixed_versions: ($ai[$k][0].fixed_versions)} ],
      new:       [ $ai | to_entries[] | select($bi[.key] == null) | .value[0]
                   | {id, package, severity, after_version: .installed_version, fixed_versions} ]
    }
  | .summary = {
      before_total: ($B | map(key) | unique | length),
      after_total:  ($A | map(key) | unique | length),
      fixed: (.fixed | length), remaining: (.remaining | length), new: (.new | length),
      before_by_severity: ($B | unique_by(key) | sevcount),
      after_by_severity:  ($A | unique_by(key) | sevcount)
    }') || vh_die "comparison failed"

if [ "$FORMAT" = md ]; then
  printf '%s' "$RESULT" | jq -r '
    def row: "| \(.id) | `\(.package)` | \(.severity) | \(.before_version // "-") | \(.after_version // "-") |";
    "| Metric | Count |", "|---|---|",
    "| Findings before | \(.summary.before_total) |", "| Findings after | \(.summary.after_total) |",
    "| Fixed | \(.summary.fixed) |", "| Remaining | \(.summary.remaining) |", "| New | \(.summary.new) |",
    "",
    "| Severity | Before | After |", "|---|---|---|",
    (["CRITICAL","HIGH","MEDIUM","LOW","UNKNOWN"][] as $s
       | "| \($s) | \(.summary.before_by_severity[$s]) | \(.summary.after_by_severity[$s]) |"),
    (if (.fixed|length) > 0 then "", "### Fixed", "", "| ID | Package | Severity | Before | After |", "|---|---|---|---|---|", (.fixed[] | row) else empty end),
    (if (.remaining|length) > 0 then "", "### Remaining", "", "| ID | Package | Severity | Before | After |", "|---|---|---|---|---|", (.remaining[] | row) else empty end),
    (if (.new|length) > 0 then "", "### New", "", "| ID | Package | Severity | Before | After |", "|---|---|---|---|---|", (.new[] | row) else empty end)'
else
  printf '%s\n' "$RESULT"
fi
