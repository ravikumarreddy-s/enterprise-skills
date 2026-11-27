# Phase: analyze

Input: `.vuln-hunt/baseline.json`, `.vuln-hunt/project.json`. Output: `.vuln-hunt/analysis.md`.

## 1. Group findings
Group by `package` (one upgrade usually fixes several CVEs). Order by highest severity.
Default scope: CRITICAL and HIGH; ask before including MEDIUM/LOW if there are many.

## 2. Trace each package

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/dependency-insight.sh" --project . group:artifact
```
Runs `dependencyInsight` on `runtimeClasspath` for every module and saves output under
`.vuln-hunt/insight/`. Use `--configuration compileClasspath|testRuntimeClasspath` when the
finding comes from those. From the output determine, per module:

- **Resolved version** and the *reason* Gradle gives (requested, by constraint, by conflict
  resolution, selected by rule, from BOM / platform).
- **Direct or transitive**: direct if the project declares it; otherwise record the full path
  (e.g. `spring-boot-starter-web → spring-boot-starter → snakeyaml`).
- **Who controls the version**: Spring Boot BOM (`io.spring.dependency-management` or
  `platform(...)`), a version catalog entry, an explicit version, a constraint, or a
  `resolutionStrategy` rule. Find the exact file and line (`grep -rn` in build files and
  `gradle/*.versions.toml`).

## 3. Choose a target version (in this order of preference)

1. **Upgrade the parent that brings it in**, e.g. a Spring Boot patch/minor release whose BOM
   already manages a fixed version. Check the managed version in the BOM for that release
   (see [spring-boot-compat.md](spring-boot-compat.md)); confirm with dependencyInsight after the change.
2. **Bump the direct dependency** (catalog entry or declared version) to the lowest fixed
   version in the **same major line**.
3. **Override a BOM-managed version** using the BOM's property (e.g. `ext['snakeyaml.version']`)
   or a dependency constraint — only if 1 is not possible.
4. **Constraint / `resolutionStrategy`** for transitive-only libraries not managed by a BOM.

Rules:
- Target versions must come from the scanner's `fixed_versions`, the Mend fix hint, or a
  verifiable source (e.g. `./gradlew dependencyInsight` after a trial, Maven Central metadata
  the user can access). If none is available, mark the finding **"no known fix"** — do not guess.
- Prefer the smallest change that fixes all CVEs for a package; flag major-version jumps
  as *breaking risk* and do not include them in the default plan.
- Respect the project's Java baseline: e.g. Spring Boot 3.x / Spring Framework 6.x need Java 17+.

## 4. Write `.vuln-hunt/analysis.md`
Per package: CVEs, severity, modules affected, path, version owner (file:line), proposed
target, strategy (1–4), risk (low/medium/high + reason), evidence files. List findings
with no known fix or out-of-scope separately. Then suggest `/vuln-hunt fix`.
