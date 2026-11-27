# Changelog

All notable changes to this repository are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project
uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2026-11-27

### Added
- `install.sh`, `update.sh`, `uninstall.sh` with shared `lib/common.sh`: install one, several
  or all skills; `--list`, `--status`, `--dry-run`, `--force`, `--require-tag`; rollback
  (`update.sh --rollback`).
- Local manifest (`~/.claude/enterprise-skills/manifest.tsv`) recording version, content hash,
  source repository, git ref and commit for every managed skill.
- Protection for personal skills, local-modification detection, backups, automatic rollback
  on failure, and an install lock.
- `vuln-hunt` skill: Gradle (Groovy/Kotlin DSL, multi-module, version catalogs) Java / Spring
  Boot vulnerability scan (Trivy), Mend / Nexus IQ import, dependencyInsight analysis,
  approval-gated remediation, build/test verification, before/after comparison and report.
- Plain-Bash test suite and GitHub Actions validation on Linux and macOS.
