# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # library: constants are used by the entry scripts; ES_REPO_ROOT is set by them
# lib/common.sh — shared logic for install.sh, update.sh and uninstall.sh.
#
# Compatibility: Bash 3.2+ (macOS default) and Linux. No associative arrays,
# no mapfile, no ${var,,}. Only POSIX utilities and git are required.
#
# The entry scripts set ES_REPO_ROOT before sourcing this file.

# ---------------------------------------------------------------------------
# Exit codes
# ---------------------------------------------------------------------------
readonly ES_OK=0
readonly ES_ERR=1          # general failure
readonly ES_USAGE=2        # usage error
readonly ES_INVALID=3      # validation error (name, path, SKILL.md, release policy)
readonly ES_CONFLICT=4     # needs explicit approval (unmanaged / locally modified)
readonly ES_ROLLED_BACK=5  # operation failed and was rolled back

readonly ES_MAX_BACKUPS=5
readonly ES_NAME_RE='^[a-z0-9][a-z0-9-]{0,63}$'
readonly ES_MANIFEST_HEADER="# enterprise-skills manifest v1	name	version	content_hash	source_repo	git_ref	git_commit	installed_at"

# ---------------------------------------------------------------------------
# Paths (override via environment for testing / custom layouts)
# ---------------------------------------------------------------------------
: "${ES_REPO_ROOT:?ES_REPO_ROOT must be set by the calling script}"
ES_SOURCE_DIR="$ES_REPO_ROOT/skills"
SKILLS_DIR="${CLAUDE_SKILLS_DIR:-${HOME:?HOME is not set}/.claude/skills}"
STATE_DIR="${ENTERPRISE_SKILLS_STATE_DIR:-$HOME/.claude/enterprise-skills}"
MANIFEST="$STATE_DIR/manifest.tsv"
BACKUP_ROOT="$STATE_DIR/backups"
LOG_FILE="$STATE_DIR/install.log"
LOCK_DIR="$STATE_DIR/.lock"

# Flags (set by es_parse_args)
DRY_RUN=0
FORCE=0
REQUIRE_TAG=0

# Current in-flight operation (used for rollback on failure / signal)
CUR_NAME=""
CUR_TARGET=""
CUR_STAGING=""
CUR_BACKUP=""
CUR_PLACED=0
CUR_PREV_LINE=""
LOCK_HELD=0

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RED=$'\033[31m'; C_YEL=$'\033[33m'; C_GRN=$'\033[32m'; C_DIM=$'\033[2m'; C_OFF=$'\033[0m'
else
  C_RED=""; C_YEL=""; C_GRN=""; C_DIM=""; C_OFF=""
fi

info()  { printf '%s\n' "$*"; }
ok()    { printf '%s✓%s %s\n' "$C_GRN" "$C_OFF" "$*"; }
warn()  { printf '%swarning:%s %s\n' "$C_YEL" "$C_OFF" "$*" >&2; }
err()   { printf '%serror:%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; }
dry()   { printf '%s[dry-run]%s %s\n' "$C_DIM" "$C_OFF" "$*"; }
die()   { local code=$1; shift; err "$*"; exit "$code"; }

log_action() {
  [ "$DRY_RUN" -eq 1 ] && return 0
  printf '%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

# Testing hook: makes the operation fail at a named point so rollback can be tested.
_test_fail_point() {
  if [ "${ES_TEST_FAIL_AT:-}" = "$1" ]; then
    err "simulated failure at '$1' (ES_TEST_FAIL_AT)"
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
# Environment checks
# ---------------------------------------------------------------------------
es_check_env() {
  if [ "$(id -u)" -eq 0 ] && [ -z "${ES_ALLOW_ROOT:-}" ]; then
    die "$ES_USAGE" "do not run as root/sudo; skills are installed per user under ~/.claude/skills"
  fi
  case "$SKILLS_DIR" in /*) ;; *) die "$ES_USAGE" "CLAUDE_SKILLS_DIR must be an absolute path: $SKILLS_DIR" ;; esac
  case "$STATE_DIR" in /*) ;; *) die "$ES_USAGE" "ENTERPRISE_SKILLS_STATE_DIR must be an absolute path: $STATE_DIR" ;; esac
  if [ -L "$SKILLS_DIR" ]; then
    warn "skills directory is a symlink: $SKILLS_DIR"
  fi
  if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1; then
    die "$ES_ERR" "neither sha256sum nor shasum is available"
  fi
  [ -d "$ES_SOURCE_DIR" ] || die "$ES_ERR" "skills source directory not found: $ES_SOURCE_DIR"
}

# ---------------------------------------------------------------------------
# Hashing
# ---------------------------------------------------------------------------
_sha256_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | awk '{print $1}'
  else shasum -a 256 | awk '{print $1}'; fi
}

_sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum < "$1" | awk '{print $1}'
  else shasum -a 256 < "$1" | awk '{print $1}'; fi
}

# Deterministic content hash of a directory: paths, contents, exec bit, symlinks.
skill_hash() {
  local dir=$1
  (
    cd "$dir" || exit 1
    find . \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r f; do
      if [ -L "$f" ]; then
        printf 'L %s -> %s\n' "$f" "$(readlink "$f")"
      else
        mode="-"
        [ -x "$f" ] && mode="x"
        printf '%s %s %s\n' "$(_sha256_file "$f")" "$mode" "$f"
      fi
    done
  ) | _sha256_stdin
}

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------
valid_name() {
  printf '%s' "$1" | grep -Eq "$ES_NAME_RE" || return 1
  # grep matches per line; make sure there is exactly one line.
  case "$1" in *$'\n'*|"") return 1 ;; esac
  return 0
}

# Print a frontmatter field from SKILL.md (handles quotes and folded/literal scalars).
frontmatter_field() {
  awk -v key="$2" '
    { sub(/\r$/, "") }
    NR == 1 { if ($0 !~ /^---[ \t]*$/) exit 2; infm = 1; next }
    infm && /^---[ \t]*$/ { exit }
    infm {
      if (pending) {
        if ($0 ~ /^[ \t]+[^ \t]/) { sub(/^[ \t]+/, ""); print; exit }
        pending = 0
      }
      if (index($0, key ":") == 1) {
        v = substr($0, length(key) + 2)
        sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
        if (v ~ /^[>|][-+]?$/) { pending = 1; next }
        if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v) - 2)
        print v; exit
      }
    }' "$1"
}

_frontmatter_closed() {
  awk '{ sub(/\r$/, "") } /^---[ \t]*$/ { c++ } END { exit (c >= 2 ? 0 : 1) }' "$1" &&
    head -n 1 "$1" | tr -d '\r' | grep -Eq '^---[[:space:]]*$'
}

# Validate SKILL.md inside a skill directory. Prints the reason on failure.
validate_skill_md() {
  local dir=$1 name=$2 md="$1/SKILL.md" fm_name desc
  if [ ! -f "$md" ] || [ -L "$md" ]; then
    err "skill '$name': SKILL.md is missing"; return 1
  fi
  if ! _frontmatter_closed "$md"; then
    err "skill '$name': SKILL.md must start with a '---' YAML frontmatter block"; return 1
  fi
  fm_name=$(frontmatter_field "$md" name)
  if [ "$fm_name" != "$name" ]; then
    err "skill '$name': frontmatter 'name' ('$fm_name') must equal the directory name"; return 1
  fi
  desc=$(frontmatter_field "$md" description)
  if [ -z "$desc" ]; then
    err "skill '$name': frontmatter 'description' is required"; return 1
  fi
  return 0
}

# Validate a source skill in the repository. Returns ES_INVALID on failure.
validate_source_skill() {
  local name=$1 src="$ES_SOURCE_DIR/$1" real_src real_root bad
  if ! valid_name "$name"; then
    err "invalid skill name '$name' (allowed: lowercase letters, digits, '-'; max 64 chars)"
    return "$ES_INVALID"
  fi
  if [ -L "$src" ]; then
    err "skill '$name': source directory must not be a symlink"; return "$ES_INVALID"
  fi
  if [ ! -d "$src" ]; then
    err "unknown skill '$name' (run --list to see available skills)"; return "$ES_INVALID"
  fi
  real_root=$(cd "$ES_SOURCE_DIR" && pwd -P) || return "$ES_INVALID"
  real_src=$(cd "$src" && pwd -P) || return "$ES_INVALID"
  if [ "$real_src" != "$real_root/$name" ]; then
    err "skill '$name': resolved path escapes the skills directory"; return "$ES_INVALID"
  fi
  bad=$(cd "$src" && find . ! -type f ! -type d | head -n 1)
  if [ -n "$bad" ]; then
    err "skill '$name': symlinks and special files are not allowed ($bad)"; return "$ES_INVALID"
  fi
  bad=$(cd "$src" && find . -name "*"$'\n'"*" -o -name "*"$'\t'"*" | head -n 1)
  if [ -n "$bad" ]; then
    err "skill '$name': file names must not contain tabs or newlines"; return "$ES_INVALID"
  fi
  validate_skill_md "$src" "$name" || return "$ES_INVALID"
  return 0
}

available_skills() {
  local d
  for d in "$ES_SOURCE_DIR"/*; do
    [ -d "$d" ] || continue
    basename "$d"
  done | LC_ALL=C sort
}

# ---------------------------------------------------------------------------
# Release / source information
# ---------------------------------------------------------------------------
GIT_URL="local"
GIT_REF="unknown"
GIT_COMMIT="unknown"
REPO_VERSION="0.0.0"

es_load_source_info() {
  local dirty=""
  if [ -f "$ES_REPO_ROOT/VERSION" ]; then
    REPO_VERSION=$(head -n 1 "$ES_REPO_ROOT/VERSION" | tr -d ' \t\r\n')
  fi
  if command -v git >/dev/null 2>&1 && git -C "$ES_REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    GIT_COMMIT=$(git -C "$ES_REPO_ROOT" rev-parse HEAD 2>/dev/null || echo unknown)
    if ! GIT_REF=$(git -C "$ES_REPO_ROOT" describe --tags --exact-match HEAD 2>/dev/null); then
      GIT_REF="$(git -C "$ES_REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo detached)@$(printf '%s' "$GIT_COMMIT" | cut -c1-12)"
      if [ "$REQUIRE_TAG" -eq 1 ]; then
        die "$ES_INVALID" "--require-tag: HEAD is not a release tag. Run 'git checkout vX.Y.Z' first"
      fi
      warn "installing from $GIT_REF, not from a release tag"
    fi
    GIT_URL=$(git -C "$ES_REPO_ROOT" remote get-url origin 2>/dev/null || echo local)
    # Strip any embedded credentials (https://user:token@host/...).
    GIT_URL=$(printf '%s' "$GIT_URL" | sed -E 's#^([a-zA-Z][a-zA-Z0-9+.-]*://)[^/@]*@#\1#' | tr -d '\t\r\n')
    dirty=$(git -C "$ES_REPO_ROOT" status --porcelain -- skills 2>/dev/null | head -n 1)
    if [ -n "$dirty" ]; then
      [ "$REQUIRE_TAG" -eq 1 ] && die "$ES_INVALID" "--require-tag: uncommitted changes under skills/"
      warn "skills/ has uncommitted changes; installed content will not match $GIT_REF"
      GIT_REF="$GIT_REF+dirty"
    fi
  else
    [ "$REQUIRE_TAG" -eq 1 ] && die "$ES_INVALID" "--require-tag: source is not a git checkout"
    warn "source is not a git checkout; release information will be recorded as 'unknown'"
  fi
}

# ---------------------------------------------------------------------------
# Manifest (TSV, one line per managed skill, rewritten atomically)
# ---------------------------------------------------------------------------
manifest_line() {
  [ -f "$MANIFEST" ] || return 0
  awk -F'\t' -v n="$1" '!/^#/ && $1 == n { print; exit }' "$MANIFEST"
}

manifest_field() {  # name field-number (1=name 2=version 3=hash 4=repo 5=ref 6=commit 7=installed_at)
  manifest_line "$1" | cut -f"$2"
}

manifest_names() {
  [ -f "$MANIFEST" ] || return 0
  awk -F'\t' '!/^#/ && NF > 0 { print $1 }' "$MANIFEST" | LC_ALL=C sort
}

is_managed() { [ -n "$(manifest_line "$1")" ]; }

# Replace (or add) the entry for <name> with a full line; empty line = remove.
_manifest_put() {
  local name=$1 line=$2 tmp
  mkdir -p "$STATE_DIR" || return 1
  tmp=$(mktemp "$STATE_DIR/.manifest.XXXXXX") || return 1
  {
    printf '%s\n' "$ES_MANIFEST_HEADER"
    if [ -f "$MANIFEST" ]; then
      awk -F'\t' -v n="$name" '!/^#/ && NF > 0 && $1 != n' "$MANIFEST"
    fi
    if [ -n "$line" ]; then printf '%s\n' "$line"; fi
  } > "$tmp" && mv "$tmp" "$MANIFEST" || { rm -f "$tmp"; return 1; }
}

manifest_set() {  # name hash
  local line
  line=$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s' "$1" "$REPO_VERSION" "$2" "$GIT_URL" "$GIT_REF" "$GIT_COMMIT" \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)")
  _manifest_put "$1" "$line"
}

manifest_remove() { _manifest_put "$1" ""; }

# ---------------------------------------------------------------------------
# Locking (prevents concurrent installer runs corrupting state)
# ---------------------------------------------------------------------------
es_acquire_lock() {
  [ "$DRY_RUN" -eq 1 ] && return 0
  mkdir -p "$STATE_DIR" "$BACKUP_ROOT" || die "$ES_ERR" "cannot create state directory $STATE_DIR"
  mkdir -p "$SKILLS_DIR" || die "$ES_ERR" "cannot create skills directory $SKILLS_DIR"
  if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    local pid
    pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      die "$ES_ERR" "another installer run (pid $pid) is in progress"
    fi
    warn "removing stale lock from pid ${pid:-unknown}"
    rm -rf "$LOCK_DIR"
    mkdir "$LOCK_DIR" 2>/dev/null || die "$ES_ERR" "cannot acquire lock $LOCK_DIR"
  fi
  printf '%s\n' "$$" > "$LOCK_DIR/pid"
  LOCK_HELD=1
  # Remove staging directories left behind by a crashed run of ours.
  rm -rf "$SKILLS_DIR"/.es-staging-* 2>/dev/null || true
}

es_release_lock() {
  if [ "$LOCK_HELD" -eq 1 ]; then rm -rf "$LOCK_DIR"; LOCK_HELD=0; fi
}

_on_signal() {
  [ -n "$CUR_NAME" ] && _rollback "interrupted"
  es_release_lock
  exit 130
}

es_install_traps() {
  trap es_release_lock EXIT
  trap _on_signal INT TERM HUP
}

# ---------------------------------------------------------------------------
# Approval
# ---------------------------------------------------------------------------
# Returns 0 when the user explicitly approved (via --force/--yes or an interactive prompt).
confirm() {
  local answer
  [ "$FORCE" -eq 1 ] && return 0
  if [ "$DRY_RUN" -eq 1 ]; then
    dry "would ask: $1 (pass --force to approve non-interactively)"
    return 1
  fi
  if [ -t 0 ] && [ -t 2 ]; then
    printf '%s [y/N] ' "$1" >&2
    IFS= read -r answer || answer=""
    case "$answer" in y|Y|yes|YES|Yes) return 0 ;; esac
  fi
  return 1
}

# ---------------------------------------------------------------------------
# Backups
# ---------------------------------------------------------------------------
_new_backup_dir() {
  local base="$BACKUP_ROOT/$1" ts n=1 d
  ts=$(date -u +%Y%m%dT%H%M%SZ)
  mkdir -p "$base" || return 1
  while [ "$n" -le 999 ]; do
    d="$base/$ts-$(printf '%03d' "$n")"
    if mkdir "$d" 2>/dev/null; then printf '%s\n' "$d"; return 0; fi
    n=$((n + 1))
  done
  return 1
}

latest_backup() {
  [ -d "$BACKUP_ROOT/$1" ] || return 0
  # shellcheck disable=SC2012  # names are generated by us (timestamp-seq)
  ls -1 "$BACKUP_ROOT/$1" | LC_ALL=C sort | tail -n 1
}

prune_backups() {
  local base="$BACKUP_ROOT/$1" total excess
  [ -d "$base" ] || return 0
  # shellcheck disable=SC2012
  total=$(ls -1 "$base" | wc -l | tr -d ' ')
  excess=$((total - ES_MAX_BACKUPS))
  [ "$excess" -gt 0 ] || return 0
  # shellcheck disable=SC2012
  ls -1 "$base" | LC_ALL=C sort | head -n "$excess" | while IFS= read -r d; do
    rm -rf "${base:?}/$d"
  done
}

# Move the current target into a fresh backup dir, recording its manifest entry.
# Sets CUR_BACKUP.
_backup_current() {
  local name=$1 target=$2
  CUR_BACKUP=$(_new_backup_dir "$name") || { err "cannot create backup directory"; CUR_BACKUP=""; return 1; }
  printf '%s\n' "$(manifest_line "$name")" > "$CUR_BACKUP/manifest-entry.tsv" || return 1
  mv "$target" "$CUR_BACKUP/$name" || return 1
  return 0
}

# ---------------------------------------------------------------------------
# Rollback of the in-flight operation
# ---------------------------------------------------------------------------
_clear_current() {
  CUR_NAME=""; CUR_TARGET=""; CUR_STAGING=""; CUR_BACKUP=""; CUR_PLACED=0; CUR_PREV_LINE=""
}

_rollback() {
  local reason=$1
  err "$reason — rolling back '$CUR_NAME'"
  [ -n "$CUR_STAGING" ] && rm -rf "$CUR_STAGING"
  if [ "$CUR_PLACED" -eq 1 ] && [ -n "$CUR_TARGET" ]; then
    rm -rf "$CUR_TARGET"
  fi
  if [ -n "$CUR_BACKUP" ] && { [ -e "$CUR_BACKUP/$CUR_NAME" ] || [ -L "$CUR_BACKUP/$CUR_NAME" ]; }; then
    if [ ! -e "$CUR_TARGET" ] && mv "$CUR_BACKUP/$CUR_NAME" "$CUR_TARGET"; then
      rm -rf "$CUR_BACKUP"
    else
      err "could not restore '$CUR_NAME'; the previous version is preserved at $CUR_BACKUP/$CUR_NAME"
    fi
  elif [ -n "$CUR_BACKUP" ]; then
    rm -rf "$CUR_BACKUP"
  fi
  _manifest_put "$CUR_NAME" "$CUR_PREV_LINE" || err "could not restore manifest entry for '$CUR_NAME'"
  log_action "rollback $CUR_NAME: $reason"
  _clear_current
}

# ---------------------------------------------------------------------------
# Core: stage, back up, swap, verify, record
# ---------------------------------------------------------------------------
_replace_skill() {
  local name=$1 src=$2 target=$3 src_hash=$4

  CUR_NAME=$name
  CUR_TARGET=$target
  CUR_PREV_LINE=$(manifest_line "$name")
  CUR_STAGING="$SKILLS_DIR/.es-staging-$name-$$"
  CUR_PLACED=0
  CUR_BACKUP=""

  rm -rf "$CUR_STAGING"
  if ! { mkdir -p "$CUR_STAGING" && cp -Rp "$src/." "$CUR_STAGING/" && _test_fail_point copy; }; then
    _rollback "copy failed"; return "$ES_ROLLED_BACK"
  fi
  if [ "$(skill_hash "$CUR_STAGING")" != "$src_hash" ]; then
    _rollback "staged copy does not match source"; return "$ES_ROLLED_BACK"
  fi
  if [ -e "$target" ] || [ -L "$target" ]; then
    if ! _backup_current "$name" "$target"; then
      _rollback "backup failed"; return "$ES_ROLLED_BACK"
    fi
  fi
  if ! { _test_fail_point swap && mv "$CUR_STAGING" "$target"; }; then
    _rollback "could not move new version into place"; return "$ES_ROLLED_BACK"
  fi
  CUR_STAGING=""
  CUR_PLACED=1
  if [ "$(skill_hash "$target")" != "$src_hash" ]; then
    _rollback "installed content verification failed"; return "$ES_ROLLED_BACK"
  fi
  if ! { _test_fail_point manifest && manifest_set "$name" "$src_hash"; }; then
    _rollback "could not update manifest"; return "$ES_ROLLED_BACK"
  fi
  [ -n "$CUR_BACKUP" ] && info "  backup: $CUR_BACKUP"
  _clear_current
  prune_backups "$name"
  return 0
}

# ---------------------------------------------------------------------------
# State of a skill
# ---------------------------------------------------------------------------
# Prints: not-installed | unmanaged | missing | modified | update-available | up-to-date | source-removed
skill_state() {
  local name=$1 target="$SKILLS_DIR/$1" mhash ihash shash
  if ! is_managed "$name"; then
    if [ -e "$target" ] || [ -L "$target" ]; then echo unmanaged; else echo not-installed; fi
    return 0
  fi
  if [ ! -d "$target" ] || [ -L "$target" ]; then echo missing; return 0; fi
  mhash=$(manifest_field "$name" 3)
  ihash=$(skill_hash "$target")
  if [ "$ihash" != "$mhash" ]; then echo modified; return 0; fi
  if [ ! -d "$ES_SOURCE_DIR/$name" ]; then echo source-removed; return 0; fi
  shash=$(skill_hash "$ES_SOURCE_DIR/$name")
  if [ "$shash" != "$mhash" ]; then echo update-available; else echo up-to-date; fi
}

# ---------------------------------------------------------------------------
# Operations
# ---------------------------------------------------------------------------
install_skill() {
  local name=$1 src target src_hash rc ihash mhash
  validate_source_skill "$name"; rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  src="$ES_SOURCE_DIR/$name"
  target="$SKILLS_DIR/$name"
  src_hash=$(skill_hash "$src")

  if is_managed "$name" && [ -d "$target" ] && [ ! -L "$target" ]; then
    ihash=$(skill_hash "$target")
    mhash=$(manifest_field "$name" 3)
    if [ "$ihash" = "$src_hash" ]; then
      if [ "$mhash" != "$src_hash" ]; then
        [ "$DRY_RUN" -eq 1 ] && { dry "would record '$name' in manifest"; return 0; }
        manifest_set "$name" "$src_hash" || return "$ES_ERR"
      fi
      ok "$name is already installed and up to date"
      return 0
    fi
    err "$name is already installed (managed) but differs from this release; run ./update.sh $name"
    return "$ES_CONFLICT"
  fi

  if ! is_managed "$name" && { [ -e "$target" ] || [ -L "$target" ]; }; then
    warn "$target exists and is not managed by enterprise-skills (personal skill?)"
    if ! confirm "Replace your existing '$name' skill? It will be backed up first."; then
      err "$name: not replacing existing personal skill without approval (use --force to approve)"
      return "$ES_CONFLICT"
    fi
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    if [ -e "$target" ] || [ -L "$target" ]; then dry "would back up $target"; fi
    dry "would install $name ($REPO_VERSION, $GIT_REF) -> $target"
    return 0
  fi
  _replace_skill "$name" "$src" "$target" "$src_hash"; rc=$?
  if [ "$rc" -eq 0 ]; then
    ok "installed $name ($REPO_VERSION, $GIT_REF)"
    log_action "install $name $REPO_VERSION $GIT_REF $src_hash"
  fi
  return "$rc"
}

update_skill() {
  local name=$1 src target src_hash rc state
  if ! valid_name "$name"; then
    err "invalid skill name '$name'"; return "$ES_INVALID"
  fi
  if ! is_managed "$name"; then
    err "$name is not managed by enterprise-skills; use ./install.sh $name"
    return "$ES_CONFLICT"
  fi
  validate_source_skill "$name"; rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  src="$ES_SOURCE_DIR/$name"
  target="$SKILLS_DIR/$name"
  src_hash=$(skill_hash "$src")
  state=$(skill_state "$name")

  case "$state" in
    up-to-date)
      ok "$name is up to date"; return 0 ;;
    modified)
      warn "$name has local modifications since it was installed"
      if ! confirm "Discard local changes to '$name'? They will be backed up first."; then
        err "$name: locally modified; not updating without approval (use --force to approve)"
        return "$ES_CONFLICT"
      fi ;;
    missing)
      warn "$name is in the manifest but missing from $SKILLS_DIR; reinstalling" ;;
  esac

  if [ "$DRY_RUN" -eq 1 ]; then
    [ -e "$target" ] && dry "would back up $target"
    dry "would update $name to $REPO_VERSION ($GIT_REF)"
    return 0
  fi
  _replace_skill "$name" "$src" "$target" "$src_hash"; rc=$?
  if [ "$rc" -eq 0 ]; then
    ok "updated $name to $REPO_VERSION ($GIT_REF)"
    log_action "update $name $REPO_VERSION $GIT_REF $src_hash"
  fi
  return "$rc"
}

uninstall_skill() {
  local name=$1 target state
  if ! valid_name "$name"; then
    err "invalid skill name '$name'"; return "$ES_INVALID"
  fi
  target="$SKILLS_DIR/$name"
  if ! is_managed "$name"; then
    if [ -e "$target" ] || [ -L "$target" ]; then
      err "$name is not managed by enterprise-skills; refusing to remove a personal skill"
    else
      err "$name is not installed"
    fi
    return "$ES_CONFLICT"
  fi
  state=$(skill_state "$name")
  if [ "$state" = missing ]; then
    if [ "$DRY_RUN" -eq 1 ]; then dry "would remove stale manifest entry for $name"; return 0; fi
    manifest_remove "$name" || return "$ES_ERR"
    ok "$name was already removed; cleaned up manifest entry"
    return 0
  fi
  if [ "$state" = modified ]; then
    warn "$name has local modifications"
    if ! confirm "Uninstall modified skill '$name'? It will be backed up first."; then
      err "$name: locally modified; not removing without approval (use --force to approve)"
      return "$ES_CONFLICT"
    fi
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    dry "would back up and remove $target"
    return 0
  fi
  CUR_NAME=$name; CUR_TARGET=$target; CUR_PREV_LINE=$(manifest_line "$name"); CUR_PLACED=0
  if ! _backup_current "$name" "$target"; then
    _rollback "backup failed"; return "$ES_ROLLED_BACK"
  fi
  if ! { _test_fail_point manifest && manifest_remove "$name"; }; then
    _rollback "could not update manifest"; return "$ES_ROLLED_BACK"
  fi
  info "  backup: $CUR_BACKUP"
  _clear_current
  prune_backups "$name"
  ok "uninstalled $name"
  log_action "uninstall $name"
  return 0
}

rollback_skill() {
  local name=$1 target latest bdir prev_line state
  if ! valid_name "$name"; then
    err "invalid skill name '$name'"; return "$ES_INVALID"
  fi
  target="$SKILLS_DIR/$name"
  latest=$(latest_backup "$name")
  if [ -z "$latest" ]; then
    err "no backup found for $name"; return "$ES_ERR"
  fi
  bdir="$BACKUP_ROOT/$name/$latest"
  if [ ! -e "$bdir/$name" ] && [ ! -L "$bdir/$name" ]; then
    err "backup $bdir is incomplete"; return "$ES_ERR"
  fi
  prev_line=$(cat "$bdir/manifest-entry.tsv" 2>/dev/null || true)

  if [ -e "$target" ] || [ -L "$target" ]; then
    if ! is_managed "$name"; then
      err "$target is not managed by enterprise-skills; refusing to replace it"
      return "$ES_CONFLICT"
    fi
    state=$(skill_state "$name")
    if [ "$state" = modified ] && ! confirm "Discard local changes to '$name' and restore backup $latest?"; then
      err "$name: locally modified; not rolling back without approval (use --force)"
      return "$ES_CONFLICT"
    fi
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    dry "would restore $name from backup $latest"
    return 0
  fi

  CUR_NAME=$name; CUR_TARGET=$target; CUR_PREV_LINE=$(manifest_line "$name"); CUR_PLACED=0; CUR_BACKUP=""
  if [ -e "$target" ] || [ -L "$target" ]; then
    _backup_current "$name" "$target" || { _rollback "backup failed"; return "$ES_ROLLED_BACK"; }
  fi
  if ! mv "$bdir/$name" "$target"; then
    _rollback "could not restore backup"; return "$ES_ROLLED_BACK"
  fi
  CUR_PLACED=1
  if ! _manifest_put "$name" "$prev_line"; then
    # Put the backup back where it was before undoing our own change.
    mv "$target" "$bdir/$name" && CUR_PLACED=0
    _rollback "could not update manifest"; return "$ES_ROLLED_BACK"
  fi
  rm -rf "$bdir"
  _clear_current
  ok "rolled back $name to backup $latest"
  log_action "rollback $name to $latest"
  return 0
}

# ---------------------------------------------------------------------------
# Reporting
# ---------------------------------------------------------------------------
list_skills() {
  local name desc state any=0
  printf '%-24s %-18s %s\n' "SKILL" "STATE" "DESCRIPTION"
  for name in $(available_skills); do
    any=1
    if valid_name "$name" && [ -f "$ES_SOURCE_DIR/$name/SKILL.md" ]; then
      desc=$(frontmatter_field "$ES_SOURCE_DIR/$name/SKILL.md" description | cut -c1-70)
      state=$(skill_state "$name")
    else
      desc="(invalid skill)"; state="-"
    fi
    printf '%-24s %-18s %s\n' "$name" "$state" "$desc"
  done
  [ "$any" -eq 1 ] || info "(no skills available in $ES_SOURCE_DIR)"
}

show_status() {
  local name any=0
  info "Skills directory: $SKILLS_DIR"
  info "Manifest:         $MANIFEST"
  info "Source:           $ES_REPO_ROOT ($REPO_VERSION, $GIT_REF)"
  info ""
  printf '%-24s %-10s %-30s %-14s %s\n' "SKILL" "VERSION" "REF" "COMMIT" "STATE"
  for name in $(manifest_names); do
    any=1
    printf '%-24s %-10s %-30s %-14s %s\n' "$name" "$(manifest_field "$name" 2)" \
      "$(manifest_field "$name" 5)" "$(manifest_field "$name" 6 | cut -c1-12)" "$(skill_state "$name")"
  done
  [ "$any" -eq 1 ] || info "(no managed skills installed)"
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
ACTION=""
ALL=0
NAMES=""

es_add_name() {
  if ! valid_name "$1"; then
    die "$ES_INVALID" "invalid skill name '$1' (allowed: lowercase letters, digits, '-'; max 64 chars)"
  fi
  case " $NAMES " in *" $1 "*) return 0 ;; esac
  NAMES="${NAMES:+$NAMES }$1"
}

# es_parse_args <allowed-actions> <args...>
# allowed-actions is a space-separated list of: list status rollback all
es_parse_args() {
  local allowed=$1 end=0
  shift
  while [ $# -gt 0 ]; do
    if [ "$end" -eq 1 ]; then es_add_name "$1"; shift; continue; fi
    case "$1" in
      -h|--help)    es_usage; exit 0 ;;
      -V|--version) cat "$ES_REPO_ROOT/VERSION" 2>/dev/null || echo unknown; exit 0 ;;
      -n|--dry-run) DRY_RUN=1 ;;
      -f|--force|-y|--yes) FORCE=1 ;;
      --require-tag) REQUIRE_TAG=1 ;;
      --all)      _es_allow all "$allowed" "$1"; ALL=1 ;;
      --list)     _es_allow list "$allowed" "$1"; _es_set_action list ;;
      --status)   _es_allow status "$allowed" "$1"; _es_set_action status ;;
      --rollback) _es_allow rollback "$allowed" "$1"; _es_set_action rollback ;;
      --) end=1 ;;
      -*) err "unknown option: $1"; es_usage >&2; exit "$ES_USAGE" ;;
      *)  es_add_name "$1" ;;
    esac
    shift
  done
  if [ -z "$ACTION" ]; then ACTION=run; fi
  case "$ACTION" in
    list|status)
      if [ -n "$NAMES" ] || [ "$ALL" -eq 1 ]; then
        die "$ES_USAGE" "--$ACTION does not take skill names"
      fi ;;
    rollback)
      [ "$ALL" -eq 0 ] || die "$ES_USAGE" "--rollback does not support --all"
      [ -n "$NAMES" ] || die "$ES_USAGE" "--rollback requires a skill name" ;;
    run)
      if [ -n "$NAMES" ] && [ "$ALL" -eq 1 ]; then die "$ES_USAGE" "use either --all or skill names, not both"; fi
      if [ -z "$NAMES" ] && [ "$ALL" -eq 0 ]; then err "no skills specified"; es_usage >&2; exit "$ES_USAGE"; fi ;;
  esac
}

_es_allow() {
  case " $2 " in *" $1 "*) return 0 ;; esac
  err "option $3 is not supported by this command"; es_usage >&2; exit "$ES_USAGE"
}

_es_set_action() {
  if [ -n "$ACTION" ] && [ "$ACTION" != "$1" ]; then die "$ES_USAGE" "conflicting options: --$ACTION and --$1"; fi
  ACTION=$1
}

# Run <fn> for every name, aggregating the most severe exit code.
es_for_each() {
  local fn=$1 names=$2 name rc final=0
  for name in $names; do
    "$fn" "$name"; rc=$?
    [ "$rc" -gt "$final" ] && final=$rc
  done
  return "$final"
}
