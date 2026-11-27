---
name: vuln-hunt
description: Find, analyze and remediate vulnerable dependencies in Java / Spring Boot projects built with Gradle (Groovy or Kotlin DSL, multi-module, version catalogs). Scans with Trivy or imports Mend / Nexus IQ reports, traces transitive dependencies with dependencyInsight, proposes compatible upgrades, applies them only after approval, verifies with build + tests, and writes a standardized Markdown report. Use for "/vuln-hunt scan|analyze|fix|verify|report", CVE remediation, or dependency vulnerability questions in Gradle projects.
argument-hint: "[scan|analyze|fix|verify|report] [--import mend|nexusiq <file>]"
---

# vuln-hunt

Vulnerability workflow for Gradle-based Java / Spring Boot projects:
**scan → analyze → fix → verify → report**. Each phase reads and writes files in the
project's `.vuln-hunt/` directory, so phases can run in separate sessions.

Helper scripts live in `scripts/` next to this file (`${CLAUDE_SKILL_DIR}/scripts`).
Run them with `bash <script> --help` for usage. They require `jq`; scanning requires `trivy`.

## Non-negotiable rules

1. **Never fabricate.** Every CVE, version, severity, fixed version, build result and test
   count you state must come from a file produced in this session (scanner output,
   imported report, Gradle output, `.vuln-hunt/*.json`). Cite the file. If you do not
   have the data, say so.
2. **If a tool is missing or a command fails, stop and report it** with the exact error.
   Do not substitute guesses, memory of CVE databases, or "likely" results.
3. **No edits before approval.** `fix` presents a remediation plan and waits for an explicit
   "yes" from the user before modifying any file.
4. **Use the project's own Gradle wrapper** (`./gradlew`). Never upgrade the Gradle wrapper,
   Java version or Spring Boot major version unless the user explicitly asks.
5. **Verification means actually running** build and tests and reporting real exit codes.
6. Do not commit, push or open PRs unless asked.

## Dispatch on `$ARGUMENTS`

| Argument | Do this | Read first |
|---|---|---|
| `scan` | Detect project, run Trivy (or import report), write `baseline.json` | [references/workflow-scan.md](references/workflow-scan.md) |
| `analyze` | Trace each finding to its declaration, pick target versions | [references/workflow-analyze.md](references/workflow-analyze.md) |
| `fix` | Present plan from template, get approval, edit build files | [references/workflow-fix.md](references/workflow-fix.md) |
| `verify` | Build + test, rescan, compare before/after | [references/workflow-verify.md](references/workflow-verify.md) |
| `report` | Render `.vuln-hunt/report.md` from template | [references/workflow-report.md](references/workflow-report.md) |
| *(none)* | Show the phases above and current `.vuln-hunt/` state; ask which to run | — |

If a phase's inputs are missing (e.g. `analyze` without `baseline.json`), say which phase
to run first instead of improvising.

## Supporting material (load only when needed)

- [references/gradle-patterns.md](references/gradle-patterns.md) — where and how to change versions (Groovy/Kotlin DSL, catalogs, BOMs, constraints)
- [references/spring-boot-compat.md](references/spring-boot-compat.md) — Boot / Spring / Java compatibility rules
- [references/findings-schema.md](references/findings-schema.md) — normalized findings format
- [templates/remediation-plan.md](templates/remediation-plan.md), [templates/report.md](templates/report.md)

## Working directory layout (in the target project)

```
.vuln-hunt/
  project.json          detect-project.sh output
  raw/                  untouched scanner / imported reports
  baseline.json         normalized findings before changes
  insight/              dependencyInsight output per artifact/module
  analysis.md           analysis results
  plan.md               approved remediation plan
  verify/               build/test logs and result JSON
  after.json            normalized findings after changes
  comparison.json       compare-findings.sh output
  report.md             final report
```
Suggest adding `.vuln-hunt/` to `.gitignore` (ask before editing it).
