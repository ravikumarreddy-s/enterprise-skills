# Spring Boot / Spring Framework / Java compatibility

Use this to judge risk, then confirm against the official Spring Boot release notes /
"System Requirements" page for the exact version. Do not rely on memory for exact
managed dependency versions — read them from the BOM (`spring-boot-dependencies-<ver>.pom`)
or confirm via dependencyInsight after the change.

| Spring Boot | Spring Framework | Minimum Java | Jakarta EE | Notes |
|---|---|---|---|---|
| 2.7.x | 5.3.x | 8 | javax.* | OSS support ended; upgrading to 3.x is a major migration |
| 3.0.x – 3.5.x | 6.0.x – 6.2.x | 17 | jakarta.* (EE 9/10) | Minor upgrades within 3.x are usually low risk |
| 4.0.x | 7.0.x | 17 | jakarta.* (EE 11) | Major upgrade — treat as breaking |

Rules of thumb
- **Patch upgrade** (3.3.1 → 3.3.5): low risk; preferred route for fixing BOM-managed libraries.
- **Minor upgrade** (3.2 → 3.3): medium risk; check deprecations and the release notes'
  "Upgrading" section; may also bump Gradle plugin requirements.
- **Major upgrade** (2.x → 3.x, 3.x → 4.x): high risk — namespace changes, configuration
  property changes. Never include in a default remediation plan; list as a recommendation.
- Boot's Gradle plugin has a minimum Gradle version per release line; if the wrapper is too
  old, report it instead of upgrading Gradle.
- Overriding a single managed version (e.g. Jackson, Tomcat, Netty) across a *major* line of
  that library is high risk even when Boot stays the same.
- Spring Cloud and other release trains must be compatible with the Boot version (check the
  train's compatibility table) — upgrading Boot may require a matching train bump.
