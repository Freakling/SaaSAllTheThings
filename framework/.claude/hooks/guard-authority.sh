#!/usr/bin/env bash
# SaaSAllTheThings authority guard · Claude Code PreToolUse hook on Edit, Write, MultiEdit and NotebookEdit ·
# framework-owned: replaced on upgrade.
#
# The architecture is framework-owned, and only the human accepts an ADR (.satt/rules.md ›
# Who decides). For those this hook doesn't block: it makes Claude Code ask the human to confirm
# when the assistant is about to
#   - edit a framework-owned file: .satt/, the check and its stack profiles, the records gate, the prototype script,
#     the git hooks, these hooks, or the OpenClaw plugin, which holds copies of them;
#   - write "Status: accepted" into an ADR in adr/.
# In a prototype it blocks, rather than asks, an edit to the git hooks, the guard (.claude/, .openclaw/), tools/prototype.sh,
# tools/setup-clone.sh, the scan (tools/check.sh, tools/archcheck.awk, tools/check.cfg), adr/ and .gitattributes.
# It blocks any write into director/ at the project root, the director's own workspace, screen
# drawings included (.satt/rules.md › Protected space).
# It blocks a write to .git, the folder or a worktree's file, in this repository or another: the commit hooks in it are
# the commit gate, and its config can turn them off. .git/info/exclude passes (ONBOARDING.md writes it).
# The records (.satt/rules.md › Who decides), which the commit gate, tools/records.sh, guards too:
#   - a write under .satt/state/records/, the human's approvals, in this checkout or another, is always blocked;
#   - a write to the PRD, to the decisions or to an ADR in adr/ whose status on disk isn't proposed is blocked from a
#     subagent (its input has an agent_id), and otherwise unless an approval of the human's no commit has used yet has
#     lines for that file (bash tools/records.sh open <path>). An ADR that is still proposed, or new, is a draft: anyone
#     may edit it, and a write that gives it the status accepted, in its own words or by the word an edit replaces, asks,
#     as above (a subagent is refused).
# Without record-paths.sh beside it, which reads the paths, it refuses every write but one that puts that file back.
# The PRD and the decisions are the [records] prd and decisions paths of the working copy's tools/check.cfg, the
# defaults (product/prd.md and product/decisions.md) always, and, while tools/check.cfg differs from the last commit,
# also the last commit's, which the record watch saves (.satt/state/records/claude/head-check.cfg): the commit gate
# reads the last commit's, so moving a path in an uncommitted tools/check.cfg doesn't unguard the file it named. For
# these the path is read by record-paths.sh, as the record watch reads it. On Windows a path below the project with a
# stream (a : after the drive) or an 8.3 short name (~1) is refused, whatever it names.
# It pattern-matches the tool input, so it's a strong safety net, not a guarantee. It starts no
# other processes, except one records.sh run for a write to the PRD, the decisions or an ADR that isn't a draft.

set -f   # no globbing of the path
case "${BASH_SOURCE[0]}" in */*) here="${BASH_SOURCE[0]%/*}" ;; *) here=. ;; esac
IFS= read -r -d '' input || true
re='"(file_path|notebook_path)"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
[[ $input =~ $re ]] || exit 0
path="${BASH_REMATCH[2]}"
json_path="$path"
path="${path//\\\\//}"   # JSON-escaped Windows separators (\\) to /

# The path from the project root: C:/x, C:\x and /c/x spell one Windows folder, in any case.
same_form() { # same_form <path>: / separators, a drive as c:/, no ./ or trailing /
  local p="${1//\\//}"
  case "$p" in /[A-Za-z]/*|/[A-Za-z]) p="${p:1:1}:${p:2}" ;; esac
  p="${p#./}"; p="${p%/}"
  REPLY="$p"
}
same_form "$path"; rel="$REPLY"
if [ -n "${CLAUDE_PROJECT_DIR:-}" ]; then
  same_form "$CLAUDE_PROJECT_DIR"; root="$REPLY"
  shopt -s nocasematch
  [[ $rel == "$root"/* ]] && rel="${rel:${#root}+1}"
  shopt -u nocasematch
fi
# A path that climbs (/..) and names director/ is blocked too, wherever it starts.
[[ "/$rel/" == */../* && "/$rel/" == */director/* ]] && rel="director/"
case "$rel" in
  director|director/*)
    echo "SaaSAllTheThings: blocked: director/ is the director's own workspace (screen drawings, mockups, notes). Read files there for context; never write to them." >&2
    exit 2 ;;
esac

refuse() { echo "SaaSAllTheThings: blocked: $1" >&2; exit 2; }
agent=0; agent_re='"agent_id"[[:space:]]*:[[:space:]]*"'
[[ $input =~ $agent_re ]] && agent=1
status_re='Status[*_[:space:]]*:[*_[:space:]]*[Aa]ccepted'

# draft <ADR file>: whether it is only proposed, by the rule of tools/records.sh (draft): it has a Status line, and each
# one it has says proposed.
draft() {
  local line any=1 st_re='^[[:blank:]>*_-]*Status[*_[:blank:]]*:(.*)$' v
  while IFS= read -r line || [ -n "$line" ]; do
    [[ $line =~ $st_re ]] || continue
    v="${BASH_REMATCH[1]//[*_[:space:]]/}"
    case "$v" in [Pp][Rr][Oo][Pp][Oo][Ss][Ee][Dd]) any=0 ;; *) return 1 ;; esac
  done < "$1"
  return "$any"
}

# edited: text, the ADR on disk as an Edit or MultiEdit of this input would leave it, to see the status a change of one word
# makes (proposed to accepted). The strings' JSON escapes are read but for \uXXXX.
edited() {
  local s="$input" nl=$'\n' cr=$'\r' tab=$'\t' old new out all
  local re='"old_string"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"[[:space:]]*,[[:space:]]*"new_string"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"([[:space:]]*,[[:space:]]*"replace_all"[[:space:]]*:[[:space:]]*true)?'
  text=""
  IFS= read -r -d '' text < "$1" || true
  text="${text//$cr/}"
  while [[ $s =~ $re ]]; do
    s="${s#*"${BASH_REMATCH[0]}"}"; all="${BASH_REMATCH[5]}"
    unjson "${BASH_REMATCH[1]}" old
    unjson "${BASH_REMATCH[3]}" new   # unjson matches no regex, so BASH_REMATCH still holds
    [[ -n $old && $text == *"$old"* ]] || continue
    out="${text%%"$old"*}$new"; text="${text#*"$old"}"
    if [ -n "$all" ]; then
      while [[ $text == *"$old"* ]]; do out="$out${text%%"$old"*}$new"; text="${text#*"$old"}"; done
    fi
    text="$out$text"
  done
}
unjson() { # unjson <JSON string body> <variable>
  local u="$1" o="" c
  while [[ $u == *\\* ]]; do
    o="$o${u%%\\*}"; u="${u#*\\}"; c="${u:0:1}"; u="${u:1}"
    case $c in n) o="$o$nl" ;; t) o="$o$tab" ;; r) ;; *) o="$o$c" ;; esac
  done
  printf -v "$2" '%s' "$o$u"
}
accepts=0   # whether the write gives an ADR the accepted status: in its own words, or (below) in what it leaves in a draft
[[ $input =~ $status_re ]] && accepts=1

if [ ! -f "$here/record-paths.sh" ]; then
  case "/$path" in
    */.claude/hooks/record-paths.sh) ;;   # putting it back goes on to the question below
    *) refuse "record-paths.sh is missing beside this hook, so it can't tell which files are the records or .git. Put the file back first: 'git checkout HEAD -- .claude/hooks/record-paths.sh' (or upgrade SaaSAllTheThings, which installs it again)." ;;
  esac
else
  . "$here/record-paths.sh"
  rp_target "$json_path"
  rp_plain || refuse "on Windows, write a path in its plain form: one with a stream (a : after the drive) or a short name (~1) can name a file the guard can't see."
  case "$resolved/" in
    */.[Gg][Ii][Tt]/info/exclude/) ;;
    */.[Gg][Ii][Tt]/*|*/.[Gg][Ii][Tt]:*|*/[Gg][Ii][Tt]~[0-9]*)
      refuse ".git holds the commit hooks and git's settings, so no tool writes there. 'bash tools/setup-clone.sh' installs the hooks; for anything else, ask the human." ;;
  esac
  [ "$rp_nocase" -eq 1 ] && shopt -s nocasematch
  case "$resolved/" in   # in any checkout: another worktree's approvals are the human's too
    */.[Ss][Aa][Tt][Tt]/[Ss][Tt][Aa][Tt][Ee]/[Rr][Ee][Cc][Oo][Rr][Dd][Ss]/*|*/[Ss][Aa][Tt][Tt]~[0-9]*/[Ss][Tt][Aa][Tt][Ee]/[Rr][Ee][Cc][Oo][Rr][Dd][Ss]/*)
      refuse ".satt/state/records/ holds the human's approvals, and no tool writes there. 'bash tools/records.sh status' says what it holds." ;;
  esac
  rp_cfg "$root/tools/check.cfg" w_
  h_prd="$w_prd"; h_decisions="$w_decisions"
  [ -f "$root/.satt/state/records/claude/head-check.cfg" ] && rp_cfg "$root/.satt/state/records/claude/head-check.cfg" h_
  rec=""; adr=0
  case "$resolved" in
    "$root/$h_prd") rec="$h_prd" ;;
    "$root/$h_decisions") rec="$h_decisions" ;;
    "$root/$w_prd") rec="$w_prd" ;;
    "$root/$w_decisions") rec="$w_decisions" ;;
    "$root/product/prd.md") rec=product/prd.md ;;              # the defaults, always: a tools/check.cfg changed where the
    "$root/product/decisions.md") rec=product/decisions.md ;;  # record watch didn't see it can't unguard them
    "$root"/[Aa][Dd][Rr]/*/*) ;;
    "$root"/[Aa][Dd][Rr]/[Aa][Dd][Rr]-*.[Mm][Dd])
      adr=1 ;;
  esac
  shopt -u nocasematch
  # The status is read with nocasematch off, as records.sh reads it: a line status: 201 in a sample isn't the ADR's.
  if [ "$adr" -eq 1 ] && [ -f "$resolved" ]; then
    if ! draft "$resolved"; then rec="${resolved:${#root}+1}"
    elif [ "$accepts" -eq 0 ]; then
      edited "$resolved"
      [[ $text =~ $status_re ]] && accepts=1
    fi
  fi
  # In a prototype an ADR is refused below, with the prototype's own reason.
  [ "$adr" -eq 1 ] && [ -f "$root/PROTOTYPE.md" ] && [ -f "$root/.git" ] && rec=""
  if [ "$agent" -eq 1 ]; then
    [ "$adr" -eq 1 ] && [ -z "$rec" ] && [ "$accepts" -eq 1 ] && rec="an ADR's accepted status"
    [ -n "$rec" ] && refuse "a subagent never writes $rec. Report the text you'd write to the session that started you; the human approves it there."
  fi
  if [ -n "$rec" ] && [ -f "$root/tools/records.sh" ]; then
    bash "$root/tools/records.sh" open "$rec" >/dev/null 2>&1 \
      || refuse "no approval of the human's covers a change to $rec. Register the lines as a summary with 'bash tools/records.sh summary <file>', show the human its lines word for word with its id, and write them once they approve it (.satt/rules.md › Who decides)."
  fi
fi

ask() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}\n' "$1"
  exit 0
}

# In a prototype (PROTOTYPE.md beside a .git file, the test guard-commands.sh reads with builtins) the hooks, the
# guard, the scan and the files that excuse a finding are refused rather than asked: a prototype has no review to
# catch a change to them, and the harvest in the main session names any that differ from main's.
root="${CLAUDE_PROJECT_DIR:-$PWD}"
if [ -f "$root/PROTOTYPE.md" ] && [ -f "$root/.git" ]; then
  case "/$path" in
    */.githooks/*|*/.claude/*|*/.openclaw/*|*/tools/prototype.sh|*/tools/setup-clone.sh|*/tools/check.sh|*/tools/archcheck.awk|*/tools/check.cfg|*/adr/*|*/.gitattributes)
      echo "SaaSAllTheThings: blocked: in a prototype, the hooks, the guard, the scan and the files that excuse a finding stay main's, and a prototype can't change them. Make the change on main, in the main session (.satt/procedures/prototype.md)." >&2
      exit 2 ;;
  esac
fi

case "/$path" in
  */.satt/state/*) exit 0 ;;
  */.satt/*|*/tools/check.sh|*/tools/records.sh|*/tools/archcheck.awk|*/tools/cfg.sh|*/tools/setup-clone.sh|*/tools/prototype.sh|*/tools/stacks/*|*/.githooks/*|*/.claude/hooks/*|*/.openclaw/plugin/*)
    ask "SaaSAllTheThings: this file is framework-owned, and holds the architecture's authority. Change it upstream in SaaSAllTheThings, or record a deviation as an ADR. Approve only if you mean to diverge locally." ;;
esac
case "/$path" in
  */adr/ADR-*)
    [ "$accepts" -eq 1 ] && ask "SaaSAllTheThings: only the human accepts an ADR. Approve only if you have accepted it." ;;
esac
exit 0
