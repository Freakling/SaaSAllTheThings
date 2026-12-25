#!/usr/bin/env bash
# SaaSAllTheThings installer: installs the workflow into an app's repository, or upgrades it.
#
#   bash /path/to/SaaSAllTheThings/install.sh [--tools claude,openclaw|none] [--force] [project folder]
#   bash /path/to/SaaSAllTheThings/install.sh --detect [project folder]
#   bash /path/to/SaaSAllTheThings/install.sh --director|--director-ui [project folder]
#
# The project folder defaults to the current one and must be the root of a git repository
# (--force skips that check). --tools picks the assistant adapters: `claude` (the default), `openclaw`,
# both with a comma between them, or `none` for the tool-neutral core only. An upgrade without it keeps
# the choice of the earlier install. --detect installs nothing: it says which assistants it finds here.
# --director installs nothing either: it makes director/, the human's folder, and its README.md where they are
# missing (--director-ui: director/ui/ too), and never changes or removes anything there. Onboarding runs it,
# since the guards refuse an assistant's own writes in director/.
#
# - framework/ is framework-owned and is copied on every run. A file you changed locally stays as
#   it is. If this version changes that file too, the new version is written next to it as
#   <file>.satt-new for you to merge.
# - project/ holds project-owned seeds, copied only when missing. They're yours from then on.
# - Framework files an earlier version installed but this one no longer ships are deleted, unless
#   you changed them.
# - .gitignore and .gitattributes get the lines SaaSAllTheThings needs.
# - What was installed is recorded in .satt/manifest (commit it). An install from a source with
#   unreleased changes (an Unreleased section in its CHANGELOG.md) says so there and when it's done.
# Nothing is committed. Review with `git status` and `git diff`, then follow ONBOARDING.md.
#
# Adapter files are the assistant's own paths: `.claude/` and `CLAUDE.md` for Claude Code, `.openclaw/` and
# `.agents/skills/` for OpenClaw. The skills have one source, framework/.claude/skills: the installer copies
# them to `.agents/skills`, where OpenClaw finds them. The guards have one source too, framework/.claude/hooks:
# the OpenClaw plugin gets copies in `.openclaw/plugin/guards`, and of the agents in `.openclaw/plugin/roles`.
# To add another assistant, add its files under framework/ and project/, its name to known_tools and its paths
# to list_files.
# Every file is hashed with one git call and the plan is made in one awk pass, because starting
# processes is slow on Windows.

set -eu

FIND=find; [ -x /usr/bin/find ] && FIND=/usr/bin/find   # not Windows' find.exe
SORT=sort; [ -x /usr/bin/sort ] && SORT=/usr/bin/sort   # not Windows' sort.exe
TAR=tar;   [ -x /usr/bin/tar ] && TAR=/usr/bin/tar      # not Windows' tar.exe
tab="$(printf '\t')"
nl='
'
known_tools="claude openclaw"

tools=""; force=0; target="."; detect=0; director=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --tools)
      [ "$#" -gt 1 ] || { echo "install: --tools needs a value (known: $known_tools, none)" >&2; exit 1; }
      tools="$2"; shift 2 ;;
    --tools=*) tools="${1#--tools=}"; shift ;;
    --force) force=1; shift ;;
    --detect) detect=1; shift ;;
    --director) director="${director:-folder}"; shift ;;
    --director-ui) director=ui; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) target="$1"; shift ;;
  esac
done

src="$(cd "$(dirname "$0")" && pwd)"
dest="$(cd "$target" && pwd)"
if [ "$detect" -eq 1 ]; then
  # One line per assistant: its name, yes or no, and what says so. Onboarding shows it to the human to confirm.
  found() { # found <name> <program> <the user's folder for it> <paths in the project...>
    _name="$1"; _program="$2"; _home="$3"; shift 3; _why=""
    command -v "$_program" >/dev/null 2>&1 && _why="$_program is installed"
    [ -d "$_home" ] && _why="${_why:+$_why, }$_home exists"
    for _p in "$@"; do [ -e "$dest/$_p" ] && _why="${_why:+$_why, }the project has $_p"; done
    if [ -n "$_why" ]; then echo "$_name: yes ($_why)"; else echo "$_name: no"; fi
  }
  found claude claude "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" .claude CLAUDE.md
  found openclaw openclaw "${OPENCLAW_STATE_DIR:-$HOME/.openclaw}" .openclaw .agents/skills
  exit 0
fi
if [ "$src" = "$dest" ]; then
  echo "install: give the app's folder, not the SaaSAllTheThings folder." >&2
  exit 1
fi
if [ -n "$director" ]; then
  # Only what is missing is made: whatever is there, a link included, stays as it is.
  made=""
  if [ ! -e "$dest/director" ] && [ ! -L "$dest/director" ]; then mkdir "$dest/director"; made="$made director/"; fi
  [ -d "$dest/director" ] || { echo "install: $dest/director is not a folder, so nothing was made there." >&2; exit 1; }
  if [ ! -e "$dest/director/README.md" ] && [ ! -L "$dest/director/README.md" ]; then
    printf '%s\n' '# director/' '' \
      'This is your own workspace: screen drawings, mockups, brand assets, notes and third-party API specs.' \
      'The AI assistant reads files here for context, and never creates, changes or deletes anything in it.' > "$dest/director/README.md"
    made="$made director/README.md"
  fi
  if [ "$director" = ui ] && [ ! -e "$dest/director/ui" ] && [ ! -L "$dest/director/ui" ]; then
    mkdir "$dest/director/ui"; made="$made director/ui/"
  fi
  if [ -n "$made" ]; then echo "SaaSAllTheThings made in $dest:$made"; else echo "SaaSAllTheThings made nothing in $dest: director/ is already there."; fi
  exit 0
fi
command -v git >/dev/null 2>&1 || { echo "install: git is required." >&2; exit 1; }
if [ "$force" -eq 0 ]; then
  # Ask git rather than compare paths: on Windows one folder has several spellings (/tmp, C:/…).
  if ! prefix="$(git -C "$dest" rev-parse --show-prefix 2>/dev/null)"; then
    echo "install: $dest isn't a git repository. Run 'git init' there first (or pass --force)." >&2
    exit 1
  fi
  if [ -n "$prefix" ]; then
    echo "install: $dest is inside a git repository, not at its root. Install at the root (or pass --force)." >&2
    exit 1
  fi
fi
if grep -rlq "$(printf '\r')" "$src/framework" "$src/project" 2>/dev/null; then
  echo "install: the framework's files have CRLF line endings. Check the folder out again with LF" >&2
  echo "         (its .gitattributes asks for LF), or convert them, then rerun." >&2
  exit 1
fi

version="$(tr -d '\r\n' < "$src/VERSION")"
# The source's commit, when the source is a git checkout of its own: not a release zip, and not a
# folder that sits inside another repository (git would report that repository's commit).
src_prefix="$(git -C "$src" rev-parse --show-prefix 2>/dev/null)" || src_prefix="?"
commit=""
if [ -z "$src_prefix" ]; then
  commit="$(git -C "$src" rev-parse --short HEAD 2>/dev/null)" || commit=""
fi
# Unreleased: CHANGELOG.md has a `## Unreleased` heading with at least one non-blank line before the
# next `## ` heading. The repo writes the heading that way; CRs are ignored.
unreleased=0
if [ -f "$src/CHANGELOG.md" ]; then
  unreleased="$(awk '
    { sub(/\r$/, "") }
    /^## Unreleased[ \t]*$/ { inside = 1; next }
    /^## / { inside = 0 }
    inside && /[^ \t]/ { found = 1 }
    END { print found + 0 }
  ' "$src/CHANGELOG.md")" || unreleased=0
fi
label="$version"
if [ "$unreleased" = 1 ]; then
  label="$version + unreleased"
  if [ -n "$commit" ]; then label="$label ($commit)"; fi
fi
manifest_rel=".satt/manifest"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

: > "$tmp/old"
old_version=""; old_tools=""
if [ -f "$dest/$manifest_rel" ]; then
  tr -d '\r' < "$dest/$manifest_rel" > "$tmp/manifest"
  old_version="$(sed -n 's/^# saasallthethings //p' "$tmp/manifest" | head -n 1)"
  old_version="${old_version% + unreleased*}"   # an unreleased install records "<version> + unreleased (<commit>)"
  old_tools="$(sed -n 's/^# tools //p' "$tmp/manifest" | head -n 1)"
  grep -v '^#' "$tmp/manifest" > "$tmp/old" || true
fi
[ -n "$tools" ] || tools="${old_tools:-claude}"
tools="$(printf '%s' "$tools" | tr ',' ' ')"
for tool in $tools; do
  case " $known_tools none " in *" $tool "*) ;; *) echo "install: unknown tool '$tool' (known: $known_tools, none)" >&2; exit 1 ;; esac
done
case " $tools " in
  "  ") echo "install: --tools needs a value (known: $known_tools, none)" >&2; exit 1 ;;
  " none ") ;;
  *" none "*) echo "install: 'none' can't be combined with another tool" >&2; exit 1 ;;
esac
has_tool() { case " $tools " in *" $1 "*) return 0 ;; esac; return 1; }

# list_files <folder>: its files, keeping the core and the chosen adapters only.
list_files() {
  local path tool
  (cd "$1" && "$FIND" . -type f | sed 's|^\./||' | LC_ALL=C "$SORT") | while IFS= read -r path; do
    case "$path" in   # adapter_of: which tool a file belongs to
      .claude/*|CLAUDE.md) tool=claude ;;
      .openclaw/*|.agents/*) tool=openclaw ;;
      *) tool=core ;;
    esac
    case " core $tools " in *" $tool "*) printf '%s\n' "$path" ;; esac
  done
}
# hash_paths <folder> <file of relative paths> [filters] → "hash<TAB>path" lines, one git call.
# In the app, git's own filters apply, so a CRLF checkout (core.autocrlf) hashes like LF.
# Inside a git repository, --stdin-paths reads paths from the repository root, not the current
# folder, so the paths get the folder's prefix and git runs at the root. That covers the SaaSAllTheThings
# folder being a clone, or sitting inside the app.
hash_paths() {
  if [ -s "$2" ]; then
    local prefix top
    prefix="$(cd "$1" && git rev-parse --show-prefix 2>/dev/null)" || prefix=""
    top="$1"
    if [ -n "$prefix" ]; then top="$(cd "$1" && git rev-parse --show-toplevel)"; fi
    sed "s|^|$prefix|" "$2" > "$tmp/hash-input"
    if [ "${3:-}" = "filters" ]; then
      (cd "$top" && git hash-object --stdin-paths < "$tmp/hash-input") > "$tmp/hashes"
    else
      (cd "$top" && git hash-object --no-filters --stdin-paths < "$tmp/hash-input") > "$tmp/hashes"
    fi
    awk 'NR == FNR { hash[FNR] = $0; next } { print hash[FNR] "\t" $0 }' "$tmp/hashes" "$2"
  fi
}
# copy_list <from> <to> <file of relative paths>: one tar pipe for all of them. The sources are
# known to be LF (checked above), so a byte copy keeps them LF.
copy_list() {
  if [ -s "$3" ]; then
    (cd "$1" && "$TAR" -cf - -T "$3") | (cd "$2" && "$TAR" -xf -)
  fi
}

# --- plan -----------------------------------------------------------------------------------------
# What this version ships to this app: the core, the chosen adapters, and for OpenClaw a copy of the skills,
# the guards and the agents.
ship="$tmp/ship"
mkdir -p "$ship"
list_files "$src/framework" > "$tmp/paths"
copy_list "$src/framework" "$ship" "$tmp/paths"
if has_tool openclaw; then
  mkdir -p "$ship/.agents" "$ship/.openclaw/plugin/guards" "$ship/.openclaw/plugin/roles"
  cp -R "$src/framework/.claude/skills" "$ship/.agents/skills"
  for role in builder reviewer researcher; do
    cp "$src/framework/.claude/agents/$role.md" "$ship/.openclaw/plugin/roles/$role.md"
  done
  for guard in guard-commands.sh guard-authority.sh record-approval.sh record-paths.sh record-watch.sh; do
    cp "$src/framework/.claude/hooks/$guard" "$ship/.openclaw/plugin/guards/$guard"
  done
  list_files "$ship" > "$tmp/paths"
fi
hash_paths "$ship" "$tmp/paths" > "$tmp/new"

# What's in the project now, for every path the old or new version ships.
awk -F'\t' '$2 != "" && !seen[$2]++ { print $2 }' "$tmp/new" "$tmp/old" \
  | (cd "$dest" && while IFS= read -r path; do [ -f "$path" ] && printf '%s\n' "$path"; done) > "$tmp/present" || true
hash_paths "$dest" "$tmp/present" filters > "$tmp/current"

# new      not in the project yet
# same     already this version
# update   unchanged since the last install: replace it
# keep     changed locally, but this version doesn't change it either: leave it
# conflict changed locally and changed in this version: write <file>.satt-new
# remove / left   no longer shipped: delete it if unchanged, otherwise leave it
awk -F'\t' -v OFS='\t' '
  FILENAME == ARGV[1] { old[$2] = $1; next }
  FILENAME == ARGV[2] { current[$2] = $1; next }
  {
    shipped[$2] = 1
    if (!($2 in current)) print "new", $2
    else if (current[$2] == $1) print "same", $2
    else if (($2 in old) && current[$2] == old[$2]) print "update", $2
    else if (($2 in old) && old[$2] == $1) print "keep", $2
    else print "conflict", $2
  }
  END {
    for (path in old)
      if (!(path in shipped) && (path in current)) print (current[path] == old[path] ? "remove" : "left"), path
  }
' "$tmp/old" "$tmp/current" "$tmp/new" > "$tmp/plan"

# --- framework-owned files ------------------------------------------------------------------------
new_count=0; updated_count=0; same_count=0
conflicts=""; kept_local=""; removed=""; left=""; seeded=""; kept=""
: > "$tmp/copy"
while IFS="$tab" read -r action rel; do
  case "$action" in
    new)      printf '%s\n' "$rel" >> "$tmp/copy"; new_count=$((new_count + 1)) ;;
    update)   printf '%s\n' "$rel" >> "$tmp/copy"; updated_count=$((updated_count + 1)) ;;
    same)     same_count=$((same_count + 1)) ;;
    keep)     kept_local="$kept_local$nl    $rel" ;;
    conflict) cp "$ship/$rel" "$dest/$rel.satt-new"; conflicts="$conflicts$nl    $rel" ;;
    remove)   rm -f "$dest/$rel"; removed="$removed$nl    $rel" ;;
    left)     left="$left$nl    $rel" ;;
  esac
done < "$tmp/plan"
copy_list "$ship" "$dest" "$tmp/copy"

mkdir -p "$dest/${manifest_rel%/*}"
# The first line says "+ unreleased" when the source has unreleased changes, and the # source line
# records the commit whenever it's known. Readers take the version from the first line, stripping
# " + unreleased (...)", and skip the other comment lines.
{ printf '# saasallthethings %s\n' "$label"
  if [ -n "$commit" ]; then printf '# source %s\n' "$commit"; fi
  printf '# tools %s\n' "$tools"; cat "$tmp/new"; } > "$dest/$manifest_rel"

# --- project-owned seeds --------------------------------------------------------------------------
: > "$tmp/seeds"
while IFS= read -r rel; do
  [ -n "$rel" ] || continue
  if [ -e "$dest/$rel" ]; then
    kept="$kept$nl    $rel"
  else
    printf '%s\n' "$rel" >> "$tmp/seeds"; seeded="$seeded$nl    $rel"
  fi
done <<EOF
$(list_files "$src/project")
EOF
copy_list "$src/project" "$dest" "$tmp/seeds"

# Scripts must be executable (git ignores a hook that isn't, on macOS and Linux).
set --
for file in "$dest"/tools/*.sh "$dest"/tools/stacks/*.sh "$dest"/.githooks/* "$dest"/.claude/hooks/*.sh; do
  if [ -f "$file" ]; then set -- "$@" "$file"; fi
done
if [ "$#" -gt 0 ]; then chmod +x "$@"; fi

# --- .gitignore / .gitattributes ------------------------------------------------------------------
ensure_lines() { # ensure_lines <file> <line>…
  local file="$1" line content added=0
  shift
  [ -f "$file" ] || : > "$file"
  content="$(tr -d '\r' < "$file")"
  for line in "$@"; do
    case "$nl$content$nl" in *"$nl$line$nl"*) continue ;; esac
    if [ "$added" -eq 0 ]; then
      if [ -s "$file" ] && [ -n "$(tail -c 1 "$file")" ]; then echo >> "$file"; fi
      echo "# SaaSAllTheThings" >> "$file"
      added=1
    fi
    echo "$line" >> "$file"
  done
}
# local.settings.json is the Functions host's per-machine settings file: it must never be committed.
# The stack's build output (bin/ and obj/ for .NET) is added by onboarding once the stack is known.
# Screen captures are regenerated on demand, and a test user's saved sign-in never leaves this machine.
ensure_lines "$dest/.gitignore" "/.satt/state/" "/.claude/settings.local.json" "*.satt-new" \
  "local.settings.json" "node_modules/" ".venv/" "__pycache__/" \
  "/product/ui/captures/" "/tools/ui/node_modules/" "/tools/ui/.auth/"
# LF everywhere SaaSAllTheThings writes: bash can't run CRLF scripts, and upgrades compare contents.
ensure_lines "$dest/.gitattributes" "*.sh text eol=lf" "/.githooks/** text eol=lf" "/.satt/** text eol=lf" \
  "/.claude/** text eol=lf" "/tools/archcheck.awk text eol=lf" "/validation/README.md text eol=lf" \
  "/tools/ui/** text eol=lf"
if has_tool openclaw; then
  ensure_lines "$dest/.gitattributes" "/.agents/skills/** text eol=lf" "/.openclaw/** text eol=lf"
fi

# --- report ---------------------------------------------------------------------------------------
if [ -z "$old_version" ]; then action="installed $version"
elif [ "$old_version" = "$version" ]; then action="$version reinstalled"
else action="upgraded from $old_version to $version"; fi
echo "SaaSAllTheThings $action in $dest (tools: $tools)"
echo "  framework files: $new_count new, $updated_count updated, $same_count unchanged"
if [ -n "$kept_local" ]; then echo "  kept your changes (this version doesn't change these files):$kept_local"; fi
if [ -n "$seeded" ]; then echo "  project files created:$seeded"; fi
if [ -n "$kept" ]; then echo "  project files kept (they already existed):$kept"; fi
if [ -n "$removed" ]; then echo "  removed (no longer part of SaaSAllTheThings):$removed"; fi
if [ -n "$left" ]; then echo "  no longer part of SaaSAllTheThings but changed locally, so left in place:$left"; fi
if [ -n "$conflicts" ]; then
  echo "  CONFLICTS: you changed these and so does this version. The new version is next to each as"
  echo "  <file>.satt-new; merge it, then delete it:$conflicts"
fi
if [ "$unreleased" = 1 ]; then
  echo "Installed $label: a development snapshot, not a release. The latest release is at https://github.com/Freakling/SaaSAllTheThings/releases."
fi
echo "Next: review with git status / git diff, then follow $src/ONBOARDING.md."
exit 0
