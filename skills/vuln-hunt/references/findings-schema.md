# Normalized findings schema (`vuln-hunt/findings@1`)

Produced by `scripts/normalize-findings.sh`; consumed by `compare-findings.sh` and the report.

```json
{
  "schema": "vuln-hunt/findings@1",
  "source": { "tool": "trivy|mend|nexusiq", "tool_version": "0.57.0|null", "input": "path", "normalized_at": "ISO-8601" },
  "summary": { "total": 3, "unique_vulnerabilities": 3,
               "by_severity": { "CRITICAL": 0, "HIGH": 2, "MEDIUM": 1, "LOW": 0, "UNKNOWN": 0 } },
  "findings": [
    {
      "id": "CVE-2022-1471",
      "aliases": [],
      "package": "org.yaml:snakeyaml",
      "installed_version": "1.33",
      "fixed_versions": ["2.0"],
      "severity": "CRITICAL|HIGH|MEDIUM|LOW|UNKNOWN",
      "cvss": 9.8,
      "title": "…|null",
      "target": "app/gradle.lockfile|jar path|null",
      "pkg_path": "…|null",
      "url": "…|null",
      "remediation_hint": "tool-provided text|null"
    }
  ]
}
```

Notes
- `package` is `groupId:artifactId` for Maven artifacts.
- `fixed_versions` is empty when the source provides none (Nexus IQ, some Mend entries).
  An empty list means *unknown*, not *unfixable*.
- Severity comes from the tool; numeric-only scores are mapped with CVSS v3 ranges
  (≥9 critical, ≥7 high, ≥4 medium, >0 low). Mend "moderate" → MEDIUM.
- Findings are de-duplicated on (id, package, installed_version, target).
