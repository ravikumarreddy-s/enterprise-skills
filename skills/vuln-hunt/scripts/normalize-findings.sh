#!/usr/bin/env bash
# normalize-findings.sh — convert Trivy / Mend / Nexus IQ JSON into the vuln-hunt findings schema.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=_common.sh
. "$HERE/_common.sh"

usage() {
  cat <<'USAGE'
Usage: normalize-findings.sh [--format auto|trivy|mend|nexusiq] INPUT.json > findings.json

Supported inputs:
  trivy    trivy fs/rootfs --format json
  mend     Mend project vulnerability report JSON (top-level "vulnerabilities" with "library"),
           or Unified Agent scan report JSON (top-level "libraries" with "vulnerabilities")
  nexusiq  Nexus IQ report API "raw" JSON (components[].securityData.securityIssues)
           or "policy" JSON (components[].violations with CVE references in conditions)

Unrecognized structures are rejected (exit 3) rather than guessed.
See references/findings-schema.md for the output format.
USAGE
}

FORMAT=auto
INPUT=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --format) FORMAT=${2:-}; shift ;;
    -*) vh_die "unknown option $1" ;;
    *) INPUT=$1 ;;
  esac
  shift
done
vh_require jq
[ -n "$INPUT" ] || { usage >&2; exit 2; }
[ -f "$INPUT" ] || vh_die "input not found: $INPUT"
jq -e . "$INPUT" >/dev/null 2>&1 || vh_die "$INPUT is not valid JSON"

if [ "$FORMAT" = auto ]; then
  FORMAT=$(jq -r '
    if (has("SchemaVersion") and has("Results")) or (has("SchemaVersion") and has("ArtifactName")) then "trivy"
    elif (.vulnerabilities | type) == "array" and ((.vulnerabilities[0] // {}) | has("library")) then "mend"
    elif (.libraries | type) == "array" then "mend"
    elif (.components | type) == "array" and ((.components[0] // {}) | (has("securityData") or has("violations"))) then "nexusiq"
    elif (.vulnerabilities | type) == "array" and (.vulnerabilities | length) == 0 then "mend"
    else "unknown" end' "$INPUT")
fi

COMMON='
def sev_from_score($s):
  if $s == null then "UNKNOWN"
  elif $s >= 9 then "CRITICAL" elif $s >= 7 then "HIGH"
  elif $s >= 4 then "MEDIUM" elif $s > 0 then "LOW" else "UNKNOWN" end;
def norm_sev: (. // "UNKNOWN") | ascii_upcase
  | if . == "MODERATE" then "MEDIUM" elif IN("CRITICAL","HIGH","MEDIUM","LOW") then . else "UNKNOWN" end;
def num: if . == null or . == "" then null else (tonumber? // null) end;
def ga($g; $a): if ($g // "") == "" then ($a // "") else "\($g):\($a)" end;
def versions_from_text: [ (. // "") | scan("[0-9]+(?:\\.[0-9A-Za-z_-]+)+") ] | unique;
'

case "$FORMAT" in
  trivy) PROGRAM='
    [ .Results[]? | .Target as $t | .Vulnerabilities[]? | {
        id: .VulnerabilityID,
        aliases: [],
        package: .PkgName,
        installed_version: .InstalledVersion,
        fixed_versions: ((.FixedVersion // "") | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0))),
        severity: (.Severity | norm_sev),
        cvss: ([.CVSS? // {} | .[] | .V3Score? // empty] | max),
        title: (.Title // null),
        target: $t,
        pkg_path: (.PkgPath // null),
        url: (.PrimaryURL // null),
        remediation_hint: null
    } ]' ;;
  mend) PROGRAM='
    ( if (.vulnerabilities | type) == "array" then
        [ .vulnerabilities[] | . as $v | ($v.library // {}) as $l | {
            id: ($v.name // $v.vulnerabilityId),
            aliases: [],
            package: ga($l.groupId; $l.artifactId // $l.name),
            installed_version: ($l.version // null),
            fixed_versions: (($v.topFix.fixResolution // "") | versions_from_text),
            severity: (if ($v.cvss3_severity // $v.severity) then ($v.cvss3_severity // $v.severity | norm_sev)
                       else sev_from_score(($v.cvss3_score // $v.score) | num) end),
            cvss: (($v.cvss3_score // $v.score) | num),
            title: ($v.description // null),
            target: ($l.filename // null),
            pkg_path: null,
            url: ($v.url // null),
            remediation_hint: ($v.topFix.fixResolution // null)
        } ]
      else
        [ .libraries[] | . as $l | ($l.vulnerabilities // [])[] | . as $v | {
            id: ($v.name // $v.vulnerabilityId),
            aliases: [],
            package: ga($l.groupId; $l.artifactId // $l.name),
            installed_version: ($l.version // null),
            fixed_versions: (($v.topFix.fixResolution // $v.fixResolutionText // "") | versions_from_text),
            severity: (if ($v.cvss3_severity // $v.severity) then ($v.cvss3_severity // $v.severity | norm_sev)
                       else sev_from_score(($v.cvss3_score // $v.score) | num) end),
            cvss: (($v.cvss3_score // $v.score) | num),
            title: ($v.description // null),
            target: ($l.filename // null),
            pkg_path: null,
            url: ($v.url // null),
            remediation_hint: ($v.topFix.fixResolution // $v.fixResolutionText // null)
        } ]
      end )' ;;
  nexusiq) PROGRAM='
    [ .components[] | . as $c
      | ($c.componentIdentifier.coordinates // {}) as $co
      | (if $co.groupId then ga($co.groupId; $co.artifactId)
         else (($c.packageUrl // "") | capture("^pkg:maven/(?<g>[^/]+)/(?<a>[^@]+)") | "\(.g):\(.a)") end) as $pkg
      | (if $co.version then $co.version
         else (($c.packageUrl // "") | capture("@(?<v>[^?]+)") | .v) end) as $ver
      | ( ( $c.securityData.securityIssues // [] | .[] | {
              id: .reference, sev: (.threatCategory // null), score: (.severity | num), url: (.url // null), title: null } ),
          ( $c.violations // [] | .[] | .policyThreatLevel as $lvl
            | [ .constraints[]?.conditions[]?.conditionReason // empty ] | .[]
            | capture("(?<id>(CVE|GHSA|sonatype|SONATYPE)-[A-Za-z0-9-]+).*?severity = (?<s>[0-9.]+)")?
            | { id: .id, sev: null, score: (.s | num), url: null, title: null } ) )
      | {
          id: .id,
          aliases: [],
          package: $pkg,
          installed_version: $ver,
          fixed_versions: [],
          severity: (if .sev then (.sev | norm_sev) else sev_from_score(.score) end),
          cvss: .score,
          title: .title,
          target: ($c.displayName // null),
          pkg_path: null,
          url: .url,
          remediation_hint: "Nexus IQ report does not include fixed versions; use the Nexus IQ remediation API or analyze phase."
        }
    ]' ;;
  unknown) printf 'vuln-hunt: error: unrecognized report format in %s; pass --format explicitly or export a supported format\n' "$INPUT" >&2; exit 3 ;;
  *) vh_die "invalid --format '$FORMAT'" ;;
esac

TOOL_VERSION=$(jq -r '.Trivy.Version? // empty' "$INPUT" 2>/dev/null || true)

jq --arg tool "$FORMAT" --arg input "$INPUT" --arg now "$(vh_now)" --arg tv "$TOOL_VERSION" \
  "$COMMON ( $PROGRAM ) as \$f | {
    schema: \"vuln-hunt/findings@1\",
    source: { tool: \$tool, tool_version: (if \$tv == \"\" then null else \$tv end), input: \$input, normalized_at: \$now },
    findings: (\$f | map(select(.id != null and .package != null))
               | unique_by([.id, .package, .installed_version, .target])
               | sort_by(.severity | {\"CRITICAL\":0,\"HIGH\":1,\"MEDIUM\":2,\"LOW\":3}[.] // 4))
  } | .summary = (.findings | {
      total: length,
      unique_vulnerabilities: (map(.id) | unique | length),
      by_severity: (reduce .[] as \$x ({CRITICAL:0,HIGH:0,MEDIUM:0,LOW:0,UNKNOWN:0}; .[\$x.severity] += 1))
  })" "$INPUT" || vh_die "failed to normalize $INPUT as $FORMAT (structure does not match the expected format)"
