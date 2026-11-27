# Vulnerability remediation plan

- **Project:** <name> (`<path>`)
- **Date:** <YYYY-MM-DD>
- **Baseline:** `.vuln-hunt/baseline.json` — <tool> <tool_version>, <N> findings (C:<n> H:<n> M:<n> L:<n>)
- **Branch:** <branch> (working tree clean: yes/no)

## Proposed changes

| # | Package | CVEs (severity) | Current → Target | Strategy | File:line | Modules | Risk |
|---|---|---|---|---|---|---|---|
| 1 | `g:a` | CVE-… (HIGH) | 1.2.3 → 1.2.9 | catalog version / BOM upgrade / BOM property / constraint | `gradle/libs.versions.toml:4` | :app, :core | low — patch release |

Strategy legend: 1 parent/BOM upgrade · 2 direct version bump · 3 BOM property override · 4 constraint.

## Not addressed

| Package | CVEs | Reason (no known fix / major upgrade required / out of scope) |
|---|---|---|

## Verification to run after applying
1. `./gradlew build --continue` via `run-gradle-check.sh --label after-fix`
2. Rescan with <tool> (same mode) and compare with baseline
3. Runtime classpath diff per module

## Approval
- Decision: <approved all / approved items … / rejected>
- Approved by: <user> on <date>
