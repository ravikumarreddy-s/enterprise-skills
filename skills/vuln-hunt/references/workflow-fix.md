# Phase: fix

Input: `.vuln-hunt/analysis.md`. Output: `.vuln-hunt/plan.md`, build file edits.

## 1. Pre-flight
- `git status` — if the working tree is dirty, tell the user and ask whether to continue.
  Suggest working on a branch (`git switch -c fix/vuln-hunt-<date>`), but do not create it unasked.
- Save a pre-change dependency snapshot for later comparison:
  `./gradlew -q :<module>:dependencies --configuration runtimeClasspath > .vuln-hunt/verify/deps-before-<module>.txt`
  (repeat per application module).
- If no baseline build result exists, offer to run
  `bash "${CLAUDE_SKILL_DIR}/scripts/run-gradle-check.sh" --label baseline` so pre-existing test
  failures are not blamed on the upgrade.

## 2. Plan and approval (mandatory)
Fill [../templates/remediation-plan.md](../templates/remediation-plan.md) into `.vuln-hunt/plan.md` and
show it. Then ask explicitly, e.g.:
> Apply these N changes? Reply **yes** to apply all, list item numbers to apply a subset, or **no**.

Do not edit anything until the user answers. Record the decision and date in `plan.md`.

## 3. Apply
Edit only the approved items, using the idiom the project already uses
(see [gradle-patterns.md](gradle-patterns.md)):
- Version catalog entry → change `[versions]` in `gradle/libs.versions.toml`.
- Spring Boot plugin version → `plugins { id 'org.springframework.boot' version '...' }` or catalog.
- BOM-managed override → BOM property (`ext['x.version']` / `extra["x.version"]`) or constraint.
- Transitive pin → `dependencies { constraints { implementation('g:a:v') { because 'CVE-…' } } }`.

Always add a `because` / comment with the CVE ids for overrides and constraints.
Never edit the Gradle wrapper, JDK toolchain, or unrelated dependencies. If dependency
locking is enabled, update lockfiles with `./gradlew dependencies --write-locks` (per module)
after approval.

## 4. After editing
Show the diff (`git diff`), confirm each change with dependencyInsight (resolved version now
equals the target), then suggest `/vuln-hunt verify`.
