# Contributing

## Adding a skill

```
skills/<name>/
  SKILL.md          required — concise entry point (aim for < 150 lines, hard limit 500)
  references/       detailed docs loaded only when needed
  scripts/          deterministic helpers the skill runs
  templates/        output templates
```

### Naming
- Directory name = skill name = slash command: lowercase letters, digits and `-`, max 64
  characters, starting with a letter or digit (`^[a-z0-9][a-z0-9-]{0,63}$`).
- No symlinks, device files, or file names containing tabs/newlines anywhere in the skill —
  the installer rejects them.

### SKILL.md
```markdown
---
name: <name>                 # must equal the directory name
description: <what it does and when Claude should use it — the trigger text>
argument-hint: "[sub-command] [args]"   # optional
---
```
- `description` decides when the skill is used: say *what* and *when*, including the phrases
  users will type.
- Keep `SKILL.md` to the routing logic and non-negotiable rules. Put procedures, tables and
  examples in `references/` and link them with relative links (CI checks they resolve).
- Refer to bundled files via `${CLAUDE_SKILL_DIR}/scripts/...` so they work wherever the skill is installed.
- State explicitly what the skill must never do (fabricate results, edit without approval,
  push, etc.).

### Scripts
- Bash 3.2 compatible (no associative arrays, `mapfile`, `${var,,}`, `|&`), or another
  language already required by the skill. Avoid adding new runtime dependencies.
- `set -uo pipefail`; check every failure explicitly and exit non-zero with a clear message.
- Provide `--help`. Validate all inputs that end up in commands or paths.
- No network access unless that is the script's documented purpose (e.g. running a scanner),
  and never `curl | sh`.
- Must pass `shellcheck --severity=warning`.
- Make entry scripts executable (`chmod +x`, `git add --chmod=+x`); prefix sourced helper
  files with `_`.

### Tests
- Add fixtures under `tests/fixtures/<skill>/` and tests in `tests/test_<skill>.sh`.
- Test functions are named `test_*`; each one calls `setup_sandbox` if it needs the
  installer, and runs in its own subshell with `set -e`. Helpers: `run`, `assert_*` in
  `tests/lib/assert.sh`. Exit 77 to skip (e.g. optional tool missing).
- Never point tests at the real `~/.claude`. `setup_sandbox` sets `HOME`,
  `CLAUDE_SKILLS_DIR` and `ENTERPRISE_SKILLS_STATE_DIR` to a temporary directory, and the
  runner fails if the real skills directory changes.

```bash
tests/run-tests.sh                         # everything
tests/run-tests.sh tests/test_update.sh    # one suite
tests/run-tests.sh -k rollback             # tests whose name contains "rollback"
/bin/bash tests/run-tests.sh               # macOS: check bash 3.2 compatibility
```

## Changing the installer

- All logic lives in `lib/common.sh`; `install.sh`, `update.sh` and `uninstall.sh` only parse
  arguments and dispatch.
- Preserve the guarantees listed in the README ("How it keeps your setup safe") and the exit
  codes — they are part of the public interface. Add a test for every new guarantee.
- The manifest format is versioned (`# enterprise-skills manifest v1`). Changing columns
  requires a migration path for existing installations.

## Review and release

1. Open a pull request. CI (`.github/workflows/validate.yml`) runs shellcheck and the test
   suite on Linux and macOS (including macOS's bash 3.2).
2. At least one reviewer from the skill's owning team must approve. Review scripts with the
   same care as production code — they run on every developer's machine.
3. Update `CHANGELOG.md` under `## [Unreleased]`.
4. To release: move the Unreleased entries under a new version heading, bump `VERSION`,
   merge, then create an annotated tag `vX.Y.Z` on the merge commit (CI checks the tag
   matches `VERSION` and the changelog). Use semantic versioning:
   - **major** — removed skill, renamed command, incompatible behavior
   - **minor** — new skill or sub-command
   - **patch** — fixes and documentation
