# Phase: report

Render [../templates/report.md](../templates/report.md) into `.vuln-hunt/report.md`.

Sources (use only these; leave a section as "Not run" if its source is missing):
| Section | Source |
|---|---|
| Project | `.vuln-hunt/project.json`, `./gradlew --version` output |
| Baseline | `.vuln-hunt/baseline.json` (`source`, `summary`, `findings`) |
| Analysis | `.vuln-hunt/analysis.md` |
| Changes | `.vuln-hunt/plan.md` + `git diff` of build files |
| Verification | `.vuln-hunt/verify/*.json` |
| Before/after | `compare-findings.sh --format md` output, `.vuln-hunt/comparison.json` |

Rules:
- Copy numbers exactly; do not round, estimate or extrapolate.
- Every phase that was not executed is marked **Not run** with the reason.
- The status line is one of: `RESOLVED` (no remaining/new CRITICAL+HIGH and build passed),
  `PARTIALLY RESOLVED`, `NOT RESOLVED`, `NOT VERIFIED` (verify not run or build failed).
- List residual risk: remaining findings, no-known-fix items, cross-tool comparisons,
  scan coverage limits (e.g. jar mode excludes test dependencies).
- Show the file path when done; do not paste the full report unless asked.
