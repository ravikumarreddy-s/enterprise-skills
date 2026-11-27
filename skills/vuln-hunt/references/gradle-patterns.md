# Gradle patterns for version changes

Always find *where* a version is controlled before changing it:
`grep -rnE "<artifact>|<property>" --include='*.gradle' --include='*.gradle.kts' --include='*.toml' --include='gradle.properties' .`

## Version catalog (`gradle/libs.versions.toml`)
```toml
[versions]
jackson = "2.17.2"          # change here
[libraries]
jackson-databind = { module = "com.fasterxml.jackson.core:jackson-databind", version.ref = "jackson" }
[plugins]
spring-boot = { id = "org.springframework.boot", version.ref = "springBoot" }
```
Change the `[versions]` entry, not the usage site. Catalogs may also live in `settings.gradle[.kts]`
(`dependencyResolutionManagement { versionCatalogs { … } }`).

## Spring Boot plugin version
| Groovy | Kotlin DSL |
|---|---|
| `id 'org.springframework.boot' version '3.3.4'` | `id("org.springframework.boot") version "3.3.4"` |
| `springBootVersion` in `gradle.properties` / `buildscript { ext {…} }` | `alias(libs.plugins.spring.boot)` → catalog |

Also check `pluginManagement { plugins { … } }` in settings and `buildSrc` / convention plugins
(`buildSrc/`, `build-logic/`) — multi-module builds often centralize versions there.

## Overriding a BOM-managed version
With `io.spring.dependency-management`:
| Groovy | Kotlin DSL |
|---|---|
| `ext['snakeyaml.version'] = '2.2'` | `extra["snakeyaml.version"] = "2.2"` |
Property names are listed in the Spring Boot reference "Dependency Versions → Version Properties"
for the project's Boot version. With Gradle platforms (`implementation(platform(…))`) properties
do not apply — use a constraint instead.

## Constraints (transitive pin, preferred over `force`)
```groovy
dependencies {
    constraints {
        implementation('org.yaml:snakeyaml:2.2') { because 'CVE-2022-1471' }
    }
}
```
```kotlin
dependencies {
    constraints {
        implementation("org.yaml:snakeyaml:2.2") { because("CVE-2022-1471") }
    }
}
```
Constraints only raise a version within conflict resolution; if a BOM enforces a lower one
(`enforcedPlatform`) the constraint loses — check with dependencyInsight.

## Multi-module
- Apply to every module that resolves the package (see `.vuln-hunt/insight/`), ideally in one
  shared place: catalog, convention plugin, or `subprojects { }` / `allprojects { }` block if
  the project already uses one. Do not introduce a new mechanism the project does not use.
- `java-platform` modules (internal BOMs) — change the version in the platform module.

## Avoid
- `resolutionStrategy.force` and `eachDependency` unless already used by the project.
- Excluding a vulnerable transitive dependency unless the user confirms it is unused at runtime.
- Editing `gradle-wrapper.properties`, toolchains, or unrelated versions.

## Dependency locking
If `gradle.lockfile` exists, after changing versions run
`./gradlew :<module>:dependencies --write-locks` (or the project's documented lock task) and
include lockfile diffs in the review.
