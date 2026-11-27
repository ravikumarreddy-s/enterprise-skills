# Phase: scan

Goal: produce `.vuln-hunt/project.json` and `.vuln-hunt/baseline.json` from real tool output.

## 1. Discover the project

```bash
mkdir -p .vuln-hunt/raw
bash "${CLAUDE_SKILL_DIR}/scripts/detect-project.sh" . > .vuln-hunt/project.json
./gradlew --version            # authoritative Gradle / JVM versions
./gradlew -q projects          # authoritative module list (multi-module builds)
```

Summarize for the user: Gradle version, DSL (Groovy/Kotlin/mixed), modules, version catalogs,
Java toolchain/compatibility, Spring Boot version and how it is applied (plugin, BOM, catalog).
Values in `project.json` are *evidence* (file:line); when evidence conflicts (e.g. two Java
versions), report both and let `./gradlew --version` / build output decide.

If `./gradlew` is missing, stop: vuln-hunt only works with the project's wrapper.

## 2a. Scan with Trivy (default)

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/run-trivy.sh" .      # prints the raw report path
```

Trivy cannot read `build.gradle` directly. `run-trivy.sh --mode auto` picks:
- **lockfile** — `gradle.lockfile` files exist → `trivy fs`.
- **jar** — built artifacts exist in `*/build/libs` → `trivy rootfs` (scans nested Spring Boot jars).
- otherwise it stops and explains the options. Offer the user:
  1. `./gradlew assemble` then `--mode jar` (no file changes; covers runtime classpath only), or
  2. enabling dependency locking and writing lockfiles (changes project files — needs approval).

Enterprise mirrors / offline use: pass `TRIVY_DB_REPOSITORY`, `TRIVY_JAVA_DB_REPOSITORY`,
`TRIVY_CACHE_DIR`, `TRIVY_SKIP_DB_UPDATE=true` etc. as environment variables.
If Trivy is not installed or fails (e.g. DB download blocked), stop and show the error.

## 2b. Import Mend or Nexus IQ (when `--import mend|nexusiq <file>` is given)

Copy the user's file into `.vuln-hunt/raw/` unchanged, then normalize it. Supported exports
are listed in `normalize-findings.sh --help`. If the format is rejected, ask the user for
a supported export — do not hand-convert the file.

Nexus IQ reports carry no fixed versions; Mend provides a fix hint text. Missing fixed
versions are resolved in `analyze`, never invented.

## 3. Normalize to the baseline

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/normalize-findings.sh" .vuln-hunt/raw/<report>.json > .vuln-hunt/baseline.json
jq '.summary' .vuln-hunt/baseline.json
```

## 4. Present results

Show counts by severity and a table of CRITICAL/HIGH findings (id, package, installed
version, fixed versions, target) taken verbatim from `baseline.json`. Zero findings is a
valid result — say so plainly, and state what was scanned (mode, targets) so coverage
limits are clear. Suggest `/vuln-hunt analyze` next.
