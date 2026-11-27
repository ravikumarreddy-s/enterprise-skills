# CLAUDE.md

Repository of organization-wide Claude Code skills and the installer that deploys them to
`~/.claude/skills/`.

## Layout
- `skills/<name>/` — one skill per directory (`SKILL.md` + `references/`, `scripts/`, `templates/`)
- `lib/common.sh` — all installer logic; `install.sh` / `update.sh` / `uninstall.sh` are thin entry points
- `tests/` — plain-Bash test runner, suites (`test_*.sh`), fixtures
- `.github/workflows/validate.yml` — shellcheck + tests on Linux and macOS

## Rules
- **Never touch the real `~/.claude`** while developing. To try the installer, use a temp dir:
  `HOME=$(mktemp -d) ./install.sh --all`. Tests already isolate themselves.
- Run `tests/run-tests.sh` after any change; on macOS also `/bin/bash tests/run-tests.sh` (bash 3.2).
- Shell code must be Bash 3.2 compatible: no associative arrays, `mapfile`/`readarray`,
  `${var,,}`, `|&`, `&>>`, negative `head -n`. Use `set -uo pipefail` and explicit error
  checks (no `set -e` in scripts). Code must pass `shellcheck --severity=warning`.
- Keep the installer free of dependencies beyond POSIX tools, `git` and `sha256sum`/`shasum`.
  No network access in the installer.
- Do not change exit codes, manifest format or safety guarantees without updating README,
  tests and CHANGELOG.
- Skills: keep `SKILL.md` short, move detail into `references/`, link files relatively, and
  keep `name:` equal to the directory name. See CONTRIBUTING.md.
- Add every user-visible change to `CHANGELOG.md` under `## [Unreleased]`.
- Do not push, tag, or create releases unless explicitly asked.
