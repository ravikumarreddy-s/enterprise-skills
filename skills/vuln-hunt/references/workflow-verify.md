# Phase: verify

Goal: prove the change builds, tests pass, and vulnerabilities are actually gone.

## 1. Build and tests
```bash
bash "${CLAUDE_SKILL_DIR}/scripts/run-gradle-check.sh" --label after-fix
```
Default runs `./gradlew build --continue` (compile + tests + checks). Report the exact
`exit_code` and JUnit totals from `.vuln-hunt/verify/after-fix.json`. If the build fails:
- Show the first relevant error from the log (not a paraphrase).
- Compare against the baseline run if one exists — failures present before the fix are pre-existing.
- Offer options (revert item, try a different target, investigate) — do not silently change more.

If `junit.suites` is 0, say that no tests ran; do not claim tests passed.

## 2. Rescan with the same tool and mode as the baseline
- Trivy: rerun `run-trivy.sh` with the same `--mode` (in jar mode run `./gradlew assemble` first,
  or reuse the jars from the build above).
- Mend / Nexus IQ: the user must rerun their scan and supply the new export; if they cannot,
  verify with Trivy separately and say the comparison is cross-tool (use `--allow-mixed-sources`
  only with that caveat stated in the report).

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/normalize-findings.sh" .vuln-hunt/raw/<new-report>.json > .vuln-hunt/after.json
bash "${CLAUDE_SKILL_DIR}/scripts/compare-findings.sh" .vuln-hunt/baseline.json .vuln-hunt/after.json > .vuln-hunt/comparison.json
bash "${CLAUDE_SKILL_DIR}/scripts/compare-findings.sh" --format md .vuln-hunt/baseline.json .vuln-hunt/after.json
```

## 3. Dependency diff
Re-run `dependencies --configuration runtimeClasspath` per module into
`.vuln-hunt/verify/deps-after-<module>.txt` and `diff` against the before snapshot. Report
any unexpected version changes (side effects of BOM upgrades).

## 4. Summarize
Fixed / remaining / new counts from `comparison.json`, build + test result, and any
unexpected changes. Highlight **new** findings introduced by upgrades. Suggest `/vuln-hunt report`.
