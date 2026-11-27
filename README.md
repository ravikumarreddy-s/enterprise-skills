# enterprise-skills

Reviewed, versioned [Claude Code skills](https://docs.claude.com/en/docs/claude-code/skills) for the
organization, plus a small, dependency-free installer that puts them in your personal skills
directory (`~/.claude/skills/`) and keeps them up to date safely.

| Skill | What it does |
|---|---|
| [`vuln-hunt`](skills/vuln-hunt/SKILL.md) | Find, analyze, fix and verify vulnerable dependencies in Java / Spring Boot Gradle projects (Trivy, Mend, Nexus IQ) |

## Requirements

- macOS or Linux, Bash 3.2+ (the macOS system bash works), `git`, and `sha256sum` or `shasum`
- No `sudo`, no network access and no extra packages are needed to install skills
- Individual skills may have their own runtime prerequisites (see [vuln-hunt prerequisites](#vuln-hunt))

## Install

Always install from a reviewed release tag:

```bash
git clone <this-repository-url> enterprise-skills
cd enterprise-skills
git checkout v1.0.0          # pick a release from CHANGELOG.md
./install.sh --list          # see what is available
./install.sh vuln-hunt       # or: ./install.sh --all
```

Start (or restart) Claude Code, then run `/vuln-hunt` inside a Java project.

The installer never downloads or executes anything remote; it only copies files from your
checkout. Review a release before installing it (`git log`, `git diff v1.0.0..v1.1.0 -- skills/`).

## Commands

| Command | Description |
|---|---|
| `./install.sh --list` | Available skills and their state on this machine |
| `./install.sh --status` | Installed (managed) skills with version, git ref, commit and state |
| `./install.sh vuln-hunt` | Install one skill |
| `./install.sh vuln-hunt pr-review` | Install several skills |
| `./install.sh --all` | Install every skill in this release |
| `./install.sh --dry-run --all` | Show what would happen; change nothing |
| `./update.sh vuln-hunt` / `./update.sh --all` | Update managed skills to the checked-out release |
| `./update.sh --rollback vuln-hunt` | Restore the most recent backup of a skill |
| `./uninstall.sh vuln-hunt` | Remove a managed skill (backup kept) |

Options for all three scripts:

| Option | Meaning |
|---|---|
| `-n`, `--dry-run` | Print every action without changing anything |
| `-f`, `--force` (`--yes`) | Explicit approval to replace a personal skill or discard local modifications (a backup is always made first) |
| `--require-tag` | Refuse to install unless `HEAD` is a release tag with no uncommitted changes under `skills/` (recommended for automation) |
| `-V`, `--version` | Print the repository version |
| `-h`, `--help` | Usage |

### Upgrading to a new release

```bash
git fetch --tags
git checkout v1.1.0
./install.sh --status        # shows "update-available" / "modified"
./update.sh --all
```

## How it keeps your setup safe

| Situation | Behavior |
|---|---|
| A skill with the same name already exists and was **not** installed by this tool (a personal skill) | Not touched. Interactive runs ask; non-interactive runs fail with exit code 4 unless `--force`. With approval it is backed up before replacement. |
| You edited an installed skill locally | Detected via content hash. `update.sh` / `uninstall.sh` refuse unless approved; the edited copy is backed up. |
| Same release installed twice | No-op (idempotent). |
| Failure mid-install/update (disk full, interrupted, …) | The new copy is staged next to the target, the old one is moved to a backup, and on any failure the previous state and manifest are restored (exit code 5). |
| `uninstall.sh` on a personal skill | Refused. Only skills recorded in the manifest are ever removed. |
| Other Claude configuration (`settings.json`, `CLAUDE.md`, agents, …) | Never read or modified. |
| Skill name like `../x`, `a/b`, `/abs`, `UPPER` | Rejected (exit 3). Names must match `^[a-z0-9][a-z0-9-]{0,63}$`. |
| Skill source containing symlinks, or `SKILL.md` without valid frontmatter (`name` equal to the directory, non-empty `description`) | Rejected (exit 3). |
| Two installer runs at once | The second fails with a clear message (lock in the state directory). |

### Files the installer manages

| Path | Contents |
|---|---|
| `~/.claude/skills/<skill>/` | Installed skills (only the ones in the manifest are managed) |
| `~/.claude/enterprise-skills/manifest.tsv` | One line per managed skill: name, version, content hash, source repository (credentials stripped), git ref, commit, install time |
| `~/.claude/enterprise-skills/backups/<skill>/<timestamp>/` | Previous versions (last 5 per skill are kept) |
| `~/.claude/enterprise-skills/install.log` | Audit log of installs, updates, uninstalls and rollbacks |

Override locations with `CLAUDE_SKILLS_DIR` and `ENTERPRISE_SKILLS_STATE_DIR` (absolute paths).

### Exit codes

| Code | Meaning |
|---|---|
| 0 | Success (including "already up to date") |
| 1 | General failure (e.g. another run in progress, no backup to roll back to) |
| 2 | Usage error (unknown option, missing arguments, run as root) |
| 3 | Validation error (invalid name, unknown skill, invalid `SKILL.md`, `--require-tag` violated) |
| 4 | Needs explicit approval (personal skill in the way, local modifications, not managed) |
| 5 | Operation failed and was rolled back |

When several skills are given, all are processed and the most severe code is returned.

## vuln-hunt

Vulnerability scanning and remediation for Gradle (Groovy or Kotlin DSL) Java / Spring Boot
projects, including multi-module builds and version catalogs.

```
/vuln-hunt scan                            # detect project, scan with Trivy → .vuln-hunt/baseline.json
/vuln-hunt scan --import mend report.json  # or import Mend / Nexus IQ (--import nexusiq) instead
/vuln-hunt analyze                         # dependencyInsight: direct vs transitive, who controls the version
/vuln-hunt fix                             # proposes a remediation plan, edits only after you approve
/vuln-hunt verify                          # build + tests, rescan, before/after comparison
/vuln-hunt report                          # standardized Markdown report → .vuln-hunt/report.md
```

**Prerequisites** (checked when used): [`trivy`](https://trivy.dev) for scanning, `jq`, a JDK,
and the project's Gradle wrapper (`./gradlew`). Trivy reads Gradle dependencies from
`gradle.lockfile` files or from built jars (`./gradlew assemble`); the skill explains the
options when neither is present. For internal mirrors set `TRIVY_DB_REPOSITORY` /
`TRIVY_JAVA_DB_REPOSITORY` (and `TRIVY_SKIP_DB_UPDATE` for offline use).

The skill never reports a vulnerability, version, build or test result that did not come from
a tool run in that session, and stops with the tool's error when something fails. Working
files are kept in the project's `.vuln-hunt/` directory — add it to `.gitignore`.

## Troubleshooting

| Message | Fix |
|---|---|
| `… exists and is not managed by enterprise-skills` | You already have a personal skill with that name. Rename yours, or rerun with `--force` (yours is backed up). |
| `… has local modifications` | Your installed copy was edited. Copy your changes elsewhere or rerun with `--force` (backed up). |
| `installing from main@…, not from a release tag` | Run `git checkout vX.Y.Z`. Use `--require-tag` to make this an error. |
| `another installer run (pid N) is in progress` | Wait for it to finish. Stale locks from crashed runs are cleaned up automatically. |
| Skill not visible in Claude Code | Restart Claude Code; check `./install.sh --status` and that `~/.claude/skills/<name>/SKILL.md` exists. |

Restore a previous version at any time with `./update.sh --rollback <skill>`.

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md). Run the tests with `tests/run-tests.sh` — they run in
throw-away directories and never touch your real `~/.claude`.
