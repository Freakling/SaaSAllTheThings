#!/usr/bin/env bash
# SaaSAllTheThings self-test. It installs the framework into temporary copies of examples/order-desk and
# tests the installer, the architecture check, the command and authority guards, the Stop hook, the
# pre-commit hook and the records gate. Run it after every change to the framework.
#
#   bash selftest.sh
#
# Nothing here needs a toolchain except the last part: where the .NET SDK is installed, the
# example's full check (build and tests) runs too. KEEP=1 keeps the temporary folder.
# The /ui-design tests use Node when it's installed; the capture of the fixture web app also needs
# Playwright with Chromium, once: cd tests/ui-web && npm install && npx playwright install chromium
# (or SATT_PLAYWRIGHT=<a node_modules folder that has playwright>). Without them they're skipped.
# The OpenClaw plugin's tests need Node too, and no OpenClaw.

set -u
src="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
if [ "${KEEP:-0}" = "1" ]; then echo "keeping $work"; else trap 'rm -rf "$work"' EXIT; fi

passed=0; failed=0
ok()  { passed=$((passed + 1)); echo "  ok    $1"; }
bad() { failed=$((failed + 1)); echo "  FAIL  $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | tail -n 15 | sed 's/^/          /'; }
expect_status() { # <what> <expected> <actual> [output]
  if [ "$3" -eq "$2" ]; then ok "$1"; else bad "$1 (exit $3, expected $2)" "${4:-}"; fi
}
# Bash's own regex matching (ERE), because process starts are slow on Windows.
expect_output() { # <what> <extended regex> <output>
  if [[ $3 =~ $2 ]]; then ok "$1"; else bad "$1 (no match for /$2/)" "$3"; fi
}
expect_no_output() { # <what> <extended regex> <output>
  if [[ $3 =~ $2 ]]; then bad "$1 (unexpected /$2/)" "$3"; else ok "$1"; fi
}
# expect_line and expect_no_line read the output line by line (^ and $ are a line's), where expect_output reads it whole.
expect_line() { # <what> <extended regex> <output>
  if printf '%s\n' "$3" | grep -qE -- "$2"; then ok "$1"; else bad "$1 (no line matches /$2/)" "$3"; fi
}
expect_no_line() { # <what> <extended regex> <output>
  if printf '%s\n' "$3" | grep -qE -- "$2"; then bad "$1 (a line matches /$2/)" "$3"; else ok "$1"; fi
}
# put <file> <text>: write a file (and its folder) with builtins where possible.
put() { [[ $1 != */* ]] || [ -d "${1%/*}" ] || mkdir -p "${1%/*}"; printf '%s\n' "$2" > "$1"; }
# keep <file> / restore <file>: save a file's content in memory, then put it back (or delete it).
keep() { kept_file="$1"; kept_text=""; kept_existed=0; [ -f "$1" ] && { kept_existed=1; IFS= read -r -d '' kept_text < "$1"; }; return 0; }
restore() { if [ "$kept_existed" -eq 1 ]; then printf '%s' "$kept_text" > "$kept_file"; else rm -f "$kept_file"; fi; }
git_q() { git -c user.name=selftest -c user.email=selftest@localhost "$@"; }
hash_of() { git hash-object --stdin < "$1"; }
finish() {
  echo "selftest: $passed passed, $failed failed"
  [ "$failed" -eq 0 ]
  exit $?
}
new_repo() { # new_repo <folder>: an empty git repository with one commit
  mkdir -p "$1" && (cd "$1" && git init -q && git config core.autocrlf false && printf '# app\n' > README.md && git add -A && git_q commit -qm init)
}
# An SDK, not just the runtime host: a machine can have dotnet on its PATH with no SDK installed, and
# then `dotnet --list-sdks` prints nothing. Both .NET checks below use this one probe.
dotnet_sdk=0
if command -v dotnet >/dev/null 2>&1; then
  sdks="$(dotnet --list-sdks </dev/null 2>/dev/null)"
  [[ $sdks =~ [0-9]+\.[0-9]+ ]] && dotnet_sdk=1
fi

# --- framework files ----------------------------------------------------------------------------
echo "framework"
plugin_version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$src/.claude-plugin/plugin.json")"
[ "$plugin_version" = "$(tr -d '\r\n' < "$src/VERSION")" ] && ok "plugin.json version matches VERSION" \
  || bad "plugin.json version ($plugin_version) matches VERSION ($(cat "$src/VERSION"))"
version="$(tr -d '\r\n' < "$src/VERSION")"
pinned_ref="$(sed -n 's/.*"ref"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$src/.claude-plugin/marketplace.json")"
[ "$pinned_ref" = "v$version" ] && ok "the marketplace pins the plugin to the release v<VERSION>" \
  || bad "the marketplace pins the plugin to '$pinned_ref', VERSION is $version"
for skill in "$src"/skills/*/SKILL.md; do
  folder="${skill%/SKILL.md}"; folder="${folder##*/}"
  name=""; description=""; skill_version=""; branch=""; clones=0; angle=0; dashes=0
  while IFS= read -r line; do
    [ "$line" = "---" ] && { dashes=$((dashes + 1)); continue; }
    if [ "$dashes" -eq 1 ]; then
      case "$line" in *'<'*|*'>'*) angle=1 ;; esac
      case "$line" in name:\ *) name="${line#name: }" ;; description:\ *) description="${line#description: }" ;; *version:\ *) skill_version="${line##*version: }" ;; esac
    fi
    [[ $line =~ --branch[[:space:]]+v([0-9.]+) ]] && branch="${BASH_REMATCH[1]}"
    [[ $line =~ git.*[[:space:]]clone[[:space:]] ]] && clones=1
  done < "$skill"
  [[ $name =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] && [ "$name" = "$folder" ] && [[ ! $name =~ claude|anthropic ]] \
    && ok "the public skill $folder is named after its folder, in lowercase with hyphens" || bad "skill $folder is named '$name'"
  [ "$angle" -eq 0 ] && [ -n "$description" ] && [ "${#description}" -lt 1024 ] \
    && ok "its frontmatter has a description under 1024 characters and no < or >" || bad "skill $folder's frontmatter (description ${#description} characters, angle brackets: $angle)"
  if [ "$clones" -eq 1 ]; then
    [ "$skill_version" = "$version" ] && [ "$branch" = "$version" ] \
      && ok "its metadata.version and the release it clones match VERSION" || bad "skill $folder: version '$skill_version', clones v$branch, VERSION is $version"
  else
    [ "$skill_version" = "$version" ] && ok "its metadata.version matches VERSION" || bad "skill $folder: version '$skill_version', VERSION is $version"
  fi
done
out="$(bash "$src/bundle.sh" --check 2>&1)"; expect_status "the design-session skill's references/ match framework/.satt/ (bash bundle.sh)" 0 $? "$out"
cmp -s "$src/LICENSE" "$src/framework/.satt/LICENSE" && ok "the installed LICENSE copy matches LICENSE" \
  || bad "framework/.satt/LICENSE differs from LICENSE"
missing=""
for skill in "$src"/framework/.claude/skills/*/SKILL.md; do
  name="${skill%/SKILL.md}"; name="${name##*/}"
  if [ ! -f "$src/framework/.satt/procedures/$name.md" ]; then
    # Allow deprecated aliases that redirect to an existing procedure under a different name
    alt_proc=""
    while IFS= read -r line; do [[ $line =~ procedures/([a-z-]+)\.md ]] && alt_proc="${BASH_REMATCH[1]}" && break; done < "$skill"
    { [ -n "$alt_proc" ] && [ -f "$src/framework/.satt/procedures/$alt_proc.md" ]; } || missing="$missing $name"
  fi
  named=0
  while IFS= read -r line; do [ "$line" = "name: $name" ] && { named=1; break; }; done < "$skill"
  [ "$named" -eq 1 ] || missing="$missing $name(name)"
done
[ -z "$missing" ] && ok "every skill points to an existing procedure" || bad "skills without procedures:$missing"
missing=""
for procedure in "$src"/framework/.satt/procedures/*.md; do
  name="${procedure##*/}"; name="${name%.md}"
  case "$name" in build|review) continue ;; esac
  [ -f "$src/framework/.claude/skills/$name/SKILL.md" ] || missing="$missing $name"
done
[ -z "$missing" ] && ok "every procedure has a skill (except build and review, which are subagents)" || bad "procedures without skills:$missing"
# Every .md a rule, procedure or reference topic names: one awk pass prints "doc<TAB>ref" pairs.
missing=""
other=" mapping.md contract.md prd.md director-brief.md decisions.md user-stories.md as-built.md interpretations.md prd-before.md postmortem.md README.md TEMPLATE.md ONBOARDING.md CHANGELOG.md AGENTS.md CLAUDE.md TASKS.md TASKS-archive.md adr.md integration-contract.md "
while IFS="$(printf '\t')" read -r doc ref; do
  case "$ref" in
    reference/*) [ -f "$src/framework/.satt/$ref" ] || missing="$missing ${doc##*/}→$ref" ;;
    rules.md|tasks.md|research-domain.md) [ -f "$src/framework/.satt/$ref" ] || missing="$missing ${doc##*/}→$ref" ;;
    *) [ -f "$src/framework/.satt/procedures/$ref" ] && continue
       [ -f "$src/framework/.satt/reference/$ref" ] && continue
       [ -f "$src/framework/.satt/workshops/$ref" ] && continue
       [ -f "$src/framework/.satt/templates/$ref" ] && continue
       case "$other" in *" $ref "*) ;; *) missing="$missing ${doc##*/}→$ref" ;; esac ;;
  esac
done < <(awk '{ s = " " $0
    while (match(s, /[^A-Za-z0-9_.*-](reference\/)?[a-z-]+\.md/)) {
      r = substr(s, RSTART + 1, RLENGTH - 1); if (!seen[FILENAME, r]++) print FILENAME "\t" r; s = substr(s, RSTART + RLENGTH)
    } }' \
  "$src"/framework/.satt/rules.md "$src"/framework/.satt/procedures/*.md "$src"/framework/.satt/reference/*.md "$src"/framework/.satt/workshops/*.md \
  "$src"/project/TASKS.md "$src/ONBOARDING.md")
[ -z "$missing" ] && ok "rules, procedures and reference topics only point to files that exist" || bad "dangling references:$missing"
missing=""
for agent in "$src"/framework/.claude/agents/*.md; do
  procedure=""
  while IFS= read -r line; do
    [[ $line =~ \.satt/procedures/([a-z-]+\.md) ]] && { procedure="${BASH_REMATCH[1]}"; break; }
  done < "$agent"
  [ -n "$procedure" ] && [ -f "$src/framework/.satt/procedures/$procedure" ] || missing="$missing ${agent##*/}"
done
[ -z "$missing" ] && ok "every subagent points to an existing procedure" || bad "subagents without procedures:$missing"
# The research assistant: every piece exists and is wired in, and the researcher can read and search but not change anything.
missing=""
for file in framework/.satt/procedures/research.md framework/.satt/research-domain.md \
    framework/.claude/agents/researcher.md framework/.claude/skills/research/SKILL.md \
    project/product/research/README.md examples/order-desk/product/research/README.md; do
  [ -f "$src/$file" ] || missing="$missing $file"
done
[ -z "$missing" ] && ok "the research assistant's files exist" || bad "research assistant files missing:$missing"
researcher="$src/framework/.claude/agents/researcher.md"
settings="$src/framework/.claude/settings.json"
if [ "$(sed -n 's/^tools: //p' "$researcher" | tr -d '\r')" = "Read, Grep, Glob, WebSearch, WebFetch" ] \
    && grep -q '^model: inherit' "$researcher" \
    && awk '/"allow": *\[/ { s = "allow" } /"ask": *\[/ { s = "ask" } /"deny": *\[/ { s = "deny" }
        s == "allow" && /^ *"(WebSearch|WebFetch)",? *$/ { n++ }
        s != "allow" && /"(WebSearch|WebFetch)/ { other++ }
        END { exit !(n == 2 && other == 0) }' "$settings"; then
  ok "the researcher has read, search and fetch tools only, and settings.json allows web search and fetch"
else
  bad "researcher.md must have exactly the tools Read, Grep, Glob, WebSearch, WebFetch (no edit, write or shell), and only settings.json › allow lists WebSearch and WebFetch"
fi
wired=""
satt="$src/framework/.satt"
grep -q 'research-domain\.md' "$satt/procedures/research.md" || wired="$wired research.md>research-domain.md"
grep -q 'never go into a public search query' "$satt/procedures/research.md" || wired="$wired research.md(confidentiality)"
grep -q 'never accepts an ADR' "$satt/procedures/research.md" || wired="$wired research.md(never accepts an ADR)"
grep -q 'researcher' "$satt/procedures/next-task.md" && grep -q '^## Research items' "$satt/procedures/next-task.md" || wired="$wired next-task.md"
grep -q 'research\.md' "$satt/procedures/design.md" && grep -q 'product/research/' "$satt/procedures/design.md" || wired="$wired design.md"
grep -q 'research\.md' "$satt/procedures/architect.md" && grep -q 'product/research/' "$satt/procedures/architect.md" || wired="$wired architect.md"
grep -q 'R<n>' "$satt/tasks.md" && grep -q '^- \*\*Research\.\*\*' "$satt/tasks.md" || wired="$wired tasks.md"
grep -q 'research' "$satt/procedures/align.md" || wired="$wired align.md"
grep -q 'research\.md' "$satt/rules.md" && grep -q 'product/research/' "$satt/rules.md" || wired="$wired rules.md"
grep -q '/research' "$src/README.md" && grep -q '/research' "$src/ONBOARDING.md" || wired="$wired README.md/ONBOARDING.md"
grep -q '^\*\*Next IDs:\*\* T[0-9]* · B[0-9]* · R[0-9]*$' "$src/project/TASKS.md" || wired="$wired project/TASKS.md(Next IDs)"
grep -q '^\*\*Next IDs:\*\* T[0-9]* · B[0-9]* · R[0-9]*$' "$src/examples/order-desk/TASKS.md" || wired="$wired order-desk/TASKS.md(Next IDs)"
[ -z "$wired" ] && ok "the research assistant is wired into the procedures, the item format, the seeds and the docs" \
  || bad "the research assistant isn't wired into:$wired"
# Two sessions that build each get a worktree, and the rule says why (half-written files and shared build artefacts).
grep -q 'git worktree add' "$satt/rules.md" && grep -q 'half-written' "$satt/rules.md" && grep -q 'Stop hook' "$satt/rules.md"   && grep -q 'build artefacts' "$satt/rules.md" && grep -q 'two coding sessions' "$satt/rules.md"   && ok "the worktree rule for parallel building sessions is in the rules, with its reason"   || bad "the worktree rule for parallel building sessions is missing or doesn't say why (rules.md › Two sessions that build at once)"
# Every subagent launch sets its model explicitly from the mapping, so none inherits the session's model:
# next-task.md says so for the builder, the reviewer, the researcher and an escalated retry, and
# rules.md states the rule the launches apply.
launch=""
nt="$satt/procedures/next-task.md"
grep -qF 'Every subagent launch sets its model explicitly' "$nt" || launch="$launch launch-rule"
grep -qF "A launch never lets a subagent inherit the session's model" "$nt" || launch="$launch no-inherit"
grep -qF 'Where the mapping has no entry for the size, or model sizing is off, the launch passes the session model explicitly' "$nt" \
  || launch="$launch session-fallback"
grep -qF 'the builder, the reviewer (Review), the researcher (Research items) and an escalated retry' "$nt" || launch="$launch launches"
grep -qF 'Pass that model as `model: <id>`' "$nt" || launch="$launch builder-model"
grep -qF 'or in a subagent if your tool has them, with its model set as Build says' "$nt" || launch="$launch builder-other-tools"
grep -qF 'subagent, with its model set as Build says for the item' "$nt" || launch="$launch reviewer"
grep -qF 'in the foreground (`run_in_background: false`), with its model set as Build says' "$nt" || launch="$launch researcher"
grep -qF 'a subagent if your tool has them, with its model set as Build says.' "$nt" || launch="$launch research-other-tools"
grep -qF 'the model mapped to the new size, set on the launch as Build says' "$nt" || launch="$launch escalation"
grep -qF "rerun it once on the next size's model, set on the launch as Build says" "$nt" || launch="$launch research-escalation"
grep -qF 'If no entry exists for this size, use the session model' "$nt" && launch="$launch old-fallback"
grep -qF 'turn on model sizing' "$nt" && launch="$launch old-research"
grep -qF 'Every subagent launch sets its model explicitly' "$satt/rules.md" \
  && grep -qF 'A size with no entry, or model sizing off, passes the session model, also explicitly' "$satt/rules.md" \
  || launch="$launch rules.md"
grep -qF 'A size with no entry uses the session model.' "$satt/rules.md" && launch="$launch rules-old"
[ -z "$launch" ] && ok "every subagent launch sets its model explicitly, and next-task.md and rules.md say so" \
  || bad "the subagent model wording is missing or has drifted:$launch"
# The human-written product brief: the SaaS variant ships as a seed (and in the example), keeps the
# director's structure and adds the SaaS sections, and onboarding, the assessment and the README present it.
wired=""
for file in project/product/director-brief.md examples/order-desk/product/director-brief.md; do
  grep -q '^# Product Brief: \[App Name\]' "$src/$file" && grep -q '^## 1\. Executive Summary' "$src/$file" \
    && grep -q '^## 7\. Enterprise Architecture' "$src/$file" && grep -q '^\*\*Identity provider:\*\*\|^\* \*\*Identity provider:\*\*' "$src/$file" \
    && grep -q '^\* \*\*Data residency:\*\*' "$src/$file" && grep -q '^\* \*\*Hosting constraints:\*\*' "$src/$file" \
    && grep -q '^### Functional requirements' "$src/$file" && grep -q '^### Non-functional requirements' "$src/$file" \
    && grep -q '^## 9\. Security Requirements' "$src/$file" && grep -q '^## 10\. Control Frameworks' "$src/$file" \
    && grep -q 'security framework' "$src/$file" || wired="$wired $file"
done
cmp -s "$src/project/product/director-brief.md" "$src/examples/order-desk/product/director-brief.md" || wired="$wired example copy differs from the seed"
grep -q 'product/director-brief\.md' "$src/ONBOARDING.md" && grep -q '(from your document)' "$src/ONBOARDING.md" \
  && grep -q '(inferred, please confirm)' "$src/ONBOARDING.md" && grep -q 'alternative to the chat interview or an addition to it' "$src/ONBOARDING.md" \
  && grep -q 'sets the stage for later development' "$src/ONBOARDING.md" || wired="$wired ONBOARDING.md"
grep -q 'director-brief\.md' "$satt/procedures/assess.md" && grep -q '(from the brief)' "$satt/procedures/assess.md" \
  && grep -q 'director-brief\.md' "$src/skills/saas-assessment/SKILL.md" || wired="$wired assess.md, saas-assessment"
grep -q 'product/director-brief\.md' "$src/README.md" || wired="$wired README.md"
[ -z "$wired" ] && ok "the SaaS product brief template ships as a seed and in the example, and onboarding, the assessment and the README present it" \
  || bad "the SaaS product brief isn't wired into:$wired"
# The README's Start here step comes first in how-to-use, before the assessment and the install, and links the brief template
# at the release tag; the template's header carries the same link, so a copied file says where the latest one is.
brief_link="https://raw.githubusercontent.com/Freakling/SaaSAllTheThings/v$version/project/product/director-brief.md"
start_line="$(grep -n '^### Start here' "$src/README.md" | head -n 1 | cut -d: -f1)"
assess_line="$(grep -n '^### Assess first' "$src/README.md" | head -n 1 | cut -d: -f1)"
[ -n "$start_line" ] && [ -n "$assess_line" ] && [ "$start_line" -lt "$assess_line" ] \
  && grep -qF "$brief_link" "$src/README.md" && grep -qF "$brief_link" "$src/project/product/director-brief.md" \
  && grep -qF "$brief_link" "$src/examples/order-desk/product/director-brief.md" \
  && ok "the README's Start here step links the brief template at v$version, and the template's header carries the same link" \
  || bad "the README's Start here step or the template header doesn't link the brief at v$version"
# User stories: the seed and the example's file have the header line, the sections and stories in the story
# format, whose roles are listed under Roles (and in the example, are personas of its PRD); the item format,
# the TASKS.md seed and the example carry Stories:; the check.cfg seeds have the cadence; the PRD links the
# file; and the rules, the procedures, the workshops, the assessment, the settings, the skills and the docs
# name them. tools/stories.sh --due is tested under "user stories".
stories_seed="$src/project/product/user-stories.md"
stories_example="$src/examples/order-desk/product/user-stories.md"
# stories_faults <file> [prd]: what a user stories file gets wrong, read in one pass with builtins; nothing when it holds.
stories_faults() {
  local line section="" next="" faults="" ids="|" roles="|" values="|" stories="" story id r found
  local header=0 value=0 rolesec=0
  local next_re='^[*][*]Next ID:[*][*] US-([0-9]+) · [*][*]Last validated:[*][*] never$'
  local role_re='^- [*][*]([^*:]+)[*][*]$'
  local value_re='^- [*][*]([^*:]+):[*][*] .+'
  local persona_re='^- [*][*]([^*:]+)[*][*] [(]'
  local row_re='^[|] US-([0-9]+) [|] As an? (.+ I [^|]+, so [^|]+[.]) [|] ([0-9]{4}-[0-9]{2}-[0-9]{2}|unconfirmed) [|]$'
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in
      '## The value in one paragraph per role') section=value; value=1; continue ;;
      '## Roles') section=roles; rolesec=1; continue ;;
      '## '*) section=table; continue ;;
      '| ID | Story | Confirmed |') header=1; continue ;;
    esac
    if [[ $line =~ $next_re ]]; then next="${BASH_REMATCH[1]}"
    elif [ "$section" = roles ] && [[ $line =~ $role_re ]]; then roles="$roles${BASH_REMATCH[1]}|"
    elif [ "$section" = value ] && [[ $line =~ $value_re ]]; then values="$values${BASH_REMATCH[1]}|"
    elif [[ $line =~ $row_re ]]; then
      id="${BASH_REMATCH[1]}"
      case "$ids" in *"|$id|"*) faults="$faults US-$id(twice)" ;; esac
      ids="$ids$id|"; stories="$stories${BASH_REMATCH[2]}"$'\n'
    else
      case "$line" in '| US-'*) faults="$faults row(not | US-<n> | As a <role> I ..., so ... | <date> or unconfirmed |)" ;; esac
    fi
  done < "$1"
  [ -n "$next" ] || faults="$faults Next-ID-and-Last-validated"
  [ "$value" -eq 1 ] && [ "$rolesec" -eq 1 ] && [ "$header" -eq 1 ] && [ -n "$stories" ] || faults="$faults sections"
  local IFS='|'
  for id in ${ids#|}; do [ -n "$next" ] && [ "$id" -lt "$next" ] || faults="$faults US-$id(not below Next ID)"; done
  for r in ${roles#|}; do case "$values" in *"|$r|"*) ;; *) faults="$faults role($r has no value paragraph)" ;; esac; done
  if [ -n "${2:-}" ]; then
    local personas="|" in_personas=0
    while IFS= read -r line || [ -n "$line" ]; do
      line="${line%$'\r'}"
      case "$line" in '## Personas and Roles') in_personas=1; continue ;; '## '*) in_personas=0; continue ;; esac
      [ "$in_personas" -eq 1 ] && [[ $line =~ $persona_re ]] && personas="$personas${BASH_REMATCH[1]}|"
    done < "$2"
    for r in ${roles#|}; do case "$personas" in *"|$r|"*) ;; *) faults="$faults role($r isn't a persona in the PRD)" ;; esac; done
  fi
  IFS=$'\n'
  shopt -s nocasematch
  for story in $stories; do
    found=0
    local IFS='|'
    for r in ${roles#|}; do [[ $story == "$r I "* ]] && { found=1; break; }; done
    IFS=$'\n'
    [ "$found" -eq 1 ] || faults="$faults story(its role isn't under Roles: ${story%% I *})"
  done
  shopt -u nocasematch
  printf '%s' "$faults"
}
wired=""
[ -f "$stories_seed" ] && [ -f "$stories_example" ] && [ -f "$src/framework/tools/stories.sh" ] || wired="$wired files"
grep -q '^# User stories: {{PROJECT_NAME}}$' "$stories_seed" || wired="$wired seed(title)"
grep -q '^# User stories: Order Desk$' "$stories_example" || wired="$wired example(title)"
faults="$(stories_faults "$stories_seed")"; [ -z "$faults" ] || wired="$wired seed:$faults"
faults="$(stories_faults "$stories_example" "$src/examples/order-desk/product/prd.md")"; [ -z "$faults" ] || wired="$wired example:$faults"
# The example: every agent item other than research has a Stories: line, every capability in its PRD names its
# stories, and every story ID an item or a capability names is in its file.
faults="$(awk '
  FNR == 1 { if (file == 2 && id != "" && agent && !st) print "item(" id " has no Stories:)"; st = 0; file++ }
  file == 1 { if ($0 ~ /^[|] US-[0-9]+ [|]/) { split($0, c, " "); have[c[2]] = 1 }; next }
  file == 2 && /^### / { if (id != "" && agent && !st) print "item(" id " has no Stories:)"; id = $2; st = 0
    agent = ($0 ~ / · agent$/ || $0 ~ / · agent · /) && id !~ /^R/ }
  file == 3 && /^## / { if (cap != "" && !st) print "capability(" cap " has no Stories:)"; cap = ""; caps = ($0 == "## Capabilities") }
  file == 3 && caps && /^### / { if (cap != "" && !st) print "capability(" cap " has no Stories:)"; cap = substr($0, 5); st = 0 }
  /^(- )?Stories: / { st = 1; n = split($0, w, /[ ,]+/)
    for (i = 1; i <= n; i++) if (w[i] ~ /^US-[0-9]+$/ && !(w[i] in have)) print FILENAME ": " w[i] " is not in the stories" }
  END { if (cap != "" && !st) print "capability(" cap " has no Stories:)" }
' "$stories_example" "$src/examples/order-desk/TASKS.md" "$src/examples/order-desk/product/prd.md")"
[ -z "$faults" ] || wired="$wired example($faults)"
grep -q '^- Stories: US-[0-9]' "$satt/tasks.md" && grep -q '^- \*\*`Stories:`\.\*\* .* or `none` for foundation, tooling and infrastructure' "$satt/tasks.md" || wired="$wired tasks.md"
grep -q '^- Stories: none$' "$src/project/TASKS.md" || wired="$wired project/TASKS.md"
for f in project/tools/check.cfg examples/order-desk/tools/check.cfg; do
  awk '/^\[stories\]$/ { s = 1; next } /^\[/ { s = 0 } s && /^every = 10$/ { found = 1 } END { exit !found }' "$src/$f" || wired="$wired $f"
done
grep -qF 'Each persona is a role in the user stories, by the same name' "$src/project/product/prd.md" \
  && grep -qF '[user stories](user-stories.md)' "$src/project/product/prd.md" && grep -qF '(Stories: US-1, US-3)' "$src/project/product/prd.md" \
  && grep -qF '[user stories](user-stories.md)' "$src/examples/order-desk/product/prd.md" || wired="$wired prd.md"
grep -q '^| Why each feature is built, for which persona | `product/user-stories\.md`: the value for each persona in PRD › Personas and Roles' "$satt/rules.md" \
  && grep -qF 'recorded in the PRD, the user stories, ADRs, contracts and TASKS.md' "$satt/rules.md" \
  && grep -q '^- \*\*Why it.s built\.\*\* A feature item names the user stories it serves' "$satt/rules.md" \
  && grep -qF '`product/user-stories.md` when a story was drafted for it' "$satt/rules.md" || wired="$wired rules.md"
grep -q '^## User stories$' "$satt/procedures/design.md" && grep -q '^### Validate the stories$' "$satt/procedures/design.md" \
  && grep -q 'bash tools/stories\.sh --due' "$satt/procedures/design.md" && grep -q 'its `Stories:`' "$satt/procedures/design.md" \
  && grep -q '^5\. \*\*`product/user-stories\.md`:\*\*' "$satt/procedures/design.md" || wired="$wired design.md"
grep -q 'bash tools/stories\.sh --due' "$satt/procedures/next-task.md" && grep -q '\[stories\] every' "$satt/procedures/next-task.md" \
  && grep -q 'A feature item (not a research item) with no story gets one before it is built' "$satt/procedures/next-task.md" \
  && grep -q 'with `product/user-stories\.md` when the claim drafted a story' "$satt/procedures/next-task.md" \
  && grep -q 'a security assessment or a stories validation if Pick step 4 found one due' "$satt/procedures/next-task.md" || wired="$wired next-task.md"
grep -qF -- '- [ ] Still right   - [ ] Needs a change' "$satt/procedures/acceptance.md" && grep -q '^4\. \*\*Stories\*\*' "$satt/procedures/acceptance.md" \
  && grep -qF 'take `Stories:` from the item it was found under' "$satt/procedures/acceptance.md" || wired="$wired acceptance.md"
grep -q 'stories no item serves' "$satt/procedures/align.md" && grep -q 'feature items with no story' "$satt/procedures/align.md" \
  && grep -q 'bugs with no story' "$satt/procedures/align.md" \
  && grep -q 'stories unconfirmed past the cadence' "$satt/procedures/align.md" \
  && grep -q 'were written from the code on <date>, before the app kept user stories\.' "$satt/procedures/align.md" || wired="$wired align.md"
grep -q 'the stories under `Stories:`' "$satt/procedures/build.md" || wired="$wired build.md"
for f in ui-design drift-reset roadmap; do grep -q '`Stories:`' "$satt/procedures/$f.md" || wired="$wired $f.md"; done
grep -q '^3\. \*\*User stories\.\*\* .*Every one is `unconfirmed`' "$satt/procedures/assess.md" \
  && grep -qF 'The stories under User stories go to `product/user-stories.md`' "$satt/procedures/assess.md" \
  && grep -q '^## User stories$' "$satt/templates/assessment.md" || wired="$wired assess.md/assessment.md"
grep -q '^## User stories$' "$satt/workshops/README.md" && grep -qF -- '- new US-? | changed US-<n> · As a <role>' "$satt/workshops/README.md" \
  && grep -q 'product/user-stories\.md' "$satt/workshops/capabilities.md" || wired="$wired workshops"
grep -qF '"Bash(bash tools/stories.sh --due)",' "$settings" && ! grep -qF '"Bash(bash tools/stories.sh*)"' "$settings" \
  && ! grep -qF '"Bash(bash tools/stories.sh *)"' "$settings" || wired="$wired settings.json"
grep -q 'validate the user stories' "$src/framework/.claude/skills/design/SKILL.md" && grep -q 'user stories' "$src/framework/.claude/skills/align/SKILL.md" \
  && grep -q 'user stories' "$src/framework/.claude/skills/assess/SKILL.md" && grep -q 'user stories' "$src/skills/saas-assessment/SKILL.md" \
  && grep -q 'under User stories' "$src/skills/saas-design-session/SKILL.md" || wired="$wired skills"
grep -q 'product/user-stories\.md' "$src/ONBOARDING.md" && grep -q '`\[stories\] every`' "$src/ONBOARDING.md" \
  && grep -q '^3\. \*\*Draft the first user stories\*\*' "$src/ONBOARDING.md" \
  && grep -q 'were written from the code on <date>, before the app kept user stories\.' "$src/ONBOARDING.md" || wired="$wired ONBOARDING.md"
grep -q 'product/user-stories\.md' "$src/README.md" && grep -q 'tools/stories\.sh' "$src/README.md" && grep -q '/design validate the stories' "$src/README.md" || wired="$wired README.md"
[ -z "$wired" ] && ok "the user stories seed and the example's have their header, sections and roles, and Stories:, the cadence, the PRD, the rules, the procedures, the workshops, the assessment, the settings, the skills and the docs name them" \
  || bad "the user stories aren't wired into:$wired"
# Prototypes: the procedure, the skill and tools/prototype.sh exist and are wired in. rules.md routes the
# procedure and says a prototype session is outside the loop, deploys nowhere and reaches main only through the
# harvest, the item format has Prototype:, the design procedure harvests one, sends what goes against the
# reference architecture to /architect and files nothing without the human, the settings allow the script, the
# hooks know proto/ branches, the guard keeps a prototype from Azure, and the docs name it. The script and the
# hooks run under "prototype".
_pp="$satt/procedures/prototype.md"
wired=""
for file in framework/.satt/procedures/prototype.md framework/.claude/skills/prototype/SKILL.md framework/tools/prototype.sh framework/.githooks/pre-push; do
  [ -f "$src/$file" ] || wired="$wired $file"
done
grep -q 'procedures/prototype\.md' "$src/framework/.claude/skills/prototype/SKILL.md" || wired="$wired SKILL.md"
grep -q '^## Start$' "$_pp" && grep -q '^## In a prototype session$' "$_pp" && grep -q '^## Harvest$' "$_pp" \
  && grep -qF 'bash tools/prototype.sh start <name>' "$_pp" && grep -qF 'bash tools/prototype.sh harvest <name>' "$_pp" \
  && grep -qF 'bash tools/prototype.sh remove <name>' "$_pp" && grep -qF 'bash tools/prototype.sh list' "$_pp" \
  && grep -qF 'git diff main...proto/<name>' "$_pp" && grep -qF 'Never push a `proto/` branch' "$_pp" \
  && grep -qF 'git branch -D proto/<name>' "$_pp" && grep -qF 'Never force it' "$_pp" \
  && grep -q 'Nothing is filed without the human.s answer' "$_pp" && grep -qF 'Commits need no approval' "$_pp" \
  && grep -qF '`ui-design.md` › capture' "$_pp" && grep -q 'Run `design\.md` on them' "$_pp" \
  && grep -qF 'git pull --ff-only' "$_pp" && grep -qF 'start <name> --as-is' "$_pp" \
  && grep -q "ask the human to stop the prototype's app and close its session" "$_pp" && grep -qF 'node_modules' "$_pp" \
  && grep -qF 'bash tools/check.sh --secrets' "$_pp" && grep -qF '`adr/`' "$_pp" && grep -qF '`tools/archcheck.awk`' "$_pp" \
  && [ "$(grep -c 'A capture opens whatever answers at `base_url`' "$_pp")" -ge 2 ] || wired="$wired prototype.md"
grep -qF '**Never deploys.** Not to dev, not to any other Azure environment' "$_pp" \
  && grep -qF 'no `az`, `azd`, `func azure` or `gh workflow run`, which the guard blocks in a prototype session' "$_pp" \
  && grep -qF 'an architecture call for `architect.md` with "comply" first, which ends in an ADR the human accepts' "$_pp" \
  && grep -qF 'to the reference architecture' "$_pp" \
  && grep -qF 'can still call `az` where no text guard sees it' "$_pp" \
  && grep -qF 'git checkout refs/heads/main -- <path>' "$_pp" && grep -qF '`.gitattributes` files' "$_pp" || wired="$wired prototype.md(deploys, architecture, scan files)"
grep -qF 'A prototype session never runs this, for dev either' "$satt/procedures/release.md" || wired="$wired release.md"
grep -qF 'Unlike Record step 5, a drafted story the human doesn' "$satt/procedures/design.md" || wired="$wired design.md(unanswered story)"
grep -qF '**prototype.md:**' "$satt/rules.md" && grep -q '^- \*\*Prototypes\.\*\*' "$satt/rules.md" \
  && grep -q 'That session is outside the loop' "$satt/rules.md" && grep -q 'reaches main only through the harvest' "$satt/rules.md" \
  && grep -qF 'nothing is deployed, to dev either' "$satt/rules.md" || wired="$wired rules.md"
grep -q '^- \*\*`Prototype:`\*\* (optional)\. `proto/<name>`' "$satt/tasks.md" || wired="$wired tasks.md"
grep -q '^## Harvest a prototype$' "$satt/procedures/design.md" && grep -q 'or harvest a prototype (Harvest a prototype, below)' "$satt/procedures/design.md" \
  && grep -qF -- '- Prototype: proto/<name>' "$satt/procedures/design.md" && grep -qF '(prototype: proto/<name>)' "$satt/procedures/design.md" \
  && grep -qF 'Each goes to `architect.md`, with "comply" first, and ends in an ADR that only the human accepts' "$satt/procedures/design.md" \
  && grep -q 'Nothing is filed without the human.s answer' "$satt/procedures/design.md" || wired="$wired design.md"
grep -qF '"Bash(bash tools/prototype.sh *)",' "$settings" || wired="$wired settings.json"
grep -qF 'bash tools/prototype.sh here' "$src/framework/.githooks/pre-commit" && grep -qF 'bash tools/prototype.sh here' "$src/framework/.claude/hooks/stop-check.sh" \
  && grep -qF 'refs/heads/proto/' "$src/framework/.githooks/pre-push" && grep -qF 'pre-commit pre-push' "$src/framework/tools/setup-clone.sh" \
  && grep -qF 'a prototype never deploys' "$src/framework/.claude/hooks/guard-commands.sh" || wired="$wired hooks"
grep -qF 'A session in a checkout that `bash tools/prototype.sh here` calls a prototype (a linked worktree on a `proto/` branch with `PROTOTYPE.md` at its root) is a prototype session: read `prototype.md` › In a prototype session before any work.' "$satt/rules.md" \
  && grep -qF 'git diff main...proto/<name> -- <path>' "$satt/procedures/build.md" || wired="$wired rules.md(prototype session) build.md"
grep -qF '`/prototype {name}`' "$src/README.md" && grep -qF 'tools/prototype.sh' "$src/README.md" && grep -qF '· prototype ·' "$src/README.md" \
  && grep -qF 'pre-push' "$src/README.md" || wired="$wired README.md"
grep -qF '`/prototype`' "$src/ONBOARDING.md" && grep -qF '.githooks/pre-push' "$src/ONBOARDING.md" || wired="$wired ONBOARDING.md"
grep -qF 'Prototypes (`prototype.md`, `/prototype`) aren' "$src/skills/saas-design-session/SKILL.md" && [ ! -e "$src/skills/saas-design-session/references/procedures/prototype.md" ] \
  || wired="$wired saas-design-session"
[ -z "$wired" ] && ok "prototypes: the procedure, the skill and tools/prototype.sh exist, and the rules, the item format, the design procedure, the release, the settings, the hooks and the docs name them" \
  || bad "prototypes aren't wired into:$wired"
# A prototype's session opens differently in OpenClaw, which starts none in another folder (B95): Start step 4 names both
# tools, and the removal takes OpenClaw's agents with it.
_ps4="$(sed -n '/^4\. \*\*Open its session/,/^## /p' "$_pp")"
[[ $_ps4 == *'in Claude Code, open a new terminal there and run `claude`'* && $_ps4 == *'In OpenClaw'* \
  && $_ps4 == *'node .openclaw/setup.mjs --agent proto-<name> --apply'* && $_ps4 == *'openclaw gateway restart'* ]] \
  && grep -qF 'openclaw agents delete <id>' "$_pp" \
  && ok "prototype.md says how a prototype's session opens in Claude Code and in OpenClaw, and how its agents go" \
  || bad "prototype.md says how a prototype's session opens in Claude Code and in OpenClaw, and how its agents go" "$_ps4"
# Which tier runs where: rules.md says it once (Done, Running the check), and the procedures and hooks follow it.
tiers=""
grep -qF 'the check exits 0 on the tier the procedure names: the fast tier for a build and a commit' "$satt/rules.md" \
  && grep -qF -- '- **Fast** for a build, a commit and the end of a turn (the Stop hook), which run it as the full tier where the change needs it' "$satt/rules.md" \
  && grep -qF -- '- **Full** when it'"'"'s due, before a push, at the end of a run of several items, and for a release, which never takes a fast pass.' "$satt/rules.md" \
  && grep -qF 'becomes a bug item' "$satt/rules.md" || tiers="$tiers rules.md"
grep -qF 'run `bash tools/check.sh --fast` (foreground, long timeout)' "$satt/procedures/build.md" && grep -qF 'Never ask for the full tier.' "$satt/procedures/build.md" || tiers="$tiers build.md"
grep -qF 'run `bash tools/check.sh --due` and, when the full tier is due, run it in the background first' "$satt/procedures/next-task.md" \
  && grep -qF 'The run ends with one full run' "$satt/procedures/next-task.md" && grep -qF 'Run `bash tools/check.sh --fast --if-changed`.' "$satt/procedures/next-task.md" || tiers="$tiers next-task.md"
grep -qF 'the full tier, never `--fast`, and never a reused fast pass' "$satt/procedures/release.md" || tiers="$tiers release.md"
grep -qF 'bash tools/check.sh --due' "$src/framework/.githooks/pre-commit" && grep -qF 'bash tools/check.sh --unignored' "$src/framework/.githooks/pre-commit" \
  && grep -qF 'bash tools/check.sh --full --if-changed' "$src/framework/.githooks/pre-push" \
  && grep -qF 'bash tools/check.sh --fast --if-changed' "$src/framework/.claude/hooks/stop-check.sh" && grep -qF 'bash tools/check.sh --unignored' "$src/framework/.claude/hooks/stop-check.sh" || tiers="$tiers hooks"
[ -z "$tiers" ] && ok "the rules say which tier runs where, and build.md, next-task.md, release.md and the hooks follow them" \
  || bad "the check's tiers aren't wired into:$tiers"
# Nothing is written without the human's approval of a summary: rules.md › Who decides has the bullet right after
# the product-call bullet, and accepts an ADR only by the approval of the summary that lists it; design.md holds the
# answers in the conversation, has Summary and approval between For each question and Record each decision in one
# change, and Finish writes what the summary lists; and every procedure that records from a conversation carries the
# pointer: design.md's validation and harvest, research.md, next-task.md, architect.md, integrate.md, assess.md,
# acceptance.md, feedback.md, align.md, drift-reset.md, ui-design.md, roadmap.md, the workshop notes, the design-session skill
# and ONBOARDING.md (Director-Driven-Development T281).
wired=""
_ap_q="'"
_ap_tail='› Summary and approval); a chat message or an "Other" answer before then re-opens the options.'
_ap_ptr='Write nothing until the human approves a summary of all of it (`design.md` '"$_ap_tail"
_ap_ptr_d='Write nothing until the director approves a summary of all of it (`design.md` '"$_ap_tail"
_ap_ptr_o='Write nothing until the human approves a summary of all of it (`.satt/procedures/design.md` '"$_ap_tail"
_ap_ptr_s='Write nothing until the human (in a workshop, the room) approves a summary of all of it (`.satt/procedures/design.md` '"$_ap_tail"
_ap_room='A one-to-one session holds its decisions, stories, open questions, actions and ADR drafts in the conversation, shows them as the summary, and writes the notes file after the human approves it. In a live group workshop the scribe still confirms each decision aloud as the room moves on, and the read-back at the end is the summary the room approves; the notes file is written from it.'
_ap_adr='- **Only the director accepts an ADR.** An ADR is accepted only by the director'"$_ap_q"'s approval of the summary that lists it. The summary names each ADR with its status, and `architect.md` writes the ADR, its exceptions, the TASKS.md items, the AGENTS.md lines and the compliance mapping rows only after that approval. A `proposed` ADR is a draft, free to write, change and delete for the commit gate; any other ADR is a record, so accepting, changing or removing one needs an approval of those lines. In Claude Code the hook still asks the director to confirm an edit that sets `Status: accepted`.'
_ap_rules="$satt/rules.md"
_ap_dm="$satt/procedures/design.md"
_ap_call="$(grep -n '^- \*\*A product call\*\* is anything a user or customer would notice' "$_ap_rules" | cut -d: -f1)"
_ap_rule="$(grep -n '^- \*\*Nothing is written without the human.s explicit approval\.\*\* While a session runs, the answers stay in the conversation\.' "$_ap_rules" | cut -d: -f1)"
[ -n "$_ap_call" ] && [ -n "$_ap_rule" ] && [ "$_ap_rule" -eq $((_ap_call + 1)) ] \
  && grep -qF 'is a scope change or a modification, not an answer to record: it re-opens the options it touches, and the session reassesses, then restarts or continues.' "$_ap_rules" \
  && grep -qF 'show a summary of every file, line, item, story and ADR status to be written (`design.md` › Summary and approval), and write and commit all of it in one change only after the human approves the summary.' "$_ap_rules" \
  || wired="$wired rules.md(the approval bullet after the product-call bullet)"
grep -qF -- "$_ap_adr" "$_ap_rules" && ! grep -qF 'only when the human has said so in this conversation' "$_ap_rules" || wired="$wired rules.md(the ADR sentence)"
_ap_each="$(grep -n '^## For each question$' "$_ap_dm" | cut -d: -f1)"
_ap_sum="$(grep -n '^## Summary and approval$' "$_ap_dm" | cut -d: -f1)"
_ap_rec="$(grep -n '^## Record each decision in one change$' "$_ap_dm" | cut -d: -f1)"
[ -n "$_ap_each" ] && [ -n "$_ap_sum" ] && [ -n "$_ap_rec" ] && [ "$_ap_each" -lt "$_ap_sum" ] && [ "$_ap_sum" -lt "$_ap_rec" ] \
  || wired="$wired design.md(Summary and approval between For each question and Record)"
grep -qF 'Hold the answer in the conversation: nothing is recorded yet, and an answered part is not recorded by itself.' "$_ap_dm" \
  && ! grep -qF 'record only that part' "$_ap_dm" || wired="$wired design.md(the wait holds the answers)"
grep -qF 'Nothing is written before the human approves it.' "$_ap_dm" && grep -qF 'Approve this summary (S<n>), or tell me what to change?' "$_ap_dm" \
  && grep -qF 'An earlier summary is not approved by a later word.' "$_ap_dm" \
  && grep -qF 'each user story with its ID and its Confirmed date, or `unconfirmed`;' "$_ap_dm" \
  && grep -qF 'each ADR with the status it will be written with;' "$_ap_dm" || wired="$wired design.md(the summary's list)"
grep -qF 'Write everything the approved summary lists, stage it, and commit it at once as one change, `docs: <summary>`' "$_ap_dm" \
  && grep -qF 'The approval of the summary is the approval to commit (`rules.md` › Git and Azure).' "$_ap_dm" || wired="$wired design.md(Finish)"
_ap_ptr2='Write nothing until the human approves a summary of all of it, registered, shown and approved as'
_ap_ptr2_d='Write nothing until the director approves a summary of all of it, registered, shown and approved as'
[ "$(grep -cF "$_ap_ptr2" "$_ap_dm")" -ge 2 ] && grep -qF 'each ADR the architecture step leads to' "$_ap_dm" \
  || wired="$wired design.md(pointers in the validation and the harvest)"
for _ap_f in research.md architect.md integrate.md assess.md acceptance.md feedback.md align.md roadmap.md security.md tenant.md; do
  grep -qF "$_ap_ptr2" "$satt/procedures/$_ap_f" || wired="$wired $_ap_f(pointer)"
done
grep -qF "$_ap_ptr" "$satt/procedures/next-task.md" || wired="$wired next-task.md(pointer)"
for _ap_f in ui-design.md drift-reset.md; do
  grep -qF "$_ap_ptr2_d" "$satt/procedures/$_ap_f" || wired="$wired $_ap_f(pointer)"
done
grep -qF 'Hold the note and the item in the conversation.' "$satt/procedures/research.md" || wired="$wired research.md(holds the note and the item)"
grep -qF 'A product decision: the summary lists its records, as `design.md` lists them.' "$satt/procedures/next-task.md" \
  && grep -qF 'its summary (`architect.md` › Summary and approval)' "$satt/procedures/next-task.md" || wired="$wired next-task.md(blocked)"
_ap_ar="$satt/procedures/architect.md"
_ap_prop="$(grep -n '^## Propose$' "$_ap_ar" | cut -d: -f1)"
_ap_sum="$(grep -n '^## Summary and approval$' "$_ap_ar" | cut -d: -f1)"
_ap_rec="$(grep -n '^## Record$' "$_ap_ar" | cut -d: -f1)"
[ -n "$_ap_prop" ] && [ -n "$_ap_sum" ] && [ -n "$_ap_rec" ] && [ "$_ap_prop" -lt "$_ap_sum" ] && [ "$_ap_sum" -lt "$_ap_rec" ] \
  && grep -qF 'The summary lists the ADR with its status' "$_ap_ar" \
  && grep -qF "An ADR is accepted only by the human${_ap_q}s approval of the summary that lists it." "$_ap_ar" \
  && grep -qF 'In Claude Code the hook still asks the human to confirm an edit that sets `Status: accepted`.' "$_ap_ar" \
  && ! grep -qF 'until the human has said in this conversation' "$_ap_ar" || wired="$wired architect.md(Summary and approval, the ADR sentence)"
grep -qF "Hold each round${_ap_q}s answers in the conversation" "$satt/procedures/integrate.md" \
  && grep -qF -- '- **Summary and approval.** Show one summary of everything this session will write' "$satt/procedures/integrate.md" || wired="$wired integrate.md(the rounds and the summary)"
grep -qF 'the ADR drafts with the status each will be written with' "$satt/procedures/assess.md" \
  || wired="$wired assess.md(the summary's list)"
! grep -qF 'straight away' "$satt/procedures/feedback.md" || wired="$wired feedback.md(straight away)"
grep -qF 'Inside a session the fixes join its summary; during onboarding they are approved at `ONBOARDING.md` › 10' "$satt/procedures/align.md"   && ! grep -qF 'If any are missing, rerun the installer.' "$satt/procedures/align.md" || wired="$wired align.md(the fixes join the summary)"
[ "$(grep -cF "$_ap_ptr2_d" "$satt/procedures/drift-reset.md")" -ge 2 ] && grep -q '^## Summary and approval$' "$satt/procedures/drift-reset.md" \
  && grep -qF 'the design diff' "$satt/procedures/drift-reset.md" \
  && grep -qF 'Commit the reset folder and the records as one change, `docs: drift reset YYYY-MM-DD`' "$satt/procedures/drift-reset.md" \
  || wired="$wired drift-reset.md(the summary, the postmortem's and one commit)"
grep -qF 'The summary lists the spec,' "$satt/procedures/ui-design.md" || wired="$wired ui-design.md(the summary's list)"
grep -qF "$_ap_room" "$satt/workshops/README.md" && ! grep -qF 'scribes live into the notes file' "$satt/workshops/README.md" \
  || wired="$wired workshops/README.md(the workshop sentence)"
grep -qF "$_ap_room" "$src/skills/saas-design-session/SKILL.md" && grep -qF "$_ap_ptr_s" "$src/skills/saas-design-session/SKILL.md" \
  && grep -qF 'That read-back is the summary the room approves' "$src/skills/saas-design-session/SKILL.md" || wired="$wired saas-design-session(the workshop sentence and pointer)"
_ap_both="$(grep -n '^### Both$' "$src/ONBOARDING.md" | cut -d: -f1)"
_ap_sum="$(grep -n '^### Summary and approval$' "$src/ONBOARDING.md" | cut -d: -f1)"
[ "$(grep -cF "$_ap_ptr_o" "$src/ONBOARDING.md")" -ge 2 ] && [ -n "$_ap_both" ] && [ -n "$_ap_sum" ] && [ "$_ap_both" -lt "$_ap_sum" ] \
  && grep -qF "An ADR is accepted only by the human${_ap_q}s approval of the summary that lists it, so ADR-1 is accepted by the approval of this summary." "$src/ONBOARDING.md" \
  && ! grep -qF 'since the human just decided' "$src/ONBOARDING.md" || wired="$wired ONBOARDING.md(pointers, Both before Summary and approval, ADR-1)"
grep -q 'once the director approves a summary of them' "$src/framework/.claude/skills/design/SKILL.md" || wired="$wired skills/design/SKILL.md(description)"
[ -z "$wired" ] && ok "nothing is written until the human approves a summary: the rule, the ADR sentence, design.md's Summary and approval, and the pointer in each procedure that records from a conversation" \
  || bad "the approval of a summary isn't wired into:$wired"
# Proposed items and the records rules (Director-Driven-Development T373): the status exists, nothing picks it, the bugs
# rule and the message rules are in rules.md once, every procedure that files a bug from what it finds points at the
# bugs rule, and the check.cfg seed and onboarding carry [records] bugs.
wired=""
grep -q '^- \*\*Status\.\*\* `proposed`, `todo`, `in-progress YYYY-MM-DD`' "$satt/tasks.md" && grep -q 'an item that depends on it waits' "$satt/tasks.md" || wired="$wired tasks.md"
grep -q '^- \*\*The bugs rule\.\*\*' "$satt/rules.md" && grep -q '`\[records\] bugs`' "$satt/rules.md" \
  && grep -q '^- \*\*A message is not an approval\.\*\*' "$satt/rules.md" && grep -q 'left unanswered is no answer' "$satt/rules.md" \
  && grep -q 'Neither ever authorises writing a decision' "$satt/rules.md" && grep -q 'An item you file yourself is `proposed`' "$satt/rules.md" || wired="$wired rules.md"
[ "$(grep -rh '\*\*The bugs rule\.\*\*' "$satt" | wc -l | tr -d ' ')" = 1 ] || wired="$wired the bugs rule(not in one place)"
grep -q 'A `proposed` item is never a candidate' "$satt/procedures/next-task.md" && grep -q 'filed `proposed`' "$satt/procedures/next-task.md" \
  && grep -q 'every `proposed` item the run filed' "$satt/procedures/next-task.md" || wired="$wired next-task.md"
grep -q 'a `proposed` item becomes `todo`' "$satt/procedures/design.md" || wired="$wired design.md"
for _p in review research tenant security; do
  grep -q '`proposed`' "$satt/procedures/$_p.md" || wired="$wired $_p.md"
done
for _p in ui-design acceptance feedback tenant security; do
  grep -q 'the bugs rule' "$satt/procedures/$_p.md" || wired="$wired $_p.md(the bugs rule)"
done
grep -q '^bugs = cited$' "$src/project/tools/check.cfg" && grep -q '`\[records\] bugs`' "$src/ONBOARDING.md" || wired="$wired check.cfg/ONBOARDING.md"
[ -z "$wired" ] && ok "the proposed status, the bugs rule, the message rules and the [records] bugs setting are wired into the rules, the procedures and onboarding" \
  || bad "the proposed status and the records rules aren't wired into:$wired"

# The procedures write records through the approved summary (Director-Driven-Development T373): design.md holds the
# steps once (register, show word for word with the id, only a recorded approval, commit after it), the other
# procedures point there, none still asks for a yes to an unregistered summary, next-task.md commits a decision's
# records before the rebuild and takes the final report from records.sh report, build.md and the agents say a subagent
# reports record text and never writes it, and the changelog keeps the upgrade points.
wired=""
_dd="$satt/procedures/design.md"
grep -q '^2\. \*\*Register it\.\*\*' "$_dd" && grep -qF 'bash tools/records.sh summary <file>' "$_dd" \
  && grep -q '^3\. \*\*Show it\.\*\*' "$_dd" && grep -qF 'word for word, with the id' "$_dd" \
  && grep -q '^4\. \*\*Only a recorded approval counts\.\*\*' "$_dd" && grep -qF 'bash tools/records.sh approve <id>' "$_dd" \
  && grep -qF 'Write these only after the approval is recorded' "$_dd" && grep -qF 'bash tools/records.sh trailer' "$_dd" \
  && grep -qF 'Never change a summary to match what was written' "$_dd" || wired="$wired design.md"
for _p in "$satt"/procedures/*.md; do
  grep -qF 'Approve this summary, or tell me' "$_p" && wired="$wired ${_p##*/}(asks without registering)"
  case "${_p##*/}" in next-task.md) continue ;; esac
  grep -qF -e "$_ap_ptr" -e "$_ap_ptr_d" "$_p" && wired="$wired ${_p##*/}(an unregistered pointer)"
done
grep -qF 'commit its records at once, as their own commit, before the rebuild' "$satt/procedures/next-task.md" \
  && grep -qF 'bash tools/records.sh report <the commit the run started from>' "$satt/procedures/next-task.md" || wired="$wired next-task.md"
grep -qF 'bash tools/records.sh trailer' "$satt/procedures/architect.md" || wired="$wired architect.md(Finish)"
grep -qF 'bash tools/records.sh summary' "$satt/rules.md" && grep -qF 'only an approval the tool recorded counts' "$satt/rules.md" \
  && grep -qF 'carries the `Approved:` line' "$satt/rules.md" || wired="$wired rules.md"
grep -qF 'report record text and never write it' "$satt/procedures/build.md" || wired="$wired build.md(who records)"
grep -qF 'report record text and never write it' "$satt/rules.md" || wired="$wired rules.md(who records)"
for _a in builder reviewer researcher; do
  _af="$src/framework/.claude/agents/$_a.md"
  grep -qF 'ile guard refuses a subagent' "$_af" && grep -qF 'is never approved' "$_af" && grep -q 'record text' "$_af" || wired="$wired agents/$_a.md"
done
grep -qF 'the commit refuses record lines no approval covers' "$src/README.md" || wired="$wired README.md"
grep -qF '`[approval] words`' "$src/ONBOARDING.md" && grep -qF 'needs no registered summary' "$src/ONBOARDING.md" || wired="$wired ONBOARDING.md"
grep -qF 'exist only in an installed app' "$src/skills/saas-design-session/SKILL.md" || wired="$wired saas-design-session"
# The changelog section that holds this change, whether it is still Unreleased or already a release.
_unrel="$(awk '/^## /{ if (hit) exit; sec = "" } { sec = sec $0 "\n" } /The procedures write records through the approved summary/{ hit = 1 } END { if (hit) printf "%s", sec }' "$src/CHANGELOG.md")"
for _pt in '.claude/settings.json.satt-new' 'bash tools/setup-clone.sh' '`[approval]`' 'Lines already committed aren'; do
  case "$_unrel" in *"$_pt"*) ;; *) wired="$wired CHANGELOG.md($_pt)" ;; esac
done
[ -z "$wired" ] && ok "the procedures write records through the approved summary, and the agents, the docs and the changelog say so" \
  || bad "the approved summary isn't wired into:$wired"
# The design-session skill runs in the Claude apps without subagents, so it leaves the research procedure out and says so.
if [ ! -e "$src/skills/saas-design-session/references/procedures/research.md" ] && [ ! -e "$src/skills/saas-design-session/references/research-domain.md" ] \
    && grep -q 'research assistant' "$src/skills/saas-design-session/SKILL.md"; then
  ok "the design-session skill leaves out the research procedure and says so"
else
  bad "the design-session skill must not carry research.md or research-domain.md, and its SKILL.md must say why"
fi
# /ui-design: every piece exists and is wired in, the same way the research assistant is.
missing=""
for file in framework/.satt/procedures/ui-design.md framework/.claude/skills/ui-design/SKILL.md \
    framework/tools/ui_capture.sh framework/tools/ui/capture.mjs framework/tools/ui/lint.mjs framework/tools/ui/drawing.mjs \
    framework/tools/ui/overlay.mjs framework/tools/ui/verify.mjs framework/tools/ui/common.mjs framework/tools/ui/package.json \
    framework/tools/ui/.npmrc project/tools/ui/screens.mjs project/tools/ui_capture.cfg project/product/ui/README.md \
    examples/order-desk/tools/ui/screens.mjs examples/order-desk/tools/ui_capture.cfg examples/order-desk/product/ui/README.md \
    tests/ui-drawing/fixture.excalidraw tests/ui-drawing/fixture-scaled.excalidraw tests/ui-drawing/fixture-conflict.excalidraw tests/ui-drawing/fixture.elements.json \
    tests/ui-drawing/fixture.expected.json tests/ui-drawing/fixture.png tests/ui-drawing/starter.expected.excalidraw \
    tests/ui-drawing/fixture.godot.drawing.json tests/ui-drawing/fixture-scaled.godot.drawing.json \
    tests/ui-drawing/README.md tests/ui-web/serve.mjs tests/ui-web/package.json tests/ui-web/site/index.html tests/ui-web/site/lint.html \
    tests/ui-web/site/order.html tests/ui-web/site/away.html tests/ui-web/site/modal.html tests/ui-web/site/reload.html; do
  [ -f "$src/$file" ] || missing="$missing $file"
done
[ -z "$missing" ] && ok "the /ui-design files exist" || bad "/ui-design files missing:$missing"
wired=""
uiproc="$satt/procedures/ui-design.md"
grep -q 'procedures/ui-design\.md' "$src/framework/.claude/skills/ui-design/SKILL.md" || wired="$wired SKILL.md"
grep -q '^- `process <screen>`' "$uiproc" && grep -q 'tools/ui/drawing\.mjs' "$uiproc" && grep -q '\.drawing\.json' "$uiproc" \
  && grep -q '\.starter\.excalidraw' "$uiproc" && grep -q 'Never read the raw' "$uiproc" && grep -q '^### The screen spec' "$uiproc" \
  && grep -q "^## If you can't view images" "$uiproc" && grep -q -- '--verify' "$uiproc" && grep -q 'seeded test tenant' "$uiproc" \
  && grep -q 'real tenant, account, token' "$uiproc" && grep -q 'architect\.md' "$uiproc" || wired="$wired ui-design.md"
grep -q 'product/ui/<screen>\.md' "$satt/rules.md" && grep -q '`director/ui/`' "$satt/rules.md" && grep -q 'tools/ui/screens\.mjs' "$satt/rules.md" \
  && grep -q 'data-testid' "$satt/rules.md" && grep -q '^## Protected space' "$satt/rules.md" && grep -q 'ui-design\.md' "$satt/rules.md" || wired="$wired rules.md"
grep -q '^- \*\*`UI:`\*\*' "$satt/tasks.md" || wired="$wired tasks.md"
grep -q '\*\*Screens\*\*' "$satt/procedures/build.md" && grep -q 'Screen: <' "$satt/procedures/build.md" \
  && grep -q 'ui_capture\.sh <id> --verify' "$satt/procedures/build.md" || wired="$wired build.md"
grep -q '`UI:`' "$satt/procedures/review.md" && grep -q 'compare@' "$satt/procedures/review.md" || wired="$wired review.md"
grep -q '`UI:`' "$satt/procedures/acceptance.md" && grep -q 'compare@' "$satt/procedures/acceptance.md" || wired="$wired acceptance.md"
grep -q -- '--missing' "$satt/procedures/align.md" && grep -q -- '--static' "$satt/procedures/align.md" \
  && grep -q '/product/ui/captures/' "$satt/procedures/align.md" || wired="$wired align.md"
grep -q 'ui-design\.md' "$satt/procedures/design.md" || wired="$wired design.md"
grep -q 'ui-design\.md' "$satt/procedures/feedback.md" || wired="$wired feedback.md"
grep -q '"Bash(bash tools/ui_capture.sh \*)"' "$settings" && grep -q '"Bash(node tools/ui/drawing.mjs \*)"' "$settings" \
  && grep -q '"Bash(node tools/ui/verify.mjs \*)"' "$settings" && ! grep -q '"Bash(node tools/ui/\*)"' "$settings" || wired="$wired settings.json"
grep -q 'director' "$src/framework/.claude/hooks/guard-authority.sh" || wired="$wired guard-authority.sh"
grep -q '/ui-design' "$src/README.md" && grep -q '/ui-design' "$src/ONBOARDING.md" && grep -q 'UI / screen layout' "$src/ONBOARDING.md" \
  && grep -q '^### Protected workspace' "$src/ONBOARDING.md" && grep -q 'UI / screen layout' "$src/project/AGENTS.md" \
  && grep -q '`product/ui/`' "$src/project/AGENTS.md" || wired="$wired README.md/ONBOARDING.md/AGENTS.md"
grep -q '"/product/ui/captures/" "/tools/ui/node_modules/" "/tools/ui/.auth/"' "$src/install.sh" || wired="$wired install.sh"
[ -z "$wired" ] && ok "/ui-design is wired into the rules, the item format, the procedures, the settings, the hook, the seeds and the docs" \
  || bad "/ui-design isn't wired into:$wired"
# The design-session skill runs without Node or the app's repository, so it leaves /ui-design out and says so.
if [ ! -e "$src/skills/saas-design-session/references/procedures/ui-design.md" ] && grep -q 'ui-design' "$src/skills/saas-design-session/SKILL.md"; then
  ok "the design-session skill leaves out the /ui-design procedure and says so"
else
  bad "the design-session skill must not carry ui-design.md, and its SKILL.md must say why"
fi
# The check must not start needing Node: it never runs the capture tools.
if grep -qiE 'ui_capture|tools/ui/|playwright' "$src/framework/tools/check.sh" "$src/framework/tools/setup-clone.sh" "$src/framework/tools/archcheck.awk"; then
  bad "the check and setup-clone never run the capture tools (they would need Node)"
else
  ok "the check and setup-clone never run the capture tools (they would need Node)"
fi
_pw_range() { sed -n 's/.*"playwright"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$1"; }
pw_tool="$(_pw_range "$src/framework/tools/ui/package.json")"
pw_test="$(_pw_range "$src/tests/ui-web/package.json")"
[ "$pw_tool" = "$pw_test" ] \
  && ok "the selftest's Playwright is the version capture asks for" \
  || bad "framework/tools/ui/package.json and tests/ui-web/package.json ask for different Playwright versions"
# One exact version, not a range: no lock file ships, so the pin is what fixes the installed tree (framework/tools/ui/.npmrc).
pw_exact='^[0-9]+\.[0-9]+\.[0-9]+$'
[[ $pw_tool =~ $pw_exact && $pw_test =~ $pw_exact ]] \
  && ok "Playwright is pinned to one exact version in both package.json files (no ^ or ~)" \
  || bad "Playwright is a range in framework/tools/ui/package.json or tests/ui-web/package.json (pin one exact version: no lock file ships)"
grep -qF "drift-reset.md" "$src/framework/.satt/procedures/align.md" \
  && ok "align.md recommends a drift reset for recurring or cross-cutting conflicts" \
  || bad "align.md doesn't point to drift-reset.md"
grep -qx "disable-model-invocation: true" "$src/framework/.claude/skills/drift-reset/SKILL.md" \
  && ok "the drift-reset skill runs only when the human starts it" \
  || bad "the drift-reset skill lacks disable-model-invocation: true"
awk_rules="$(sed -n 's/^  rules = "\(.*\)"$/\1/p' "$src/framework/tools/archcheck.awk" | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ')"
doc_rules="$(sed -n 's/^| `\([a-z-]*\)` | .*/\1/p' "$src/framework/.satt/reference/README.md" | LC_ALL=C sort | tr '\n' ' ')"
[ -n "$awk_rules" ] && [ "$awk_rules" = "$doc_rules" ] && ok "the check's rules match reference/README.md › What the check enforces" \
  || bad "rules differ: archcheck.awk has '$awk_rules', reference/README.md has '$doc_rules'"
# Extract "SIZE:model-id" pairs from model sizing blocks, sorted, pipe-separated.
_model_ids() {
  awk '/^[[:space:]]*-[[:space:]]*(XS|S|M|L|XL):[[:space:]]+[a-z]/{
    line=$0; sub(/^[[:space:]]*-[[:space:]]*/,"",line); gsub(/:[[:space:]]+/,":",line); gsub(/[[:space:]]/,"",line); print line
  }' "$1" | LC_ALL=C sort | tr '\n' '|'
}
refresh_ids="$(_model_ids "$src/framework/.satt/procedures/refresh-model-sizing.md")"
onboarding_ids="$(_model_ids "$src/ONBOARDING.md")"
[ -n "$refresh_ids" ] && [ "$refresh_ids" = "$onboarding_ids" ] \
  && ok "default model IDs in ONBOARDING.md match the refresh-model-sizing procedure" \
  || bad "model ID mismatch: ONBOARDING: '$onboarding_ids' refresh-model-sizing: '$refresh_ids'"
grep -qF "retries once on the next size" "$src/README.md" \
  && ok "README.md model sizing paragraph matches the canonical wording" \
  || bad "README.md model sizing paragraph is missing the canonical wording"
git -C "$src" grep -qrl $'\xe2\x80\x93\|\xe2\x80\x94' -- '*.md' '*.sh' '*.txt' '*.cfg' '*.js' '*.mjs' '*.json' 2>/dev/null \
  && bad "en/em dashes found in tracked text files: run the dash removal" \
  || ok "no en/em dashes in tracked text files"

# --- check workflow template ----------------------------------------------------------------------
echo "check workflow template"
wf="$src/framework/.satt/templates/check-workflow.yml"
if [ -f "$wf" ]; then
  ok "the check workflow template exists"
  wf_flat="$(grep -v '^[[:space:]]*#' "$wf" | tr '\n' ' ' | tr -s ' ')"   # comments dropped, one line
  yaml_out="$(python3 -c 'import sys, yaml; yaml.safe_load(open(sys.argv[1]))' "$wf" 2>&1)"; yaml_status=$?
  case "$yaml_out" in *"No module named"*|*"not found"*|*"was not found"*) ok "no YAML parser here: the grep checks below stand in" ;;
    *) expect_status "the check workflow template is valid YAML" 0 "$yaml_status" "$yaml_out" ;; esac
  expect_output "the workflow runs on pull_request" ' on: pull_request: ' " $wf_flat"
  expect_output "the workflow runs on pushes to main" 'push: branches: \[main\]' "$wf_flat"
  expect_output "the workflow has read-only contents permission" 'permissions: contents: read ' "$wf_flat"
  expect_no_output "the workflow grants no write permission" '(contents|actions|id-token|packages): write' "$wf_flat"
  expect_output "the workflow runs bash tools/check.sh and keeps its output" 'bash tools/check\.sh 2>&1 \| tee ' "$wf_flat"
  expect_output "the workflow fails on the check's exit code (pipefail)" 'set -o pipefail' "$wf_flat"
  expect_output "the workflow uploads with if: always()" 'if: always\(\) uses: actions/upload-artifact@[0-9a-f]{40} # v[0-9.]+ ' "$wf_flat"
  expect_output "the artifact name carries the run number" 'name: check-\$\{\{ github\.run_number \}\}' "$wf_flat"
  expect_no_output "the workflow sets no retention-days" 'retention-days' "$wf_flat"
  wf_unpinned="$(printf '%s' "$wf_flat" | sed -E 's/uses: [^@ ]+@[0-9a-f]{40} # v[0-9]+(\.[0-9]+)*( |$)//g')"   # what's left once the pinned ones are gone
  expect_no_output "every action is pinned to a full commit SHA, with its version in a comment" 'uses: ' "$wf_unpinned"
  expect_output "the workflow skips secrets.txt when it collects logs" 'secrets\.txt\) continue' "$wf_flat"
  expect_output "dependency review runs only on pull requests" 'dependency-review: if: github\.event_name == .pull_request. runs-on' "$wf_flat"
  expect_output "dependency review uses the v4 action at high severity" 'uses: actions/dependency-review-action@[0-9a-f]{40} # v4[0-9.]* with: fail-on-severity: high' "$wf_flat"
  expect_no_output "dependency review comments on pull requests (needs pull-requests: write)" 'comment-summary-in-pr|pull-requests: write' "$wf_flat"
  expect_output "the SBOM job runs only on pushes" 'sbom: if: github\.event_name == .push. runs-on' "$wf_flat"
  expect_output "the SBOM comes from the dependency-graph endpoint with the job token" 'GH_TOKEN: \$\{\{ github\.token \}\} run: .*/repos/\$\{GITHUB_REPOSITORY\}/dependency-graph/sbom' "$wf_flat"
  expect_output "the SBOM is written to sbom.spdx.json and checked as SPDX" '--jq .\.sbom. > sbom\.spdx\.json grep -q .\"spdxVersion\". sbom\.spdx\.json' "$wf_flat"
  expect_output "the SBOM is uploaded with upload-artifact v4" 'uses: actions/upload-artifact@[0-9a-f]{40} # v4[0-9.]* with: name: sbom-\$\{\{ github\.run_number \}\}-\$\{\{ github\.run_attempt \}\} path: sbom\.spdx\.json' "$wf_flat"
else
  bad "the check workflow template is missing: framework/.satt/templates/check-workflow.yml"
fi
onboarding_text="$(cat "$src/ONBOARDING.md")"
expect_output "onboarding names the workflow template and its target path" '\.satt/templates/check-workflow\.yml.*\.github/workflows/check\.yml' "$onboarding_text"
expect_output "onboarding never overwrites an existing check.yml" 'Never overwrite an existing `\.github/workflows/check\.yml`' "$onboarding_text"
expect_output "release.md names the CI run and artifact as the check's record" 'CI run for the release commit' "$(cat "$src/framework/.satt/procedures/release.md")"
infra_text="$(cat "$src/framework/.satt/reference/infra.md")"
expect_output "infra.md has the dependencies and SBOM section" '## Dependencies and the SBOM' "$infra_text"
expect_output "infra.md says vulnerability response stays the customer's process" "Vulnerability response stays the customer.s process" "$infra_text"
expect_output "infra.md says what the SBOM and review don't cover" 'Not covered: vulnerabilities in the app' "$infra_text"

# --- installer ----------------------------------------------------------------------------------
echo "installer"
app="$work/order-desk"
cp -R "$src/examples/order-desk" "$app"
rm -rf "$app/.satt" "$app/.claude" "$app/.githooks" "$app/tools/check.sh"
(cd "$app" && git init -q && git config core.autocrlf false && git add -A && git_q commit -qm "example") || exit 1
cd "$app" || exit 1

out="$(bash "$src/install.sh" . 2>&1)"; expect_status "installs" 0 $? "$out"
if [ -f .satt/manifest ] && [ -f .satt/procedures/next-task.md ] && [ -f .satt/reference/tenancy.md ] && [ -f tools/archcheck.awk ] \
    && [ -f tools/stacks/dotnet.sh ] && [ -f .claude/skills/next-task/SKILL.md ] && [ -f .claude/hooks/guard-authority.sh ]; then
  ok "copies the core and the Claude adapter, and writes the manifest"
else
  bad "copies the core and the Claude adapter, and writes the manifest" "$out"
fi
if [ -f .satt/procedures/research.md ] && [ -f .satt/research-domain.md ] && [ -f .claude/agents/researcher.md ] \
    && [ -f .claude/skills/research/SKILL.md ] && [ -f product/research/README.md ]; then
  ok "installs the research assistant: procedure, domain file, researcher, skill and note folder"
else
  bad "installs the research assistant: procedure, domain file, researcher, skill and note folder" "$out"
fi
if [ -f .satt/procedures/ui-design.md ] && [ -f .claude/skills/ui-design/SKILL.md ] && [ -x tools/ui_capture.sh ] \
    && [ -f tools/ui/capture.mjs ] && [ -f tools/ui/drawing.mjs ] && [ -f tools/ui/package.json ] && [ -f tools/ui/.npmrc ] \
    && [ -f tools/ui/screens.mjs ] && [ -f tools/ui_capture.cfg ] && [ -f product/ui/README.md ]; then
  ok "installs /ui-design: procedure, skill, capture tools, catalog, settings and the drawing guide"
else
  bad "installs /ui-design: procedure, skill, capture tools, catalog, settings and the drawing guide" "$out"
fi
grep -qx '/product/ui/captures/' .gitignore && grep -qx '/tools/ui/node_modules/' .gitignore && grep -qx '/tools/ui/.auth/' .gitignore \
  && grep -qx '/tools/ui/\*\* text eol=lf' .gitattributes \
  && ok "ignores captures, the capture tools' packages and test users' saved sign-ins" || bad "the /ui-design .gitignore and .gitattributes lines" "$(cat .gitignore)"
[ -f .claude/hooks/session-touched.sh ] && grep -q "$(printf '\t').claude/hooks/session-touched.sh$" .satt/manifest \
  && git check-ignore -q .satt/state/sessions/design.touched && git check-ignore -q .satt/state/sessions/design.before \
  && ok "installs the session record hook, and git ignores the records it keeps" || bad "installs the session record hook, and git ignores the records it keeps" "$(cat .gitignore)"
[ -f .claude/hooks/release-check.sh ] && grep -q "$(printf '\t').claude/hooks/release-check.sh$" .satt/manifest && git check-ignore -q .satt/state/latest-release \
  && ok "installs the release check hook, and git ignores the answer it keeps" || bad "installs the release check hook, and git ignores the answer it keeps" "$(cat .gitignore)"
[ -x .claude/hooks/orphan-report.sh ] && grep -q "$(printf '\t').claude/hooks/orphan-report.sh$" .satt/manifest \
  && ok "installs the orphan report hook" || bad "installs the orphan report hook"
grep -q "$(printf '\t')tools/ui/capture.mjs$" .satt/manifest && ! grep -q "$(printf '\t')tools/ui/screens.mjs$" .satt/manifest \
  && ok "the manifest lists the capture tools, not the app's own catalog" || bad "the manifest lists the capture tools, not the app's own catalog"
grep -q "Order Desk" AGENTS.md && ok "keeps the project's own files" || bad "keeps the project's own files"
[ -x tools/stories.sh ] && grep -q "$(printf '\t')tools/stories.sh$" .satt/manifest && grep -q '^# User stories: Order Desk$' product/user-stories.md \
  && ok "installs tools/stories.sh and keeps the app's own user stories" || bad "installs tools/stories.sh and keeps the app's own user stories" "$out"
[ -f .satt/procedures/prototype.md ] && [ -f .claude/skills/prototype/SKILL.md ] && [ -x tools/prototype.sh ] && [ -x .githooks/pre-push ] \
  && grep -q "$(printf '\t')tools/prototype.sh$" .satt/manifest && grep -q "$(printf '\t').githooks/pre-push$" .satt/manifest \
  && ok "installs prototypes: the procedure, the skill, tools/prototype.sh and the pre-push hook" \
  || bad "installs prototypes: the procedure, the skill, tools/prototype.sh and the pre-push hook" "$out"
git add -A >/dev/null 2>&1 && git_q commit -qm "install" >/dev/null 2>&1
out="$(bash "$src/install.sh" . 2>&1)"; expect_output "a second run changes nothing" "0 new, 0 updated" "$out"
[ -z "$(git status --porcelain)" ] && ok "adds no duplicate .gitignore/.gitattributes lines" || bad "adds no duplicate lines" "$(git status --porcelain)"

echo "# my own note" >> .satt/procedures/prune.md
out="$(bash "$src/install.sh" . 2>&1)"
if grep -q "my own note" .satt/procedures/prune.md && [ ! -f .satt/procedures/prune.md.satt-new ]; then
  ok "keeps a local edit when this version doesn't change the file"
else
  bad "keeps a local edit when this version doesn't change the file" "$out"
fi
# Pretend the installed version had a different prune.md: now both sides changed.
awk -F'\t' -v OFS='\t' '$2 == ".satt/procedures/prune.md" { $1 = "0000000000000000000000000000000000000000" } { print }' \
  .satt/manifest > "$work/manifest" && cp "$work/manifest" .satt/manifest
out="$(bash "$src/install.sh" . 2>&1)"
if [ -f .satt/procedures/prune.md.satt-new ] && grep -q "my own note" .satt/procedures/prune.md; then
  ok "writes .satt-new when both sides changed a file"
else
  bad "writes .satt-new when both sides changed a file" "$out"
fi
mv .satt/procedures/prune.md.satt-new .satt/procedures/prune.md
# An unchanged file from an older version is replaced.
printf 'old version\n' > .satt/procedures/align.md
awk -F'\t' -v OFS='\t' -v h="$(hash_of .satt/procedures/align.md)" '$2 == ".satt/procedures/align.md" { $1 = h } { print }' \
  .satt/manifest > "$work/manifest" && cp "$work/manifest" .satt/manifest
out="$(bash "$src/install.sh" . 2>&1)"
cmp -s .satt/procedures/align.md "$src/framework/.satt/procedures/align.md" \
  && ok "replaces a file unchanged since the last install" || bad "replaces a file unchanged since the last install" "$out"

printf 'retired\n' > tools/retired.sh
printf '%s\ttools/retired.sh\n' "$(hash_of tools/retired.sh)" >> .satt/manifest
out="$(bash "$src/install.sh" . 2>&1)"
[ ! -f tools/retired.sh ] && ok "removes a file this version no longer ships" || bad "removes a file this version no longer ships" "$out"

core_only="$work/core-only"; new_repo "$core_only"
out="$(bash "$src/install.sh" --tools none "$core_only" 2>&1)"
if [ ! -e "$core_only/.claude" ] && [ ! -e "$core_only/CLAUDE.md" ] && [ ! -e "$core_only/.agents" ] && [ ! -e "$core_only/.openclaw" ] && [ -f "$core_only/AGENTS.md" ] && [ -f "$core_only/.satt/rules.md" ]; then
  ok "--tools none installs the tool-neutral core only"
else
  bad "--tools none installs the tool-neutral core only" "$out"
fi
if [ -f "$core_only/.satt/procedures/research.md" ] && [ -f "$core_only/.satt/research-domain.md" ] \
    && [ -f "$core_only/product/research/README.md" ] && grep -q '^\*\*Next IDs:\*\* T[0-9]* · B[0-9]* · R[0-9]*$' "$core_only/TASKS.md"; then
  ok "a new app gets the research procedure and domain file, the note folder, and an R counter in TASKS.md, even with --tools none"
else
  bad "a new app gets the research procedure and domain file, the note folder, and an R counter in TASKS.md" "$out"
fi
if [ -f "$core_only/product/director-brief.md" ] && grep -q '^## 10\. Control Frameworks' "$core_only/product/director-brief.md"; then
  ok "a new app gets the product brief template, even with --tools none"
else
  bad "a new app gets the product brief template, even with --tools none" "$out"
fi
[ -x "$core_only/tools/stories.sh" ] && cmp -s "$core_only/product/user-stories.md" "$stories_seed" \
  && ok "a new app gets tools/stories.sh and the user stories seed, even with --tools none" \
  || bad "a new app gets tools/stories.sh and the user stories seed, even with --tools none" "$out"
# Installing from a SaaSAllTheThings folder that is itself a git clone, or sits inside the app.
s_clone="$work/satt-clone"; cp -R "$src" "$s_clone"; rm -rf "$s_clone/.git"
(cd "$s_clone" && git init -q && git config core.autocrlf false && git add -A && git_q commit -qm satt) >/dev/null 2>&1
from_clone="$work/from-clone"; new_repo "$from_clone"
out="$(bash "$s_clone/install.sh" "$from_clone" 2>&1)"; expect_status "installs from a SaaSAllTheThings git clone" 0 $? "$out"
inside="$work/inside"; new_repo "$inside"; cp -R "$s_clone" "$inside/SaaSAllTheThings"; rm -rf "$inside/SaaSAllTheThings/.git"
printf '/SaaSAllTheThings/\n' >> "$inside/.git/info/exclude"
out="$(bash "$inside/SaaSAllTheThings/install.sh" "$inside" 2>&1)"; expect_status "installs from a SaaSAllTheThings folder inside the app" 0 $? "$out"
[ -f "$inside/.satt/LICENSE" ] && ok "installs the license copy" || bad "installs the license copy" "$out"
mkdir -p "$core_only/sub"
out="$(bash "$src/install.sh" "$core_only/sub" 2>&1)"; expect_status "refuses a folder that isn't the repository root" 1 $? "$out"

# An install says when its source has unreleased changes: the manifest's first line and the closing
# lines carry it, with the commit when the source is a git checkout. A release records the plain version.
src_copy() { # src_copy <folder> <CHANGELOG.md to use>: a fresh git checkout of this framework, with that changelog
  rm -rf "$1" && cp -R "$src" "$1" && rm -rf "$1/.git" && cp "$2" "$1/CHANGELOG.md" \
    && (cd "$1" && git init -q && git config core.autocrlf false && git add -A && git_q commit -qm source) >/dev/null 2>&1
}
printf '# Changelog\n\n## Unreleased\n\n- **A change not released yet.**\n\n## 0.9.0 (2026-10-16)\n\n- Earlier.\n' > "$work/changelog-unreleased.md"
printf '# Changelog\n\n## Unreleased\n\n## 0.9.0 (2026-10-16)\n\n- Earlier.\n' > "$work/changelog-empty.md"
printf '# Changelog\n\n## 0.9.0 (2026-10-16)\n\n- Earlier.\n' > "$work/changelog-none.md"
unrel_src="$work/unreleased-src"; src_copy "$unrel_src" "$work/changelog-unreleased.md"
unrel_sha="$(git -C "$unrel_src" rev-parse --short HEAD)"
unrel_app="$work/unreleased-app"; new_repo "$unrel_app"
out="$(bash "$unrel_src/install.sh" "$unrel_app" 2>&1)"; expect_status "installs from a checkout with unreleased changes" 0 $? "$out"
if [ "$(head -n 1 "$unrel_app/.satt/manifest" | tr -d '\r')" = "# saasallthethings $version + unreleased ($unrel_sha)" ] \
    && grep -qxF "# source $unrel_sha" "$unrel_app/.satt/manifest" && grep -qxF "# tools claude" "$unrel_app/.satt/manifest"; then
  ok "the manifest records '+ unreleased (<commit>)' and the source commit, and keeps the tools line"
else
  bad "the manifest records '+ unreleased (<commit>)' and the source commit" "$(head -n 3 "$unrel_app/.satt/manifest")"
fi
printf '%s\n' "$out" | grep -qxF "Installed $version + unreleased ($unrel_sha): a development snapshot, not a release. The latest release is at https://github.com/Freakling/SaaSAllTheThings/releases." \
  && ok "the closing lines say it's a development snapshot, with the commit" || bad "the closing lines don't say it's a development snapshot" "$out"
# A release zip has no .git: the same changelog records the version without a commit.
zip_src="$work/unreleased-zip"; rm -rf "$zip_src" && cp -R "$src" "$zip_src" && rm -rf "$zip_src/.git" && cp "$work/changelog-unreleased.md" "$zip_src/CHANGELOG.md"
zip_app="$work/unreleased-zip-app"; new_repo "$zip_app"
out="$(bash "$zip_src/install.sh" "$zip_app" 2>&1)"
if [ "$(head -n 1 "$zip_app/.satt/manifest" | tr -d '\r')" = "# saasallthethings $version + unreleased" ] \
    && ! grep -q '^# source ' "$zip_app/.satt/manifest" && printf '%s\n' "$out" | grep -qxF "Installed $version + unreleased: a development snapshot, not a release. The latest release is at https://github.com/Freakling/SaaSAllTheThings/releases."; then
  ok "a source without a git checkout (a release zip) records '+ unreleased' with no commit"
else
  bad "a source without a git checkout records '+ unreleased' with no commit" "$out"
fi
for empty in empty none; do
  rel_src="$work/release-$empty"; src_copy "$rel_src" "$work/changelog-$empty.md"
  rel_sha="$(git -C "$rel_src" rev-parse --short HEAD)"
  rel_app="$work/release-$empty-app"; new_repo "$rel_app"
  out="$(bash "$rel_src/install.sh" "$rel_app" 2>&1)"; expect_status "installs from a release ($empty Unreleased)" 0 $? "$out"
  if [ "$(head -n 1 "$rel_app/.satt/manifest" | tr -d '\r')" = "# saasallthethings $version" ] && grep -qxF "# source $rel_sha" "$rel_app/.satt/manifest" \
      && ! printf '%s' "$out" | grep -qE 'unreleased|development snapshot'; then
    ok "a release ($empty Unreleased) records the plain version and its commit, and doesn't say unreleased"
  else
    bad "a release ($empty Unreleased) records the plain version and its commit" "$(head -n 3 "$rel_app/.satt/manifest")"
  fi
done
# Upgrade detection reads the version out of an unreleased manifest, and skips the source line.
up_app="$work/upgrade-app"; new_repo "$up_app"
bash "$work/release-none/install.sh" "$up_app" >/dev/null 2>&1
{ printf '# saasallthethings 0.8.0 + unreleased (abc1234)\n'; tail -n +2 "$up_app/.satt/manifest"; } > "$work/manifest-up" && cp "$work/manifest-up" "$up_app/.satt/manifest"
out="$(bash "$work/release-none/install.sh" "$up_app" 2>&1)"
expect_output "an upgrade from an unreleased 0.8.0 reads the old version as 0.8.0" "upgraded from 0.8.0 to $version" "$out"
{ printf '# saasallthethings %s + unreleased (abc1234)\n' "$version"; tail -n +2 "$up_app/.satt/manifest"; } > "$work/manifest-up" && cp "$work/manifest-up" "$up_app/.satt/manifest"
out="$(bash "$work/release-none/install.sh" "$up_app" 2>&1)"
expect_output "a reinstall over an unreleased manifest of the same version says reinstalled" "$version reinstalled" "$out"

# A Windows clone with core.autocrlf=true, and an editor that saved CRLF.
crlf_src="$work/crlf-src"; new_repo "$crlf_src"
bash "$src/install.sh" "$crlf_src" >/dev/null 2>&1 && (cd "$crlf_src" && git add -A && git_q commit -qm install)
git -c core.autocrlf=true clone -q "$crlf_src" "$work/crlf" && cd "$work/crlf" && git config core.autocrlf true
[ -f .satt/rules.md ] && ok "a clone carries the installed framework" || bad "a clone carries the installed framework"
awk '{ printf "%s\r\n", $0 }' .satt/rules.md > "$work/crlf-rules" && cp "$work/crlf-rules" .satt/rules.md
out="$(bash "$src/install.sh" . 2>&1)"; status=$?
expect_status "reinstalls in a CRLF clone" 0 "$status" "$out"
expect_output "reports that clone as reinstalled" "reinstalled" "$out"
expect_no_output "CRLF line endings don't count as local edits" "CONFLICT|kept your changes" "$out"
cd "$app" || exit 1
git checkout -q -- .satt 2>/dev/null; git add -A >/dev/null 2>&1; git_q commit -qm "after installer tests" >/dev/null 2>&1

# put with a name that has no slash writes a file in the current folder (it made a folder of that name
# before), and a name with a folder still makes the folder first.
(cd "$work" && mkdir -p put-scratch && cd put-scratch && put notes.txt x && put sub/a.txt y && [ -f notes.txt ] && [ "$(< notes.txt)" = x ] && [ -f sub/a.txt ] && [ "$(< sub/a.txt)" = y ]) 2>/dev/null
expect_status "put writes a name without a slash as a file, and a name with a folder under its folder" 0 $?

# --- OpenClaw -------------------------------------------------------------------------------------
echo "OpenClaw"
# --detect says which assistants it finds, and installs nothing.
mkdir -p "$work/detect-app" "$work/detect-home/.openclaw" "$work/detect-bin"; git -C "$work/detect-app" init -q
printf '#!/bin/sh\n' > "$work/detect-bin/claude"; chmod +x "$work/detect-bin/claude"
out="$(HOME="$work/detect-home" CLAUDE_CONFIG_DIR= OPENCLAW_STATE_DIR= PATH="$work/detect-bin:/usr/bin:/bin" bash "$src/install.sh" --detect "$work/detect-app" 2>&1)"; expect_status "the installer detects assistants" 0 $? "$out"
expect_line "it finds Claude Code by its program" "^claude: yes [(]claude is installed[)]$" "$out"
expect_line "and OpenClaw by its folder" "^openclaw: yes [(].*/.openclaw exists[)]$" "$out"
[ "$(ls -A "$work/detect-app")" = .git ] && ok "and installs nothing" || bad "and installs nothing" "$(ls -A "$work/detect-app")"
out="$(HOME="$work" CLAUDE_CONFIG_DIR= OPENCLAW_STATE_DIR= PATH="/usr/bin:/bin" bash "$src/install.sh" --detect "$work/detect-app" 2>&1)"
expect_line "it says when an assistant isn't there" "^openclaw: no$" "$out"
# --director makes director/ and its README for onboarding, only where they are missing, and installs nothing. The guards let its
# commands through, exactly as ONBOARDING.md writes them (the assistant's own writes there are refused).
dir_app="$work/director-app"; mkdir -p "$dir_app"
out="$(bash "$src/install.sh" --director "$dir_app" 2>&1)"; expect_status "makes director/ without installing" 0 $? "$out"
[ -s "$dir_app/director/README.md" ] && [ ! -e "$dir_app/director/ui" ] && [ "$(ls -A "$dir_app")" = director ] \
  && ok "--director makes director/ and its README, and nothing else" || bad "--director makes director/ and its README, and nothing else" "$(ls -AR "$dir_app")"
echo "my own" > "$dir_app/director/README.md"; echo sketch > "$dir_app/director/notes.md"
out="$(cd "$dir_app" && bash "$src/install.sh" --director-ui . 2>&1)"; expect_status "adds director/ui/ when asked" 0 $? "$out"
[ -d "$dir_app/director/ui" ] && [ "$(cat "$dir_app/director/README.md" "$dir_app/director/notes.md")" = "my own
sketch" ] && ok "--director-ui adds director/ui/ and leaves what is in director/" || bad "--director-ui adds director/ui/ and leaves what is in director/" "$(ls -AR "$dir_app")"
_dc_bad=""
for c in "$(grep -o 'bash "\$SATT/install\.sh" --director \.' "$src/ONBOARDING.md" | head -n 1)" "$(grep -o 'bash "\$SATT/install\.sh" --director-ui \.' "$src/ONBOARDING.md" | head -n 1)"; do
  [ -n "$c" ] || { _dc_bad="$_dc_bad; ONBOARDING.md lacks a command"; continue; }
  c="${c//\"/\\\"}"
  o="$(cd "$dir_app" && printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$c" | bash "$src/framework/.claude/hooks/guard-commands.sh" 2>&1)" && [ -z "$o" ] || _dc_bad="$_dc_bad; $c: $o"
done
[ -z "$_dc_bad" ] && ok "the command guard passes ONBOARDING.md's commands that make director/" || bad "the command guard passes ONBOARDING.md's commands that make director/" "$_dc_bad"
# One onboarding for both: it detects, has the human confirm, installs for the chosen ones, and ends with the doctor.
_ob="$src/ONBOARDING.md"; _ob_bad=""; _ob_at=0
for c in 'bash "$SATT/install.sh" --detect .' '**Confirm.** Tell the human what was found' '--tools <claude|openclaw|claude,openclaw|none> .' '`tools/check.cfg` › `[deploy] dev-apps`' \
  '## 11. OpenClaw' 'node .openclaw/setup.mjs --agent <id>' 'node .openclaw/doctor.mjs --model <provider/model>' '`Model sizing for OpenClaw` block' '**Done** when the doctor ends with "All good"'; do
  _ob_n="$(awk -v from="$_ob_at" -v s="$c" 'NR >= from && index($0, s) { print NR; exit }' "$_ob")"
  [ -n "$_ob_n" ] && _ob_at="$_ob_n" || _ob_bad="$_ob_bad; $c"
done
[ -z "$_ob_bad" ] && ok "onboarding detects the assistants, has them confirmed, asks about dev deploys and ends with the doctor, in that order" \
  || bad "onboarding detects the assistants, has them confirmed, asks about dev deploys and ends with the doctor, in that order" "missing or out of order:$_ob_bad"
# --tools picks the assistant adapters. OpenClaw's skills are copies of the Claude ones, made by the installer.
tools_app="$work/tools-both"; new_repo "$tools_app"
out="$(bash "$src/install.sh" --tools claude,openclaw "$tools_app" 2>&1)"; expect_status "installs for Claude Code and OpenClaw" 0 $? "$out"
[ -f "$tools_app/.claude/settings.json" ] && [ -f "$tools_app/CLAUDE.md" ] && diff -r "$src/framework/.claude/skills" "$tools_app/.agents/skills" >/dev/null \
  && ok "both adapters are there, and .agents/skills is the same as the Claude skills" \
  || bad "both adapters are there, and .agents/skills is the same as the Claude skills" "$out $(diff -r "$src/framework/.claude/skills" "$tools_app/.agents/skills" 2>&1)"
[ ! -e "$src/framework/.agents/skills" ] && ok "the framework keeps one copy of the skills" \
  || bad "the framework keeps one copy of the skills" "framework/.agents/skills exists: the installer makes it from framework/.claude/skills"
grep -q "$(printf '\t').agents/skills/next-task/SKILL.md$" "$tools_app/.satt/manifest" && grep -qxF '# tools claude openclaw' "$tools_app/.satt/manifest" \
  && grep -qxF '/.agents/skills/** text eol=lf' "$tools_app/.gitattributes" \
  && ok "the manifest records the skills and the choice, and .gitattributes covers them" || bad "the manifest records the skills and the choice, and .gitattributes covers them" "$(head -n 4 "$tools_app/.satt/manifest")"
printf 'my own line\n' >> "$tools_app/.agents/skills/prune/SKILL.md"
rm "$tools_app/.agents/skills/align/SKILL.md"
out="$(bash "$src/install.sh" "$tools_app" 2>&1)"; expect_status "an upgrade without --tools runs" 0 $? "$out"
expect_output "it keeps the earlier choice, and puts back only the missing skill" "1 new, 0 updated" "$out"
grep -q 'my own line' "$tools_app/.agents/skills/prune/SKILL.md" && cmp -s "$src/framework/.claude/skills/align/SKILL.md" "$tools_app/.agents/skills/align/SKILL.md" \
  && ok "and a skill the app changed stays as it is" || bad "and a skill the app changed stays as it is" "$out"
# A skill the app and this version both changed: the new one, from the skills' one source, is written beside it.
awk -F'\t' -v OFS='\t' '$2 == ".agents/skills/prune/SKILL.md" { $1 = "0" } { print }' "$tools_app/.satt/manifest" > "$work/manifest-both" && cp "$work/manifest-both" "$tools_app/.satt/manifest"
out="$(bash "$src/install.sh" "$tools_app" 2>&1)"
cmp -s "$src/framework/.claude/skills/prune/SKILL.md" "$tools_app/.agents/skills/prune/SKILL.md.satt-new" && grep -q 'my own line' "$tools_app/.agents/skills/prune/SKILL.md" \
  && ok "one both sides changed gets the new version beside it" || bad "one both sides changed gets the new version beside it" "$out"

claw_app="$work/tools-claw"; new_repo "$claw_app"
out="$(bash "$src/install.sh" --tools=openclaw "$claw_app" 2>&1)"; expect_status "installs for OpenClaw alone" 0 $? "$out"
[ ! -e "$claw_app/.claude" ] && [ ! -e "$claw_app/CLAUDE.md" ] && [ -f "$claw_app/.agents/skills/next-task/SKILL.md" ] && [ -f "$claw_app/AGENTS.md" ] \
  && ok "OpenClaw alone gets the core and its skills, and no Claude files" || bad "OpenClaw alone gets the core and its skills, and no Claude files" "$(ls -A "$claw_app")"
_guards_same=1
for _g in guard-commands.sh guard-authority.sh record-approval.sh record-paths.sh record-watch.sh; do
  cmp -s "$src/framework/.claude/hooks/$_g" "$claw_app/.openclaw/plugin/guards/$_g" || _guards_same=0
done
for _g in builder reviewer researcher; do cmp -s "$src/framework/.claude/agents/$_g.md" "$claw_app/.openclaw/plugin/roles/$_g.md" || _guards_same=0; done
[ "$_guards_same" -eq 1 ] && [ ! -e "$src/framework/.openclaw/plugin/guards" ] && ok "the OpenClaw plugin gets copies of the guards, which have one source" \
  || bad "the OpenClaw plugin gets copies of the guards, which have one source" "$(ls -R "$claw_app/.openclaw" 2>&1)"
if command -v node >/dev/null 2>&1; then
  mkdir -p "$claw_app/director" "$work/not-a-project"
  out="$(node "$src/tests/openclaw-plugin.mjs" "$claw_app" "$work/not-a-project" 2>&1)"; _rc=$?
  printf '%s\n' "$out" | grep -E '^  (ok|note) ' || true
  _n="$(printf '%s\n' "$out" | grep -c '^  ok ')"; passed=$((passed + _n))
  [ "$_rc" -eq 0 ] && [ "$_n" -gt 0 ] && ok "the OpenClaw plugin loads the rules and runs the guards" \
    || bad "the OpenClaw plugin loads the rules and runs the guards" "$(printf '%s\n' "$out" | grep -v '^  ok ')"
else
  printf '  skip  the OpenClaw plugin (needs Node)\n'
fi
# setup.mjs, doctor.mjs and the model test come with the OpenClaw adapter, and an upgrade keeps them in step.
_scripts=1
for _g in openclaw programs setup doctor qualify; do
  cmp -s "$src/framework/.openclaw/$_g.mjs" "$claw_app/.openclaw/$_g.mjs" && grep -q "$(printf '\t').openclaw/$_g.mjs$" "$claw_app/.satt/manifest" || _scripts=0
done
[ "$_scripts" -eq 1 ] && ok "OpenClaw gets the setup, the programs list, the doctor and the model test" || bad "OpenClaw gets the setup, the programs list, the doctor and the model test" "$(ls -A "$claw_app/.openclaw" 2>&1)"
rm "$claw_app/.openclaw/doctor.mjs"
grep -v "$(printf '\t').openclaw/qualify.mjs$" "$claw_app/.satt/manifest" > "$work/manifest-claw" && cp "$work/manifest-claw" "$claw_app/.satt/manifest"
rm "$claw_app/.openclaw/qualify.mjs"
out="$(bash "$src/install.sh" "$claw_app" 2>&1)"
cmp -s "$src/framework/.openclaw/doctor.mjs" "$claw_app/.openclaw/doctor.mjs" && cmp -s "$src/framework/.openclaw/qualify.mjs" "$claw_app/.openclaw/qualify.mjs" \
  && ok "an upgrade puts back a missing script and adds a new one" || bad "an upgrade puts back a missing script and adds a new one" "$out"
if command -v node >/dev/null 2>&1; then
  scripts_app="$work/scripts-claw"; new_repo "$scripts_app"
  bash "$src/install.sh" --tools openclaw "$scripts_app" >/dev/null 2>&1; mkdir -p "$scripts_app/director"
  out="$(node "$src/tests/openclaw-scripts.mjs" "$scripts_app" 2>&1)"; _rc=$?
  printf '%s\n' "$out" | grep -E '^  ok ' || true
  _n="$(printf '%s\n' "$out" | grep -c '^  ok ')"; passed=$((passed + _n))
  [ "$_rc" -eq 0 ] && [ "$_n" -gt 0 ] && ok "the OpenClaw setup, doctor and model test work, against a stand-in for OpenClaw" \
    || bad "the OpenClaw setup, doctor and model test work, against a stand-in for OpenClaw" "$(printf '%s\n' "$out" | grep -v '^  ok ')"
else
  printf '  skip  the OpenClaw setup and doctor (needs Node)\n'
fi
plain_app="$work/tools-default"; new_repo "$plain_app"
out="$(bash "$src/install.sh" "$plain_app" 2>&1)"
[ -f "$plain_app/.claude/settings.json" ] && [ -f "$plain_app/CLAUDE.md" ] && [ ! -e "$plain_app/.agents" ] && [ ! -e "$plain_app/.openclaw" ] \
  && ok "without --tools a new app gets the Claude Code adapter only" || bad "without --tools a new app gets the Claude Code adapter only" "$out"

# An app from before --tools has no # tools line: it keeps the Claude adapter. Changing the choice removes
# the adapter that isn't chosen any more, except a file the app changed.
grep -v '^# tools ' "$plain_app/.satt/manifest" > "$work/manifest-old" && cp "$work/manifest-old" "$plain_app/.satt/manifest"
out="$(bash "$src/install.sh" "$plain_app" 2>&1)"
expect_output "an app from before --tools keeps the Claude adapter" "0 new, 0 updated" "$out"
printf '# mine\n' >> "$plain_app/.claude/hooks/release-check.sh"
out="$(bash "$src/install.sh" --tools openclaw "$plain_app" 2>&1)"; expect_status "changes the choice" 0 $? "$out"
[ ! -e "$plain_app/.claude/settings.json" ] && [ -f "$plain_app/.claude/hooks/release-check.sh" ] && [ -f "$plain_app/.agents/skills/design/SKILL.md" ] \
  && ok "the old adapter goes, apart from the file the app changed, and the new one arrives" \
  || bad "the old adapter goes, apart from the file the app changed, and the new one arrives" "$out"
out="$(bash "$src/install.sh" --tools codex "$core_only" 2>&1)"; expect_status "refuses an unknown tool" 1 $? "$out"
expect_output "and names the ones it knows" "known: claude openclaw, none" "$out"
out="$(bash "$src/install.sh" --tools none,claude "$core_only" 2>&1)"; expect_status "refuses none beside a tool" 1 $? "$out"
out="$(cd "$core_only" && bash "$src/install.sh" --tools 2>&1)"; expect_status "refuses --tools without a value" 1 $? "$out"

# --- command guard (Claude Code PreToolUse hook on Bash) ----------------------------------------
echo "command guard"
# The wildcard git rules take any flag, and some git flags write a file (--output), read a file
# outside the repository (--no-index, commit -F and --file) or run a configured command
# (--ext-diff, grep -O and --open-files-in-pager), none of which should run without the human (the
# docs repo's security assessment, product/security/2026-10-29.md, F1, and its item B14). A template
# that allows a wildcard git rule has to carry its deny rules (four for diff, log, show, stash and
# commit; two for grep); the hook's cases (below) cover the rest.
git_deny_missing() { # git_deny_missing <settings file>: the deny rules it lacks, for the wildcard git rules it allows
  local rule allow deny
  allow="$(sed -n '/"allow": *\[/,/\]/p' "$1")"
  deny="$(sed -n '/"deny": *\[/,/\]/p' "$1")"
  if printf '%s\n' "$allow" | grep -qE '"Bash\(git (diff|log|show|stash|commit) \*\)"'; then
    for rule in 'Bash(git *--output*)' 'Bash(git *--no-index*)' 'Bash(git *--ext-diff*)' 'Bash(git commit *--file*)'; do
      printf '%s\n' "$deny" | grep -qF "\"$rule\"" || printf '%s\n' "$rule"
    done
  fi
  if printf '%s\n' "$allow" | grep -qF '"Bash(git grep *)"'; then
    for rule in 'Bash(git grep *--open*)' 'Bash(git grep *-O*)'; do
      printf '%s\n' "$deny" | grep -qF "\"$rule\"" || printf '%s\n' "$rule"
    done
  fi
}
# The credential stores and the secret files: the Read tool may not open the gh CLI's token file, git's
# credentials, ~/.ssh, or a .env, *.pem or *.key file, nor a .env.<suffix> file that holds values (the docs
# repo's item T253 adds the twelve .env.<suffix> rules, which name the common suffixes). Each of these Read
# rules has to be in the deny list, named exactly.
read_deny_missing() { # read_deny_missing <settings file>: the Read rules it doesn't deny
  local rule deny
  deny="$(sed -n '/"deny": *\[/,/\]/p' "$1")"
  for rule in 'Read(~/.ssh/**)' 'Read(~/.git-credentials)' 'Read(~/.config/git/credentials)' \
      'Read(~/.config/gh/**)' 'Read(~/AppData/Roaming/GitHub CLI/**)' \
      'Read(.env)' 'Read(**/.env)' 'Read(*.pem)' 'Read(**/*.pem)' 'Read(*.key)' 'Read(**/*.key)' \
      'Read(.env.local)' 'Read(**/.env.local)' 'Read(.env.*.local)' 'Read(**/.env.*.local)' \
      'Read(.env.development)' 'Read(**/.env.development)' 'Read(.env.production)' 'Read(**/.env.production)' \
      'Read(.env.staging)' 'Read(**/.env.staging)' 'Read(.env.test)' 'Read(**/.env.test)'; do
    printf '%s\n' "$deny" | grep -qF "\"$rule\"" || printf '%s\n' "$rule"
  done
}
if [ ! -f "$settings" ]; then
  bad "the settings template is missing, so its git deny rules can't be checked"
elif [ -n "$(git_deny_missing "$settings")" ]; then
  bad "the settings template allows a wildcard git rule but doesn't deny these (git flags that write or read any file, or run a command):" "$(git_deny_missing "$settings")"
else
  ok "the settings template denies git's file-writing, file-reading and external-command flags next to its wildcard git rules"
fi
if [ ! -f "$settings" ]; then
  bad "the settings template is missing, so its credential-store and secret-file Read rules can't be checked"
elif [ -n "$(read_deny_missing "$settings")" ]; then
  bad "the settings template lets the Read tool open the credential stores (the gh CLI's, git's credentials, ~/.ssh) or the secret files (.env, the .env.<suffix> files with values, *.pem, *.key):" "$(read_deny_missing "$settings")"
else
  ok "the settings template denies the Read tool the gh CLI's, git's and SSH credential stores, and the .env, .env.<suffix>, *.pem and *.key files"
fi
# The check is tested on planted settings, so a change that stops it flagging a missing rule fails here.
git_planted=""
printf '{\n  "permissions": {\n    "allow": [\n      "Bash(git diff *)"\n    ],\n    "deny": [\n      "Read(.env)"\n    ]\n  }\n}\n' > "$work/git-deny-none.json"
[ "$(git_deny_missing "$work/git-deny-none.json" | wc -l | tr -d ' ')" = 4 ] || git_planted="$git_planted none"
for git_rule in 'git log' 'git show' 'git stash' 'git commit'; do
  printf '{\n  "permissions": {\n    "allow": [\n      "Bash(%s *)"\n    ],\n    "deny": [\n      "Bash(git *--output*)"\n    ]\n  }\n}\n' \
    "$git_rule" > "$work/git-deny-one.json"
  [ "$(git_deny_missing "$work/git-deny-one.json" | wc -l | tr -d ' ')" = 3 ] || git_planted="$git_planted $git_rule"
done
printf '{\n  "permissions": {\n    "allow": [\n      "Bash(git status)",\n      "Bash(git add *)"\n    ]\n  }\n}\n' > "$work/git-deny-no-wildcard.json"
[ -z "$(git_deny_missing "$work/git-deny-no-wildcard.json")" ] || git_planted="$git_planted no-wildcard"
printf '{\n  "permissions": {\n    "allow": [\n      "Bash(git grep *)"\n    ],\n    "deny": [\n      "Bash(git *--output*)"\n    ]\n  }\n}\n' > "$work/git-deny-grep.json"
[ "$(git_deny_missing "$work/git-deny-grep.json" | wc -l | tr -d ' ')" = 2 ] || git_planted="$git_planted grep"
printf '{\n  "permissions": {\n    "allow": [\n      "Bash(git grep *)"\n    ],\n    "deny": [\n      "Bash(git grep *--open*)"\n    ]\n  }\n}\n' > "$work/git-deny-grep-one.json"
[ "$(git_deny_missing "$work/git-deny-grep-one.json")" = 'Bash(git grep *-O*)' ] || git_planted="$git_planted grep-one"
printf '{\n  "permissions": {\n    "allow": [\n      "Bash(git grep *)"\n    ],\n    "deny": [\n      "Bash(git grep *--open*)",\n      "Bash(git grep *-O*)"\n    ]\n  }\n}\n' > "$work/git-deny-grep-all.json"
[ -z "$(git_deny_missing "$work/git-deny-grep-all.json")" ] || git_planted="$git_planted grep-all"
[ -z "$git_planted" ] && ok "the git deny check flags each missing deny rule, and passes settings with no wildcard git rule" \
  || bad "the git deny check misses a planted case:$git_planted"
# The same for the Read rules, on planted settings.
read_planted=""
printf '{\n  "permissions": {\n    "allow": [\n      "Bash(git status)"\n    ]\n  }\n}\n' > "$work/read-deny-none.json"
[ "$(read_deny_missing "$work/read-deny-none.json" | wc -l | tr -d ' ')" = 23 ] || read_planted="$read_planted none"
printf '{\n  "permissions": {\n    "deny": [\n      "Read(~/.ssh/**)",\n      "Read(~/.git-credentials)",\n      "Read(~/.config/git/credentials)",\n      "Read(~/.config/gh/**)",\n      "Read(.env)",\n      "Read(**/.env)",\n      "Read(.env.local)",\n      "Read(**/.env.local)",\n      "Read(.env.*.local)",\n      "Read(**/.env.*.local)",\n      "Read(.env.development)",\n      "Read(**/.env.development)",\n      "Read(.env.production)",\n      "Read(**/.env.production)",\n      "Read(.env.staging)",\n      "Read(**/.env.staging)",\n      "Read(.env.test)",\n      "Read(**/.env.test)",\n      "Read(*.pem)",\n      "Read(**/*.pem)",\n      "Read(*.key)",\n      "Read(**/*.key)"\n    ]\n  }\n}\n' > "$work/read-deny-four.json"
[ "$(read_deny_missing "$work/read-deny-four.json")" = 'Read(~/AppData/Roaming/GitHub CLI/**)' ] || read_planted="$read_planted four"
printf '{\n  "permissions": {\n    "deny": [\n      "Read(~/.ssh/**)",\n      "Read(~/.git-credentials)",\n      "Read(~/.config/git/credentials)",\n      "Read(~/.config/gh/**)",\n      "Read(~/AppData/Roaming/GitHub CLI/**)",\n      "Read(.env)",\n      "Read(**/.env)",\n      "Read(.env.local)",\n      "Read(**/.env.local)",\n      "Read(.env.*.local)",\n      "Read(**/.env.*.local)",\n      "Read(.env.development)",\n      "Read(**/.env.development)",\n      "Read(.env.production)",\n      "Read(**/.env.production)",\n      "Read(.env.staging)",\n      "Read(**/.env.staging)",\n      "Read(.env.test)",\n      "Read(**/.env.test)",\n      "Read(*.pem)",\n      "Read(**/*.pem)",\n      "Read(*.key)",\n      "Read(**/*.key)"\n    ]\n  }\n}\n' > "$work/read-deny-all.json"
[ -z "$(read_deny_missing "$work/read-deny-all.json")" ] || read_planted="$read_planted all"
# A secret file written in a shorter form doesn't count: this one lacks Read(**/*.pem) and nothing else.
printf '{\n  "permissions": {\n    "deny": [\n      "Read(~/.ssh/**)",\n      "Read(~/.git-credentials)",\n      "Read(~/.config/git/credentials)",\n      "Read(~/.config/gh/**)",\n      "Read(~/AppData/Roaming/GitHub CLI/**)",\n      "Read(.env)",\n      "Read(**/.env)",\n      "Read(.env.local)",\n      "Read(**/.env.local)",\n      "Read(.env.*.local)",\n      "Read(**/.env.*.local)",\n      "Read(.env.development)",\n      "Read(**/.env.development)",\n      "Read(.env.production)",\n      "Read(**/.env.production)",\n      "Read(.env.staging)",\n      "Read(**/.env.staging)",\n      "Read(.env.test)",\n      "Read(**/.env.test)",\n      "Read(*.pem)",\n      "Read(*.key)",\n      "Read(**/*.key)"\n    ]\n  }\n}\n' > "$work/read-deny-no-recursive-pem.json"
[ "$(read_deny_missing "$work/read-deny-no-recursive-pem.json")" = 'Read(**/*.pem)' ] || read_planted="$read_planted recursive-pem"
[ -z "$read_planted" ] && ok "the Read deny check flags each missing credential-store and secret-file rule, and passes settings that deny all twenty-three" \
  || bad "the Read deny check misses a planted case:$read_planted"
nl=$'\n'
guard_dir="$work/guard-cases"; mkdir -p "$guard_dir"
git_fail=""
guard_report() { # guard_report <failed cases> <what is wrong> <what holds>: one line for a block of cases, and the failed ones under it
  if [ -n "$1" ]; then
    bad "$2"
    printf '%s\n' "${1#$'\n'}" | sed 's/^/          /'
  else ok "$3"; fi
  git_fail=""
}
# json_str <text>: sets JSON_STR to the text as the inside of a JSON string, with \, ", a line break, a tab and a return escaped. (A ${//}
# replacement left a backslash single and turned a line break into n, so a newline case reached the guard as a joined word.)
json_str() {
  local s="$1" out="" i c
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:i:1}"
    case $c in
      '\') out+='\\' ;;
      '"') out+='\"' ;;
      $'\n') out+='\n' ;;
      $'\t') out+='\t' ;;
      $'\r') out+='\r' ;;
      *) out+="$c" ;;
    esac
  done
  JSON_STR="$out"
}
# The guard cases (Director-Driven-Development B41). guard queues a case: its JSON payload goes to a file, and its expected
# exit code, tool and text are kept. guard_run runs the queued cases, guard_jobs at a time, each as its own run of the hook
# with its own payload, then checks every exit code against that case's expected one, in the order the cases were queued,
# so a failure names its case and why. Each block of cases ends with guard_run and guard_report. A case may name a word its
# message must hold (the fourth argument, matched in any case), so a block that exits 2 is shown to be blocked by its own rule.
guard_jobs=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4); [ "$guard_jobs" -le 8 ] || guard_jobs=8
guard_cmds=(); guard_exps=(); guard_tools=(); guard_pats=()
guard() { # guard <expected-exit> <command> [tool name: Bash by default, or PowerShell] [a word the hook's message must hold]
  local n=${#guard_cmds[@]} tool="${3:-Bash}"
  json_str "$2"
  printf '{"session_id":"s","tool_name":"%s","tool_input":{"command":"%s","description":"run"}}' "$tool" "$JSON_STR" > "$guard_dir/$n.json"
  guard_cmds+=("$2"); guard_exps+=("$1"); guard_tools+=("$tool"); guard_pats+=("${4:-}")
}
guard_run() {
  local n=${#guard_cmds[@]} first i k
  local -a pid=() rc=()
  for ((first = 0; first < n; first += guard_jobs)); do
    for ((k = 0; k < guard_jobs && first + k < n; k++)); do
      bash .claude/hooks/guard-commands.sh < "$guard_dir/$((first + k)).json" >/dev/null 2>"$guard_dir/$((first + k)).err" &
      pid[k]=$!
    done
    for ((k = 0; k < guard_jobs && first + k < n; k++)); do
      wait "${pid[k]}"; rc[first + k]=$?
    done
  done
  for ((i = 0; i < n; i++)); do
    if [ "${rc[i]}" -ne "${guard_exps[i]}" ]; then
      git_fail="$git_fail"$'\n'"  guard exited ${rc[i]}, expected ${guard_exps[i]} (${guard_tools[i]}): ${guard_cmds[i]//$'\n'/ NL }"
    elif [ -n "${guard_pats[i]}" ] && ! grep -qi -- "${guard_pats[i]}" "$guard_dir/$i.err"; then
      git_fail="$git_fail"$'\n'"  guard's message doesn't name ${guard_pats[i]} (${guard_tools[i]}): ${guard_cmds[i]//$'\n'/ NL }"
    fi
  done
  guard_cmds=(); guard_exps=(); guard_tools=(); guard_pats=()
  rm -f "$guard_dir"/*.json "$guard_dir"/*.err
}
for cmd in 'git commit -m x --no-verify' 'git commit -nm "x"' 'git push origin main --force' \
    'git push --force-with-lease=main origin' 'git push origin +main' 'git reset HEAD --hard' \
    'git -c core.hooksPath=/dev/null commit -m x' 'git config core.hooksPath ""' 'cd x && git clean -fd' \
    'git checkout -- .' 'git restore .' 'git stash drop' 'git branch -D topic' 'git checkout -f main' \
    'azd down --purge' 'az group delete -n rg-orderdesk-dev --yes' 'az cosmosdb delete -n x -g y' \
    'az deployment group create -g rg --template-file main.bicep --mode Complete' \
    'az keyvault secret sh''ow --vault-name kv --name db' 'az ad app credential reset --id 123'; do
  guard 2 "$cmd"
done
for cmd in 'git status --short' 'git commit -m "feat: x (T12)" -- a.cs' 'git commit --amend --no-edit' \
    'git push origin feature-flag' 'git restore --staged a.cs' 'git checkout -b topic' 'bash tools/check.sh' \
    'git commit -m "docs: az group delete is for the human" -- a.md' "git commit -m 'fix: handle -f flag' -- a.cs" \
    'git reset --soft HEAD~1' 'az deployment group what-if -g rg --template-file infra/main.bicep' \
    'az bicep build --file infra/main.bicep' 'az ad app federated-credential create --id 1 --parameters fc.json' 'dotnet test'; do
  guard 0 "$cmd"
done
guard_run
guard_report "$git_fail" "the guard hook doesn't block every destructive git command, Azure delete, complete-mode deployment, Key Vault secret read and client secret, or it blocks a plain form" "the guard hook blocks a destructive git command, an Azure delete, a complete-mode deployment, a Key Vault secret read and a client secret, and passes the plain forms"
# The wildcard git allow rules (`git diff *`, `git log *`, `git show *`, `git commit *`, `git grep *`)
# take any flag, and some flags write a file (--output), read a file outside the repository
# (--no-index, commit -F and --file, a `git diff` of a path outside it) or run a configured command
# (--ext-diff; grep -O, which runs its argument as the pager), with no prompt. The hook reads the
# command as the shell hands it to git, so a flag that is quoted, escaped, attached to a short option
# or hidden behind another command is still seen, and a flag named inside a commit message or a
# heredoc body is not. The deny rules in settings.json cover the plain forms; the hook covers the
# rest: commit -F, where a rule can't tell `-F <path>` from `-F -`, and grep's pager flag in its short,
# combined and abbreviated spellings (the docs repo's security assessment,
# product/security/2026-10-29.md, F1, and its item B14).
for cmd in \
    'git log -1 --format=probe --output=/tmp/probe.txt' \
    'git log --output /tmp/probe.txt' \
    'git show --output /tmp/probe.txt HEAD' \
    'git diff --output=probe.txt' \
    'git stash show --output=/tmp/probe.txt' \
    "git log '--output=/tmp/probe.txt'" \
    'git log "--no-index"' \
    'git log --out\put=/tmp/probe.txt' \
    'git log --output="/tmp/my probe.txt"' \
    'git diff --no-index a b' \
    'git diff --no-index /dev/null /etc/hosts' \
    'git log -p --ext-diff' \
    'git diff --ext-diff' \
    'git diff /etc/hosts README.md' \
    'git diff ../other.txt README.md' \
    'git commit -F /tmp/msg.txt' \
    'git commit -F/tmp/msg.txt' \
    'git commit -aF /tmp/msg.txt' \
    'git commit -F "/tmp/my msg.txt"' \
    'git commit --file /tmp/msg.txt' \
    'git commit --file=/tmp/msg.txt' \
    'git commit -F - -F /tmp/msg.txt' \
    'git add -A && git commit -F /tmp/msg.txt' \
    'git -C work/SaaSAllTheThings log --output=/tmp/probe.txt' \
    $'git commit -q -F - <<\'EOF\'\nmsg\nEOF\ngit log --output=/tmp/probe.txt' \
    'git grep -O foo' \
    'git grep -Oecho foo' \
    'git grep -n -Ovim foo' \
    'git grep -iO foo' \
    'git grep -nOvim foo' \
    'git grep -e foo -Oecho' \
    'git grep -A 1 -Oecho foo' \
    'git grep --open-files-in-pager foo' \
    'git grep --open-files-in-pager=echo foo' \
    'git grep --open=echo foo' \
    'git grep --op foo' \
    'git grep "-Obj"' \
    "git grep '-Oecho' foo" \
    'git grep -nO"echo hi" foo' \
    'git grep --"open-files-in-pager"=echo foo' \
    'git -C work/SaaSAllTheThings grep -Oecho foo' \
    'git add . && git grep -Oecho foo'; do
  guard 2 "$cmd"
done
for cmd in \
    'git log --oneline -5' \
    'git diff HEAD' \
    'git diff --cached --stat' \
    'git diff origin/main..HEAD -- docs/index.md' \
    'git show HEAD:README.md' \
    'git commit -m "fix the --output handling"' \
    'git commit -F -' \
    'git commit --file=-' \
    $'git commit -q -F - <<\'EOF\'\nfix the --output and --no-index handling, not -F /tmp/x\nEOF' \
    'git stash list' \
    'git worktree list' \
    'git grep -n foo' \
    "git grep -i -e x -- '*.md'" \
    'git grep -ie -O' \
    'git grep -e -Oecho' \
    'git grep -n "an -Obj pattern"' \
    'git grep -c --no-open-files-in-pager foo' \
    'git grep --only-matching foo' \
    'git log --grep -O'; do
  guard 0 "$cmd"
done
guard_run
guard_report "$git_fail" "the guard hook doesn't block every git flag that writes a file, reads outside the repository or runs a configured command, or it blocks a plain form" "the guard hook blocks the git flags that write a file, read outside the repository or run a configured command, and passes the plain forms"
# The credential stores: ~/.ssh, git's credentials files and the gh CLI's hosts.yml, read by the shell
# in any spelling of the path (the Read tool is denied them in settings.json), and the commands that
# print a stored credential (the docs repo's item B15).
for cmd in \
    'cat ~/.ssh/id_ed25519' \
    'head "$HOME/.git-credentials"' \
    'cat ~/.config/gh/hosts.yml' \
    'less "/c/Users/V/AppData/Roaming/GitHub CLI/hosts.yml"' \
    'cat "C:\Users\V\.ssh\id_rsa"' \
    'tail -n 5 ${HOME}/.config/git/credentials' \
    'cd ~ && strings .ssh/known_hosts' \
    'gh auth token' \
    'gh auth status -t' \
    'gh auth status --show-token' \
    "printf 'protocol=https\\nhost=github.com\\n' | git credential fill" \
    "printf 'protocol=https\\nhost=github.com\\n' | git credential get"; do
  guard 2 "$cmd"
done
for cmd in \
    'cat README.md' \
    'cat docs/how-to/where.md' \
    'grep -n ssh docs/how-to/trouble.md' \
    'git log --oneline -3' \
    'ls ~/.ssh' \
    'gh auth status' \
    'git commit -m "docs: gh auth token prints the stored token"'; do
  guard 0 "$cmd"
done
# The secret files: .env, *.pem and *.key read by the shell, relative, from a folder or quoted (the docs
# repo's item T248, as App-Director's guard blocks them). Names that only look like one pass. The .env.<suffix>
# files that hold values are blocked too (the docs repo's item T253), and the committed templates pass.
for cmd in \
    'cat .env' \
    'head ./.env' \
    'cat "certs/server.pem"' \
    'less deploy.key' \
    "head '.env'" \
    'tail -n 5 config/.env' \
    'cat "deploy keys/prod.key"' \
    'strings "C:\certs\server.pem"' \
    'cat .env.local' \
    'head ./.env.production' \
    'cat "config/.env.staging"' \
    'less .env.development.local' \
    "tail '.env.test'" \
    'tail -n 20 .env.local' \
    'cat .env.example .env.local' \
    'cat .env.example; cat .env.local'; do
  guard 2 "$cmd"
done
for cmd in \
    'cat .env.example' \
    'cat README.md' \
    'cat docs/keys.md' \
    'ls .env' \
    'cat x.env' \
    'cat config/.env.sample' \
    'head .env.template' \
    'cat .env.dist' \
    'ls .env.local'; do
  guard 0 "$cmd"
done
guard_run
guard_report "$git_fail" "the guard hook doesn't block every shell read of a credential store or a secret file, or it blocks an ordinary read" "the guard hook blocks shell reads of the credential stores and the secret files, and the commands that print a stored credential, and passes the templates and ordinary reads"

# A quoted or split no-verify (the docs repo's item B26, as App-Director's guard blocks them): the test runs on the words
# after their quotes are resolved, so '-n', "-n", -""n and --no-ve''rify skip the check as -n and --no-verify do. The
# -- that ends the options stops it, so a -n after it is a pathspec and passes.
for cmd in "git commit '-n' -m x" 'git commit "-n" -m x' 'git commit -""n -m x' "git commit --no-ve''rify -m x" \
    "git commit --no-'verify' -m x" 'git commit -m x --no-ve"rify"' "git commit -'n' -m x" \
    "git commit '-nm' x" 'git commit -m x "-n"'; do
  guard 2 "$cmd"
done
for cmd in "git commit -m x -- '-n'" "git commit -m 'fix: the -n flag' -- a.cs"; do
  guard 0 "$cmd"
done

# Prototypes (.satt/procedures/prototype.md): the harvest removes a worktree, never forced, and leaves deleting
# the branch to the human, so the guard blocks every spelling of what discards a worktree's changes or a
# branch's commits, or overwrites a branch: worktree remove with a force (-f, a cluster with f, --force from its
# first three characters), worktree add -B, -f and --force, branch -D, -d with a force, -M, -C, and -m or -c with
# a force. An unquoted brace expansion or $IFS in a git command could spell such a flag past it, so they are
# blocked too, while git's own @{...} passes; the global options that take a value are read past.
for cmd in \
    'git branch -D proto/quick-add' \
    'git worktree remove --force ../app-proto-quick-add' \
    'git worktree remove --forc ../x' \
    'git worktree remove --f ../x' \
    "git worktree remove '--force' ../x" \
    'git worktree remove ../app-proto-quick-add -f' \
    'git worktree remove -ff ../x' \
    'git -C ../app worktree remove --fo ../x' \
    'git branch -d -f proto/quick-add' \
    'git branch --delete --force proto/quick-add' \
    'git branch --del --forc proto/quick-add' \
    'git branch -df proto/quick-add' \
    'git branch -qD proto/quick-add' \
    'git worktree remove --{force,} x' \
    'git worktree remove -{f,f} x' \
    'git worktree remove x$IFS--force' \
    'git worktree remove x${IFS}--force' \
    'git branch -{D,} x' \
    'git branch -{d..f} x' \
    'git --git-dir .git worktree remove --forc x' \
    'git --work-tree . branch -df x' \
    'git --config-env x=Y worktree remove -f x' \
    'git branch -M a b' \
    'git branch -C a b' \
    'git branch -m -f a b' \
    'git branch --move --force a b' \
    'git branch -cf a b' \
    'git worktree add -B proto/x ../x main' \
    'git worktree add -f ../x proto/x' \
    'git worktree add --forc ../x proto/x'; do
  guard 2 "$cmd"
done
for cmd in \
    'git worktree add --no-track -b proto/quick-add ../app-proto-quick-add main' \
    'git worktree remove ../app-proto-quick-add' \
    'git worktree list' \
    'git branch -d proto/quick-add' \
    'git branch -f topic main' \
    'git branch -uorigin/feature-dev' \
    'git commit -m "git branch -d -f x"' \
    'git log HEAD@{1}' \
    'git log --oneline @{u}..HEAD' \
    'git diff stash@{0}' \
    'git branch -m old new' \
    'git branch -c old new' \
    'git commit -m "a {b,c} message"' \
    'bash tools/prototype.sh start quick-add' \
    'bash tools/prototype.sh remove quick-add'; do
  guard 0 "$cmd"
done
# A command that starts a later line, tab-indented or not, is a command of its own. The command arrives
# JSON-escaped, so its first letter follows the n or t of \n or \t, and a rule that wants a word boundary before
# git, az or azd must read the line break as a separator (the first line must not hide it).
for cmd in \
    $'cd x\ngit branch -D y' \
    $'cd x\n\tgit branch -D y' \
    $'echo hi\ngit push origin main --force' \
    $'echo hi\n\tgit commit -m x --no-verify' \
    $'cd x\ngit worktree remove --force y' \
    $'cd x\ngit log --output=/tmp/probe.txt' \
    $'cd x\nazd down --purge' \
    $'cd x\n\taz group delete -n rg --yes' \
    $'cd x\n\naz keyvault secret show --vault-name kv --name db' \
    '/usr/bin/git branch -D y'; do
  guard 2 "$cmd"
done
for cmd in \
    $'cd x\ngit branch -d y' \
    $'cd x\n\tgit status' \
    $'git add a.md\ngit commit -m "docs: a note" -- a.md' \
    $'cd x\nls' \
    $'cd x\naz account show'; do
  guard 0 "$cmd"
done
guard_run
guard_report "$git_fail" "the guard hook doesn't block every quoted no-verify, prototype branch rule or command on a later line, or it blocks a plain form" "the guard hook blocks a quoted or split no-verify, the prototype branch and worktree rules, and a command on a later line, and passes the plain forms"

# Hangs: Python that reads its script from a heredoc (T309: with a body or without), a polling loop without a limit, a lone long sleep.
nlc=$'\n'
for cmd in "python3 - <<'EOF' 2>/dev/null || echo \"no python\"${nlc}EOF" "python3 - <<EOF${nlc}EOF" \
    "py.exe - <<'PY'${nlc}PY" "python3 - <<'EOF' 2>/dev/null || python - <<'EOF2'${nlc}EOF${nlc}x${nlc}EOF2" \
    "cd x && /usr/bin/python3 - <<'EOF'${nlc}EOF" "python3 - <<'EOF'${nlc}EOF${nlc}echo after" \
    "python - <<-'EOF'${nlc}${nlc}EOF" "python3 - <<'EOF'${nlc}print(1)${nlc}EOF" "python3 - <<EOF 2>/dev/null || echo no${nlc}import sys${nlc}EOF"; do
  guard 2 "$cmd" Bash python
  guard 2 "$cmd" PowerShell python
done
for cmd in \
    'until grep -q "^exit" /tmp/t/tasks/b1.output; do sleep 5; done' 'while true; do sleep 10; done' \
    'until [ -f done.flag ]; do sleep 2; done' 'timeout 900 bash -c "until [ -f f ]; do sleep 2; done"' \
    "timeout 300 bash -c 'until [ -f f ]; do sleep 2; done'" 'timeout 5m bash -c "while sleep 1; do :; done"' \
    'timeout 0 bash -c "until [ -f f ]; do sleep 2; done"' 'while ! grep -q ok /tmp/t/tasks/b1.output; do sleep 3; done' \
    'sleep 300' 'sleep 5m' 'echo hi && sleep 1h' 'sleep 281'; do
  guard 2 "$cmd"
done
for cmd in 'python3 --version' \
    "python3 -c 'print(1)'" 'timeout 240 bash -c "until [ -f f ]; do sleep 2; done"' \
    "(timeout 240s bash -c 'while [ ! -f f ]; do sleep 2; done')" 'cd x && timeout 4m bash -c "until [ -f f ]; do sleep 2; done"' \
    'timeout -k 5 280 bash -c "until [ -f f ]; do sleep 2; done"' \
    'until grep -q "exited with code" /tmp/t/tasks/b1.output; do sleep 5; done' \
    'until grep -qE "exited with code|\[killed\]" /tmp/t/tasks/b1.output; do sleep 5; done' \
    'sleep 5' 'sleep 280' 'sleep 4m' 'sleep 0.5' 'echo "wait: sleep 600"' 'git commit -m "no until loop with sleep" -- a.md' \
    'while read -r l; do echo "$l"; done < f'; do
  guard 0 "$cmd"
done
guard_run
guard_report "$git_fail" "the guard hook doesn't block every hang, or it blocks a bounded wait" "the guard hook blocks Python reading its script from a heredoc, a polling loop without a limit and a long sleep, and passes the bounded forms"
grep -q 'run_in_background' .satt/rules.md && grep -q 'Never feed Python its script from a heredoc' .satt/rules.md && grep -q 'time limit under five minutes' .satt/rules.md \
  && ok "rules.md names the time limit, run_in_background and the Python heredoc" || bad "rules.md says: time limits, run_in_background, never feed Python its script from a heredoc"

# The hook runs under macOS's bash 3.2 too (.claude/CLAUDE.md > Scripts), so it holds no bash 4 form: case conversion (${x,,}, ${x^^}),
# an associative array, mapfile or readarray, coproc, |&, or a negative substring offset (${x: -1}). Comment lines are skipped.
bash4=$(grep -nE '^[^#]*(\$\{[A-Za-z_0-9]+(\[[^]]*\])?(,,|\^\^)\}|(declare|local|typeset) +-[a-zA-Z]*A|(^|[;&| ])(mapfile|readarray) +|(^|[;&| ])coproc +[A-Za-z]|[[:space:]]\|&[[:space:]]|\$\{[A-Za-z_0-9@*]+(\[[^]]*\])?: -[0-9])' .claude/hooks/guard-commands.sh || true)
if [ -z "$bash4" ]; then ok "the guard hook uses no bash 4 form, so it runs under bash 3.2"
else bad "the guard hook uses a bash 4 form (bash 3.2 on macOS has none)" "$bash4"; fi
# bash 3.2 keeps the quotes of a quoted replacement string (${t//x/"$y"}), so the hook replaces text with str_swap, which quotes none.
bash43=$(grep -nE '^[^#]*\$\{[A-Za-z_0-9]+(\[[^]]*\])?//?("[^"]*"|[^/"}]+)/"' .claude/hooks/guard-commands.sh || true)
if [ -z "$bash43" ]; then ok "the guard hook quotes no replacement string, which bash 3.2 would keep"
else bad "the guard hook quotes a replacement string (bash 3.2 keeps the quotes)" "$bash43"; fi

# The guard starts no other process (it runs on every Bash, Monitor and PowerShell call, and a process start is slow on Windows). With no
# PATH only a builtin can run, so "command not found" in its output names a process it tried to start. A spread of the cases that
# reach most of its rules (credential reads, wrappers, substitutions, loops, heredocs, git flags, Azure) is run that way.
nopath_fail=""
for cmd in \
    'git push origin main --force' 'git commit -m x --no-verify' $'git commit -q -F - <<\'EOF\'\nmsg\nEOF' 'git log --output=/tmp/x' \
    'git -c core.pager=x log' 'git branch -df x' 'git worktree remove --force x' 'GIT=git; $GIT push --force' \
    'cat .env.local' 'cat ~/.ssh/id_rsa' 'Get-Content .env' 'gh auth token' 'bash -c "git push --force"' 'eval "cat .env"' \
    'echo $(git push --force)' 'git push "$(echo --force)"' $'git commit \\\n-n -m x' $'# note\\\ngit push --force' \
    'until test -f x; do sleep 1; done' 'sleep 300' 'for ((i=0;i<9;i++)); do sleep 1; done' $'python3 - <<\'EOF\'\nEOF' \
    'until [ -f done ]; do sleep 5; done' 'sleep 600.5' $'$gd = @\'\nx\n\'@\nSet-Content x.gd -Value $gd' \
    'azd down' 'az group delete -n rg' 'az keyvault secret show --name x' 'bash -c "az group delete -n rg"' 'echo $(az ad sp credential reset --id 1)' \
    'Invoke-Expression "git push --force"' 'bash tools/../x.sh' $'cat <<EOF | bash\ngit push --force\nEOF' 'git status' 'ls'; do
  json_str "$cmd"
  for tool in Bash PowerShell; do
    printf '{"session_id":"s","tool_name":"%s","tool_input":{"command":"%s","description":"run"}}' "$tool" "$JSON_STR" > "$guard_dir/nopath.json"
    err=$(PATH=/nonexistent "$BASH" .claude/hooks/guard-commands.sh < "$guard_dir/nopath.json" 2>&1 >/dev/null)
    case $err in *"command not found"*) nopath_fail="$nopath_fail"$'\n'"  ($tool) ${cmd//$'\n'/ NL }: ${err//$'\n'/ | }" ;; esac
  done
done
rm -f "$guard_dir/nopath.json"
guard_report "$nopath_fail" "the guard starts another process" "the guard starts no other process"

# The guard's reading of a command, case by case (Director-Driven-Development T276; the B numbers are its bug IDs): the PowerShell
# tool, the readers of credential files, continuations (a backslash in Bash, a backtick in PowerShell, and the comments
# that end in one), tabs, command substitutions, variables, shell wrappers, wait loops, heredoc bodies, git configuration
# and program flags, quoted and capitalised names, and Invoke-Expression.
if [ ! -f .claude/settings.json ]; then
  bad ".claude/settings.json is missing, so the guard's wiring can't be checked"
else
  git_fail=""
  perm_allow=$(sed -n '/"allow": *\[/,/\]/p' .claude/settings.json)
  if [ ! -f .claude/hooks/guard-commands.sh ]; then
    git_fail="$git_fail"$'\n'"  .claude/hooks/guard-commands.sh is missing"
  else
    for cmd in \
        'git log -1 --format=probe --output=/tmp/probe.txt' \
        'git log --output /tmp/probe.txt' \
        'git show --output /tmp/probe.txt HEAD' \
        'git diff --output=probe.txt' \
        'git stash show --output=/tmp/probe.txt' \
        "git log '--output=/tmp/probe.txt'" \
        'git log "--no-index"' \
        'git log --out\put=/tmp/probe.txt' \
        'git log --output="/tmp/my probe.txt"' \
        'git diff --no-index a b' \
        'git diff --no-index /dev/null /etc/hosts' \
        'git log -p --ext-diff' \
        'git diff --ext-diff' \
        'git diff /etc/hosts README.md' \
        'git diff ../other.txt README.md' \
        'git commit -F /tmp/msg.txt' \
        'git commit -F/tmp/msg.txt' \
        'git commit -aF /tmp/msg.txt' \
        'git commit -F "/tmp/my msg.txt"' \
        'git commit --file /tmp/msg.txt' \
        'git commit --file=/tmp/msg.txt' \
        'git commit -F - -F /tmp/msg.txt' \
        'git add -A && git commit -F /tmp/msg.txt' \
        'git -C work/SaaSAllTheThings log --output=/tmp/probe.txt' \
        $'git commit -q -F - <<\'EOF\'\nmsg\nEOF\ngit log --output=/tmp/probe.txt' \
        'git grep -O foo' \
        'git grep -Oecho foo' \
        'git grep -n -Ovim foo' \
        'git grep -iO foo' \
        'git grep -nOvim foo' \
        'git grep -e foo -Oecho' \
        'git grep -A 1 -Oecho foo' \
        'git grep --open-files-in-pager foo' \
        'git grep --open-files-in-pager=echo foo' \
        'git grep --open=echo foo' \
        'git grep --op foo' \
        'git grep "-Obj"' \
        "git grep '-Oecho' foo" \
        'git grep -nO"echo hi" foo' \
        'git grep --"open-files-in-pager"=echo foo' \
        'git -C work/SaaSAllTheThings grep -Oecho foo' \
        'git add . && git grep -Oecho foo' \
        'git tag -F /tmp/msg.txt v1' \
        'git tag -aF /tmp/msg.txt v1' \
        'git tag -a v1 -F/tmp/msg.txt' \
        'git tag -a v1 --file=/tmp/msg.txt' \
        'git tag --file /tmp/msg.txt v1' \
        'git tag --fi=/tmp/msg.txt v1' \
        'bash tools/stacks/../../x.sh' \
        'bash -x tools/stacks/../x.sh' \
        'bash tools/stacks/.\./x.sh' \
        'bash tools/stacks/".."/x.sh' \
        'sh ./tools/../x.sh' \
        '/bin/bash tools/stacks/../x.sh' \
        'cat ~/.ssh/id_ed25519' \
        'head "$HOME/.git-credentials"' \
        'cat ~/.config/gh/hosts.yml' \
        'less "/c/Users/V/AppData/Roaming/GitHub CLI/hosts.yml"' \
        'cat "C:\Users\V\.ssh\id_rsa"' \
        'cat "certs/server.pem"' \
        "head '.env'" \
        'cat .env.local' \
        'head ./.env.production' \
        'cat "config/.env.staging"' \
        'less .env.development.local' \
        "tail '.env.test'" \
        'tail -n 20 .env.local' \
        'cat .env.example; cat .env.local' \
        'cat README.md .env.local' \
        'tail -n 20 .env' \
        'head -5 certs/server.pem' \
        'cat docs/a.md "deploy.key"' \
        'less -R .env.production' \
        'gh auth token' \
        'gh auth status -t' \
        "printf 'protocol=https\\nhost=github.com\\n' | git credential fill" \
        "printf 'protocol=https\\nhost=github.com\\n' | git credential get" \
        $'cd x\ngit branch -D y' \
        $'cd x\ngit commit --no-verify -m x' \
        $'cd x\n\tgit log --output=/tmp/x' \
        $'echo a\ngit push --force' \
        $'cd x\ngit commit -F /tmp/msg.txt' \
        $'cd x\ngit credential fill' \
        $'echo x\nbash tools/stacks/../x.sh' \
        "git commit '-n' -m x" \
        'git commit "-n" -m x' \
        'git commit -""n -m x' \
        "git commit --no-ve''rify -m x" \
        "git commit -m -- '-n'" \
        $'git commit \\\n-n -m x' \
        $'git push \\\n--force' \
        $'git push origin \\\n+main' \
        $'git reset \\\n--hard' \
        $'git credential \\\nfill' \
        $'git log \\\n--output=/tmp/probe.txt' \
        $'cat \\\n.env.local' \
        $'cat README.md \\\n.env.local' \
        $'cat\t.env.local' \
        $'head\t-n\t20\t.env' \
        $'git\tpush --force' \
        $'git\tcommit -n -m x' \
        $'git\tlog --output=/tmp/probe.txt' \
        $'echo a\\\\\ngit push --force' \
        $'echo a\\\\\ngit commit -F /tmp/msg.txt' \
        $'sleep \\\n300'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'git log --oneline -5' \
        'git diff HEAD' \
        'git diff --cached --stat' \
        'git diff origin/main..HEAD -- docs/index.md' \
        'git show HEAD:README.md' \
        'git commit -m "fix the --output handling"' \
        'git commit -m x -- docs/index.md' \
        "git commit -m x -- '-n'" \
        'git commit -F -' \
        'git commit --file=-' \
        $'git commit -q -F - <<\'EOF\'\nfix the --output and --no-index handling, not -F /tmp/x\nEOF' \
        'git stash list' \
        'git worktree list' \
        'git grep -n foo' \
        "git grep -i -e x -- '*.md'" \
        'git grep -ie -O' \
        'git grep -e -Oecho' \
        'git grep -n "an -Obj pattern"' \
        'git grep -c --no-open-files-in-pager foo' \
        'git grep --only-matching foo' \
        'git log --grep -O' \
        'git tag -a v1 -m x' \
        'git tag -a v1 -m "see --file and -F"' \
        'git tag -n' \
        'git tag -a v1 -F -' \
        'git tag --file=- -a v1' \
        'bash tools/check.sh' \
        'bash tools/prototype.sh start quick-add' \
        'bash tools/stacks/dotnet.sh --since HEAD~3..HEAD' \
        'bash tools/check.sh && git log origin/main..HEAD' \
        'bash ../x.sh' \
        'cd tools && bash ../x.sh' \
        'cat README.md' \
        'cat docs/how-to/where.md' \
        'cat .env.example' \
        'cat config/.env.sample' \
        'head .env.template' \
        'cat .env.dist' \
        'cat README.md docs/x.md' \
        'tail -n 20 .env.example' \
        'head -5 notes.txt' \
        'cat .env.example .env.sample' \
        'grep -n ssh docs/how-to/trouble.md' \
        'git log --oneline -3' \
        'ls ~/.ssh' \
        'gh auth status' \
        $'git status\ngit log --oneline -3' \
        $'git status\ngit commit -q -F - <<\'EOF\'\nfix the --output and --no-index handling, not -F /tmp/x\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nfix the -n flag, not a flag\nEOF' \
        'echo x\\ngit branch -D y' \
        $'git log \\\n--oneline -3' \
        $'git status \\\n-s' \
        $'git diff \\\nHEAD' \
        $'echo a\\\\\nls' \
        $'cat README.md \\\ndocs/x.md' \
        $'cat\tREADME.md' \
        $'git\tstatus'; do
      guard 0 "$cmd"
    done
    # PowerShell (B24): its input carries the command as tool_input.command, like Bash's, so the hook must
    # exit the same way on a PowerShell payload. These are the git flags the deny rules and the guard block.
    for cmd in \
        'git push --force' \
        'git commit --no-verify -m x' \
        'git reset --hard HEAD~1' \
        'git log --output=/tmp/probe.txt' \
        'git diff --no-index a b' \
        'git commit -F /tmp/msg.txt' \
        'git grep -Oecho foo' \
        'git tag -F /tmp/msg.txt v1' \
        'bash tools/stacks/../../x.sh' \
        'cat .env.local'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in 'git status' 'git log --oneline -5' 'git diff HEAD'; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "git's file-writing, file-reading and external-command flags, and script paths outside tools/, are not all blocked" "the wildcard rules deny, and the guard hook blocks, git's file-writing, file-reading and external-command flags and script paths outside tools/"

  # The PowerShell readers of credential files (B27): Get-Content and its aliases gc and type, Select-String
  # and sls, and [IO.File]::ReadAll... block a credential file in any case, as cat does, and so does a reader
  # inside a -Command or -c string. The same readers of ordinary files pass, and the checks run for the Bash
  # tool too, since the hook reads every tool's command the same way.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for reader in 'Get-Content' 'gc' 'type' 'GET-CONTENT' 'Select-String -Pattern x' 'sls x' \
        'Get-Content -Path' 'Get-Content -LiteralPath'; do
      for target in '.env.local' '.env' '.env*' 'certs/server.pem' '~/.ssh/id_ed25519' \
          '$HOME\.ssh\id_rsa' '~/.config/gh/hosts.yml' '"$env:APPDATA\GitHub CLI\hosts.yml"'; do
        guard 2 "$reader $target" PowerShell
      done
    done
    for cmd in \
        "[IO.File]::ReadAllText('.env.local')" \
        '[System.IO.File]::ReadAllLines(".env")' \
        '[io.file]::readallbytes("certs/server.pem")' \
        '[IO.File]::ReadLines("$HOME\.ssh\id_rsa")' \
        'Get-Content .env.example; Get-Content .env.local' \
        'powershell -NoProfile -Command "Get-Content .env.local"' \
        'powershell -c "gc .env"' \
        'cmd /c "type .env.local"' \
        "bash -c 'cat .env.local'" \
        'bash -c "cat .env.local"' \
        'cat .env*' \
        '\cat .env.local' \
        'echo `cat .env.local`' \
        'type .env.local' \
        'gc .env.local'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'Get-Content README.md' \
        'gc docs/index.md' \
        'Get-Content -Path docs/index.md' \
        'Get-Content -LiteralPath README.md' \
        'Select-String -Path docs/index.md -Pattern title' \
        'Get-Content .env.example' \
        'gc config/.env.sample' \
        '[IO.File]::ReadAllText("docs/index.md")' \
        'Get-ChildItem ~/.ssh' \
        'powershell -NoProfile -Command "Get-Content README.md"' \
        'type git'; do
      guard 0 "$cmd" PowerShell
    done
    guard 0 'type git'
    guard 0 'type README.md'
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't block every read of a credential file, or blocks a read of an ordinary file (B27)" "the guard hook blocks the PowerShell and Bash readers of credential files, in any case, and passes the readers of ordinary files and templates"

  # PowerShell's backtick (B28): a backtick that ends a line continues it, so a flag or a read it splits is
  # blocked as the plain form is, and a benign continuation passes. An escaped backtick (``) and a backtick
  # followed by spaces don't continue. In Bash a backtick is command substitution, so the same text passes
  # there. A comment that ends in a backtick still shows the next line, which the joined text would hide.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'git push `\n--force' \
        $'git commit `\n-n -m x' \
        $'cat `\n.env.local' \
        $'cat README.md `\n.env.local' \
        $'git push `\r\n--force' \
        $'git push `\r--force' \
        $'git log `\n--output=/tmp/probe.txt' \
        $'git pu`\nsh --force' \
        $'cat .en`\nv.local' \
        $'# note`\ngit push --force'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        $'git log `\n--oneline -3' \
        $'git status `\n-s' \
        $'cat ``\n.env.local' \
        $'git push ``\n--force' \
        $'git push ` \n--force'; do
      guard 0 "$cmd" PowerShell
    done
    guard 0 $'cat README.md `\n.env.local'
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't treat a PowerShell backtick at a line's end as a continuation, or treats a Bash or an escaped one as one (B28)" "the guard hook blocks a flag or a read that a PowerShell backtick continuation splits, and passes the benign continuations and the escaped and Bash backticks (B28)"

  # A Bash comment that ends in a backslash (B31): Bash ends the comment at the line break, so the line after it is a
  # command of its own, and the guard reads it as written. A continued command after such a comment is read from its
  # own line on. A # inside a word (a#b) is no comment, so its continuation is joined, as Bash joins it. The hang
  # check reads a heredoc header joined to its delimiter (B29): python3 with - <<'EOF' on the next line, with a body or without.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'# note\\\ngit push --force' \
        $'# note\\\ngit commit --no-verify -m x' \
        $'git status # note\\\ngit push --force' \
        $'# a\\\ngit commit \\\n-F /tmp/msg.txt' \
        $'# a\\\ngit push \\\n--force' \
        $'# a\\\n# b\\\ngit push \\\n--force' \
        $'git push origin main#\\\n  --force' \
        $'python3 \\\n- <<\'EOF\'\nEOF' \
        $'python3 \\\n- <<\'EOF\'\nprint(1)\nEOF'; do
      guard 2 "$cmd"
    done
    for cmd in \
        $'# note\\\ngit status' \
        $'git status # note\\\n-s' \
        $'echo a#b\\\n--force' \
        $'python3 \\\ntool.py <<\'EOF\'\ndata\nEOF'; do
      guard 0 "$cmd"
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads a command after a Bash comment that ends in a backslash as hidden, or blocks a benign one (B31, B29)" "the guard hook reads the line after a Bash comment that ends in a backslash, and the command continued after it, as Bash does (B31, B29)"

  # A PowerShell comment that ends in a backtick (B35): PowerShell ends the comment at the line break too, so the line after it
  # is a command of its own, and a continued command after it is read from its own line on, as for a Bash comment (B31). A CRLF
  # break is the same. A comment that ends in a backtick, followed by a plain command, passes.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'# note`\ngit commit `\n-F x' \
        $'# note`\r\ngit commit `\r\n-F x'; do
      guard 2 "$cmd" PowerShell
    done
    guard 0 $'# note`\ngit status' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a command after a PowerShell comment that ends in a backtick, or blocks a plain one (B35)" "the guard hook reads the command after a PowerShell comment that ends in a backtick, and the command continued after it, as PowerShell does (B35)"

  # A quoted or path-qualified reader, a backtick inside a word and a StreamReader (B30): the call operator with a
  # quoted name (& 'Get-Content' .env.local), a reader by its path (/bin/cat, cat.exe, the Management module's
  # Get-Content), a backtick escape that leaves a letter or a dot in a reader or a name (Get-Con`tent, .en`v.local),
  # and the StreamReader constructors are read as the plain forms are. A reader in a string with a backtick-escaped
  # quote, a template and an ordinary file pass. In PowerShell the escape also reaches the git flag rules (--fo`rce).
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        "& 'Get-Content' .env.local" \
        '& "gc" .env.local' \
        ". 'type' .env.local" \
        "& 'Get-Content' -Path '.env.local'" \
        "Get-Content '.env.local'" \
        'Get-Con`tent .env.local' \
        'gc .en`v.local' \
        'type `.env.local' \
        'C:\Git\usr\bin\cat.exe .env.local' \
        'Microsoft.PowerShell.Management\Get-Content .env.local' \
        '[System.IO.StreamReader]::new(".env.local")' \
        "[IO.StreamReader]::new('.env')" \
        "New-Object System.IO.StreamReader('.env.local')" \
        'New-Object -TypeName System.IO.StreamReader -ArgumentList .env.local' \
        'git push --fo`rce' \
        'Write-Output x; & "gc" .env'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        '/bin/cat .env.local' \
        '/usr/bin/head -n 5 .env' \
        "'/bin/cat' .env.local" \
        '/usr/bin/tail -n 20 .env.production'; do
      guard 2 "$cmd"
    done
    for cmd in \
        "& 'Get-Content' README.md" \
        "& 'Get-Content' '.env.example'" \
        'Write-Output "say `"hi`" now"' \
        'Write-Output "run `"gc README.md`" next"' \
        "[System.IO.StreamReader]::new('docs/index.md')" \
        "New-Object System.IO.StreamReader('README.md')" \
        'Get-Con`tent README.md' \
        'cat.exe README.md'; do
      guard 0 "$cmd" PowerShell
    done
    for cmd in \
        '/bin/cat README.md' \
        '/usr/bin/head -n 5 .env.example' \
        "'/bin/cat' README.md"; do
      guard 0 "$cmd"
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook misses a quoted or path-qualified reader, a backtick inside a word or a StreamReader of a credential file (B30)" "the guard hook blocks a quoted or path-qualified reader, a backtick-escaped word and a StreamReader of a credential file, and passes the same readers of ordinary files (B30)"

  # The common file readers (B36): grep, sed, awk, sort, base64, xxd and the rest of the list in the hook print a
  # credential file as cat does, in Bash and in a PowerShell payload; a reader or a name split by quotes (ca''t, c"a"t)
  # is read as the shell runs it; [IO.File]::OpenText, OpenRead and Open read one. A pattern is an argument as well
  # (B27), so grep "\.env" and git grep .env are blocked, and the templates and ordinary files pass. A commit message
  # that names a reader, with no credential file after it, passes.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'grep x .env.local' \
        'awk 1 .env' \
        'sed -n p .env.local' \
        'base64 .env.local' \
        'xxd .env.local' \
        'egrep x .env' \
        'fgrep -i x .env.production' \
        'rg x .env.local' \
        'gawk "{print}" .env.staging' \
        'sort .env.local' \
        'uniq .env' \
        'cut -d= -f2 .env.local' \
        'nl .env' \
        'tac .env.local' \
        'rev .env' \
        'od -c .env' \
        'hexdump -C .env.local' \
        'diff .env.local .env.example' \
        'cmp .env .env.example' \
        '/usr/bin/grep x .env.local' \
        'grep -rn "\.env" docs/' \
        'git grep .env' \
        "ca''t .env.local" \
        'c"a"t .env.local' \
        "'ca'\"t\" .env" \
        'g""rep x .env' \
        'ba"se"64 .env.local' \
        'cat .en'"''"'v.local' \
        'c'"'"'a'"'"'t .env.local'; do
      guard 2 "$cmd"
    done
    for cmd in \
        "[System.IO.File]::OpenText('.env.local')" \
        '[IO.File]::OpenRead(".env")' \
        "[System.IO.File]::Open('.env.local', 'Open', 'Read')" \
        '[io.file]::opentext("certs/server.pem")' \
        '[IO.File]::OpenRead("$HOME\.ssh\id_rsa")' \
        '& "Get-Content" .env.local' \
        'Select-String -Path .env -Pattern x'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        'grep x .env.example' \
        'sed -n p .env.sample' \
        'awk 1 .env.template' \
        'base64 .env.dist' \
        'xxd .env.example' \
        'ca""t .env.example' \
        'c"a"t config/.env.sample' \
        'grep -n "DATABASE_URL" src/' \
        'sed -n 1,5p docs/index.md' \
        'awk 1 docs/index.md' \
        'sort README.md' \
        'cut -c1-3 README.md' \
        'diff README.md docs/index.md' \
        'git grep TODO' \
        'git diff README.md' \
        'git commit -m "fix: sort the docs and grep notes"' \
        'git commit -m "docs: sed, awk and diff notes" -- docs/index.md' \
        'rev-parse --show-toplevel'; do
      guard 0 "$cmd"
    done
    for cmd in \
        "[System.IO.File]::OpenText('docs/index.md')" \
        '[IO.File]::OpenRead("README.md")' \
        "[System.IO.File]::Open('docs/index.md', 'Open')" \
        "[IO.File]::OpenText('.env.example')"; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook misses a common file reader, a reader or a name split by quotes, or an IO.File Open method of a credential file, or blocks an ordinary read (B36)" "the guard hook blocks grep, sed, awk, sort, base64, xxd and the other common readers, a reader or name split by quotes, and [IO.File]::OpenText, OpenRead and Open of a credential file, and passes the same readers of templates and ordinary files (B36)"

  # A backslash that escapes an ordinary character in a Bash command is removed by the shell (B44): c\at is cat, and .en\v.local
  # is .env.local, so the reader and the name are read as the shell runs them. An escaped backslash (\\) is one backslash, and a
  # backslash before a space stays, as the shell keeps the name one word. Windows paths and the templates pass, and PowerShell's
  # escape is the backtick (B30), so a backslash in a PowerShell payload is a path separator, not an escape.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'c\at .env.local' \
        'he\ad .env' \
        'cat .en\v.local' \
        'cat .env\.local' \
        'cat .e\nv.local' \
        'c\a\t .env.local' \
        'ca\t .en\v.local' \
        'sed -n p .en\v.local' \
        'C\AT .env.local' \
        'c\at "config/.en\v.local"' \
        'cat ~/.s\sh/id_rsa' \
        'cat C:\Users\V\.env' \
        'cat .\pem'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'c\\at .env.local' \
        'cat .en\\v.local' \
        'cat .en\v.example' \
        'cat .en\v.sample' \
        'cat .env\ .example' \
        'c\at README.md' \
        'cat C:\Users\V\README.md' \
        'cat C:\Users\V\docs\index.md' \
        'cat C:\repo\.env.example' \
        'git commit -m "docs: c\at notes"'; do
      guard 0 "$cmd"
    done
    guard 0 'c\at .env.local' PowerShell
    guard 0 "bash -c 'c\at README.md'" PowerShell
    guard 0 "powershell -c \"c\at .env.local\"" PowerShell
    guard 2 "bash -c 'c\at .env.local'" PowerShell
    guard 2 'bash -c "cat .en\v.local"' PowerShell
    guard 2 'type C:\x\.env' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook misses a backslash that escapes a character in a Bash credential read, or blocks an ordinary read or a PowerShell backslash (B44)" "the guard hook blocks a Bash credential read whose reader or name has a backslash that escapes a character (c\\at, .en\\v.local), and passes the templates, Windows paths and a PowerShell backslash (B44)"

  # The credential-read check (B52): an escaped space in a store path (GitHub\ CLI is the gh CLI's folder, and the backslash-space is
  # the space in it); an ANSI-C string ($'...') in a reader's or a file's name, which is read as the shell reads it (\xHH, \NNN and the
  # common escapes), with an escape the guard can't decode (\u, \0) blocked as unjudgeable; and a PowerShell command's $(...), read as
  # a command of its own, so a Bash command in it that reads through a backslash (c\at) is blocked. A backslash-space in a name
  # (.env\ .example) is one word, not .env, and passes. PowerShell's backslash is no escape (its escape is the backtick), so its store
  # path passes as written (B44).
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'cat ~/AppData/Roaming/GitHub\ CLI/hosts.yml' \
        'cat ~/AppData/Roaming/GitHub\ CLI' \
        'cat "~/AppData/Roaming/GitHub\ CLI/hosts.yml"' \
        'cat ~/AppData/Roaming/Git\Hub\ CLI/hosts.yml' \
        "\$'\\x63at' .env.local" \
        "\$'\\143at' .env.local" \
        "cat \$'.en\\x76.local'" \
        "cat \$'\\x2eenv.local'" \
        "cat \$'\\x2e\\x65nv\\x2elocal'" \
        "cat \$'\\x2eenv'\$'.local'" \
        "cat \$'.env\\x2elocal' docs/index.md" \
        "cat \$'\\x2eenv' .example" \
        "cat \$'\\u0063at' .env.local" \
        "cat \$'\\0' README.md" \
        "echo \$(bash -c \$'c\\x61t .env.local')" \
        "echo \$(bash -c 'c\\at .env.local')" \
        "git log \$(bash -c 'c\\at .env.local')"; do
      guard 2 "$cmd"
    done
    for cmd in \
        "echo \$(bash -c 'c\\at .env.local')" \
        "echo \"\$(bash -c 'c\\at .env.local')\"" \
        "Write-Output \$(bash -c \"c\\at ~/.ssh/id_rsa\")"; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        'cat .env\ .example' \
        'cat README.md docs/index.md' \
        "printf '%s' \$'\\e[31mred\\e[0m'" \
        "tr -d \$'\\r' < docs/index.md" \
        "cat \$'README\\56md'" \
        "cat \$'\\101\\x42C.md'" \
        "cat \$'.env.example'" \
        "cat \$'\\x2eenv.template'" \
        "echo \"\$(bash -c 'c\\at README.md')\"" \
        "echo \$(bash -c 'echo hi')"; do
      guard 0 "$cmd"
    done
    for cmd in \
        'cat ~/AppData/Roaming/GitHub\ CLI/hosts.yml' \
        'Write-Output "$(Get-Content .env.example)"' \
        'Write-Output "$(Get-Content README.md)"' \
        "Write-Output \"\$(bash -c 'c\\at README.md')\""; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook misses an escaped space in a store path, an ANSI-C string in a reader's or a file's name, or a PowerShell command's substitution that reads a credential file, or blocks an ordinary read (B52)" "the guard hook blocks a credential read through an escaped space in a store path, an ANSI-C string in a name, and a PowerShell command's substitution, and passes an ANSI-C string that names no credential and the substitutions that read none (B52)"

  # A command substitution in a git command's words (B32): what it prints can be a flag, and the text it runs is a command
  # the guard can't see. The repro (git push $(echo --force) and its backtick form) is blocked as the plain flag is, in Bash
  # and PowerShell, and so is a substitution as the command name, or one that runs a non-reading command. A double-quoted
  # value that starts with fixed text, a commit's or tag's -m value and a read (git, date, cat, echo, printf) pass, as the
  # procedures use them. The text of a substitution is judged as a command of its own.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'git push $(echo --force)' \
        'git push `echo --force`' \
        'git push "$(echo --force)"' \
        'git log $(echo --output=/tmp/x)' \
        'git log "$(echo --output=/tmp/x)"' \
        'git log "--output=$(echo /tmp/x)"' \
        'git log "--since=$(rm -rf x)"' \
        'git log -1 "$(date +%F)"' \
        'git log "x$(git push --force)"' \
        'git push $(git push --force)' \
        'git status && echo $(git push --force)' \
        'echo "$(git push --force)"' \
        'git log > >(git push --force)' \
        '$(echo git) push --force' \
        'git log $(echo git) push' \
        'git commit -m x "$(cat x)"' \
        'git commit -m "$(echo $(rm -rf x))"' \
        $'git commit -c -m "$(cat <<\'EOF\'\n--file=/tmp/x\nEOF\n)"' \
        $'git commit -m -m "$(cat <<\'EOF\'\n--file=/tmp/x\nEOF\n)"' \
        $'git commit -m "$(cat <<EOF\n$(git push --force)\nEOF\n)"' \
        $'git commit -m "$(cat x; git push --force)"' \
        $'git log \\\n$(echo --output=/tmp/x)' \
        'git push "--force"$(echo x)'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'git push $(echo --force)' \
        'git push `echo --force`' \
        'git push "$(echo --force)"' \
        'git push (echo --force)' \
        'git push @(echo --force)' \
        '$(echo git) push --force' \
        'git log -- $(echo --output=/tmp/x)' \
        'git log "$(git push --force)"'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        $'git commit -m "$(cat <<\'EOF\'\nfix the --output handling, and -F /tmp/x\nEOF\n)"' \
        $'git commit -a -m "$(cat <<\'EOF\'\nmsg one\n\nBody with `ticks` and $(vars) text\nEOF\n)" -- docs/index.md' \
        $'git commit -m "$(cat <<\'EOF\'\nmsg `git push --force` in a quoted heredoc\nEOF\n)" -- x' \
        $'git commit -m "$(cat <<EOF\nplain body\nEOF\n)"' \
        'git commit -m "$(git log -1 --format=%s)"' \
        'git commit -m "$(echo --file=/tmp/x)"' \
        'git tag -a "v$(cat VERSION)" -m "release"' \
        'git checkout -q -b "ddd/bundle-$(date +%F)" origin/main' \
        'git ls-remote --heads origin "ddd/bundle-$(date +%F)*"' \
        "git log --since=\"\$(date -d '7 days ago' +%F)\" --oneline" \
        'git log --format=%h -n 1 -- "docs/$(echo index).md"' \
        'test -z "$(git status --porcelain)"' \
        'echo "$r $(git -C work/$r describe --tags)"' \
        'for f in $(git diff --name-only); do echo "$f"; done' \
        'K=$(git rev-parse HEAD); echo $K' \
        'cd "$(git rev-parse --show-toplevel)" && git status' \
        'git status; echo $(date)' \
        'git log -1 --format=%h \$(echo --output)' \
        'echo `date`'; do
      guard 0 "$cmd"
    done
    guard 0 'Write-Output "$(git status)"' PowerShell
    guard 0 $'git commit -m "$(cat <<\'EOF\'\nmsg\nEOF\n)" && git push origin main' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads a command substitution in a git command's words, or as its name, as harmless, or blocks a plain read (B32)" "the guard hook blocks a command substitution that can print a git flag or run a command the guard can't read, in git's words or as a command name, and passes the quoted values, messages and reads the procedures use (B32)"

  # A Bash comment holds no substitution and opens no quoted string (B43): a backtick, $( or quote in it is text, so the
  # command after the comment is read as Bash reads it. A substitution after a comment, a tab, ; or & is still read, and so is
  # one after a # inside a word (a#b) or after an escaped blank, since neither starts a comment. A ) in a comment doesn't close a
  # substitution, so its text runs to the next line and is blocked. A blank before a # inside ${...} is part of the expansion,
  # not a comment. An unquoted heredoc body's substitutions are read whole, as the shell expands them, so a comment in one is
  # read too; a quoted body is text.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'git push # x\n`echo --force`' \
        $'git push # x\ngit push `echo --force`' \
        $'git status # note\ngit push $(echo --force)' \
        $'# it\'s\ngit push `echo --force`' \
        $'git status a#b `echo --force`' \
        $'git status a\\ #`echo --force`' \
        $'git status ${x:- #a} $(echo --force)' \
        $'git push origin ":${y:- #}$(echo main)"' \
        $'git push `# x`' \
        $'git push `echo --force` # x' \
        $'git push $(echo --force) # `' \
        $'git status $(echo a # `)' \
        $'git log "--format=$(echo a # )\nprintf x)"' \
        $'git commit -q -F - <<EOF\n# note `\nmsg\nEOF' \
        $'git log <<EOF\n# $(git push --force)\nEOF' \
        $'git status <<EOF\n# `git push --force`\nEOF' \
        $'# note `\\\ngit push `echo --force`'; do
      guard 2 "$cmd"
    done
    for cmd in \
        $'# note `\ngit status' \
        $'# note `echo --force`\ngit status' \
        $'# note $(echo --force)\ngit status' \
        $'git status\t# note `\ngit log -1' \
        $'git status;# note `\ngit log -1' \
        $'# it\'s\ngit status' \
        $'git status # $(echo --force)' \
        $'git status # `echo --force`' \
        $'git status ${x:-y} # $(echo --force)' \
        $'# note `\\\ngit status' \
        $'git commit -q -F - <<\'EOF\'\n# note `echo --force`\nmsg\nEOF'; do
      guard 0 "$cmd"
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads a backtick, \$( or quote in a Bash comment as a substitution or a string, or misses a substitution after one (B43)" "the guard hook reads a Bash comment as text, so a backtick, \$( or quote in it starts no substitution or string, and a substitution after a comment, an escaped blank or a # in a word is still read (B43)"

  # The word decoder (B51) reads a comment on its own line: a quote in it pairs with nothing after the line break, so the
  # quoted flag, refspec or credential command after it is seen, in Bash, in a heredoc body a shell runs and in PowerShell
  # (whose # starts a comment the same way). A quote in a comment that never closes is text, so the flags it names pass,
  # and a quoted command in a comment passes as it did; a # inside a quoted string, an escaped #, ${#x} or $# starts no
  # comment, so a flag after one is blocked.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'# it\'s\ngit push origin \':main\'' \
        $'# it\'s\ngit push "--force" \'x\'' \
        $'# say "hi\ngit push "--force" "x"' \
        $'# it\'s\ngit commit -q "-n" -m \'x\'' \
        $'# it\'s\ngit push origin "+main" \'x\'' \
        $'# say "hi\ngit push origin \':main\'' \
        $'# say "hi\ngit commit -q "-n" -m "x"' \
        $'git status\n# it\'s\ngit push "--force" \'x\'' \
        $'echo \'a\'  # it\'s\ngit push "--force" \'x\'' \
        $'# it\'s\n# don\'t\ngit push origin \':main\' \'x\'' \
        $'bash <<\'EOF\'\n# it\'s\ngit push origin \':main\'\nEOF' \
        $'bash <<\'EOF\'\n# it\'s\ngit push "--force" \'x\'\nEOF' \
        $'# it\'s\ngit credential fill \'x\'' \
        $'# note\\\ngit push --force' \
        $'echo a\\ #b ; git push --force' \
        $'echo "#" ; git push --force' \
        $'git status ${x:- #} ; git push --force' \
        $'echo "$(echo "a #") # b" ; git push --force'; do
      guard 2 "$cmd"
    done
    for cmd in \
        $'# it\'s\ngit status' \
        $'# it\'s --force\ngit status' \
        $'# it\'s "--force" -n :main\ngit status' \
        $'# it\'s \':main\'\ngit log -1' \
        $'# it\'s "git push --force"\ngit status' \
        $'# say "--force" and "-n" and ":main"\ngit status' \
        $'git status # it\'s --force\ngit log -1' \
        $'git status\n# it\'s\ngit log --oneline -3' \
        $'# it\'s -n\ngit push origin main' \
        $'git commit -q -F - <<\'EOF\'\n# it\'s git push origin \':main\'\nEOF' \
        $'bash <<\'EOF\'\n# it\'s --force\necho done\nEOF' \
        $'git commit -m "fix #12 it\'s" -m "x"' \
        $'git status "#" \'it\'' \
        $'echo ;#x'; do
      guard 0 "$cmd"
    done
    for cmd in \
        $'# it\'s\ngit push "--force" \'x\'' \
        $'# it\'s\ngit commit -q "-n" -m \'x\'' \
        $'echo "a""b # " ; git push --force' \
        'git push `#x --force'; do
      guard 2 "$cmd" PowerShell
    done
    guard 0 $'# it\'s --force\ngit status' PowerShell
    guard 0 $'# it\'s\ngit log -1' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads a quote in a comment as pairing with a quote after its line break, or blocks a comment that names a flag or quotes a command (B51)" "the guard hook reads a quote in a Bash or PowerShell comment as pairing with nothing after its line break, so a quoted flag, refspec or credential command after it is blocked, and a comment that names a flag or quotes a command passes (B51)"

  # A destructive git rule (B33) reads the words as the shell hands them over: a quoted flag, refspec or path is seen, a flag
  # ends at ; & | ) or a line break as it does at a space, and a heredoc body a shell runs is read too. The rules are a force
  # push, a +refspec, reset --hard, clean -f, checkout or switch -f, checkout or restore of ".", stash drop or clear, and
  # branch -D. A quoted message that names one passes, and so does a quoted word that isn't a flag.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
      $'git push --force\necho done' \
      'git push --force;echo done' \
      'git push --force&&echo done' \
      'git push --force|cat' \
      '(git push --force)' \
      'git push "--force"' \
      "git push '--force'" \
      'git push "--force-with-lease=origin/main"' \
      'git push --fo"rce"' \
      'git push -f;echo done' \
      'git push origin "+main"' \
      "git push origin '+main'" \
      'git pu"sh" --force' \
      'git status && git push --force' \
      $'git status\ngit push "--force"' \
      'git checkout "."' \
      'git checkout -- "."' \
      'git restore "."' \
      'git checkout .;echo done' \
      'git checkout -f;echo done' \
      'git checkout "-f" main' \
      'git checkout -qf main' \
      'git switch "--discard-changes" main' \
      'git reset "--hard"' \
      'git reset --hard;echo done' \
      'git clean "-f"' \
      'git stash "drop"' \
      'git stash drop;echo done' \
      'git branch "-D" x' \
      'git branch -D x;echo done' \
      'git branch -vD x' \
      'git commit -n;echo done' \
      'git commit -m "-x;y" -F /tmp/msg.txt' \
      'git diff "/etc/passwd"' \
      'bash "tools/../x.sh"' \
      $'bash <<\'EOF\'\ngit push --force\nEOF' \
      $'bash <<\'EOF\'\ngit push "--force"\nEOF' \
      $'bash <<\'EOF\'\ngit push origin "+main"\nEOF' \
      $'bash <<\'EOF\'\ngit checkout "."\nEOF' \
      $'bash <<\'EOF\'\ngit commit -n -m x\nEOF' \
      $'sh <<EOF\ngit reset --hard\nEOF'; do
      guard 2 "$cmd"
    done
    for cmd in \
      'git push origin main' \
      'git push origin "HEAD:refs/heads/main"' \
      'git push "origin" main' \
      'git push origin main;git status' \
      'git push -u origin "ddd/bundle-$(date +%F)"' \
      'git commit -m "stop git push --force;"' \
      'git commit -m "reset --hard" -m "checkout ."' \
      'git commit -m "stash drop"' \
      'git commit -m "-x" -F -' \
      'git checkout -b "feature/x"' \
      'git checkout "main"' \
      'git branch -d x' \
      'git branch -vv' \
      'git log --grep "push --force"' \
      'git log --oneline "--grep=push"' \
      'git stash show "drop"' \
      'git tag -a v1 -m "push --force note"' \
      'echo "git push --force"' \
      'git status && echo "reset --hard"' \
      $'git status\ngit log --oneline -3' \
      $'git commit -q -F - <<\'EOF\'\nStop "git push --force" in the hook, and "git reset --hard".\nEOF' \
      $'git commit -q -F - <<\'EOF\'\nfix the --output and --no-index handling, not -F /tmp/x\nEOF'; do
      guard 0 "$cmd"
    done
    for cmd in 'git push "--force"' 'git push origin "+main"' 'git checkout "."' 'git push --force;echo done' 'git reset "--hard"'; do
      guard 2 "$cmd" PowerShell
    done
    guard 0 'Write-Output "git push --force"' PowerShell
    guard 0 'git push origin "HEAD:main"' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a destructive git rule's flag, refspec or path as the shell does, or blocks a message that names one (B33)" "the guard hook blocks a force push, a +refspec, reset, clean, checkout, stash drop and branch -D that a quote, a line break, ; & | ) or a heredoc body hides, and passes the quoted messages (B33)"

  # A script a shell or an interpreter runs is a command of its own (B34): a quoted string given to bash -c, sh -c or
  # zsh -c (with options before -c), eval, powershell -Command, pwsh -c or cmd /c is read by the same rules, to four levels
  # of nesting, whatever the name is quoted or prefixed with. A comment, a heredoc body or a message in quotes that names
  # one is text, and a read or a benign script passes. A command whose quoting the guard can't close, and PowerShell's
  # -EncodedCommand, whose text is hidden, are blocked.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        "bash -c 'git push --force'" \
        'sh -c "git commit --no-verify -m x"' \
        "eval 'git log --output=x'" \
        'sh -c "git push $(echo --force)"' \
        "sh -c 'git commit -n -m x'" \
        "zsh -c 'git branch -D x'" \
        "bash -lc 'git reset --hard'" \
        "bash -o pipefail -c 'git push --force'" \
        'eval "git push" --force' \
        "bash -c \"git push '--force'\"" \
        "timeout 240 bash -c 'git push --force'" \
        "bash -c 'bash -c \"git push --force\"'" \
        'sh -c "git commit -m \"x\" -n"' \
        'powershell -NoProfile -Command "git push --force"' \
        'cmd /c "git push --force"' \
        '"bash" -c "git push --force"' \
        "ba''sh -c 'git push --force'" \
        "nice -n 5 bash -c 'git push --force'" \
        "sudo sh -c 'git push --force'" \
        "eval 'bash -c \"git push --force\"'" \
        "bash -c \"\$(echo git push --force)\"" \
        "bash -c 'git checkout .'" \
        'bash -c "git push origin +main"' \
        "/bin/bash -c 'git push --force'" \
        "bash -c \$'git push --force'" \
        "bash -c 'git commit -F /tmp/msg.txt'" \
        "bash -c 'bash tools/stacks/../x.sh'" \
        "bash -c 'sleep 300'" \
        'sh -c "git status' \
        'powershell -EncodedCommand ZwBpAHQAIABwAHUAcwBoAA==' \
        $'# don\'t\nbash -c \'git push --force\'' \
        $'cat <<\'EOF\'\nit\'s\nEOF\nbash -c \'git push --force\'' \
        $'bash -c \'echo hi\' ; sh -c "git status\nbash -c \'git push --force\'"'; do
      guard 2 "$cmd"
    done
    # Four wrappers nested (bash -c inside sh -c inside zsh -c inside bash -c) reach the git inside; a fifth is blocked.
    wrap_esc() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "$s"; }
    nest="bash -c 'git push --force'"
    for _ in 1 2 3; do nest="sh -c \"$(wrap_esc "$nest")\""; done
    guard 2 "$nest"
    nest="bash -c 'echo hi'"
    for _ in 1 2 3; do nest="sh -c \"$(wrap_esc "$nest")\""; done
    guard 0 "$nest"
    nest="sh -c \"$(wrap_esc "$nest")\""
    guard 2 "$nest"
    for cmd in \
        "bash -c 'git status'" \
        'sh -c "echo hi"' \
        "bash -c 'git log --oneline -3'" \
        "sh -c \"git commit -m 'fix the --output handling'\"" \
        'echo "bash -c '"'"'git push --force'"'"'"' \
        'git commit -m "fix: sh -c '"'"'git push --force'"'"' now blocked"' \
        $'git commit -q -F - <<\'EOF\'\nthe sh -c \'git push --force\' guard\nEOF' \
        "timeout 240 bash -c 'until test -f x; do sleep 5; done'" \
        '(timeout 4m bash -c "while true; do sleep 1; done")' \
        'bash -c "echo $(date)"' \
        'powershell -NoProfile -Command "Write-Output '"'"'hi'"'"'"' \
        "bash -c 'cat README.md'" \
        'eval "echo hi"' \
        'git log --grep "bash -c git push --force"' \
        "bash -c 'echo hi' git status" \
        'echo sh -c' \
        'git commit -m "run cmd /c later"' \
        $'bash -c "git commit -F - <<\'EOF\'\nmsg\nEOF"' \
        $'git commit -m "$(cat <<\'EOF\'\nmsg with sh -c \'git push --force\'\nEOF\n)"' \
        'bash tools/check.sh'; do
      guard 0 "$cmd"
    done
    # PowerShell (B34): the same wrappers in the PowerShell tool's payload, and a backtick that joins a flag.
    for cmd in \
        "pwsh -c 'git reset --hard'" \
        'powershell -Command "git push --force"' \
        'bash -c "git push --force"' \
        'cmd /c "git push --force"' \
        'powershell -EncodedCommand ZwBpAHQAIABwAHUAcwBoAA==' \
        'powershell -c "git push --fo`rce"'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        "pwsh -c 'git status'" \
        'powershell -NoProfile -Command "Write-Output '"'"'hi'"'"'"' \
        'cmd /c "echo hi"' \
        'powershell -File tools/x.ps1 "git push --force"' \
        'pwsh -c "Get-ChildItem | Select-Object Name"'; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a script a shell or an interpreter runs as a command of its own, or blocks a message that names one (B34)" "the guard hook reads a script given to bash -c, sh -c, zsh -c, eval, powershell -Command, pwsh -c or cmd /c as a command, to four levels, and passes the messages, heredocs and reads that name one (B34)"

  # A wait loop in a script a shell or an interpreter runs (B42): the hang check reads each such script as it reads the command,
  # so an until, while true or while : loop with sleep is blocked under eval, bash -c, sh -c, powershell -Command and cmd /c.
  # A timeout of 280 seconds or less above the wrapper bounds the whole script, as it bounds a loop the command runs itself,
  # and a loop with no sleep, or in a message that names one, passes.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        "eval 'until false; do sleep 1; done'" \
        "eval 'while true; do sleep 1; done'" \
        "eval 'while :; do sleep 1; done'" \
        "sh -c 'until false; do sleep 1; done'" \
        "eval \"until false; do sleep 1; done\"" \
        "eval 'bash -c \"until false; do sleep 1; done\"'" \
        "eval 'eval \"while true; do sleep 1; done\"'" \
        "sh -c \"eval 'while : ; do sleep 1; done'\"" \
        "timeout 9999 eval 'until false; do sleep 1; done'" \
        "timeout 0 eval 'until false; do sleep 1; done'" \
        "timeout 5m eval 'until false; do sleep 1; done'" \
        'cmd /c "until false; do sleep 1; done"' \
        'cmd /c "while true; do sleep 1; done"' \
        'powershell -Command "while ($true) { Start-Sleep 1 }"' \
        'powershell -NoProfile -Command "while ($true) { sleep 1 }"'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'while ($true) { Start-Sleep 1 }' \
        'While ($true) { Start-Sleep -Seconds 5 }' \
        'WHILE ($true) { start-sleep 2 }'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        "timeout 60 eval 'until false; do sleep 1; done'" \
        "timeout 4m eval 'until false; do sleep 1; done'" \
        "timeout 240s eval 'until false; do sleep 1; done'" \
        'timeout 60 cmd /c "until false; do sleep 1; done"' \
        "timeout 60 bash -c \"eval 'until false; do sleep 1; done'\"" \
        "sh -c \"timeout 60 eval 'until false; do sleep 1; done'\"" \
        "eval 'timeout 60 bash -c \"until false; do sleep 1; done\"'" \
        "eval 'until false; do echo hi; done'" \
        "eval 'sleep 1'" \
        "eval 'git commit -m \"until false; do sleep 1; done\"'" \
        'cmd /c "echo until"' \
        'powershell -Command "Write-Output (Get-Date)"'; do
      guard 0 "$cmd"
    done
    for cmd in \
        'while ($true) { Get-Date }' \
        'timeout 60 powershell -Command "while ($true) { Start-Sleep 1 }"'; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't block a wait loop in a script a shell or an interpreter runs, or blocks one a timeout bounds (B42)" "the guard hook blocks an until or while loop with sleep in a script given to eval, bash -c, sh -c, powershell -Command or cmd /c, and passes one under a timeout of 280 seconds or less (B42)"

  # The hang check's other forms (B49): a C-style for (( loop with sleep and no time limit; a PowerShell do { } while or until with a
  # sleep in its body; Start-Sleep and its alias sleep with -Seconds, -s or -Milliseconds over 280 seconds; cmd's timeout /t N over 280
  # seconds, or -1, which waits for a key press for ever (cmd's timeout is a wait, not a time limit); and a Bash substitution, which
  # runs before a timeout above it starts, so the timeout doesn't bound it. A substitution in single quotes, or escaped, is the
  # script's own, so a timeout above a script bounds it. A message that names one of these passes (the quoted text is blanked).
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'for ((;;)); do sleep 1; done' \
        'for (( ; ; )); do sleep 1; done' \
        'for ((i = 0; i < 3; i++)); do sleep 1; done' \
        'timeout 60 echo "$(until false; do sleep 1; done)"' \
        'timeout 60 echo $(until false; do sleep 1; done)' \
        'timeout 60 bash -c "echo $(until false; do sleep 1; done)"' \
        'timeout 60 echo "$(bash -c "until false; do sleep 1; done")"' \
        'echo "$(sleep 600)"' \
        'echo "$(cmd /c "timeout /t 600")"' \
        'powershell -Command "Start-Sleep -Seconds 600"' \
        'powershell -Command "Start-Sleep -Milliseconds 300001"' \
        'cmd /c "timeout /t 300"' \
        'cmd /c "timeout /t -1"' \
        'timeout 60 cmd /c "timeout /t 600"' \
        'timeout 60 echo $(cat <<'"'"'EOF'"'"'
x
EOF
) ; while true; do sleep 1; done'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'do { Start-Sleep 1 } while ($true)' \
        'do { Start-Sleep 1 } until ($false)' \
        'DO { START-SLEEP -S 600 } WHILE ($true)' \
        'Start-Sleep -Seconds 600' \
        'Start-Sleep -s 600' \
        'Start-Sleep -Milliseconds 280001' \
        'sleep -Seconds 300' \
        'timeout 60 Write-Output $(while ($true) { Start-Sleep 1 })' \
        'powershell -Command "do { Start-Sleep 1 } while ($true)"'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        "timeout 60 bash -c 'echo \$(until false; do sleep 1; done)'" \
        'timeout 240 bash -c "echo \$(until test -f x; do sleep 5; done)"' \
        "timeout 240 bash -c 'for ((i = 0; i < 3; i++)); do sleep 1; done'" \
        'echo "$(date +%s)"' \
        'echo $(sleep 280)' \
        'bash -c "echo $(date)"' \
        'timeout 60 cmd /c "timeout /t 60"' \
        'cmd /c "timeout /t 280"' \
        "echo '\$(until false; do sleep 1; done)'" \
        'git commit -m "wait: Start-Sleep 600 and for ((;;)) and do { x } while (y)"' \
        'git log --format="%h $(date +%F)" -3' \
        'echo "$(git log --oneline -3)"' \
        'for i in 1 2 3; do echo $i; done' \
        'for ((i = 0; i < 3; i++)); do echo $i; done'; do
      guard 0 "$cmd"
    done
    for cmd in \
        'timeout 60 powershell -Command "do { Start-Sleep 1 } while ($true)"' \
        'timeout 240 powershell -Command "Start-Sleep -Seconds 240"' \
        'Start-Sleep -Seconds 280' \
        'Start-Sleep -Milliseconds 280000' \
        'Start-Sleep 5' \
        'do { Get-Date } while ($false)' \
        "Write-Output 'do { Start-Sleep 1 } while (\$true)'"; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't block a for (( loop, a do ... while, Start-Sleep or timeout /t over 280 seconds, or a substitution before a timeout, or blocks a message or a bounded script that names one (B49)" "the guard hook blocks a for (( loop with sleep, a do ... while with sleep, Start-Sleep and timeout /t over 280 seconds, and a substitution that runs before a timeout, and passes a bounded script and a message that names them (B49)"

  # The hang check reads the command without the bodies no shell runs (B50): a commit's, tag's or gh message, and a cat or tee body
  # nothing runs (the classification's reading, B40 and B48). So a message can name a loop, a pause or a timed wait, as plain text,
  # in a C-style or a PowerShell loop, with a pause or a wait over five minutes. A body a shell, an interpreter or a runner executes
  # is still read, and so is a Python heredoc (T309) and a command after a message. An unquoted message's substitution is run, so it
  # is read; a quoted one is text, and so are its backticks.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'git commit -q -F - -- a <<\'EOF\'\nPowerShell\'s While loop with Start-Sleep is now seen.\nEOF' \
        $'gh pr edit 5 --body-file - <<\'EOF\'\nPowerShell\'s While loop with Start-Sleep is now seen.\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nfix: for ((i = 0; i < 3; i++)); do sleep 600; done\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nwait: Start-Sleep -Seconds 600 before retry\nEOF' \
        $'gh pr create --body-file - <<\'EOF\'\nUse cmd\'s timeout /t 600 to wait\nEOF' \
        $'gh pr create --body-file - <<\'EOF\'\ndo { Start-Sleep 600 } while ($true)\nEOF' \
        $'gh pr create --body-file - <<\'EOF\'\nuse `sleep 600` and `timeout /t 600` as examples\nEOF' \
        $'gh pr create --body-file - <<\'EOF\'\n$(until false; do sleep 1; done)\nEOF' \
        $'git commit -q -F - <<EOF\nwhile you wait, Start-Sleep 600 $(date +%F)\nEOF' \
        $'git tag -a v1 -F - <<\'EOF\'\nwhile true; do sleep 600; done\nEOF' \
        $'gh issue comment 5 -F - <<\'EOF\'\nfor ((;;)); do sleep 1; done\nEOF' \
        $'gh release create v1 --notes-file - <<\'EOF\'\ndo { Start-Sleep 600 } until ($false)\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nfix: sleep 600\nEOF\ngit status' \
        $'cat > notes.md <<\'EOF\'\nuntil false; do sleep 600; done\nEOF' \
        $'cat > notes.md <<EOF\nuntil false; do sleep 600; done\nEOF' \
        $'tee notes.md <<\'EOF\'\nStart-Sleep -Seconds 600\nEOF'; do
      guard 0 "$cmd"
    done
    guard 0 'git commit -q -m "wait: Start-Sleep -Seconds 600"' PowerShell
    for cmd in \
        $'python3 - <<\'EOF\'\nEOF' \
        $'bash <<\'EOF\'\nuntil false; do sleep 600; done\nEOF' \
        $'cat > x.sh <<\'EOF\'\nwhile true; do sleep 1; done\nEOF\nbash x.sh' \
        $'cat > x.sh <<\'EOF\'\nStart-Sleep -Seconds 600\nEOF\nsh x.sh' \
        $'cat > x.sh <<\'EOF\'\nuntil false; do sleep 1; done\nEOF\n. ./x.sh' \
        $'echo start; cat > x.sh <<\'EOF\'\nuntil false; do sleep 1; done\nEOF\nbash x.sh' \
        $'git commit -q -F - <<\'EOF\'\nmsg\nEOF\nwhile true; do sleep 1; done' \
        $'gh pr create --body-file - <<\'EOF\'\nmsg\nEOF\nsleep 600' \
        $'git commit -q -F - <<EOF\n$(until false; do sleep 1; done)\nEOF' \
        $'gh pr create --body-file - <<EOF\n$(sleep 600)\nEOF' \
        $'git commit -q -F - <<EOF\n`until false; do sleep 1; done`\nEOF' \
        $'cat > notes.md <<\'EOF\'\nmsg\nEOF\nbash -c "until false; do sleep 600; done"'; do
      guard 2 "$cmd"
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook blocks a message or an unrun cat body that names a loop, a pause or a timed wait, or passes a body a shell, an interpreter or a runner executes (B50)" "the guard hook passes a commit's, tag's or gh message, and a cat or tee body nothing runs, that names a loop, a pause or a timed wait, and blocks a body a shell, an interpreter or a runner executes (B50)"

  # The hang check's loops and pauses (T39, as Godot-Director's T278 has them). A wait loop ends at the done that closes it as a command,
  # not at a done in its condition or in a quoted word, and the do and done of a loop nested in it are counted, so each loop below runs
  # to its own done. A pause with a fraction is judged as its whole part is (sleep 600.5, sleep 4.7m, Start-Sleep -Seconds 280.5).
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'until [ -f done ]; do sleep 5; done' \
        'while [ "$x" = done ]; do sleep 5; done' \
        'while true; do for f in a b; do :; done; sleep 5; done' \
        'while true; do while read l; do :; done < f; sleep 5; done' \
        $'until false\ndo\n  for f in a; do echo $f; done\n  sleep 5\ndone' \
        'for ((;;)); do until true; do :; done; sleep 1; done' \
        'while true; do for f in a; do :; done;sleep 9;done' \
        'until [ -f done ]; do echo x; for f in a; do :; done; sleep 5; done' \
        'while true; do echo "done"; sleep 5; done' \
        "while true; do echo '; done'; sleep 5; done" \
        'sleep 600.5' 'sleep 280.5' 'echo x; sleep 300.0' 'sleep 4.7m'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'while read l; do for f in a; do :; done; done < x; sleep 5' \
        'for f in a b; do while read l; do :; done < f; done' \
        'while true; do for f in a; do :; done; done; sleep 5' \
        'until [ -f x ]; do echo done; done' \
        'timeout 240 bash -c "while true; do for f in a; do :; done; sleep 5; done"' \
        'sleep 0.5' 'sleep 280.0' 'sleep 4.5m' 'sleep 1.'; do
      guard 0 "$cmd"
    done
    for cmd in 'Start-Sleep -Seconds 600.5' 'Start-Sleep 280.5' 'Start-Sleep -Milliseconds 280000.5'; do guard 2 "$cmd" PowerShell; done
    for cmd in 'Start-Sleep -Seconds 0.5' 'Start-Sleep -Milliseconds 280000.0' 'Start-Sleep -Milliseconds 279999.5'; do guard 0 "$cmd" PowerShell; done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't end a wait loop at the done that closes it, doesn't read a pause with a fraction as its whole part, or blocks a loop a timeout bounds or a plain pause" "the guard hook reads each wait loop to its own done, judges a pause with a fraction as its whole part is, and passes the bounded and the short forms"

  # The view flags start empty (T39): a variable of the same name in the hook's environment changes nothing, so an exported vhang=1
  # doesn't skip the git rules, and the other per-view names (vcov, vdep, vpx, vps, cn_all, hsubb) change nothing either.
  env_fail=""
  printf '%s' '{"session_id":"s","tool_name":"Bash","tool_input":{"command":"git push --force origin main","description":"run"}}' > "$guard_dir/env.json"
  for v in vhang vcov vdep vpx vps cn_all hsubb; do
    env "$v=1" bash .claude/hooks/guard-commands.sh < "$guard_dir/env.json" >/dev/null 2>&1
    [ $? -eq 2 ] || env_fail="$env_fail"$'\n'"  with $v=1 in the environment the guard passes git push --force"
  done
  rm -f "$guard_dir/env.json"
  guard_report "$env_fail" "a variable in the hook's environment named like a per-view flag changes what the guard blocks" "a variable in the hook's environment named like a per-view flag changes nothing"

  # The credential-print rules read the text without a commit's, tag's or gh message, or a cat body nothing runs (T39): a message may
  # name gh auth token or git credential fill. A body a shell runs, a substitution in a message and a command after a message still block.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in 'git commit -q -m "docs: gh auth token is blocked"' \
        $'git commit -q -F - <<\'EOF\'\nfix: gh auth token is blocked\nEOF' \
        $'git commit -q -F - <<\'EOF\'\ndocs: git credential fill prints a token\nEOF' \
        $'gh pr edit 5 --body-file - <<\'EOF\'\nThe guard blocks gh auth token and git credential get.\nEOF' \
        $'cat > notes.md <<\'EOF\'\ngh auth token\nEOF'; do
      guard 0 "$cmd"
    done
    for cmd in 'gh auth token' \
        $'bash <<\'EOF\'\ngh auth token\nEOF' \
        $'git commit -q -F - <<EOF\n$(gh auth token)\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nmsg\nEOF\ngh auth token' \
        $'cat > x.sh <<\'EOF\'\ngit credential fill\nEOF\nbash x.sh'; do
      guard 2 "$cmd"
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook blocks a message or a cat body that names a credential print and runs nothing, or doesn't block one that runs" "the guard hook passes a message that names gh auth token or git credential fill, and blocks the commands that print a credential, a body a shell runs, and a substitution in a message"

  # The guard judges a 30 KB body in time (the hook's timeout is 10 seconds): 900 GDScript-like lines of $AnimationPlayer.play("walk_N"),
  # written by a Bash heredoc into cat > and by a PowerShell here-string assigned and written with Set-Content. Each runs under a UTF-8
  # locale, where the per-character walks cost the most, and must exit 0 in under 5 seconds (bash's time keyword starts no process).
  # The third case is a here-string whose lines all name py (T309), so the Python heredoc check opens its gate and reads each line.
  gd_body=""; py_body=""
  for ((gi = 1; gi <= 900; gi++)); do gd_body+="\$AnimationPlayer.play(\"walk_$gi\")"$'\n'; py_body+="\$copy_$gi = python3 -c \"print($gi)\""$'\n'; done
  slow_cmds=("cat > scripts/hero.gd <<'EOF'"$'\n'"$gd_body""EOF" "\$gd = @'"$'\n'"$gd_body""'@"$'\n'"Set-Content -Path scripts/hero.gd -Value \$gd" \
    "\$gd = @'"$'\n'"$py_body""'@"$'\n'"Set-Content -Path scripts/hero.py -Value \$gd" \
    "@'"$'\n# director\n'"$gd_body""'@ | Set-Content scripts/hero.gd; rm old.gd")   # names director beside a command that writes
  slow_tools=(Bash PowerShell PowerShell PowerShell); slow_fail=""; slow_times=""
  TIMEFORMAT=%R
  for ((si = 0; si < ${#slow_cmds[@]}; si++)); do
    json_str "${slow_cmds[si]}"
    printf '{"session_id":"s","tool_name":"%s","tool_input":{"command":"%s","description":"run"}}' "${slow_tools[si]}" "$JSON_STR" > "$guard_dir/slow.json"
    { time LC_ALL=C.UTF-8 bash .claude/hooks/guard-commands.sh < "$guard_dir/slow.json" >/dev/null 2>&1; } 2>"$guard_dir/slow.time"
    slow_rc=$?
    slow_s="$(cat "$guard_dir/slow.time")"
    slow_times="$slow_times ${slow_tools[si]} ${slow_s}s"
    [ "$slow_rc" = 0 ] || slow_fail="$slow_fail"$'\n'"  (${slow_tools[si]}) the guard exited $slow_rc on a 30 KB body, expected 0"
    [ "${slow_s%%.*}" -lt 5 ] 2>/dev/null || slow_fail="$slow_fail"$'\n'"  (${slow_tools[si]}) the guard took ${slow_s}s on a 30 KB body, over 5 seconds"
  done
  unset TIMEFORMAT
  rm -f "$guard_dir/slow.json" "$guard_dir/slow.time"
  guard_report "$slow_fail" "the guard is too slow on a 30 KB body, or it exits non-zero on one" "the guard reads a 30 KB heredoc and here-string in under 5 seconds each:$slow_times"

  # The same, for a body that names the programs the shell and git rules look for (Director-Driven-Development T294): 300 lines of
  # "see C:\Git\bin\bash.exe -c and git.exe -c here" (about 14 KB), in a Bash heredoc and a PowerShell here-string. Every line gives
  # the wrapper gate and the git option rules something to read, so this body costs more than the one above, and its cost grows
  # faster than its length (900 lines take about 5 seconds in the heredoc and 4 in the here-string; 300 take about 1). The body is
  # short because this part runs beside the others, where a longer one took several times as long. Each must take under 5 seconds,
  # the best of three runs counting. A here-string's body is no command, so the rules leave it out and it must cost about what the
  # heredoc costs: the here-string must also take no more than 1.5 times the heredoc's time plus half a second (it took 25 seconds
  # against 8 at 900 lines when the rules read it). The two are measured one after the other, so a busy machine slows both.
  nm_body=""
  for ((gi = 1; gi <= 300; gi++)); do nm_body+=$'see C:\\Git\\bin\\bash.exe -c and git.exe -c here\n'; done
  slow_cmds=("cat > scripts/hero.gd <<'EOF'"$'\n'"$nm_body""EOF" "\$gd = @'"$'\n'"$nm_body""'@"$'\n'"Set-Content -Path scripts/hero.gd -Value \$gd")
  slow_tools=(Bash PowerShell); slow_fail=""; slow_times=""; slow_bt_Bash=999
  TIMEFORMAT=%R
  for ((si = 0; si < ${#slow_cmds[@]}; si++)); do
    json_str "${slow_cmds[si]}"
    printf '{"session_id":"s","tool_name":"%s","tool_input":{"command":"%s","description":"run"}}' "${slow_tools[si]}" "$JSON_STR" > "$guard_dir/slow.json"
    slow_best=999; slow_rc=0
    for slow_try in 1 2 3; do
      { time LC_ALL=C.UTF-8 bash .claude/hooks/guard-commands.sh < "$guard_dir/slow.json" >/dev/null 2>&1; } 2>"$guard_dir/slow.time"
      slow_rc=$?
      slow_s="$(cat "$guard_dir/slow.time")"
      [ "${slow_s%%.*}" -lt "${slow_best%%.*}" ] 2>/dev/null && slow_best="$slow_s"
    done
    slow_times="$slow_times ${slow_tools[si]} ${slow_best}s"
    [ "${slow_tools[si]}" = Bash ] && slow_bt_Bash="$slow_best"
    [ "$slow_rc" = 0 ] || slow_fail="$slow_fail"$'\n'"  (${slow_tools[si]}) the guard exited $slow_rc on a 14 KB body that names bash.exe and git.exe, expected 0"
    [ "${slow_best%%.*}" -lt 5 ] 2>/dev/null || slow_fail="$slow_fail"$'\n'"  (${slow_tools[si]}) the guard took ${slow_best}s on a 14 KB body that names bash.exe and git.exe, over 5 seconds"
    if [ "${slow_tools[si]}" = PowerShell ] && ! awk -v p="$slow_best" -v b="$slow_bt_Bash" 'BEGIN { exit !(p <= 1.5 * b + 0.5) }'; then
      slow_fail="$slow_fail"$'\n'"  (PowerShell) the here-string took ${slow_best}s against ${slow_bt_Bash}s for the heredoc: its body is read as commands"
    fi
  done
  unset TIMEFORMAT
  rm -f "$guard_dir/slow.json" "$guard_dir/slow.time"
  guard_report "$slow_fail" "the guard is too slow on a long body that names bash.exe and git.exe -c, reads a here-string's body as commands, or exits non-zero on one" "the guard reads a 14 KB heredoc and here-string that name bash.exe and git.exe -c, each in under 5 seconds, the here-string in about the heredoc's time:$slow_times"

  # A long script a shell runs gets an answer in time (Director-Driven-Development B100): a hook that runs past its 10 seconds blocks
  # nothing. 290 lines with substitutions (about 17 KB) in bash <<'E', ending in a force push, are refused; without the push they pass,
  # or are refused as too long on a slow machine, never without an answer; and so is one of 70 KB. Each in 9 seconds or less, side
  # by side. The lines are escaped once and repeated as JSON, since json_str walks its text a character at a time.
  slow_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    json_str $'x="$(basename "$(dirname "$f")")"; echo "$x" | sed "s/a/b/"\n'
    slow_body=""; for ((si = 0; si < 290; si++)); do slow_body+="$JSON_STR"; done
    slow_head='{"session_id":"s","tool_name":"Bash","tool_input":{"command":"bash <<'"'E'"'\n'
    printf '%s%sgit push --force\nE"}}' "$slow_head" "$slow_body" > "$guard_dir/slow-push.json"
    printf '%s%secho done\nE"}}' "$slow_head" "$slow_body" > "$guard_dir/slow-plain.json"
    printf '%s%s%s%s%sgit push --force\nE"}}' "$slow_head" "$slow_body" "$slow_body" "$slow_body" "$slow_body" > "$guard_dir/slow-huge.json"
    for slow_case in push plain huge; do
      (
        slow_t0=$SECONDS
        bash .claude/hooks/guard-commands.sh < "$guard_dir/slow-$slow_case.json" > /dev/null 2> "$guard_dir/slow-$slow_case.err"; slow_rc=$?
        printf '%s %s\n' "$slow_rc" "$((SECONDS - slow_t0))" > "$guard_dir/slow-$slow_case.rc"
      ) &
    done
    wait
    for slow_case in push plain huge; do
      read -r slow_rc slow_s < "$guard_dir/slow-$slow_case.rc"
      [ "$slow_s" -le 9 ] || slow_fail="$slow_fail"$'\n'"  ($slow_case) the guard took ${slow_s}s, over 9 seconds"
      [ "$slow_rc" = 2 ] || { [ "$slow_case" = plain ] && [ "$slow_rc" = 0 ]; } || slow_fail="$slow_fail"$'\n'"  ($slow_case) the guard exited $slow_rc"
      if [ "$slow_case" = plain ] && [ "$slow_rc" = 2 ] && ! grep -q "too long for the guard to read in time.*Write the script to a file" "$guard_dir/slow-plain.err"; then
        slow_fail="$slow_fail"$'\n'"  (plain) refused without saying it is too long: $(<"$guard_dir/slow-plain.err")"
      fi
    done
    rm -f "$guard_dir"/slow-*
  fi
  guard_report "$slow_fail" "the guard gives no answer in time on a long script a shell runs, passes one with a force push, or refuses a plain one without a reason (B100)" "the guard answers in 9 seconds or less on a long script a shell runs, and refuses one with a force push or one it can't read in time (B100)"
  git_fail=""
  # A command over 3000 characters is read by a second bash, whose block, ask and pass reach the caller.
  if [ -f .claude/hooks/guard-commands.sh ]; then
    slow_body=""; for ((si = 0; si < 70; si++)); do slow_body+=$'# a comment of about fifty characters, to be long\n'; done
    guard 2 "$slow_body"$'git push --force' Bash 'force-push'
    guard 0 "$slow_body"$'git status'
    slow_out="$(printf '{"tool_name":"Bash","tool_input":{"command":"%sgit push origin main"}}' "${slow_body//$'\n'/\\n}" | bash .claude/hooks/guard-commands.sh 2>/dev/null)"
    [[ $slow_out == '{"hookSpecificOutput"'*'"ask"'*'push to main'* ]] || git_fail=$'\n'"  a long command with a push to main isn't asked about: $slow_out"
  fi
  guard_run
  guard_report "$git_fail" "the guard's answer on a command over 3000 characters is lost" "the guard's block, ask and pass on a command over 3000 characters reach the caller"

  # A << opens a heredoc only where the shell reads one (Director-Driven-Development B99): not in a quoted string, a comment,
  # arithmetic, ${...} or an array's subscript, so the lines after it are commands. A quoted delimiter is read whole.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'git commit -m \'see <<E\'\ngit push --force\nE' \
        $'git commit -m "see <<E"\ngit push --force\nE' \
        $'git commit -m \'see <<E\'\nrm director/notes.md\nE' \
        $'git commit -m \'line one\nsee <<E\nend\'\ngit push --force\nE' \
        $'git commit -m $\'it\\\'s <<E\'\ngit push --force\nE' \
        $'git commit -m "a <<E"\nbash -c \'git push --force\'\nE' \
        $'git commit -m \'<<\'; bash <<\'E\'\ngit push --force\nE' \
        $'git status # see <<E\ngit push --force\nE' \
        $'cat > n.txt $((1<<E))\ngit push --force\nE' \
        $'cat $[1<<E]\ngit push --force\nE' \
        $'cat ${x:-<<E}\ngit push --force\nE' \
        $'cat <<\'E X\'\nhi\nE X\ngit push --force\nE' \
        $'cat > n.txt <<\'E.x\'\nhi\nE.x\ngit push --force\nE' \
        $'echo \'see <<E\'\nsleep 900\nE'; do
      guard 2 "$cmd"
    done
    guard 2 $'git commit -m "see <<E"\ngit push --force\nE' PowerShell
    for cmd in \
        $'git commit -F - <<\'E\'\nit\'s: git push --force is refused\nE' \
        $'git commit -m "$(cat <<\'E\'\nit\'s: git push --force is refused\nE\n)" -- a.js && ls' \
        $'# it\'s a comment\ngit commit -m "it\'s" -F - <<E\ngit push --force\nE' \
        $'git commit -F - <<-\\E 2>&1 | tail -3\ngit push --force\n\tE' \
        $'x=$((1 + 2)); (cd src; cat > n.txt <<"E"\ngit push --force\nE\n)' \
        $'git commit -F - <<\'END-1\'\ngit push --force\nEND-1' \
        $'git commit -m "see <<E"\ngit status' \
        "git commit -m 'says git push --force is refused'"; do
      guard 0 "$cmd"
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook takes a << that opens no heredoc for one, or misses one that does (B99)" "the guard hook reads the lines after a << in a quoted string, a comment or arithmetic as commands, and a real heredoc's as its body (B99)"

  # A variable in a git command's words (B37): the guard can't read what it holds. A variable that the command assigns once,
  # to a plain value, is read as that value, so FLAG=--force; git push $FLAG is the force push it is. Any other unquoted
  # variable in the words of a git subcommand the rules read is blocked, and so is a quoted one that a flag or a path could
  # be, a fixed text that starts a flag (--$X), a variable as the subcommand, and a variable as a command's name followed by
  # -c or -Command. The everyday forms pass: a quoted variable as the value of -m, -e, -b or -C, after --, after fixed text
  # that doesn't start a flag, as a push's branch after its remote, and in a subcommand the rules don't read (git status).
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'FLAG=--force; git push $FLAG' \
        'FLAG=-f; git push ${FLAG} origin' \
        'export ST=-f && git push $ST origin' \
        'FLAG=--force; git push "$FLAG"' \
        'FLAG=ok; FLAG=--force; git push $FLAG' \
        'FLAG=ok; read FLAG; git push $FLAG' \
        'NV=--no-verify; git commit $NV -m x' \
        'git commit $NV -m x' \
        "git commit \"\$NV\" -m x" \
        'git push $FLAG' \
        'git push "$FLAG"' \
        'git push origin $BR' \
        'git push --$X' \
        'git push "--$X"' \
        'git push -$F origin' \
        'git log $X' \
        'git log --output="$X"' \
        'git diff "$f"' \
        'git -C $d log' \
        'git $CMD --force' \
        'git commit -nm"$x" -- a' \
        'git commit -m$msg' \
        'git checkout -b $name' \
        'git reset --hard $REF' \
        'git branch -D "$b"' \
        'git grep "$p"' \
        $'bash <<\'EOF\'\ngit push $FLAG\nEOF' \
        "\$X -c 'git push --force'" \
        '"$SHELL" -c "git push --force"' \
        'sudo "$X" -c "git push --force"' \
        'env FOO=1 $X -c x' \
        'timeout 240 "$X" -c x' \
        'echo ok && $X -c x' \
        '"$EDITOR" -c x'; do
      guard 2 "$cmd"
    done
    for cmd in 'git commit $NV -m x' 'git push "$FLAG"' 'git push -u origin $BR' '$X -c "git push --force"' \
        '& $X -c "git push --force"'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        'for r in A B C; do git -C work/$r status --short; done' \
        'git -C "work/$r" log --oneline -1' \
        'git -C "$repo" fetch' \
        'git -C $d status' \
        'git status $X' \
        'git add $FILE' \
        'git log --since="$since"' \
        'git commit -m "$msg" -- a' \
        'git commit -m"$msg" -- a' \
        'git commit -am "$msg"' \
        'git commit -C "$c"' \
        'git push -u origin "$branch"' \
        'git push origin "$a" "$b"' \
        'git checkout -b "ddd/bundle-$day"' \
        'git checkout -b "ddd/bundle-$day" origin/main' \
        'git switch -c "$b"' \
        'git grep -e "$p"' \
        'git tag -a "v$VER" -m "release"' \
        'git log --format="%h $X"' \
        'git log -- $X' \
        'git commit -m "$msg" -- $X' \
        'git log > "$out"' \
        'git log >"$out" --oneline' \
        'FLAG=ok; git push $FLAG' \
        'FLAG=--force; echo $FLAG' \
        'MSG=--force; git commit -m "$MSG"' \
        'a=1; git push $a' \
        'echo $X -c x' \
        'echo -n $X -c x' \
        'echo "$X -c y"' \
        '"$EDITOR" notes.txt' \
        'git commit -m "& $X -c y" -- a' \
        $'git commit -q -F - <<\'EOF\'\nfix the $X handling\nEOF'; do
      guard 0 "$cmd"
    done
    guard 0 'git push -u origin "$branch"' PowerShell
    guard 0 'git commit -m "$msg" -- a' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads a variable in a git command's words as a value it can't see, or blocks a plain form (B37)" "the guard hook reads a variable a git command assigns once as its value, blocks an unquoted or flag-capable variable in a git command's words, a variable as a subcommand or as a shell's name followed by -c, and passes the everyday forms (B37)"

  # A variable as a command's name, and a variable a shell's script or a script path holds (B45): the name a command assigns is
  # the name it runs (G=git; $G push --force is git), and an unresolved name that the command sets another way, or that a git
  # subcommand or a destructive flag follows, is blocked. A variable a shell's script (bash -c, eval, -Command) holds, or that a
  # script path under tools/ holds, is blocked too. The everyday forms pass: "$PY" -I script.py, a loop that runs "$PY" "$f", a
  # variable as an argument, and a single-quoted script's own variable (its shell reads it, and it can't name a command here).
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'G=git; $G push --force' \
        '$G push --force' \
        '"$G" push --force' \
        'G=git; ${G} push --force' \
        'G=git; "$G" push --force' \
        '$G --force' \
        'if true; then $G push --force; fi' \
        'for f in x; do $G push --force; done' \
        '{ $G push --force; }' \
        'xargs $G push --force' \
        'find . -exec $G push --force \;' \
        'if true; then "$X" -c x; fi' \
        'CMD="git push --force"; $CMD' \
        'read CMD <<< "git push --force"; $CMD' \
        'FOO=$(echo git); $FOO push --force' \
        'X=../../evil.sh; bash tools/stacks/$X' \
        'bash tools/stacks/$X.sh' \
        'bash "tools/$X"' \
        'bash -c "$CMD"' \
        'eval "$CMD"' \
        'eval $CMD' \
        "bash -c '\$CMD'" \
        'CMD="git push --force" bash -c '"'"'$CMD'"'"'' \
        'sh -c "echo $HOME"' \
        $'G=git; bash <<\'EOF\'\n$G push --force\nEOF' \
        $'bash <<\'EOF\'\n$G push --force\nEOF' \
        $'CMD="git push --force" bash <<\'EOF\'\n$CMD\nEOF'; do
      guard 2 "$cmd"
    done
    for cmd in "\$G = 'git'; & \$G push --force" '& $G push --force'; do
      guard 2 "$cmd" PowerShell
    done
    guard 2 'powershell -Command "$P"' PowerShell
    for cmd in \
        'G=git; $G status' \
        'G=ls; $G push --force' \
        'echo $G push --force' \
        '"$PY" -I script.py' \
        'PY=python3; "$PY" -I script.py' \
        'FOO="a b" "$PY" -I x.py' \
        'for f in tools/*.py; do "$PY" "$f"; done' \
        'for f in a b; do echo "$f"; done' \
        'if true; then "$PY" -I x.py; fi' \
        'find . -name x -exec "$PY" -I y {} \;' \
        'xargs -I{} echo {}' \
        '"$PY" tools/usage.py status' \
        'bash "$script"' \
        'bash tools/check.sh "$X"' \
        'cd "$dir" && git status' \
        'bash -c "echo \$HOME"' \
        "bash -c 'echo \$HOME'" \
        $'git commit -q -F - <<\'EOF\'\n$G push --force\nEOF'; do
      guard 0 "$cmd"
    done
    guard 0 "powershell -Command 'Get-ChildItem | % { \$_.Name }'" PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a variable as a command's name, or a script or script path that a variable holds, or blocks an everyday form (B45)" "the guard hook reads a variable as a command's name as the value it assigns, blocks an unresolved one that the command sets another way or a git subcommand follows, blocks a shell's script, eval or -Command that a variable holds and a tools/ script path with a variable, and passes the everyday forms (B45)"

  # An assignment is not a command, so it isn't read as a variable command name (B55): a PowerShell $x = 1, $x += 1 or $env:X = 'y',
  # and a PowerShell constant or automatic value that no call operator runs ($true, $null, $args), pass in a PowerShell payload and in
  # a PowerShell script a shell runs. A Bash NAME+=value is an assignment prefix, as NAME=value is. A call operator still runs
  # what its name holds, and a git subcommand after any name is still read: & $x, & $args[0], $args push --force and $G push
  # --force block, and so does out+=x $G push --force.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        '$x = 1' \
        '$files = Get-ChildItem docs' \
        '$x=1' \
        '$x += 1' \
        '$x ??= 1' \
        "\$env:X = 'y'" \
        '$x[0] = 1' \
        '$null = Get-Date' \
        '$true' \
        '$false' \
        '$null' \
        'while ($true) { Get-Date }' \
        '$args' \
        '$_.Name' \
        '$input | Out-Null'; do
      guard 0 "$cmd" PowerShell
    done
    for cmd in \
        "\$x = 1; & \$x" \
        "\$x = 'git'; & \$x push --force" \
        '$args push --force' \
        '& $args[0] push --force' \
        '$input | ForEach-Object { & $_ push --force }' \
        '& $env:COMSPEC push --force'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        "powershell -Command 'while (\$true) { Get-Date }'" \
        "powershell -Command '\$x = 1'" \
        'c="${x:0:1}"; out+="$c"; echo hi' \
        'out+=x; echo hi'; do
      guard 0 "$cmd"
    done
    for cmd in \
        'out+=x $G push --force' \
        'out+=x; $G push --force' \
        'c+=y; "$c" push --force' \
        "powershell -Command '\$args push --force'" \
        "powershell -Command '\$G = \"git\"; & \$G status'"; do
      guard 2 "$cmd"
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads an assignment or a constant as a variable command name, or passes a call operator or a NAME+=value prefix that runs a git command (B55)" "the guard hook passes a PowerShell assignment, a constant and an automatic value that runs nothing, and a Bash NAME+=value assignment, and blocks a call operator or a prefixed variable that runs git (B55)"

  # PowerShell's Invoke-Expression and iex (B60) run their one string argument as a script, as eval does. A literal argument is read as
  # a script of its own, and a variable the command assigns once to a plain literal before the call is read as its value. A pipeline into
  # the call, no argument, an argument that isn't one string (a concatenation, a second argument, a double-quoted $( the caller expands),
  # and a variable that can't be resolved (one set another way, in a branch, or after the call) are blocked. The benign forms pass.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        "iex 'git push --force'" \
        "Invoke-Expression 'git push --force'" \
        "Invoke-Expression -Command 'git push --force'" \
        "iex -Command:'git push --force'" \
        "IEX \"git push --force\"" \
        "iex 'git push --force' -Verbose" \
        "iex -Verbose 'git push --force'" \
        "iex '-Verbose git push --force'" \
        "Microsoft.PowerShell.Utility\\Invoke-Expression 'git push --force'" \
        "& iex 'git push --force'" \
        "ForEach-Object { iex 'git push --force' }" \
        "ForEach-Object {iex 'git push --force'}" \
        "\$x = 'git push --force'; iex \$x" \
        "\$x='git push --force'; iex \$x" \
        "\$x = 'git push --force'; Invoke-Expression \$x" \
        "\$x = 'git push --force'; iex \"\$x\"" \
        "\$x = \"git push --force\"; iex \$x" \
        "\$x = 'git push --force'; iex \${x}" \
        "\$x = 'git push --force'; iex \$x -Verbose" \
        "\$x = 'git push --force'; iex \$x | Out-Null" \
        "\$x = 'git'; iex \"\$x push --force\"" \
        "iex \$x" \
        "iex \"\$x\"" \
        "iex" \
        "iex \$x; \$x = 'git push --force'" \
        "\$x = 'git push --force' | Out-Null; iex \$x" \
        "\$x = 'ls'; iex \"\$x\" \"--force\"" \
        "\$x = 'ls'; iex \"\$x\"-f ''" \
        "\$x = 'ls'; iex \$x \$y" \
        "\$x = 'ls'; Set-Variable x 'git push --force'; iex \$x" \
        "\$x = 'ls'; . ./evil.ps1; iex \$x" \
        "\$x = 'ls'; Import-Module ./m.psm1; iex \$x" \
        "if (\$true) { \$x = 'ls' }; iex \$x" \
        "\$x = 'git push --force'; iex \$x[0]" \
        "\$x = 'ls'; \$x[0] = 'git push --force'; iex \$x" \
        "\$x = 'ls'; \$x += 'git push --force'; iex \$x" \
        "\$y = '\$x = ''git push --force'''; iex \$y; iex \$x" \
        "\$x = 'ls'; \$y = '\$x = ''git push --force'''; iex \$y; iex \$x" \
        "\$x = 'git push --force'; \$y = \$x; iex \$y" \
        "iex \"\$(Get-Content x.txt)\"" \
        "iex @args" \
        "\$x = 'Get-Date'; iex @x" \
        "iex ('git push' + ' --force')" \
        "iex 'git pu' + 'sh --force'" \
        "iex \"git push\" + \" --force\"" \
        "'git push --force' | iex" \
        "Get-Content x.ps1 | iex"; do
      guard 2 "$cmd" PowerShell
    done
    guard 2 "powershell -Command \"iex 'git push --force'\"" PowerShell
    for cmd in \
        "\$x = 'Get-Date'; iex \$x" \
        "\$x = 'Get-Date'; iex \"\$x\"" \
        "\$x = 'git status'; iex \$x" \
        "\$x = 'Get-Date'; \$y = 'git status'; iex \$x; iex \$y" \
        "\$x = 'git push --force'" \
        "\$x = 'git push --force'; iex 'Get-Date'" \
        "iex 'Get-Date'" \
        "iex 'Get-Date' -Verbose" \
        "Invoke-Expression -Command 'Get-Date' -Verbose" \
        "iex 'Write-Output \$x'" \
        "iex '\$x = 1'" \
        "iex \$true" \
        "iex 'Get-Date' | Out-Null" \
        "ForEach-Object { iex 'Get-Date' }" \
        "Get-Help Invoke-Expression" \
        "Get-Command iex" \
        "Write-Output 'iex git push --force'"; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read an Invoke-Expression or iex script as a command, or passes one it can't read (B60)" "the guard hook reads the string argument of Invoke-Expression and iex as a script, resolves a variable the command assigns once to a plain literal, blocks a pipeline into it, an argument that isn't one string and an unresolved variable, and passes the benign forms (B60)"

  # A git command name in another case (B46): PowerShell finds a command case-insensitively, and Windows finds GIT too, so GIT and
  # Git are git in every git rule. Only the name is matched so: git's subcommands and flags stay case-sensitive, as git reads them.
  # The git rules, the credential prints, a substitution in the words and a shell body that runs GIT block as their lowercase
  # forms do, and the everyday forms and a quoted or heredoc message that names git in another case pass.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'GIT push --force origin main' \
        'Git commit --no-verify -m x' \
        'GIT reset --hard HEAD~1' \
        'GIT log --output=/tmp/probe.txt' \
        'Git diff --no-index a b' \
        'GIT commit -F /tmp/msg.txt' \
        'GIT grep -Oecho foo' \
        'GIT push origin :main' \
        'GIT branch -D x' \
        'GIT credential fill' \
        'Git credential get' \
        'GIT -c core.pager=calc log' \
        'Git push "$(echo --force)" origin main' \
        $'bash <<\'EOF\'\nGIT push --force\nEOF'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in 'GIT push --force origin main' 'Git commit --no-verify -m x'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'GIT status' \
        'Git log --oneline -5' \
        'GIT diff HEAD' \
        'GIT grep -n foo' \
        'GIT tag -a v1 -m "see --force and -F"' \
        'echo "Git push --force is blocked"' \
        'echo "Git credential fill is blocked"' \
        $'Git commit -q -F - <<\'EOF\'\nfix the --output and --no-index handling, not -F /tmp/x\nEOF'; do
      guard 0 "$cmd" PowerShell
    done
    guard 0 'GIT status'
  fi
  guard_run
  guard_report "$git_fail" "the guard hook passes a git command name in another case, or blocks a message that names git in another case (B46)" "the guard hook blocks a git command name in any case (GIT, Git) as it blocks git, and passes the everyday forms and the messages that name git in another case (B46)"

  # A shell's name in a bash script path under tools/ (B47): a quoted name is the same shell as the bare one, and so is one in another
  # case (PowerShell and Windows find a command case-insensitively). So "bash", 'sh' and BASH lead a path that leaves tools/ as bash
  # and sh do, and a quoted or split path, and a wrapper's script that names the shell in any case, are read too. The everyday forms
  # pass, and so does a message or an echo that names a shell with its path.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        '"bash" tools/../x.sh' \
        "'sh' tools/stacks/../../x.sh" \
        'BASH tools/stacks/../../x.sh' \
        'Bash tools/../x.sh' \
        '"bash" "tools/../x.sh"' \
        'sh -x "tools/stacks/../x.sh"' \
        'BASH -x tools/stacks/../x.sh' \
        '"/bin/bash" tools/../x.sh' \
        'bash tools/".."/x.sh' \
        "bash 'tools/../x.sh'" \
        'env "bash" tools/../x.sh' \
        '"bash" ./tools/../x.sh' \
        '"BASH" -c "BASH tools/../x.sh"' \
        "sh -c 'BASH tools/../x.sh'" \
        '"bash" tools/stacks/$X.sh' \
        $'echo x\n"bash" tools/../x.sh'; do
      guard 2 "$cmd"
    done
    for cmd in '"bash" tools/../x.sh' 'BASH tools/stacks/../../x.sh'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        'bash tools/check.sh' \
        '"bash" tools/check.sh' \
        'BASH tools/check.sh' \
        "'sh' tools/stacks/dotnet.sh --since HEAD~3..HEAD" \
        'echo "bash" tools/../x.sh' \
        'echo "BASH tools/../x.sh"' \
        'git commit -m "bash tools/../x.sh"' \
        'cat "sh" tools/../x.sh' \
        'git status'; do
      guard 0 "$cmd"
    done
    guard 0 '"bash" tools/check.sh' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook passes a bash script path that leaves tools/ when its shell's name is quoted or in another case (B47)" "the guard hook blocks a script path under tools/ that leaves it, when bash or sh is quoted or in any case, and passes the everyday forms and the messages that name a shell (B47)"

  # Git's configuration keys and program flags (B38). A -c key, or --config-env, that names a program git runs (an alias that
  # starts with !, the pager, the editor, the ssh command, a diff or credential helper, an include) is blocked, and so is a key a
  # variable holds; the keys that run nothing pass (core.quotepath, color.*, advice.*, log.*, user.name, pager.<cmd>=false). The
  # flags that name a program for a remote (--upload-pack, --receive-pack, --exec, and clone's -u), abbreviations included, are
  # blocked on fetch, pull, push, clone, ls-remote and archive, and a plain fetch, push -u and clone -b pass. A variable that names
  # a program git runs (GIT_CONFIG_*, GIT_SSH_COMMAND, GIT_PAGER, GIT_EDITOR, EDITOR) set on a git command is blocked too.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'git -c alias.x="!echo hi" x' \
        "git -c 'alias.x=!echo hi' x" \
        'git -c "alias.x=!echo hi" x' \
        'git -c core.pager="sh -c x" log' \
        'git -c core.sshCommand=x fetch' \
        'git -c diff.external=x diff' \
        'git -c "$k=v" log' \
        'git -c Alias.X=y x' \
        'git -c core.quotepath=false -c alias.x=y x' \
        'git -c color.ui=always -c core.pager=x log' \
        'git -c sequence.editor=x rebase -i HEAD~2' \
        "git -c credential.helper='!x' fetch origin" \
        'git -c protocol.ext.allow=always fetch origin' \
        'git -c include.path=/tmp/x log' \
        'git -c "core.$(echo pager)=x" log' \
        'git -c pager.log=less log' \
        'git --config-env=core.pager=PAGER_VAR log' \
        'git --git-dir .git -c alias.x=y x' \
        "git -c \$'alias.x=!echo hi' x" \
        "git -c 'alias.x=y' x" \
        'git -c "alias.x" x' \
        'git -c "a""lias.x=!echo" x' \
        'git -c "core.pager"=sh x' \
        'k=core.pager; git -c "$k=sh" log' \
        $'git \\\n-c core.pager=x log' \
        'git clone -c core.sshCommand=x https://example.com/r.git d' \
        'git clone --config=alias.x=y https://example.com/r.git d' \
        'git clone --config alias.x=y https://example.com/r.git d' \
        'git clone -c alias.x=y https://example.com/r.git d' \
        'git clone -u "sh -c x" https://example.com/r.git d' \
        'git clone --upload-pack="sh -c x" https://example.com/r.git d' \
        'git clone -qu "sh -c x" https://example.com/r.git d' \
        'git fetch --upload-pack x origin' \
        'git fetch --upl=x origin' \
        'git fetch --upload-pack="$(echo x)" origin' \
        'git fetch "--$(echo upload-pack)=x" origin' \
        'git pull --upload-pack=x' \
        'git push --receive-pack=x origin main' \
        'git push --receive-pack x origin main' \
        'git push --exec=x origin main' \
        'git push origin main --receive=x' \
        'git ls-remote --upload-pack=x origin' \
        'git archive --remote=origin --exec=x HEAD' \
        'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.pager GIT_CONFIG_VALUE_0=x git log' \
        'GIT_SSH_COMMAND=x git fetch' \
        'GIT_PAGER=x git log' \
        'GIT_EXTERNAL_DIFF=x git log -p' \
        'env GIT_EDITOR=x git commit' \
        'export GIT_PAGER=x; git log' \
        'EDITOR=x git commit -a'; do
      guard 2 "$cmd"
    done
    for cmd in 'git -c core.pager=x log' 'git -c "$k=v" log' 'git fetch --upload-pack=x' 'git -c alias.x=!echo x' \
        '$env:GIT_PAGER="x"; git log'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        'git -c core.quotePath=false status --porcelain --untracked-files=all' \
        'git -c core.quotepath=off log --oneline -3' \
        'git -c color.ui=never log --oneline' \
        'git -c user.name=selftest -c user.email=selftest@localhost commit -m x' \
        "git -c 'user.name=A B' commit -m x" \
        'git -c advice.detachedHead=false checkout HEAD~1' \
        'git -c log.showSignature=false log -1' \
        'git -c pager.log=false log --oneline' \
        'git -c "color.ui=always" diff --stat' \
        'k=color.ui; git -c "$k=always" log --oneline' \
        'git -C work/SaaSAllTheThings fetch' \
        'git -c core.quotepath=false -C work/SaaSAllTheThings status' \
        'git clone -b main https://example.com/r.git d' \
        'git clone -q --depth 1 https://example.com/r.git d' \
        'git clone -c core.quotepath=false https://example.com/r.git d' \
        'git fetch origin' \
        'git fetch --unshallow origin' \
        'git push -u origin "$branch"' \
        'git push origin main' \
        'git push --recurse-submodules=check origin main' \
        'git ls-remote origin' \
        'git archive --format=tar HEAD' \
        'git pull --rebase origin main' \
        'git log -c' \
        'git commit -c HEAD' \
        'git commit -m "--upload-pack=x fix"' \
        'git commit -m "alias.x=!echo hi"' \
        'git tag -a v1 -m "-c alias.x=y"' \
        'git commit -m "set EDITOR=vim and GIT_PAGER=x"' \
        'GIT_AUTHOR_NAME=x git commit -m y' \
        'FOO=1 git status' \
        'EDITORCONFIG=x git status' \
        $'git commit -q -F - <<\'EOF\'\nGIT_PAGER=x and EDITOR=vim in a message\nEOF' \
        $'git \\\n-c core.quotepath=false status'; do
      guard 0 "$cmd"
    done
    guard 0 'git -c user.email=a@b.c commit -m x' PowerShell
    guard 0 'git -c color.ui=always status' PowerShell
    guard 0 'git push -u origin main' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook passes a git -c key or a program flag that runs a command, or a variable that names one, or blocks a plain form (B38)" "the guard hook blocks a git -c key that names a program (an alias, the pager, the ssh command, a diff or credential helper), a key a variable holds, a program flag for a remote (--upload-pack, --receive-pack, --exec, clone's -u), and a GIT_CONFIG_*, GIT_PAGER or EDITOR variable on a git command; the keys that run nothing and the plain forms pass (B38)"

  # A quoted git name, a heredoc body a shell runs, the long forms and a credential subcommand in quotes (B39). The git name is
  # read as the shell reads it, quotes removed, so "git", 'git' and g"it" are git. A heredoc body a shell runs (any body but a
  # commit's or tag's message) is read by the file-writing flag rules, and a backtick ends a flag in it. git branch with --delete
  # and --force (-d -f, -df, --del --forc), git push --mirror, --delete and -d (abbreviations too) and a :ref refspec are blocked,
  # as their plain forms are, and the credential-print rules read the decoded words. A message that names them, and a read that
  # names none, pass: a commit's or tag's message is text no shell runs.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        '"git" push --force' \
        "'git' push --force" \
        'g"it" push --force' \
        '"git" log --output=/tmp/x' \
        $'bash <<\'EOF\'\ngit log --output=/tmp/x\nEOF' \
        $'sh <<EOF\ngit diff --no-index a b\nEOF' \
        $'bash <<\'EOF\'\ngit commit -F /tmp/msg.txt\nEOF' \
        $'bash <<\'EOF\'\ngit grep -Oecho foo\nEOF' \
        $'cat <<\'EOF\' | bash\ngit log --output=/tmp/x\nEOF' \
        $'bash <<\'EOF\'\ngit branch --delete --force x\nEOF' \
        $'bash <<\'EOF\'\ngit push --mirror\nEOF' \
        $'bash <<\'EOF\'\ngit credential "fill"\nEOF' \
        $'bash <<\'EOF\'\ngit push `echo --force`\nEOF' \
        $'bash <<\'EOF\'\ngit push --force`echo x`\nEOF' \
        $'ssh host <<\'EOF\'\ngit push `echo --force`\nEOF' \
        $'git status && bash <<\'EOF\'\ngit push `echo --force`\nEOF' \
        $'"bash" <<\'EOF\'\ngit push --mirror\nEOF' \
        $'git commit -m "$(source /dev/stdin <<\'EOF\'\ngit push `echo --force`\nEOF\n)"' \
        'sh -c "git push --mirror"' \
        'git branch --delete --force x' \
        'git branch --delete -f x' \
        'git branch -d -f x' \
        'git branch -df x' \
        'git branch -fd x' \
        'git branch --del --forc x' \
        'git push --mirror' \
        'git push --mirror origin' \
        'git push --mi origin' \
        'git push --delete origin x' \
        'git push --de origin x' \
        'git push -d origin x' \
        'git push -fd origin x' \
        'git push origin :x' \
        'git push origin ":x"' \
        'git push origin :refs/heads/x' \
        'git credential "fill"' \
        "git credential 'get'" \
        'git credential fi"ll"' \
        'gh "auth" "token"' \
        'g"h" auth token'; do
      guard 2 "$cmd"
    done
    for cmd in \
        'git branch -d x' \
        'git branch -vv' \
        'git branch -m old new' \
        'git branch --list "*f*"' \
        'git push origin main:main' \
        'git push origin HEAD:refs/heads/x' \
        'git push --dry-run origin main' \
        'git push --set-upstream origin x' \
        'echo "git push --mirror"' \
        'echo "git credential fill"' \
        'git log --grep "push --mirror"' \
        'git status && echo "git credential fill"' \
        $'git commit -q -F - <<\'EOF\'\nfix: git push --mirror and git branch -d x\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nfix: git log --output=x in the docs\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nmsg with `git push --force` in it\nEOF' \
        $'git tag -a v1 -F - <<\'EOF\'\nfix: git push --delete origin x\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nfix the --mirror and --delete flags, not -d\nEOF' \
        $'bash <<\'EOF\'\necho hi\nEOF' \
        $'bash <<\'EOF\'\ngit status\nEOF' \
        $'bash <<\'EOF\'\ngit branch -d x\nEOF' \
        $'git status && bash <<\'EOF\'\necho x\nEOF'; do
      guard 0 "$cmd"
    done
    for cmd in '"git" push --force' 'git branch --delete --force x' 'git push --mirror' 'git push origin :x' \
        'git credential "fill"' 'gh "auth" "token"'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in 'git branch -d x' 'git push origin main'; do
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a quoted git name, a heredoc body a shell runs, a long-form branch or push flag, a push refspec that deletes, or a quoted credential subcommand as the shell does, or blocks a message that names a plain form (B39)" "the guard hook blocks a quoted git name, a heredoc body a shell runs with a file-writing flag, a backtick flag or a destructive command, git branch --delete --force, git push --mirror, --delete or a :ref refspec, and a quoted credential subcommand, and passes the messages and reads that name them (B39)"

  # A heredoc body no shell runs is text (B40): a commit's or tag's message, and a cat or tee body that the command doesn't run (no
  # shell, interpreter, ssh, chmod, make, a ./ path, a dot-source or the .git folder). The destructive rules and the file-writing flag
  # rules skip such a body, so a message or a written file that names a destructive git command passes, and its substitutions are
  # still read. A body written to a file and run in the same command (cat > x.sh, then bash x.sh, ./x.sh or . x.sh) is a script a
  # shell runs, and is read as before. The guard reads command text, so a file written by an earlier command isn't judged.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'git commit -q -F - <<\'EOF\'\nfix: git push --force; done\nEOF' \
        $'git tag -a v1 -F - <<\'EOF\'\nfix: git push --delete origin x\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nmsg with `git push --force` in it\nEOF' \
        $'git commit -m "$(cat <<\'EOF\'\nfix: git reset --hard\nEOF\n)"' \
        $'git commit -q -F - <<\'EOF\'\nfix: git log --output=x in the docs\nEOF\nbash x.sh' \
        $'cat > notes.md <<\'EOF\'\nsee git log --output=x\nEOF' \
        $'cat > notes.md <<\'EOF\'\na backticked `git push --force` here\nEOF' \
        $'tee notes.md <<\'EOF\'\ngit push --mirror\nEOF' \
        $'cat <<\'EOF\' > notes.md\ngit reset --hard\nEOF' \
        $'cat >> notes.md <<\'EOF\'\ngit branch -D x\nEOF' \
        $'cat > notes.md <<\'EOF\'\ngit push --force\nEOF\ngit add notes.md && git status' \
        $'cat > ./notes.md <<\'EOF\'\ngit grep -Oecho foo\nEOF' \
        $'cat > notes.md <<\'EOF\'\nbash -c \'git push --force\'\nEOF' \
        $'cat > notes.md <<EOF\nplain text, no git here\nEOF' \
        $'cat > notes.md <<\'EOF\'\ngit push --force\nEOF\necho "run bash later"' \
        $'cat > notes.md <<\'EOF\'\ngit push --force\nEOF\ngit commit -q -F - <<\'EOF2\'\nfix: git push --force\nEOF2'; do
      guard 0 "$cmd"
    done
    for cmd in \
        $'cat > x.sh <<EOF\ngit push --force\nEOF\nbash x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit push --force\nEOF\nbash x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit push --force\nEOF\nchmod +x x.sh && ./x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit reset --hard\nEOF && sh x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit log --output=/tmp/x\nEOF\nbash x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit push --force\nEOF\nsource x.sh' \
        $'tee x.sh <<\'EOF\'\ngit push --force\nEOF\n. ./x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit push --force\nEOF\n"bash" x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit push --force\nEOF\npython3 x.sh' \
        $'cat > x.sh <<\'EOF\'\ngit push --force\nEOF\nenv bash x.sh' \
        $'cat > Makefile <<\'EOF\'\npush:\n\tgit push --force\nEOF\nmake push' \
        $'cat > .git/hooks/pre-commit <<\'EOF\'\ngit push --force\nEOF\ngit commit -q -m x' \
        $'cat > notes.md <<EOF\n$(git push --force)\nEOF' \
        $'cat > notes.md <<EOF\n`git push --force`\nEOF' \
        $'git commit -q -F - <<EOF\nfix `git push --force`\nEOF' \
        $'cat <<\'EOF\' | bash\ngit push --force\nEOF' \
        $'bash <<\'EOF\'\ngit push --force\nEOF'; do
      guard 2 "$cmd"
    done
    guard 2 $'cat > x.ps1 <<\'EOF\'\ngit push --force\nEOF\n& ./x.ps1' PowerShell
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads a commit's or tag's message, or a cat or tee body that nothing in the command runs, as a script (B40), or passes a body a shell runs" "the guard hook passes a commit's or tag's message and a cat or tee body that the command doesn't run, and blocks a body written to a file and run in the same command (B40)"

  # A gh message with a quoted delimiter (B48): gh pr create and edit, issue create, edit and comment, and release create and edit
  # take the body from stdin (--body-file -, -F -, --notes-file -) or from a $(cat <<'EOF') given to --body, -b, --notes or -n. That
  # body is text no shell runs, as a commit's message is (B40), so the destructive rules skip it, and the variable rules (B37)
  # skip it and a cat body nothing runs. A body a shell runs, an unquoted body with a substitution, a git command that goes on past
  # the body, or a body piped to a shell is still read.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        $'gh pr edit 5 --body-file - <<\'EOF\'\nfix: git push --force; done\nEOF' \
        $'gh pr create --body "$(cat <<\'EOF\'\nfix: git push --force\nEOF\n)"' \
        $'gh pr create --title t --body-file - <<\'EOF\'\nDo not run git push --force\nEOF' \
        $'gh issue comment 5 -F - <<\'EOF\'\ngit reset --hard\nEOF' \
        $'gh issue create -b "$(cat <<\'EOF\'\ngit branch -D x\nEOF\n)"' \
        $'gh release create v1 --notes-file - <<\'EOF\'\ngit push --mirror\nEOF' \
        $'gh release edit v1 -n "$(cat <<\'EOF\'\ngit push --delete origin x\nEOF\n)"' \
        $'gh pr create --body-file=- <<\'EOF\'\ngit push --force\nEOF' \
        $'GH pr create -F- <<\'EOF\'\ngit push --force\nEOF' \
        $'gh pr create --body="$(cat <<\'EOF\'\ngit push --force\nEOF\n)"' \
        $'gh pr edit 5 --body-file - <<\'EOF\'\ngit push --force\nEOF' \
        $'gh pr create --body-file - <<\'EOF\'\nbash -c \'git push --force\'\nEOF' \
        $'gh pr create --body-file - <<\'EOF\'\necho cmd /c "git push --force"\nEOF' \
        $'gh pr edit 5 --body-file - <<\'EOF\'\nfix: git push $X handling\nEOF' \
        $'git commit -q -F - <<\'EOF\'\nfix: git push $X handling\nEOF' \
        $'git tag -a v1 -F - <<\'EOF\'\nfix: git push $X handling\nEOF' \
        $'cat > notes.md <<\'EOF\'\nfix: git push $X handling\nEOF'; do
      guard 0 "$cmd"
    done
    for cmd in \
        $'gh pr edit 5 --body-file - <<\'EOF\' && git push --force\nmsg\nEOF' \
        $'gh pr create --body-file - <<\'EOF\'\nmsg\nEOF\ngit push --force' \
        $'gh pr create --body-file - <<\'EOF\' | bash\ngit push --force\nEOF' \
        $'gh pr create --body-file - <<EOF\nfix: git push --force\nEOF' \
        $'gh pr create --body "$(cat <<EOF\n$(git push --force)\nEOF\n)"' \
        $'gh pr create --body "$(cat <<\'EOF\'\nmsg\nEOF\n)" --title "$(git push --force)"' \
        $'bash <<\'EOF\'\ngit push $X\nEOF' \
        $'cat > x.sh <<\'EOF\'\ngit push $X\nEOF\nbash x.sh'; do
      guard 2 "$cmd"
    done
    # A shell or PowerShell name right after a word that only prints its words (echo, printf, Write-Output, Write-Host, write) is
    # text (B48). Anywhere else it may run a script, so a launcher's argument stays read: ssh, find -exec, docker exec, Start-Process.
    for cmd in \
        "echo PowerShell 'bash tools/../x.sh'" \
        "echo pwsh 'bash tools/../x.sh'" \
        "echo bash -c 'git push --force'" \
        'echo sh -c "git push --force"' \
        $'printf sh -c \'git push --force\'' \
        $'echo eval \'git push --force\'' \
        'echo PowerShell -Command "git push --force"'; do
      guard 0 "$cmd"
    done
    for cmd in \
        'ssh host pwsh -c "git push --force"' \
        'find . -exec pwsh -c "git push --force" \;' \
        'docker exec ctr pwsh -c "git push --force"' \
        'ssh host sh -c "git push --force"' \
        'find . -exec sh -c "git push --force" \;' \
        $'docker exec ctr bash -c \'git push --force\''; do
      guard 2 "$cmd"
    done
    for cmd in \
        'Write-Output PowerShell -Command "git push --force"' \
        "Write-Output powershell 'bash tools/../x.sh'" \
        "echo pwsh 'bash tools/../x.sh'" \
        "Write-Host Pwsh.exe 'bash tools/../x.sh'"; do
      guard 0 "$cmd" PowerShell
    done
    for cmd in \
        "Start-Process powershell -ArgumentList 'git push --force'" \
        'ssh host pwsh -c "git push --force"' \
        'timeout 60 powershell -c "git push --force"'; do
      guard 2 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook reads a gh message's body, or a variable in a message or a cat body nothing runs, as a command, passes a body a shell runs, or reads a word after echo, printf, Write-Output, Write-Host or write, or a launcher's argument, wrongly (B48)" "the guard hook passes a gh pr, issue or release message with a quoted delimiter, and a variable in a message or in a cat body nothing runs, and blocks a git command after a message, an unquoted message, a message piped to a shell, and a variable in a body a shell runs; a shell or PowerShell name after echo, printf, Write-Output, Write-Host or write is text, and one that a launcher passes a script to is read (B48)"

  # SaaSAllTheThings' own rules, read as the git rules are: deleting Azure resources (azd down, az ... delete), a complete-mode
  # deployment, a Key Vault secret read (show, download, backup) and az ad app or sp credential reset (a client secret) are the
  # human's. The az and azd names are read in any case and with .cmd, .exe or .bat, after a path or with quotes around the name
  # or a word; a continuation, a tab, a comment, a wrapper (bash -c, eval, powershell -Command, cmd /c), a substitution and a
  # heredoc body a shell runs are read like the plain command. Both tools get the same cases. A message that names a command is text.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'azd down --purge' \
        'azd down' \
        'azd down;echo done' \
        'az group delete -n rg-orderdesk-dev --yes' \
        'az cosmosdb delete -n x -g y' \
        'az servicebus namespace delete -n x -g y' \
        'az deployment group create -g rg --template-file main.bicep --mode Complete' \
        'az deployment group create -g rg --template-file main.bicep --mode=complete' \
        'az deployment group create -g rg --template-file main.bicep --mode "Complete"' \
        'az keyvault secret show --vault-name kv --name db' \
        'az keyvault secret download --vault-name kv --name db --file f' \
        'az keyvault secret backup --vault-name kv --name db --file f' \
        'az ad app credential reset --id 123' \
        'az ad sp credential reset --id 123 --append' \
        'AZ group delete -n rg' \
        'AZD down' \
        'az.cmd group delete -n rg' \
        'az.exe group delete -n rg' \
        'azd.exe down' \
        '/usr/bin/az group delete -n rg' \
        '"az" group delete -n rg' \
        "'azd' down" \
        'a"z" group delete -n rg' \
        'az group "delete" -n rg' \
        'az "group" delete -n rg' \
        'az keyvault secret "show" --name x' \
        'cd infra && az group delete -n rg --yes' \
        'az account show && az group delete -n rg' \
        'true | az group delete -n rg' \
        'FLAG=1 az group delete -n rg' \
        'env az group delete -n rg' \
        'timeout 60 azd down' \
        $'cd x\naz group delete -n rg' \
        $'cd x\n\taz group delete -n rg' \
        $'az\tgroup\tdelete -n rg' \
        $'az group delete\necho done' \
        $'# note\\\naz group delete -n rg' \
        $'az account show # note\\\naz group delete -n rg' \
        'bash -c "az group delete -n rg --yes"' \
        "sh -c 'azd down'" \
        'eval "az group delete -n rg"' \
        'powershell -Command "az group delete -n rg --yes"' \
        'pwsh -c "azd down"' \
        'cmd /c "az group delete -n rg"' \
        'timeout 30 bash -c "az keyvault secret show --name x"' \
        'echo $(az group delete -n rg --yes)' \
        'echo "$(az keyvault secret show --name x --query value)"' \
        'x=$(az ad sp credential reset --id 1)' \
        'echo `az group delete -n rg`' \
        $'bash <<\'EOF\'\naz group delete -n rg\nEOF' \
        $'cat > x.sh <<\'EOF\'\nazd down\nEOF\nbash x.sh'; do
      guard 2 "$cmd"
      guard 2 "$cmd" PowerShell
    done
    # Bash's backslash escapes a quote, so a script nested in a script is read through both (PowerShell's escape is the backtick).
    guard 2 'bash -c "bash -c \"az group delete -n rg\""'
    # A backslash at a line's end continues a Bash command, so the lines are one command. In PowerShell it is a path separator,
    # no continuation (its escape is the backtick, below), so the second line is a command of its own and the first runs nothing.
    for cmd in \
        $'az group \\\ndelete -n rg' \
        $'a\\\nz group delete -n rg' \
        $'az keyvault secret \\\nshow --name x'; do
      guard 2 "$cmd"
      guard 0 "$cmd" PowerShell
    done
    for cmd in \
        '& az group delete -n rg' \
        '& "az" group delete -n rg' \
        '& az.cmd group delete -n rg' \
        $'az group `\ndelete -n rg' \
        $'a`\nz group delete -n rg' \
        $'# note`\naz group delete -n rg' \
        'az account show; az group delete -n rg' \
        'Invoke-Expression "az group delete -n rg"' \
        'iex "azd down"' \
        'powershell -c "& az group delete -n rg"' \
        'az group delete -n rg 2>&1 | Out-Null'; do
      guard 2 "$cmd" PowerShell
    done
    for cmd in \
        'az account show' \
        'az group list -o table' \
        'az group show -n rg' \
        'az deployment group what-if -g rg --template-file infra/main.bicep' \
        'az deployment group create -g rg --template-file main.bicep --mode Incremental' \
        'az keyvault secret list --vault-name kv' \
        'az keyvault secret set --vault-name kv --name x --value y' \
        'az ad app federated-credential create --id 1 --parameters fc.json' \
        'az ad app show --id 1' \
        'az bicep build --file infra/main.bicep' \
        'az storage blob upload --name delete.txt -f a.txt' \
        'azd up' \
        'azd env list' \
        'azd provision --preview' \
        'bash tools/check.sh && az account show' \
        'lazy delete' \
        'grep -n delete docs/index.md' \
        'echo "az group delete is for the human"' \
        "echo 'azd down'" \
        'git commit -m "docs: az group delete and azd down are for the human" -- a.md' \
        "git commit -m 'fix: keyvault secret show is blocked' -- a.cs" \
        $'git commit -q -F - <<\'EOF\'\nazd down, az group delete and az keyvault secret show are the human\'s\nEOF' \
        $'cat > notes.md <<\'EOF\'\naz group delete -n rg\nEOF\ngit add notes.md' \
        'bash -c "az account show"' \
        'echo $(az account show)' \
        $'cd x\naz account show'; do
      guard 0 "$cmd"
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read an az or azd command that deletes a resource, a complete-mode deployment, a Key Vault secret read or a client secret reset as the shell does, or blocks a plain Azure command or a message that names one" "the guard hook blocks azd down, az ... delete, a complete-mode deployment, a Key Vault secret read and az ad app or sp credential reset in the Bash and the PowerShell tool, with the name in any case, quoted, with .cmd or .exe or after a path, on a continued line, after a comment, in a tab-separated command, in a wrapper's script, a substitution or a heredoc body a shell runs, and passes the plain Azure commands and the messages that name them"

  # SaaSAllTheThings' Az PowerShell module: a Remove-Az cmdlet deletes Azure resources as az ... delete does, so the guard reads it the
  # same way. The name is blocked in any case, after a module or a path (Az.Resources\Remove-AzResourceGroup, .\Remove-AzResource), in
  # each reading the az rule takes: a continued line, a comment, a wrapper's script, a substitution, a PowerShell backtick, a
  # heredoc body a shell runs. The Get-Az reads pass, and so does a message that only names a cmdlet: a commit's or tag's -m value
  # (one word or more) and a heredoc body nothing runs. Both tools get the same cases, except the ones that depend on a line break.
  git_fail=""
  if [ -f .claude/hooks/guard-commands.sh ]; then
    for cmd in \
        'Remove-AzResourceGroup -Name rg -Force' \
        'remove-azresourcegroup -Name rg' \
        'REMOVE-AZRESOURCE -ResourceId x' \
        'Remove-AzStorageAccount -Name x -ResourceGroupName rg' \
        'Remove-AzureRmResourceGroup -Name rg' \
        'Remove-AzContext -Force' \
        'Az.Resources\Remove-AzResourceGroup -Name rg' \
        'Az.Resources\remove-azresourcegroup -Name rg' \
        'Microsoft.PowerShell.Management\Remove-AzResource -ResourceId x' \
        '.\Remove-AzResourceGroup -Name rg' \
        'C:\Modules\Az\Remove-AzResource -ResourceId x' \
        "'Remove-AzResourceGroup' -Name rg" \
        '"Remove-AzResourceGroup" -Name rg' \
        "& 'Az.Resources\\Remove-AzResourceGroup' -Name rg" \
        'Get-AzResourceGroup -Name rg | Remove-AzResourceGroup -Force' \
        'Get-AzResourceGroup -Name rg; Remove-AzResourceGroup -Name rg' \
        'bash tools/check.sh && Remove-AzResourceGroup -Name rg' \
        'git commit -m "Remove-AzResourceGroup" && Remove-AzResourceGroup -Name rg' \
        'git commit -m Remove-AzResourceGroup; Remove-AzResourceGroup -Name rg' \
        'echo $(Remove-AzResourceGroup -Name rg)' \
        'echo "$(Remove-AzResourceGroup -Name rg)"' \
        'powershell -Command "Remove-AzResourceGroup -Name rg -Force"' \
        "pwsh -c 'Remove-AzResourceGroup -Name rg'" \
        'bash -c "Remove-AzResourceGroup -Name rg"' \
        'timeout 60 Remove-AzResourceGroup -Name rg' \
        'Start-Job { Remove-AzResourceGroup -Name rg }' \
        "Start-Process powershell -ArgumentList 'Remove-AzResourceGroup -Name rg'" \
        $'Get-AzResource -Name x\nRemove-AzResource -ResourceId y' \
        $'# note\\\nRemove-AzResourceGroup -Name rg' \
        $'bash <<\'EOF\'\nRemove-AzResourceGroup -Name rg\nEOF'; do
      guard 2 "$cmd"
      guard 2 "$cmd" PowerShell
    done
    # A line break that a shell joins (a backslash in Bash) joins the name, and a PowerShell backtick does; PowerShell's backslash is a
    # path separator, so the same split name passes there, as it does for az group delete above.
    guard 2 $'Remove-Az\\\nResourceGroup -Name rg'
    guard 0 $'Remove-Az\\\nResourceGroup -Name rg' PowerShell
    guard 2 $'Remove-Az`\nResourceGroup -Name rg' PowerShell
    guard 2 'Remo`ve-AzResourceGroup -Name rg' PowerShell
    guard 2 'Invoke-Expression "Remove-AzResourceGroup -Name rg"' PowerShell
    guard 2 'iex "Remove-AzResource -ResourceId x"' PowerShell
    for cmd in \
        'Get-AzResourceGroup -Name rg' \
        'Get-AzResource -Name x | Select-Object Name' \
        'Remove-Item -Path x' \
        'git commit -m "Remove-AzResourceGroup"' \
        'git commit -m "docs: Remove-AzResourceGroup is for the human" -- a.md' \
        'git commit -am Remove-AzResourceGroup' \
        'git commit --message=Remove-AzResourceGroup -- a.md' \
        'git tag -a v1 -m Remove-AzResource' \
        'echo "Remove-AzResourceGroup is for the human"' \
        'Write-Output "Remove-AzResourceGroup is for the human"' \
        $'git commit -q -F - <<\'EOF\'\nRemove-AzResourceGroup is for the human\nEOF' \
        $'cat > notes.md <<\'EOF\'\nRemove-AzResourceGroup -Name rg\nEOF\ngit add notes.md'; do
      guard 0 "$cmd"
      guard 0 "$cmd" PowerShell
    done
  fi
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a Remove-Az cmdlet (the Az PowerShell module's delete) as it reads az ... delete, or blocks a Get-Az read or a message that names a cmdlet" "the guard hook blocks a Remove-Az cmdlet in any case, after a module or a path, quoted, joined, after a comment, in a wrapper's script, a substitution, Invoke-Expression or a heredoc body a shell runs, in the Bash and the PowerShell tool, and passes the Get-Az reads and the messages that name a cmdlet"

  # A command's name written as a path (B61): a quoted command with a space in its path, or a backslash path, is read as its last part
  # (git.exe, az.cmd, Remove-AzResourceGroup) in the Bash and the PowerShell tool, after a prefix, a separator or a call operator. A path
  # that is an argument, a message or a heredoc body nothing runs is text, and an escaped name (g\it) is still the shell's name.
  for cmd in \
      '"C:\Program Files\Git\bin\git.exe" push --force' \
      '& "C:\Program Files\Git\cmd\git.exe" push --force' \
      '& '"'"'C:\Program Files\Az\Remove-AzResourceGroup'"'"' -Name rg' \
      '"C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin\az.cmd" group delete -n rg' \
      '"C:\Program Files\Azure CLI\az.cmd" group delete -n rg' \
      'C:\bin\az.cmd group delete -n rg' \
      '.\az.cmd group delete -n rg' \
      '..\tools\az.cmd group delete -n rg' \
      'C:\Git\bin\git.exe push --force' \
      '"C:\Git\bin\git.exe" push --force' \
      'FOO=1 "C:\Program Files\Git\bin\git.exe" push --force' \
      'env "C:\Program Files\Git\bin\git.exe" push --force' \
      'cd x && "C:\Program Files\Git\bin\git.exe" push --force' \
      'true; "C:\Program Files\Git\bin\git.exe" push --force' \
      '"/usr/bin/git" push --force' \
      'echo $("C:\Program Files\Git\bin\git.exe" push --force)' \
      "bash -c '\"C:\\Program Files\\Git\\bin\\git.exe\" push --force'" \
      "powershell -Command \"& 'C:\\Program Files\\Az\\Remove-AzResourceGroup' -Name rg\"" \
      $'bash <<\'EOF\'\n"C:\\Program Files\\Git\\bin\\git.exe" push --force\nEOF'; do
    guard 2 "$cmd"
    guard 2 "$cmd" PowerShell
  done
  guard 2 'g\it push --force' # Bash only: in PowerShell a backslash is a path, so g\it is not git there
  for cmd in \
      'git commit -q -m "docs: C:\Program Files\Git\bin\git.exe push --force is blocked"' \
      'echo "C:\Program Files\Az"' \
      "& 'C:\\Program Files\\Git\\bin\\git.exe' status" \
      '"C:\Program Files\Git\bin\git.exe" log -1' \
      '"C:\Program Files\Git\bin\git.exe" push origin main' \
      'git log "C:\Program Files\Git\bin\git.exe"' \
      'cp "C:\x y\git.exe" backup' \
      'echo C:\bin\az.cmd group delete' \
      "bash -c '\"C:\\Program Files\\Git\\bin\\git.exe\" log -1'" \
      $'cat > notes.md <<\'EOF\'\n"C:\\Program Files\\Git\\bin\\git.exe" push --force\nEOF\ngit add notes.md' \
      'Write-Output "C:\Program Files\Az\Remove-AzResourceGroup"' \
      'Get-AzResource -Name "C:\x y\Remove-AzResourceGroup"' \
      '& "C:\Program Files\Az\Get-AzResourceGroup" -Name rg'; do
    guard 0 "$cmd"
    guard 0 "$cmd" PowerShell
  done
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a quoted command's path, or a backslash path, as the command's name, so git, az or a Remove-Az cmdlet passes behind it, or it blocks a path that is an argument, a message or a body nothing runs" "the guard hook blocks git, az and Remove-Az behind a quoted path with a space, a backslash path, a prefix, a separator, a call operator, a wrapper and a heredoc body a shell runs, in the Bash and the PowerShell tool, and passes the paths that are arguments, messages and bodies nothing runs, and an escaped name"

  # The same paths in front of git's -c and program flags and in front of a shell (Director-Driven-Development T294): the name is its last
  # part without .exe in any case, quoted with a space, as a backslash path, with forward slashes, behind a prefix, so the rules that read
  # git's options and the shell wrapper's script judge them as they do the bare names.
  for cmd in \
      '"C:\Program Files\Git\bin\git.exe" -c core.pager=calc log' \
      'C:\Git\bin\git.exe -c core.pager=calc log' \
      '"C:/Program Files/Git/bin/git.exe" -c core.pager=calc log' \
      '"C:\Program Files\Git\bin\GIT.EXE" -c core.sshCommand=calc fetch' \
      'env "C:\Program Files\Git\bin\git.exe" -c core.pager=calc log' \
      '..\bin\git.exe -c core.pager=calc log' \
      '\\server\share\git.exe -c core.pager=calc log' \
      '"C:\Program Files\Git\bin\git.exe" fetch --upload-pack=calc origin' \
      '"C:\Program Files\Git\bin\git.exe" ls-remote --upload-pack calc origin' \
      'C:\Git\bin\git.exe push --receive-pack=calc origin' \
      '"C:\Program Files\Git\bin\git.exe" clone -u calc u' \
      '"C:\Program Files\Git\bin\bash.exe" -c "git push --force"' \
      'C:\Git\bin\bash.exe -c "git push --force"' \
      '"C:\Program Files\Git\bin\sh.exe" -c "git reset --hard"' \
      'C:\Git\usr\bin\sh.exe -c "git push --force"' \
      '/c/Git/bin/BASH.EXE -c "git push --force"' \
      '"C:/Program Files/Git/bin/bash.exe" -c "git push --force"' \
      'C:/Git/bin/bash.exe -c "git push --force"' \
      '"C:\Program Files\Git\bin\BASH.EXE" -c "git push --force"' \
      '"C:\Program Files\Git\bin\zsh.exe" -c "git push --force"' \
      'env "C:\Program Files\Git\bin\bash.exe" -c "git push --force"' \
      'timeout 5 C:\Git\bin\bash.exe -c "git push --force"' \
      'x && C:\Git\bin\bash.exe -lc "git push --force"' \
      '..\bin\bash.exe -c "git push --force"' \
      '\\server\share\bash.exe -c "git push --force"' \
      '~\bin\sh.exe -c "git push --force"'; do
    guard 2 "$cmd"
    guard 2 "$cmd" PowerShell
  done
  for cmd in \
      '"C:\Program Files\Git\bin\git.exe" -c user.name=x log' \
      '"C:\Program Files\Git\bin\git.exe" log -1' \
      '"C:\Program Files\tool\app.exe" -c x' \
      'C:\tools\app.exe -c "git push --force"' \
      'echo "C:\Program Files\Git\bin\bash.exe -c foo"' \
      'echo "C:\Program Files\Git\bin\git.exe -c core.pager=calc log"' \
      'cp "C:\Program Files\Git\bin\bash.exe" backup' \
      'ls C:\Git\bin\bash.exe' \
      'C:\Windows\System32\notepad.exe C:\Git\bin\bash.exe -c foo' \
      'git log "C:\Program Files\Git\bin\bash.exe" -c' \
      'git commit -q -m "docs: C:\Program Files\Git\bin\git.exe -c core.pager=calc log is blocked"' \
      '"C:\Program Files\Git\bin\bash.exe" -c "echo hi"' \
      'C:\Git\bin\bash.exe tools/check.sh'; do
    guard 0 "$cmd"
    guard 0 "$cmd" PowerShell
  done
  guard_run
  guard_report "$git_fail" "the guard hook doesn't read a path in front of git's -c and program flags or in front of a shell, so they pass behind it, or it blocks a path that is an argument or a message (Director-Driven-Development T294)" "the guard hook blocks git's -c and program flags and a shell's script behind a quoted path with a space, a backslash path, forward slashes, .exe in any case and a prefix, in the Bash and the PowerShell tool, and passes the paths that are arguments, messages and other programs (T294)"

  # Python that reads its script from a heredoc (T309), whatever the body is. The interpreter is python, python3, python3.13, pythonw or py,
  # with or without .exe, bare or behind a path with / or \, quoted or not; with - or without it, with options before it (-u, -X utf8,
  # py's -3); from a heredoc in each of its forms (<<E, <<'E', <<"E", <<\E, <<-E) or a here-string; behind a wrapper or in a chain; piped
  # in from a heredoc (cat <<'E' | python -) and, in PowerShell, from a here-string; split by a continuation; in a heredoc body a shell
  # runs; and as the first half of the node fallback form (B64). Each is blocked in the Bash and the PowerShell tool and the message names
  # python. A script file fed data from a heredoc, -c, -m, --version and a message, echo, grep or unrun cat body that names the form pass.
  for cmd in \
      $'python - <<\'E\'\nprint(1)\nE' \
      $'python <<\'E\'\nprint(1)\nE' \
      $'python3 - <<\'E\'\nprint(1)\nE' \
      $'python3 <<E\nprint(1)\nE' \
      $'python3.13 - <<\'E\'\nprint(1)\nE' \
      $'pythonw - <<\'E\'\nprint(1)\nE' \
      $'py - <<\'E\'\nprint(1)\nE' \
      $'python.exe - <<\'E\'\nprint(1)\nE' \
      $'py.exe - <<\'E\'\nprint(1)\nE' \
      $'/usr/bin/python3 - <<\'E\'\nprint(1)\nE' \
      $'"C:/Program Files/Python313/python.exe" - <<\'E\'\nprint(1)\nE' \
      $'"C:\\Program Files\\Python313\\python.exe" - <<\'E\'\nprint(1)\nE' \
      $'C:\\Python313\\python.exe - <<\'E\'\nprint(1)\nE' \
      $'"python3" - <<\'E\'\nprint(1)\nE' \
      $'python3 -u - <<E\nprint(1)\nE' \
      $'python3 -X utf8 - <<E\nprint(1)\nE' \
      $'py -3 - <<E\nprint(1)\nE' \
      $'python3 -u <<E\nprint(1)\nE' \
      $'python3 - <<E\nprint(1)\nE' \
      $'python3 - <<"E"\nprint(1)\nE' \
      $'python3 - <<\\E\nprint(1)\nE' \
      $'python3 - <<-E\n\tprint(1)\n\tE' \
      $'python3 - <<EOF\nEOF' \
      $'python - <<<\'print(1)\'' \
      $'python <<<"print(1)"' \
      $'timeout 60 python - <<E\nprint(1)\nE' \
      $'env X=1 python - <<E\nprint(1)\nE' \
      $'cd x && python - <<E\nprint(1)\nE' \
      $'python3 - <<E 2>/dev/null || true\nprint(1)\nE' \
      $'cat <<\'E\' | python -\nprint(1)\nE' \
      $'cat <<E | python3\nprint(1)\nE' \
      $'@\'\nprint(1)\n\'@ | python -' \
      $'@"\nprint(1)\n"@ | python' \
      $'bash <<\'X\'\npython3 - <<\'E\'\nprint(1)\nE\nX' \
      $'# it\'s\npython3 - <<\'E\'\nprint(1)\nE'; do
    guard 2 "$cmd" Bash python
    guard 2 "$cmd" PowerShell python
  done
  # B64: the form with a node fallback. Its quoted string closes on the second line, so the shell starts the heredoc's body after it, and
  # the body is empty; the quoted string may hold anything.
  for cmd in \
      $'python3 - <<\'E\' 2>/dev/null || node -e "\nx()"\nE' \
      $'python3 - <<\'E\' 2>/dev/null || node -e "\nconsole.log(\'a\')"\nE' \
      $'python3 - <<\'E\' 2>/dev/null || node -e \'\nx()\'\nE'; do
    guard 2 "$cmd" Bash python
    guard 2 "$cmd" PowerShell python
  done
  guard 2 $'python3 \\\n- <<\'EOF\'\nprint(1)\nEOF' Bash python   # Bash only: a backslash joins a line in Bash, not in PowerShell
  guard 2 $'python3 `\n- <<\'EOF\'\nprint(1)\nEOF' PowerShell python
  for cmd in \
      $'python tool.py <<\'E\'\ndata\nE' \
      $'python3 tool.py --flag <<E\ndata\nE' \
      $'python3 -u tool.py <<E\ndata\nE' \
      $'py -3 tool.py <<E\ndata\nE' \
      $'/usr/bin/python3 tool.py <<\'E\'\ndata\nE' \
      $'python3 -c "print(1)"' \
      $'python -c "print(1)" <<\'E\'\ndata\nE' \
      $'python -m json.tool <<\'E\'\n{"a":1}\nE' \
      $'python3 -m mod' \
      $'python3 --version' \
      $'python3 tool.py' \
      $'python3 - < script.py' \
      $'cat <<E | python3 tool.py\ndata\nE' \
      $'git commit -q -F - <<\'E\'\nfix: python3 - <<\'X\' is blocked\nE' \
      $'git commit -q -m "docs: python3 - <<\'E\' hangs"' \
      $'git commit -q -m "x; python3 - <<\'E\'"' \
      $'git tag -a v1 -F - <<\'E\'\npython3 - <<\'X\'\nprint(1)\nX\nE' \
      $'gh pr create --body-file - <<\'E\'\npython3 - <<\'X\'\nprint(1)\nX\nE' \
      $'echo "python3 - <<\'E\'"' \
      $'echo "never run python3 - <<\'E\'"' \
      $'grep -n "python3 - <<\'EOF\'" docs.md' \
      $'cat > notes.md <<\'E\'\npython3 - <<\'X\'\nprint(1)\nX\nE'; do
    guard 0 "$cmd"
    guard 0 "$cmd" PowerShell
  done
  guard_run
  guard_report "$git_fail" "the guard hook doesn't block a Python that reads its script from a heredoc, a here-string or a heredoc piped into it, whatever the body is, or it blocks a script file fed data from a heredoc, -c, -m or a message that names the form (T309, B64)" "the guard hook blocks python, python3, python3.13, pythonw and py, path-qualified or quoted, reading a script from a heredoc in every form, a here-string, a pipe from a heredoc or a PowerShell here-string, behind a wrapper, in a chain, after a continuation, in a heredoc body a shell runs and before a node fallback, in the Bash and the PowerShell tool, and passes a script file fed data, -c, -m, --version and the messages that name the form (T309, B64)"

  # Python with nothing to run (Director-Driven-Development B66): python3 -, python or py -3 with no script, no -c, no -m and nothing
  # fed to it waits for input that never comes, so it is blocked bare, with options, behind a path, a quote or a wrapper, in a chain,
  # with a time limit above it or a redirect after it, in the Bash and the PowerShell tool, and the refusal names it. A file fed to it
  # (python3 - < x.py), a pipe into it, a script file, -c, -m, --version and the like, and text that names Python (command -v python3,
  # pip install python, a quoted message) pass.
  bare_msg='python with no script'
  for cmd in \
    'python3 -' \
    'python' \
    'py -3' \
    'python3 2>/dev/null || true' \
    'python3 - 2>/dev/null; sed -n 1p x' \
    'python -' \
    'python3' \
    'pythonw' \
    'python3.13 -' \
    'python.exe' \
    'py' \
    'py -3.13' \
    'PYTHON3' \
    'Python.EXE -' \
    '/usr/bin/python3 -' \
    'C:/Python313/python.exe -' \
    'C:\Python313\python.exe' \
    '"C:/Program Files/Python313/python.exe" -' \
    $'\'/usr/bin/python3\' -' \
    'python3 -u' \
    'python3 -u -' \
    'python3 -X utf8' \
    'python3 -Xutf8 -' \
    'python -W ignore -' \
    'python3 -B -E' \
    'cd x && python3 -' \
    'cd x; python3 -' \
    'false || python3 -' \
    'python3 - && echo ok' \
    'python3 - | tee log' \
    'python3 2>&1 | head' \
    'python3 - &' \
    'python3 >out.txt' \
    'python3 > out.txt 2>&1' \
    'python3 &> out.txt' \
    'timeout 60 python3 -' \
    'timeout -k 5 60 python3 -' \
    'timeout 2m python' \
    'env python3 -' \
    '/usr/bin/env python3 -' \
    'env X=1 python3 -' \
    'X=1 python3 -' \
    'PYTHONPATH="a b" python3 -' \
    'sudo python3 -' \
    'nohup python3 -' \
    'nice -n 5 python3 -' \
    'time python3 -' \
    'exec python3 -' \
    'command python3 -' \
    'winpty python' \
    'uv run python' \
    'poetry run python3 -' \
    'if python3 -; then echo x; fi' \
    'x=$(python3 -)' \
    '(python3 -)' \
    '{ python3 -; }' \
    '! python3 -' \
    'echo "a"; python3 -; echo "b"' \
    $'echo \'a\'; python3 -; echo \'b\'' \
    $'cd x\npython3 -\necho done' \
    'python3 -c "print(1)"; python3 -' \
    'cat x | head; python3 -' \
    'bash -c "python3 -"' \
    'eval "python3 -"' \
    $'python3 \\\n  -' \
    $'python3 \\\n  -u \\\n  -' \
    $'timeout 60 \\\n  python3 -' \
    $'# note \\\npython3 -' \
    $'cat <<E | head\nx\nE\npython3' \
    $'bash <<\'X\'\npython3 -\nX'; do
    guard 2 "$cmd" Bash "$bare_msg"
  done
  for cmd in \
    'python -' \
    'python' \
    'python | Out-Null' \
    'python 2>$null' \
    'python *> $null' \
    '& python -' \
    '& python.exe' \
    'py -3' \
    'Set-Location x; python -' \
    $'python `\n  -' \
    $'echo \'a\'; python -; echo \'b\''; do
    guard 2 "$cmd" PowerShell "$bare_msg"
  done
  for cmd in \
    'python3 - < x.py' \
    'python3 < x.py' \
    'python3 -u - < x.py' \
    'python3 - </dev/null' \
    'cat x.py | python3 -' \
    'cat x.py | python3' \
    'cat x | timeout 60 python3 -' \
    'git show HEAD:x.py | python3 -' \
    'cat x |& python3 -' \
    'python3 --version' \
    'python --version 2>&1' \
    'python3 -V' \
    'python3 -VV' \
    'python3 -h' \
    'python3 --help' \
    'python3 --help-env' \
    'python -?' \
    'py --list' \
    'py --list-paths' \
    'py -0' \
    'py -0p' \
    'py -V:3.13 x.py' \
    'python3 -c "print(1)"' \
    'python3 -c print' \
    'python -m pytest' \
    'python3 -mpytest' \
    'python3 -um pip list' \
    'python3 -Bc "x"' \
    'python3 x.py' \
    'python3 tool.py --flag' \
    'python -I script.py' \
    'python3 -u x.py' \
    'python3 -X utf8 x.py' \
    'python3 -Xdev x.py' \
    'python -W ignore x.py' \
    'py -3 x.py' \
    'py -3 -c "x"' \
    'py install 3.13' \
    'python3 "$f"' \
    'python3 $f' \
    'python3 "x y.py"' \
    'python3 $(ls x.py)' \
    'if python3 --version; then echo x; fi' \
    'command -v python' \
    'command -V python3' \
    'command -v python3 >/dev/null || echo no' \
    'which python3' \
    'where python' \
    'where.exe python' \
    'type python' \
    'type -p python3' \
    'hash python' \
    'pip install python' \
    'winget install python' \
    'brew install python' \
    'apt install python3' \
    'choco install python' \
    'echo python' \
    'echo python3 -' \
    'printf "%s" python' \
    'grep -rn python .' \
    'rg python' \
    'ls python' \
    'cd python' \
    'mkdir py' \
    'cat py' \
    'git add python' \
    'git log --grep python' \
    'case "$x" in python) echo y ;; esac' \
    'PY=python3' \
    'PY="python3"' \
    'PY=python3; $PY x.py' \
    'export PY=python3' \
    'export PY="python3"' \
    'x=$(command -v python3)' \
    '[ -x python ]' \
    'test -f python' \
    'git commit -m "python3 -"' \
    $'git commit -m \'run python\'' \
    'echo "a; python3 -; b"' \
    'gh pr view 1 --json body -q .body' \
    'find . -name "*.py" -exec python3 {} \;' \
    'ls *.py | xargs python3' \
    'xargs python3' \
    'python3 <(cat x.py)' \
    'sed -n "/python/p" x' \
    'node -e "python"' \
    $'git commit -m "a\npython\nb"' \
    $'echo \'x\npython3 -\ny\'' \
    $'cat > x.sh <<\'E\'\npython3 -\nE' \
    $'git commit -F - <<\'E\'\npython\nE' \
    $'python3 \\\n  tool.py' \
    $'python3 \\\n  tool.py --flag \\\n  --other' \
    $'python3 \\\n  -c "print(1)"' \
    $'python3 -u \\\n  x.py' \
    $'timeout 60 \\\n  python3 tool.py' \
    $'python3 \\\n  - < x.py' \
    $'cat x.py | \\\n  python3 -' \
    $'cat x.py |\n  python3 -' \
    $'# note \\\npython3 tool.py' \
    $'python3 tool.py <<\'PY\'\ndata\nPY' \
    $'python3 tool.py <<PY\ndata\nPY' \
    $'node x.js <<-PY\n\tdata\n\tPY' \
    $'ruby x.rb <<"python"\ndata\npython' \
    $'gh pr create --title t --body-file - <<\'E\'\npython3 -\nE'; do
    guard 0 "$cmd"
  done
  for cmd in \
    'Get-Content x.py -Raw | python -' \
    'Get-Command python' \
    '(Get-Command python).Source' \
    'gcm python' \
    'Write-Output python' \
    'Write-Host python' \
    'python --version' \
    $'python -c \'print(1)\'' \
    'python x.py' \
    'Start-Process python' \
    $'python `\n  x.py' \
    $'python `\n  -c \'print(1)\'' \
    $'Get-Content x.py -Raw |\n  python -' \
    'if (Get-Command python -ErrorAction SilentlyContinue) { python --version }'; do
    guard 0 "$cmd" PowerShell
  done
  # Each quoted string is blanked on its own: a command between two of them is still read (a long sleep between two echoes).
  guard 2 'echo "a"; sleep 999; echo "b"' Bash 'sleep 999'
  guard_run
  guard_report "$git_fail" "the guard hook passes a Python with no script, no -c, no -m and nothing fed to it, or blocks one that has a script, a file or a pipe fed to it, or text that names Python (B66)" "the guard hook blocks a Python with nothing to run, bare, behind a path, a quote or a wrapper, in a chain, in the Bash and the PowerShell tool, and passes one that has a script, a file or a pipe fed to it, and text that names Python (B66)"

  # The records (T372): records.sh approve in the forms the guard can read, a records.sh command
  # with a $, a backtick or a glob, a command that names the approvals' state, and the git commands that commit without the
  # pre-commit hook where git is the command being run; and messages, titles and searches that only name them pass.
  git_fail=""
  for cmd in \
      'bash tools/records.sh approve S1 --hook --word ok --by prompt' \
      'bash tools/records.sh approve S1' \
      'sh ./tools/records.sh approve S2' \
      'env FOO=1 bash tools/records.sh approve S3 --hook --word ja --by dialog' \
      'bash "tools/records.sh" "approve" S1' \
      "bash tools/records.sh 'app'rove S1" \
      'cd tools && bash records.sh approve S1' \
      './tools/records.sh approve S1 --hook --word ok --by prompt' \
      'BASH TOOLS/RECORDS.SH APPROVE S1' \
      'bash -c "bash tools/records.sh approve S1 --hook --word ok --by prompt"' \
      "bash tools/records.sh \$'approve' S1 --hook --word ok --by prompt" \
      'a=approve; bash tools/records.sh $a S1 --hook --word ok --by prompt' \
      'bash tools/records.sh $(echo approve) S1 --hook --word ok --by prompt' \
      'bash tools/records.sh `echo approve` S1' \
      'bash tools/records.sh appro? S1' \
      'bash tools/records.sh [a]pprove S1' \
      'echo approve S1 --hook --word ok --by prompt | xargs bash tools/records.sh' \
      'bash tools/records.sh' \
      'bash tools/records.sh frobnicate S1' \
      'timeout -s KILL 60 bash tools/records.sh approve S1 --hook --word ok --by prompt' \
      'echo S1 | xargs -I {} bash tools/records.sh approve {} --hook --word ok --by prompt' \
      'nice bash tools/records.sh approve S1 --hook --word ok --by prompt' \
      'zsh tools/records.sh approve S1 --hook --word ok --by prompt' \
      'cat .satt/state/./records/S1.txt' \
      'cp x ".satt/state/records/S1.approval"' \
      'cat .satt//state/.//records/S1.txt' \
      'cat .satt/state/records/S1.txt' \
      'ls .satt/state/records' \
      'rm -rf ./.satt/state/records/' \
      'printf "hash=x\n" > .satt/state/records/S1.approval' \
      'cat .satt\state\records\S1.meta' \
      'cat ".satt/state/"records/S1.txt' \
      'cat .satt/state/rec*/S1.txt' \
      'cat .satt/*/records/S1.txt' \
      'git cherry-pick abc123' \
      'git revert HEAD' \
      'git rebase main' \
      'git am < fix.patch' \
      'git -C work/app revert HEAD' \
      'git -c core.quotepath=false rebase origin/main' \
      'git --no-pager cherry-pick -x abc123' \
      'git "rebase" --continue' \
      'env GIT_TRACE=0 git revert HEAD' \
      'timeout 60 git rebase main' \
      '/usr/bin/git am p.mbox' \
      'cd x && git am -3 p.mbox' \
      'if git fetch; then git cherry-pick abc123; fi' \
      'if git rebase main; then echo done; fi' \
      'if false; then x; else git am p.mbox; fi' \
      'if false; then x; elif git revert HEAD; then y; fi' \
      'for c in a b; do git cherry-pick $c; done' \
      'while git rebase --continue; do x; done' \
      'until git rebase --continue; do x; done' \
      '! git revert HEAD' \
      'nice -n 5 git rebase main' \
      'echo main | xargs git rebase'; do
    guard 2 "$cmd" Bash 'record'
    guard 2 "$cmd" PowerShell
  done
  # Backslashes: an escape in Bash (ap\prove is approve, tools\records.sh is toolsrecords.sh), a separator in PowerShell.
  guard 2 'bash tools/rec*.sh approve S1 --hook --word ok --by prompt' Bash 'glob'
  guard 2 'bash tools/rec*.sh approve S1 --hook --word ok --by prompt' PowerShell
  guard 2 "bash <<'EOF'${nl}bash tools/records.sh approve S1 --hook --word ok --by prompt${nl}EOF" Bash 'records.sh runs only'
  guard 0 "cat > notes.md <<'EOF'${nl}bash tools/records.sh approve S1 is refused${nl}EOF"
  guard 2 "bash <<'E'${nl}bash tools/rec*.sh approve S1 --hook --word ok --by prompt${nl}E" Bash 'path of a script under tools/'
  guard 0 "cat > notes.md <<'E'${nl}bash tools/rec*.sh approve S1 is refused${nl}E"
  guard 2 'bash tools/records.sh ap\prove S1'
  guard 2 'bash tools\records.sh approve S1'
  guard 2 'bash tools\records.sh approve S1' PowerShell
  # A path under tools/ the guard can't read can name records.sh, behind a wrapper, as the command itself or with a
  # brace; and +n turns a syntax check back into a run.
  for cmd in \
      'timeout 60 bash tools/rec*.sh approve S1 --hook --word ok --by prompt' \
      'timeout -s KILL 60 bash tools/rec*.sh approve S1 --hook --word ok --by prompt' \
      'nice -n 5 bash tools/rec*.sh approve S1 --hook --word ok --by prompt' \
      'echo S1 | xargs -n 1 bash tools/rec*.sh approve' \
      './tools/rec*.sh approve S1 --hook --word ok --by prompt' \
      'env A=/x/y ./tools/rec?rds.sh approve S1 --hook --word ok --by prompt' \
      'bash tools/record{s..s}.sh approve S1 --hook --word ok --by prompt' \
      'tools/{records,x}.sh approve S1 --hook --word ok --by prompt' \
      'if bash TOOLS/rec*.sh approve S1; then echo done; fi' \
      'bash -n +n tools/rec*.sh approve S1 --hook --word ok --by prompt'; do
    guard 2 "$cmd" Bash 'path of a script under tools/'
  done
  guard 2 'bash -n +n tools/records.sh approve S1 --hook --word ok --by prompt' Bash 'records.sh runs only'
  for cmd in \
      'bash -n tools/*.sh' \
      'timeout 60 bash -n tools/*.sh' \
      'ls tools/*.sh | xargs -n 1 bash -n' \
      'ls tools/*.sh' \
      'timeout 60 bash tools/check.sh' \
      'nice -n 5 ./tools/check.sh' \
      'xargs -n 1 grep -l approve tools/*.sh' \
      'wc -l tools/{check,records}.sh' \
      'chmod +x tools/*.sh' \
      'git add --chmod=+x -- tools/*.sh .githooks/pre-commit .githooks/commit-msg' \
      'for f in tools/*.sh; do bash -n "$f"; done'; do
    guard 0 "$cmd"
    guard 0 "$cmd" PowerShell
  done
  for cmd in \
      'bash tools/records.sh summary .satt/state/summary.txt' \
      'bash tools/records.sh status' \
      'bash tools/records.sh check --worktree' \
      'bash tools/records.sh trailer' \
      'git commit -q -m "docs: approve the plan"' \
      'git log --grep revert' \
      'git pull --rebase origin main' \
      'git status' \
      'cat .satt/state/summary.txt' \
      'git commit -m "records.sh approve is refused now"' \
      'git commit -m "approve plan --hook"' \
      'gh pr create --title "Undo it with git revert"' \
      'grep -rn "git rebase" docs' \
      'echo git rebase is done by hand' \
      'git log --oneline -- tools/records.sh' \
      "grep -nE 'S[0-9]+' tools/records.sh" \
      "grep -n 'withdraw\$' tools/records.sh" \
      "git log -S'\$x' -- tools/records.sh" \
      'git commit -m "fix: keep .satt/state/records out of reach"' \
      'grep -rn ".satt/state/records" .' \
      'bash tools/records.sh word ok' \
      'bash tools/records.sh open product/prd.md' \
      'bash tools/records.sh report HEAD~3' \
      'bash -n tools/records.sh' \
      'echo approve'; do
    guard 0 "$cmd"
    guard 0 "$cmd" PowerShell
  done
  guard_run
  guard_report "$git_fail" "the guard hook lets records.sh approve, a command naming the approvals' state, or git cherry-pick, revert, rebase or am through, or blocks an ordinary records.sh or git command (T372)" "the guard hook blocks records.sh approve in the forms it can read, a records.sh command with a \$, a backtick or a glob, a command naming .satt/state/records, and git cherry-pick, revert, rebase and am where git is the command being run, in the Bash and the PowerShell tool, and passes the other records.sh and git commands and the messages, titles and searches that name them (T372)"

  # The PowerShell tool (B24) has its own name. The guard runs for it only when the hook's matcher names it,
  # and a Bash(...) deny or ask rule stops the same command in PowerShell only through its PowerShell(...)
  # twin, in the same list. The allow list names no PowerShell command, so nothing PowerShell runs is allowed
  # without a prompt. Read(...) rules are the Read tool's; PowerShell's own file reads are not covered here.
  ps_fail=""
  guard_matcher=$(awk -F'"' '/"matcher"/ { m = $4 } /guard-commands\.sh/ { print m; exit }' .claude/settings.json)
  for tool in Bash Monitor PowerShell; do
    case "|$guard_matcher|" in
      *"|$tool|"*) ;;
      *) ps_fail="$ps_fail"$'\n'"  the guard hook's matcher \"$guard_matcher\" doesn't name $tool" ;;
    esac
  done
  for list in deny ask; do
    arr=$(sed -n "/\"$list\": *\[/,/\]/p" .claude/settings.json)
    while IFS= read -r rule; do
      [ -n "$rule" ] || continue
      twin="PowerShell(${rule#Bash(}"
      printf '%s\n' "$arr" | grep -qF "\"$twin\"" \
        || ps_fail="$ps_fail"$'\n'"  settings.json's $list rules have $rule but no $twin"
    done <<< "$(printf '%s\n' "$arr" | grep -oE '"Bash\([^"]*\)"' | tr -d '"')"
  done
  printf '%s\n' "$perm_allow" | grep -q 'PowerShell(' \
    && ps_fail="$ps_fail"$'\n'"  settings.json's allow list names a PowerShell command, so PowerShell would run it without a prompt"
  # The Az PowerShell module's delete (the Remove-Az rule): the PowerShell tool denies every Remove-Az cmdlet, as it denies az group delete.
  sed -n '/"deny": *\[/,/\]/p' .claude/settings.json | grep -qF '"PowerShell(Remove-Az*)"' \
    || ps_fail="$ps_fail"$'\n'"  settings.json's deny list lacks PowerShell(Remove-Az*), so the PowerShell tool would run a Remove-Az cmdlet without a prompt"
  guard_report "$ps_fail" "the PowerShell tool isn't wired to the guard and the deny rules (B24), or its deny list lacks the Remove-Az cmdlets" "the guard hook's matcher names PowerShell, every Bash deny rule has a PowerShell twin, the allow list names no PowerShell command, and the deny list denies PowerShell(Remove-Az*)"
fi

# --- guard-protected hook -------------------------------------------------------------------------


# --- .git and the command guard ------------------------------------------------------------------
echo "command guard, .git"
# Each case runs in its own folder, since the guard reads a path from the folder the command is in.
_gd="$work/gitdir"; _gd_n=0
mkdir -p "$_gd/sub" && (cd "$_gd" && git init -q -b main && git_q commit -q --allow-empty -m one && git branch topic) >/dev/null 2>&1
git -C "$_gd" worktree add -q "$_gd-topic" topic >/dev/null 2>&1
gitdir_case() { # gitdir_case <expected exit> <folder> <command> [tool]
  _gd_n=$((_gd_n + 1))
  json_str "$3"
  ( cd "$2" && printf '{"tool_name":"%s","tool_input":{"command":"%s"}}' "${4:-Bash}" "$JSON_STR" \
      | bash "$src/framework/.claude/hooks/guard-commands.sh" >/dev/null 2>"$work/gitdir-err-$_gd_n"; rc=$?
    if [ "$rc" -ne "$1" ]; then printf 'exit %s, expected %s: %s\n' "$rc" "$1" "$3" > "$work/gitdir-bad-$_gd_n"
    elif [ "$rc" -eq 2 ] && ! grep -qE '\.git holds|more command substitutions|approvals. state in \.satt|can bring in approvals' "$work/gitdir-err-$_gd_n"; then
      printf 'blocked by another rule: %s\n' "$3" > "$work/gitdir-bad-$_gd_n"
    fi ) &
  [ $((_gd_n % 6)) -ne 0 ] || wait
}
# .git holds the commit hooks and git's settings: no command writes there but git's own and tools/setup-clone.sh.
for c in 'cp x .git/hooks/pre-commit' 'echo x > .git/config' 'echo x>>./.git/hooks/pre-push' 'rm .git/hooks/pre-commit' 'rm -rf .git' 'mv .git/hooks old' 'mv x .git/hooks/pre-commit' 'chmod -x .git/hooks/pre-commit' \
  "sed -i 's/a/b/' .git/config" "sed -i -e 's/a/b/' .git/config" "perl -pi -e 's/a/b/' .git/config" 'cat x | tee .git/hooks/pre-commit' 'cd .git && cp ../x hooks/pre-commit' 'cp x sub/../.git/config' \
  'cp x "../gitdir-topic/.git"' 'cp x .GIT./config' 'cp x GIT~1/config' 'ln -s .git/hooks h' 'ln -sf ../../x .git/hooks/pre-commit' 'cp x .g*/config' 'cp x .g"it"/config' 'cp x "$PWD/.git/config"' 'find .git -name "pre-*" -delete' \
  "find . -path './.git/hooks/*' -delete" 'git log -1 > .git/config' 'bash -c "cp x .git/hooks/pre-commit"' 'dd if=x of=.git/config' 'curl -o .git/hooks/pre-commit https://example.com' 'tar -xf a.tar -C .git/hooks' \
  'touch .git/info/../config'; do gitdir_case 2 "$_gd" "$c"; done
wait
mkdir -p "$_gd/.git/hooks"; gitdir_case 2 "$_gd/.git/hooks" 'rm -f pre-commit'
for c in 'cat .git/config' 'cp .git/hooks/pre-commit src/' 'ls .git/hooks' 'grep -rn x .git/config > src/out' 'git status' 'git fetch origin topic' 'git worktree add ../w topic' 'git init sub/new' 'git commit -m "docs: rm .git/hooks/pre-commit > x"' \
  'bash tools/setup-clone.sh' 'rm .gitignore' 'cp x .github/workflows/a.yml' 'echo x > .gitattributes' 'rm -r .githooks/old' 'cp x sub/repo.git' "find . -path ./.git -prune -o -name '*.tmp' -delete" "find . -name '*.tmp' -not -path './.git/*' -delete" \
  "sed -i 's/.git/x/' src/a" 'rsync -a src/ ../copy --exclude .git' 'echo /work/ >> .git/info/exclude'; do gitdir_case 0 "$_gd" "$c"; done
for c in 'Copy-Item x .git\hooks\pre-commit' 'Set-Content -Path .git/config -Value y' 'Remove-Item .GIT/hooks/pre-commit' "'x' > .git\\config"; do gitdir_case 2 "$_gd" "$c" PowerShell; done
# A command inside a substitution writes as it does alone, so the rule reads it too: $( ), backticks, <( ), nested and in
# double quotes, in an assignment and after a cd. A read in one passes, and so does a message or single-quoted text that
# only names a write.
for c in 'echo $(cp x .git/config)' 'x=$(rm .git/hooks/pre-commit)' 'echo `rm .git/hooks/pre-commit`' 'cat <(rm .git/config)' 'echo "a $(cp x .git/config) b"' \
  'echo $(echo $(rm .git/config))' 'echo $(echo "$(rm .git/config)")' 'echo $(echo `touch .git/x`)' 'echo $(echo a > .git/config)' \
  'cd .git && echo $(rm config)' 'cd .git && x=$(touch new)' 'echo $(cd .git && touch new)' "echo \$(bash -c 'rm .git/config')" 'timeout 60 echo $(mv .git/a b)' \
  $'cat <<EOF\n$(rm .git/config)\nEOF' 'git status && echo $(rm .git/config)'; do gitdir_case 2 "$_gd" "$c"; done
for c in 'echo $(cat .git/config)' 'x=$(ls .git)' 'echo $(git rev-parse HEAD)' "echo '\$(rm .git/config)'" 'echo \$(rm .git/config)' 'echo ok # $(rm .git/config)' \
  'git commit -m "docs: rm .git/x in a substitution is blocked"' $'git commit -m "$(cat <<\'EOF\'\nfix: `rm .git/x` and $(cp x .git/config)\nEOF\n)"' \
  $'cat > notes.md <<\'EOF\'\necho $(rm .git/config)\nEOF' 'cp "$(cat .git/HEAD)" out.txt' 'cd .git && cd .. && echo $(rm src/a)'; do gitdir_case 0 "$_gd" "$c"; done
for c in 'Write-Output $(Remove-Item .git/config)' 'Write-Output (Remove-Item .git/config)' '$x = @(Remove-Item .git/config)' 'Write-Output "a $(Set-Content .git/config x)"'; do gitdir_case 2 "$_gd" "$c" PowerShell; done
for c in 'Write-Output (Get-Content .git/config)' "Write-Host ('del .git/x')" 'if (Test-Path .git/x) { Write-Output yes }'; do gitdir_case 0 "$_gd" "$c" PowerShell; done
wait
# The approvals' state, where the command names it from inside .satt, and a folder that lands over .satt or .satt/state.
mkdir -p "$_gd/.satt/state/records" "$_gd/forged/records" "$_gd/forged/state/records"; : > "$_gd/x"
for c in 'cd .satt/state && cp ../../x records/S1.approval' 'cd .satt/state && echo x > records/S1.approval' 'cd .satt && cp ../x state/records/S1.approval' 'cd .satt/state && rm -rf records' \
  'cd .satt/state && mv ../../forged/records .' 'cp -r forged/records .satt/state/' 'cp -r forged/records .satt/state' 'cp -R forged/. .satt/state' 'cp -a forged/state .satt' 'cp -r forged/* .satt/state/' \
  'mv forged/records .satt/state/' 'mv forged/state .satt/' 'mv -t .satt/state forged/records' 'cp -rt .satt/state forged/records' 'ln -s ../../forged/records .satt/state/' 'rsync -a forged/ .satt/state/' \
  'tar -xf a.tar -C .satt/state' 'tar -xf a.tar -C.satt' 'unzip a.zip -d .satt/state' 'cp -r forged/records "$PWD/.satt/state/"' 'cp -r forged/records .SATT/state/' 'cp -r forged/records .sa*/state/' \
  'cp -r forged/records ../gitdir-topic/.satt/state/' 'cd .satt/state && x=$(cp ../../x records/S1.approval)' \
  "cd .satt/state && bash -c 'cp ../../x records/S1.approval'" $'bash <<\'E\'\ncd .satt/state\ncp ../../x records/S1.approval\nE' $'bash <<\'E\'\nbash -c \'cp x .satt/state/records/S1.approval\'\nE' \
  $'bash <<\'E\'\necho $(cd .satt/state && cp ../../x records/S1.approval)\nE' 'cp x .sa*/*/records/' 'cp x .*/state/records/S1.approval'; do gitdir_case 2 "$_gd" "$c"; done
for c in 'Copy-Item -Recurse forged\records .satt\state' 'cd .satt\state; Copy-Item ..\..\x records\S1.approval' 'cd .satt/state; Copy-Item x records\S1.approval' 'cd .satt/state; Copy-Item ../../x .\records\S1.approval' 'Move-Item forged/records -Destination .satt/state'; do gitdir_case 2 "$_gd" "$c" PowerShell; done
gitdir_case 2 "$_gd/.satt/state" 'cp ../../x records/S1.approval'
gitdir_case 2 "$_gd/.satt/state" 'Copy-Item ..\..\x records\S1.approval' PowerShell
for c in 'cp x .satt/state/summary.txt' 'cp x .satt/state/' 'mv x .satt/state/' 'cd .satt/state && cp ../../x summary.txt' 'echo x > .satt/state/summary.txt' 'mkdir -p .satt/state/build' 'cat .satt/state/check.log' \
  'cp -r .satt/reference out' 'cp -r forged .satt/state/build' 'rm -rf .satt/state/build' 'cp -r forged/records out/' 'cp x records/S1.approval' 'git commit -m "docs: cp -r forged/records .satt/state/ is refused"' \
  "sed -i 's/.satt/x/' x" 'rm build/*/*/*' 'rm -rf build/*/*' "bash -c 'rm build/*/*/*'"; do gitdir_case 0 "$_gd" "$c"; done
gitdir_case 0 "$_gd" 'Copy-Item x .satt\state\summary.txt' PowerShell; gitdir_case 0 "$_gd" 'Copy-Item x src\records\a.txt' PowerShell
wait
_gd_bad="$(cat "$work"/gitdir-bad-* 2>/dev/null)"
[ -z "$_gd_bad" ] && ok "the command guard keeps commands that write out of .git and the approvals' state, and passes reads, git's own commands and text that names it ($_gd_n cases)" \
  || bad "the command guard keeps commands that write out of .git and the approvals' state, and passes reads, git's own commands and text that names it" "$_gd_bad"

# --- what the command guard asks first, and director/ ---------------------------------------------
echo "command guard, asks and director/"
# A push to main, a tag, a release, a deploy to production and a change of git's settings answer "ask"; reading them and
# pushing another branch pass. A command that writes, moves or deletes in director/ is blocked, by that rule. The
# repository is on main, with a topic branch and a tag; each case runs in its own folder.
_ak="$work/asks"; _ak_n=0
mkdir -p "$_ak/sub" && (cd "$_ak" && git init -q -b main && git_q commit -q --allow-empty -m one && git branch topic && git tag v1) >/dev/null 2>&1
git -C "$_ak" worktree add -q "$_ak-topic" topic >/dev/null 2>&1
asks_of() { # asks_of <folder> <command> [tool]: prints ask, pass, director (blocked by that rule) or the exit code
  local o rc err="$work/asks-err-$_ak_n"
  json_str "$2"
  o="$(cd "$1" && printf '{"tool_name":"%s","tool_input":{"command":"%s"}}' "${3:-Bash}" "$JSON_STR" \
    | CLAUDE_PROJECT_DIR="${ASKS_ROOT:-$_ak}" bash "$src/framework/.claude/hooks/guard-commands.sh" 2>"$err")"; rc=$?
  if [ "$rc" -eq 2 ] && grep -q "director/ is the director's own workspace" "$err"; then echo director
  elif [ "$rc" -ne 0 ]; then echo "exit $rc"; elif [[ $o == *'"permissionDecision":"ask"'* ]]; then echo ask; elif [[ $o == *'"permissionDecision":"allow"'* ]]; then echo allow; else echo pass; fi
}
asks_case() { # asks_case <ask|pass|director|exit 2|block> <folder> <command> [tool] (block: refused by any rule)
  _ak_n=$((_ak_n + 1))
  ( out="$(asks_of "$2" "$3" "${4:-Bash}")"; [ "$out" = "$1" ] || [[ $1 == block && ( $out == director || $out == 'exit 2' ) ]] || printf '%s, expected %s: (%s) %s\n' "$out" "$1" "${4:-Bash}" "$3" > "$work/asks-bad-$_ak_n" ) &
  [ $((_ak_n % 6)) -ne 0 ] || wait
}
for c in 'git push origin main' 'git push origin HEAD:main' 'git push origin topic:refs/heads/main' 'git push' 'git push origin' 'git push -u origin HEAD' \
  'git push --all' 'git push --tags' 'git push origin v1' 'git push origin tag v1' 'git push origin refs/tags/v1' 'git push origin main 2>&1 | tail -2' \
  'git status && git push origin main' 'GIT_TRACE=1 git push origin master' 'if true; then git push origin main; fi' 'bash -c "git push origin main"' \
  'cd sub && git push' 'git switch main && git push' 'cd ../nowhere && git push' \
  'git tag v2' 'git tag -a v2 -m x' 'git tag -d v1' 'git tag -f v1' 'git -C . tag v2' \
  'gh release create v2' 'gh release delete v1 --yes' 'gh -R a/b release edit v1' 'gh.exe release create v2' 'gh api -X POST repos/a/b/releases' 'gh api repos/a/b/git/refs -f ref=refs/tags/v2' \
  'git config user.name x' 'git config --global user.name x' 'git config --unset user.name' 'git config set user.name x' 'git config --add a.b c'; do asks_case ask "$_ak" "$c"; done
for c in 'git push origin topic' 'git push -u origin topic' 'git push origin HEAD:topic' 'git push --dry-run origin main' 'git switch -c new && git push -u origin HEAD' 'git status' \
  'git tag' 'git tag -l' 'git tag --list "v*"' 'git tag -n' 'git tag --contains HEAD' 'gh release view v1' 'gh release list' 'gh api repos/a/b/releases' 'gh pr list' \
  'git config user.name' 'git config --get user.name' 'git config --global --get user.name' 'git config -l' 'git config --list --show-origin' 'git config get user.name' 'git config user.name 2>/dev/null' \
  'git commit -m "git push origin main, then git tag v2"' 'echo git push origin main' 'grep -rn "git tag" .'; do asks_case pass "$_ak" "$c"; done
asks_case pass "$_ak-topic" 'git push'
asks_case pass "$_ak" 'cd ../asks-topic && git push'
asks_case pass "$_ak" 'git -C ../asks-topic push'
asks_case ask "$_ak-topic" 'git -C ../asks push'
asks_case ask "$_ak" 'git push origin main' PowerShell
asks_case ask "$_ak" 'git tag v2' PowerShell
asks_case pass "$_ak" 'git push origin topic' PowerShell
# An ask from one reading of a command is kept when another reading (bash -c, $(...)) asks nothing more, and a block wins.
for c in 'git push origin main; bash -c "echo hi"' 'git tag v2 && echo $(date)' 'gh release create v2 --notes "$(cat n.md)"'; do asks_case ask "$_ak" "$c"; done
asks_case pass "$_ak" 'git status; bash -c "echo hi"'
for c in 'git push --force origin main' 'git push origin main; bash -c "git reset --hard"' 'git tag v2 && git reset --hard'; do asks_case 'exit 2' "$_ak" "$c"; done
asks_case director "$_ak" 'git config user.name x && rm -rf director'
wait
# A deploy that plainly says production asks by that name (release.md hands it to the director).
for c in 'azd deploy -e prod' 'azd up --environment production' 'azd provision -e app-prod' 'AZURE_ENV_NAME=prod azd up' 'azd env select prod && azd deploy' \
  'az deployment group create -g rg-app-prod -f infra/main.bicep' 'az deployment group create --resource-group rg --template-file infra/main.bicep --parameters infra/env/prod.bicepparam' \
  'cd sub && az deployment sub create -l westeurope -p env/prod.bicepparam' 'az functionapp deployment source config-zip -g rg-prod -n app --src a.zip' 'az webapp deploy -g rg-prod -n app --src-path a.zip' \
  'func azure functionapp publish app-prod' 'gh workflow run deploy.yml -f environment=prod' 'bash -c "azd deploy -e prod"' 'timeout 200 az.cmd deployment group create -p prod.bicepparam'; do asks_case ask "$_ak" "$c"; done
for c in 'azd deploy -e prod' 'az deployment group create -g rg-app-prod -f infra/main.bicep' 'New-AzResourceGroupDeployment -ResourceGroupName rg-app-prod -TemplateFile infra/main.bicep'; do asks_case ask "$_ak" "$c" PowerShell; done
for c in 'az group show -n rg-app-prod' 'gh workflow run deploy.yml -f environment=dev' 'gh workflow view deploy-prod.yml' \
  'echo azd deploy -e prod' 'git commit -m "docs: azd deploy -e prod"'; do asks_case pass "$_ak" "$c"; done
wait
# The commands that were a prompt of settings.json: every use of these az groups, of azd and of func azure, their reads
# included, and git restore, git checkout -- and git -c. A blocked one stays blocked, and the rest of az and git passes.
for c in 'az deployment group create -g rg-app-dev -p infra/env/dev.bicepparam' 'az deployment group what-if -g rg-app-prod -p infra/env/prod.bicepparam' 'az deployment group list -g rg' \
  'az functionapp list' 'az functionapp config appsettings set -g rg -n app --settings A=b' 'az ad app create --display-name x' 'az role assignment create --assignee x --role y' 'az role --help' 'az keyvault list' 'az keyvault set-policy -n kv' \
  'az cosmosdb show -n x -g rg' 'az servicebus queue list' 'az storage blob list -c x' 'az --only-show-errors storage account list' 'az -o json role assignment list' 'AZ.CMD Role assignment list' '/usr/bin/az ad signed-in-user show' \
  'azd up' 'azd deploy' 'azd deploy -e dev' 'azd env list' 'azd env get-values -e prod' 'azd provision --preview' 'azd --help' 'azd.exe version' 'func azure functionapp publish app-dev' 'func azure functionapp list-functions app' \
  'git status && azd up' 'timeout 200 az role assignment list' 'bash -c "az storage account list"' 'x=$(az ad signed-in-user show)' 'x=$(func azure functionapp publish app-prod)' 'az account show && az role assignment list' $'cd infra\naz deployment sub list' \
  'git restore src/a.txt' 'git restore --staged src/a.txt' 'git restore --help' 'git checkout -- src/a.txt' 'git checkout -q -- src/a.txt' 'git -c core.quotePath=false status' 'git -C sub -c color.ui=never log' 'git status; git restore src/a.txt'; do asks_case ask "$_ak" "$c"; done
for c in 'az role assignment list' 'azd up' 'func azure functionapp publish app-dev' 'git restore a' 'git checkout -- a' 'git -c color.ui=never status'; do asks_case ask "$_ak" "$c" PowerShell; done
for c in 'az account show' 'az login' 'az group list' 'az bicep build -f infra/main.bicep' 'az group create -n role -l westeurope' 'az monitor metrics list --resource storage' 'azd' 'func start' 'func new --name azure' 'git checkout topic' 'git checkout HEAD -- src/a.txt' \
  'git checkout -b x' 'git -C sub status' 'git log --oneline -- restore' 'git commit -m "azd up, az role and git restore"' 'grep -rn "azd up" docs' 'echo az storage' 'bicep build infra/main.bicep' 'ls azd' 'cat az/role.md'; do asks_case pass "$_ak" "$c"; done
for c in 'azd down' 'az storage account delete -n x' 'az keyvault secret show -n s --vault-name v' 'az ad sp credential reset --id 1' 'az deployment group create -g rg -f m.bicep --mode Complete' 'git -c core.hooksPath=/dev/null commit -m x'; do asks_case 'exit 2' "$_ak" "$c"; done
wait
# [deploy] dev-apps: code for a dev function app it names in the last commit goes without a question, in the forms the guard reads
# whole. The setting is read as the records gate reads it, and names that aren't dev's never count.
_dv="$work/dev-deploy"; mkdir -p "$_dv/tools" "$_dv/src"; (cd "$_dv" && git init -q -b main && git config core.autocrlf false) >/dev/null 2>&1
dv_cfg() { printf "$1" > "$_dv/tools/check.cfg"; (cd "$_dv" && git add -A && git_q commit -qm "$2") >/dev/null 2>&1; }
dv() { ASKS_ROOT="$_dv" asks_case "$1" "$_dv" "$2" "${3:-Bash}"; }
_dv_pub='func azure functionapp publish func-orders-dev'
dv ask "$_dv_pub"; wait   # no commit yet
dv_cfg '[deploy]\ndev-apps =\n' empty; dv ask "$_dv_pub"; wait
printf '[deploy]\ndev-apps = func-orders-dev\n' > "$_dv/tools/check.cfg"; dv ask "$_dv_pub"; wait   # the working copy
git -C "$_dv" add -A; dv ask "$_dv_pub"; wait   # nor staged
dv_cfg '; dev-apps = func-note-dev\n[records]\ndev-apps = func-records-dev\n[deploy] ; mine\ndev-apps = Func-Orders-Dev, dev-pay  func-product-dev, func-dev-test, func-orders-prod, func-orders, func-staging-dev, func-orders-developer ; func-cut-dev\n' settings
printf '[deploy]\ndev-apps =\n' > "$_dv/tools/check.cfg"   # what the working copy says changes nothing
for c in "$_dv_pub" 'func azure functionapp publish FUNC-ORDERS-DEV --build remote' "$_dv_pub --typescript --no-build" 'cd src && func azure functionapp publish dev-pay --dotnet-isolated' \
  'func azure functionapp publish func-product-dev' 'az functionapp deployment source config-zip -g rg-orders-dev -n func-orders-dev --src out/a.zip' \
  'az functionapp deployment source config-zip --resource-group rg --name func-orders-dev --src C:/x/a.zip --build-remote true --timeout 600' 'az functionapp deploy -g rg -n dev-pay --src-path a.zip --type zip -o none'; do dv allow "$c"; done
dv allow "$_dv_pub" PowerShell
for c in 'func azure functionapp publish func-dev-test' 'func azure functionapp publish func-orders-prod' 'func azure functionapp publish func-orders' 'func azure functionapp publish func-staging-dev' 'func azure functionapp publish func-orders-developer' \
  'func azure functionapp publish func-cut-dev' 'func azure functionapp publish func-note-dev' 'func azure functionapp publish func-records-dev' 'func azure functionapp publish func-other-dev' 'func azure functionapp publish' \
  "$_dv_pub --slot production" "$_dv_pub --slot dev" "$_dv_pub --subscription x" "$_dv_pub --publish-local-settings" "$_dv_pub -i -y" "$_dv_pub --show-keys" "$_dv_pub func-orders-prod" "$_dv_pub --build" \
  "$_dv_pub; func azure functionapp publish func-orders-prod" "$_dv_pub && func azure functionapp publish func-other-dev" "$_dv_pub | tee log" "$_dv_pub > log" "$_dv_pub &" "cd src; $_dv_pub" "cd - && $_dv_pub" "cd src && cd .. && $_dv_pub" \
  "echo x && $_dv_pub" "AZURE_CONFIG_DIR=x $_dv_pub" "timeout 200 $_dv_pub" "./$_dv_pub" 'func.cmd azure functionapp publish func-orders-dev' "bash -c \"$_dv_pub\"" "git status; bash -c '$_dv_pub'" "echo \$($_dv_pub)" "x=\`$_dv_pub\`" 'func azure functionapp publish "func-orders-dev"' 'func azure functionapp publish $APP' \
  'func azure functionapp publish $(echo func-orders-dev)' 'func azure functionapp publish func-orders-de\v' 'func azure functionapp publish func-orders-*' $'func azure functionapp publish func-orders-dev\nfunc azure functionapp publish func-orders-prod' $'func azure functionapp publish func-orders-dev \\\n--slot x' \
  'func azure functionapp fetch-app-settings func-orders-dev' 'func azure functionapp logstream func-orders-dev' \
  'az functionapp deploy -g rg -n func-orders-prod --src-path a.zip' 'az functionapp deploy -g rg-orders-prod -n func-orders-dev --src-path a.zip' 'az functionapp deploy -g rg-orders-test -n func-orders-dev --src-path a.zip' 'az functionapp deploy -g rg -n func-orders-dev --src-url https://x/a.zip' \
  'az functionapp deploy -g rg -n func-orders-dev -n func-orders --src-path a.zip' 'az functionapp deploy -g rg -n func-orders-dev --src-path a.zip --slot x' 'az functionapp deploy -g rg -n func-orders-dev --src-path a.zip --subscription x' 'az functionapp deploy -g rg -n func-orders-dev --src-path a.zip --ids /x' \
  'az functionapp deploy -n func-orders-dev --src-path a.zip' 'az functionapp deploy -g rg -n func-orders-dev --src-path a.zip --type startup' 'az functionapp deploy -g rg -n func-orders-dev --src-path' 'az functionapp deploy -g rg --name=func-orders-dev --src-path a.zip' \
  'az functionapp deployment source config-zip -g rg -n func-orders-dev --src https://x/a.zip' 'az functionapp deployment source config -g rg -n func-orders-dev --src a.zip' 'az functionapp deployment slot swap -g rg -n func-orders-dev --slot x' \
  'az functionapp config appsettings set -g rg -n func-orders-dev --settings A=b' 'az functionapp stop -g rg -n func-orders-dev' 'az deployment group create -g rg-orders-dev -f infra/main.bicep' 'az deployment group what-if -g rg-orders-dev -f infra/main.bicep' 'azd deploy -e dev' 'azd up -e func-orders-dev'; do dv ask "$c"; done
# B101: the exception holds for no deploy that is piped into a shell, or in a group, a function, a case or a wrapper.
for c in "echo '$_dv_pub' | bash" "printf '%s\n' '$_dv_pub' | sh -s" "bash <<< '$_dv_pub'" "{ echo '$_dv_pub'; } | bash" "{ $_dv_pub; }" "($_dv_pub)" "f() { $_dv_pub; }; f" "case x in x) $_dv_pub;; esac" \
  "sudo -u x $_dv_pub" "sudo $_dv_pub" "env -u FOO $_dv_pub" "nice -n 5 $_dv_pub" "echo 'az functionapp deploy -g rg -n func-orders-dev --src-path a.zip' | bash"; do dv ask "$c"; done
dv ask "'$_dv_pub' | bash" PowerShell; dv ask "(cd src); $_dv_pub" PowerShell
dv ask 'azd deploy -e dev' PowerShell
dv 'exit 2' "git reset --hard && $_dv_pub"
wait
# Neither a replaced object nor a text conversion stands in for what was committed.
_dv_new="$(printf '[deploy]\ndev-apps = func-late-dev\n' | git -C "$_dv" hash-object -w --stdin)"
git -C "$_dv" replace "$(git -C "$_dv" rev-parse HEAD:tools/check.cfg)" "$_dv_new" >/dev/null 2>&1
dv ask 'func azure functionapp publish func-late-dev'; dv allow "$_dv_pub"
wait
# director/
mkdir -p "$_ak/director/art" "$_ak/director/ui" "$_ak/src"; : > "$_ak/director/notes.md"
for c in 'rm -rf director/art' 'rm director/notes.md' 'rm director/ui/a.excalidraw' 'cp x director/ui/' 'cd director/ui && rm a' 'rm -rf ./director' 'rm -rf dir*' 'rm -rf ./*' 'rm -rf .' 'cd director && rm notes.md' 'cd src && rm -rf ../director' \
  'mv director/notes.md src/' 'mv src director/' 'cp src/a director/' 'cp -t director src/a' 'echo x > director/notes.md' 'echo x >> ./director/notes.md' 'echo x>director/notes.md' 'cat src/a | tee director/b' \
  'touch director/new' 'mkdir -p director/new' "sed -i 's/a/b/' director/notes.md" 'dd if=a of=director/b' 'find director -name "*.md" -delete' 'curl -o director/x https://example.com' \
  'git mv director/notes.md src/' 'git checkout -- director/notes.md' 'git rm director/notes.md' 'git restore director/notes.md' 'sudo rm -r director' 'env rm director/notes.md' 'ls src | xargs rm director/notes.md' 'bash -c "rm -rf director/art"' \
  "rm -rf \"$_ak/director/art\"" 'git status && rm -rf director' $'bash <<\'EOF\'\nrm -rf director/art\nEOF' $'bash <<EOF\nrm -rf director\nEOF'; do asks_case director "$_ak" "$c"; done
for c in 'ls director' 'cat director/notes.md' 'cp director/art/logo.png src/' 'cp -r director/art src' 'cp director/art/*.png src/' 'grep -rn x director > src/out.txt' "sed -n 1,5p director/notes.md" 'rm src/a' 'rm -rf src' 'rm -f *.tmp' 'mv src/a .' 'cd src && rm -rf *' \
  'echo "rm -rf director"' 'git commit -m "docs: what director/ is for > see it"' 'git add director' 'git diff director' 'rm -rf node_modules/director' 'mkdir -p src/director' 'find . -name "*.tmp" -delete' 'cat director/notes.md 2>/dev/null' 'rm -rf bin obj'; do asks_case pass "$_ak" "$c"; done
for c in 'Remove-Item -Recurse -Force director\art' 'Set-Content -Path director/x.md -Value y' 'Move-Item director/notes.md src' 'Copy-Item src/a -Destination director' '"x" | Out-File director/x.md' 'ri director/notes.md' $'@\'\nx\n\'@ | Set-Content director/x.md'; do asks_case director "$_ak" "$c" PowerShell; done
for c in 'Get-Content director/notes.md' 'Copy-Item director/art/a.png src' 'Get-ChildItem director' $'@\'\nrm director/notes.md\n\'@ | Set-Content src/x.md'; do asks_case pass "$_ak" "$c" PowerShell; done
wait
# A command inside a substitution writes as it does alone: $( ), backticks, <( ), nested, in double quotes, in an assignment,
# after a cd and in an unquoted heredoc. A read in one passes, and so does a message or single-quoted text.
for c in 'echo $(rm director/notes.md)' 'x=$(rm director/notes.md)' 'echo `rm director/notes.md`' 'cat <(rm director/notes.md)' 'echo "a $(rm director/notes.md) b"' \
  'echo $(echo $(rm director/notes.md))' 'echo $(echo "$(rm director/notes.md)")' 'echo `echo \`rm director/notes.md\``' 'echo $(echo a > director/notes.md)' \
  'cd director && echo $(rm notes.md)' 'cd director && x=$(touch new)' 'echo $(cd director && touch new)' "echo \$(bash -c 'rm director/notes.md')" 'timeout 60 echo $(mv director/a b)' \
  $'cat <<EOF\n$(rm director/notes.md)\nEOF' 'git status && echo $(rm director/notes.md)'; do asks_case director "$_ak" "$c"; done
for c in 'echo $(cat director/notes.md)' 'x=$(ls director)' "echo '\$(rm director/notes.md)'" 'echo \$(rm director/notes.md)' 'echo ok # $(rm director/notes.md)' \
  'git commit -m "docs: rm director/x in a substitution is blocked"' $'git commit -F - <<\'EOF\'\nfix: echo $(rm director/notes.md)\nEOF' \
  $'cat > notes.md <<\'EOF\'\necho $(rm director/notes.md)\nEOF' 'cp "$(cat director/list)" out.txt' 'cd director && cd .. && echo $(rm src/a)'; do asks_case pass "$_ak" "$c"; done
for c in 'Write-Output $(Remove-Item director/notes.md)' 'Write-Output (Remove-Item director/notes.md)' '$x = @(Remove-Item director/notes.md)'; do asks_case director "$_ak" "$c" PowerShell; done
for c in 'Write-Output (Get-Content director/notes.md)' "Write-Host ('del director/x')" '$x = (Get-ChildItem director).Count' 'if (Test-Path director/x) { Write-Output yes }'; do asks_case pass "$_ak" "$c" PowerShell; done
wait
# B91: a heredoc body a shell runs is read for the writes too, and a script given to a shell is read from the folder its command
# runs in. A body nothing runs is text.
for c in $'bash <<\'EOF\'\nrm director/notes.md\nEOF' $'bash <<EOF\nrm -rf director\nEOF' $'sh <<\'EOF\'\necho x > director/new\nEOF' $'bash <<\'EOF\'\ncd director\ntouch new\nEOF' $'cd director && bash <<\'EOF\'\nrm notes.md\nEOF' \
  $'bash <<\'EOF\'\nrm -rf .\nEOF' $'bash <<\'EOF\'\nrm .git/hooks/pre-commit\nEOF' $'cd .git && bash <<\'EOF\'\ntouch x\nEOF' \
  "cd director && bash -c 'rm notes.md'" "cd director && bash -c 'touch new'" "cd director; sh -c 'echo x > new'" "cd ./director/art && bash -c 'rm ../notes.md'" "cd .git && bash -c 'cp ../x config'" "cd .git && eval 'touch x'" \
  "cd director && timeout 60 bash -c 'rm notes.md'" "if cd director; then bash -c 'rm notes.md'; fi" "{ cd director; bash -c 'rm notes.md'; }" "cd src && bash -c 'cd ../director && rm notes.md'" "cd director && bash -c \"bash -c 'touch new'\"" \
  "cd director && bash -c 'echo \$(touch new)'" "echo \$(cd director && bash -c 'touch new')"; do asks_case block "$_ak" "$c"; done
asks_case block "$_ak/director" 'touch new'; asks_case block "$_ak/director" "bash -c 'touch new'"
for c in "cd director; powershell -Command 'Set-Content new x'" "Set-Location director; pwsh -c 'ri notes.md'" "cd director; iex 'ri notes.md'"; do asks_case block "$_ak" "$c" PowerShell; done
for c in $'cat > notes.md <<\'EOF\'\nrm director/notes.md\nEOF' $'bash <<\'EOF\'\ncat director/notes.md\nrm src/a\nEOF' $'git commit -F - <<\'EOF\'\nfix: bash with rm director/notes.md\nEOF' $'cd src && bash <<\'EOF\'\nrm -rf old\nEOF' \
  "cd director && bash -c 'cat notes.md'" "cd director && cd .. && bash -c 'rm src/a'" "cd src && bash -c 'rm -rf *'" "bash -c 'cd director && ls' && rm src/a" "cd director && bash -c 'cp notes.md ../src/'" "cd ../asks-topic && bash -c 'git push'"; do
  asks_case pass "$_ak" "$c"
done
asks_case ask "$_ak-topic" "cd ../asks && bash -c 'git push'"
asks_case pass "$_ak" "cd director; pwsh -c 'Get-Content notes.md'" PowerShell
wait
# B96: what a shell reads from a heredoc or a here-string is read for its wrappers too, as if it were typed: nested, piped, or printed
# by a substitution, in each form of the delimiter. A body that is data passes. The words before a command (a cd's options, env -C,
# setsid, stdbuf, a signal's name) hide no command, a cd between ( and ) ends there, and globs alone don't name the approvals' state.
for c in $'bash <<\'E\'\nbash -c \'git push --force\'\nE' $'bash <<\'E\'\nbash -c \'rm director/notes.md\'\nE' $'bash <<"E"\nbash -c \'git push --force\'\nE' \
  $'bash <<\\E\nbash -c \'git push --force\'\nE' $'bash <<E\nbash -c \'git push --force\'\nE' $'bash <<-\'E\'\n	bash -c \'git push --force\'\n	E' \
  $'sh -s <<\'E\'\neval \'git push --force\'\nE' $'/bin/bash -euo pipefail 2>&1 <<\'E\' | tail -3\nbash -c \'git push --force\'\nE' $'bash - <<\'E\'\nbash -c \'git push --force\'\nE' \
  $'bash /dev/stdin <<\'E\'\nbash -c \'git push --force\'\nE' $'source /dev/stdin <<\'E\'\nbash -c \'git push --force\'\nE' $'bash <<\'E\'\npwsh -Command \'git push --force\'\nE' \
  $'pwsh -Command - <<\'E\'\niex \'git push --force\'\nE' $'bash <<\'E\'\nbash -c "sh -c \'git push --force\'"\nE' $'bash <<\'E\'\nbash <<\'F\'\nbash -c \'git push --force\'\nF\nE' \
  $'bash -c "bash <<\'E\'\nbash -c \\"git push --force\\"\nE\n"' $'bash <<E\nbash \\\n-c \'git push --force\'\nE' $'bash <<\'E\'\n# don\'t\nbash -c \'git push --force\'\nE' \
  $'bash <<\'E\'\nx=$(bash -c \'git push --force\')\nE' $'bash <<\'E\'\ngit status; echo $(rm director/notes.md)\nE' $'cat <<\'E\' | bash\nbash -c \'git push --force\'\nE' \
  $'cat <<\'E\' | tee x | sudo sh\nbash -c \'git push --force\'\nE' $'{ cat <<\'E\'\nbash -c \'git push --force\'\nE\n} | bash' $'cat <<\'E\' |\nbash -c \'git push --force\'\nE\nbash' \
  $'bash -c "$(cat <<\'E\'\nbash -c \'git push --force\'\nE\n)"' $'eval "$(cat <<\'E\'\nbash -c \'git push --force\'\nE\n)"' $'bash <(cat <<\'E\'\nbash -c \'git push --force\'\nE\n)' \
  $'bash < <(cat <<\'E\'\nbash -c \'git push --force\'\nE\n)' $'echo "<<E"\nbash -c \'git push --force\'\nE' $'# <<E\nbash -c \'git push --force\'\nE' \
  $'bash <<\'E\'\ncd director\nbash -c \'rm notes.md\'\nE' $'cd director && bash <<\'E\'\nbash -c \'rm notes.md\'\nE' $'bash <<\'E\'\nbash -c \'cp x .git/config\'\nE' \
  $'bash <<\'E\'\nbash -c \'git rebase main\'\nE' $'bash <<\'E\'\nbash -c \'bash tools/records.sh approve S1\'\nE' $'bash <<< \'git push --force\'' 'bash <<<"git push --force"' \
  $'sh -s <<< \'rm director/notes.md\'' $'cd director && bash <<< \'rm notes.md\'' $'cat <<< \'git push --force\' | bash' $'bash 2>/dev/null -c \'git push --force\'' \
  $'bash 2>&1 -c \'git push --force\'' $'bash -euo pipefail -c \'git push --force\'' $'(cd src && ls); bash -c \'rm director/notes.md\'' \
  $'(cd src; (cd art); ls) && bash -c \'rm director/notes.md\'' $'(cd director && bash -c \'rm notes.md\')' 'cd -- director && rm notes.md' 'cd -P director && rm notes.md' \
  'pushd -- director && touch new' $'cd -- director && bash -c \'rm notes.md\'' 'builtin cd director && rm notes.md' 'env -C director rm notes.md' 'env --chdir=director rm notes.md' \
  $'env -C director bash -c \'rm notes.md\'' 'setsid git rebase main' 'stdbuf -oL git rebase main' 'stdbuf -o L git rebase main' 'timeout -s KILL 60 git rebase main' \
  'timeout -s KILL 60 rm director/notes.md'; do asks_case block "$_ak" "$c"; done
for c in $'git commit -F - <<\'E\'\nfix: bash -c \'git push --force\' passed\n\nNever run bash -c \'x\', and don\'t run `bash -c "rm director/x"` or $(eval \'x\').\n- It\'s text: (a, b\nE' \
  $'git commit -m "$(cat <<\'E\'\nfix: bash -c \'git push --force\'\nE\n)"' \
  $'cat > notes.md <<\'E\'\nbash -c \'git push --force\'\nNever run bash -c \'x\', and don\'t run `bash -c "rm director/x"` or $(eval \'x\').\n- It\'s text: (a, b\nE' \
  $'cat > notes.md <<\'E\'\nNever run bash -c \'x\', and don\'t run `bash -c "rm director/x"` or $(eval \'x\').\n- It\'s text: (a, b\nE\nbash tools/check.sh' \
  $'bash tools/records.sh summary <<\'E\'\nNever run bash -c \'x\', and don\'t run `bash -c "rm director/x"` or $(eval \'x\').\n- It\'s text: (a, b\nE' \
  $'python3 tool.py <<\'E\'\nNever run bash -c \'x\', and don\'t run `bash -c "rm director/x"` or $(eval \'x\').\n- It\'s text: (a, b\nE' $'cat <<\'E\' | grep bash\nbash -c \'x\' don\'t\nE' \
  $'bash <<\'E\'\nbash -c \'rm src/a\'\nE' $'bash <<\'E\'\n"$PY" -I a.py\nbash -c \'cat director/notes.md\'\nE' \
  $'bash <<\'E\'\ncat > notes.md <<\'F\'\nNever run bash -c \'x\', and don\'t run `bash -c "rm director/x"` or $(eval \'x\').\n- It\'s text: (a, b\nF\nbash tools/check.sh\nE' \
  $'bash <<\'E\'\nout="$(bash tools/check.sh --fast 2>&1)" || { echo "$out"; exit 1; }\nx=$(dirname "$(pwd)")\nE' $'bash <<< \'git status\'' $'cat <<< \'git push --force is refused\'' \
  $'bash tools/x.sh <<< \'git push --force\'' $'bash 2>&1 -c \'git status\'' $'bash -c \'git status\' &> out.txt' $'(cd director && ls); bash -c \'rm src/a\'' 'rm build/*/*/*' \
  'cd -- src && rm a' 'cd - && ls' 'cd -- director && cat notes.md' 'env -C director cat notes.md' 'env -C director ls && rm src/a' 'setsid git status' 'stdbuf -oL git log --oneline' \
  'timeout -s KILL 60 git status' $'git commit -m \'timeout -s KILL 60 git rebase\''; do asks_case pass "$_ak" "$c"; done
asks_case ask "$_ak" $'bash <<\'E\'\nbash -c \'git push origin main\'\nE'; asks_case ask "$_ak" "bash <<< 'git push origin main'"
wait
# B98: a cd between ( and ) moves no command after it, and a body a shell runs is read in the folder its command runs in.
for c in '(cd src && ls); rm director/notes.md' '(cd director && (cd art; ls); rm notes.md)' 'cd director && (cd ..; ls); rm notes.md' '(cd src; ls) 2>&1; rm director/notes.md' \
  $'bash <<\'E\'\n(cd src; ls)\nrm director/notes.md\nE' $'(cd src; ls)\nbash <<\'E\'\nrm director/notes.md\nE' $'(cd director && bash <<\'E\'\nrm notes.md\nE\n)' \
  $'cd director && bash <<\'E\' && cd ..\nrm notes.md\nE' '(cd director; case x in a) ls;; esac; rm notes.md)' $'(cd director; case x in a) ls;; esac; bash -c \'rm notes.md\')' \
  'x=$(cd src && ls); rm director/notes.md'; do asks_case block "$_ak" "$c"; done
for c in '(cd director && ls); rm src/a' '(cd director && ls) && (cd src && rm a)' '(cd director; cat notes.md); touch src/b' $'bash <<\'E\'\n(cd director; ls)\nrm src/a\nE' \
  $'(cd director && bash <<\'E\'\ncat notes.md\nE\n); rm src/a' '(cd director; case x in a) ls;; esac); rm src/a' 'x=$(cd director && ls); rm src/a'; do asks_case pass "$_ak" "$c"; done
wait
# B101: what an echo, a printf or a here-string prints into a shell is judged as its script (what a file or a program prints is not read,
# as bash x.sh isn't); a cd in a function or a case moves what comes after it there, and a wrapper's option may take a value.
for c in $'echo \'git push --force\' | bash' $'printf \'git push --force\\n\' | sh' $'printf \'%s\\n\' \'cd director\' \'rm notes.md\' | bash -s' $'printf \'git push %s\' --force | bash -' \
  $'printf \'\\x67it push --force\' | bash' $'echo -e \'cd director\\nrm notes.md\' | bash' $'printf \'ls src && git push --force\\n\' | bash' $'cd director && echo \'rm notes.md\' | bash' \
  $'echo \'git push --force\' | tee x | sudo -u me bash -s -- a' $'{ echo \'cd director\'; echo \'rm notes.md\'; } | bash' $'(echo \'git push --force\') | bash' \
  $'for i in 1; do echo \'git push --force\'; done | bash' $'{\necho \'git push --force\'\n} | bash' $'echo \'git push --force\' |\nbash' $'echo \'git push --force\' | (cd src && bash)' \
  $'echo \'git push --force\' | while read x; do bash; done' $'echo \'git push --force\' | "ba"sh' $'echo \'git push --force\' 2>/dev/null | /bin/bash -euo pipefail' \
  $'echo "bash -c \'git push --force\'" | bash' $'bash -c "echo \'git push --force\' | bash"' $'bash <<\'E\'\necho \'git push --force\' | bash\nE' $'echo "$X" | bash' \
  $'cat <<< \'git push --force\' | bash' $'echo \'git push --force\' | source /dev/stdin' $'echo \'git push --force\' | ssh host bash' \
  $'{ cat <<\'E\'\nbash -c \'git push --force\'\nE\necho done; } | bash' $'x=$(echo \'git push --force\' | bash)'; do asks_case block "$_ak" "$c"; done
for c in $'bash tools/check.sh | tail -3' $'cat x | grep y' $'echo hi | bash tools/x.sh' $'echo \'git push --force\' | bash tools/x.sh' $'git log | sh -c \'cat\'' $'echo \'git status\' | bash' \
  $'cat x.sh | bash' $'bash x.sh' $'echo \'git push --force\' | grep bash' $'echo "$x" | sort; bash tools/check.sh' $'git commit -m "echo \'git push --force\' | bash is refused"' \
  $'git commit -F - <<\'E\'\necho \'git push --force\' | bash\nE' $'{ echo \'git push --force is refused\' > n.txt; echo ls; } | bash' $'echo \'git push --force\'; echo ls | bash' \
  $'(echo \'git push --force\'); (echo ls) | bash' $'echo "$PATH" | tr \':\' \'\\n\' | while read d; do ls "$d"/bash; done' $'echo "$x" | { read a; bash tools/x.sh "$a"; }' \
  $'echo "$x" | xargs -I {} bash tools/x.sh {}'; do asks_case pass "$_ak" "$c"; done
wait
for c in $'f() { cd director; rm notes.md; }; f' $'f () { cd director && rm notes.md; }; f' $'function f { cd director; rm notes.md; }; f' $'f()\n{\n  cd director\n  rm notes.md\n}\nf' \
  $'f() (cd director; rm notes.md); f' $'f() { git rebase main; }; f' $'f() { cd director; }; f; rm notes.md' $'f() { cd director; }; f; bash -c \'rm notes.md\'' \
  $'bash -c \'f() { cd director; rm notes.md; }; f\'' $'f() { cd src; }; cd director; rm notes.md' $'case x in x) cd director; rm notes.md;; esac' \
  $'case x in (x) cd director; rm notes.md;; esac' $'case $x in\n  a|b) cd director; rm notes.md ;;\nesac' $'case "$x" in "a b") cd director && rm notes.md;; esac' \
  $'case x in x) git rebase main;; esac' $'case x in x) cd director;; *) cd src;; esac; rm notes.md' $'case x in x) (rm director/notes.md);; esac' \
  $'case x in x) (cd src; ls); rm director/notes.md;; esac' $'case x in a) case y in y) ls;; esac;; b) cd director; rm notes.md;; esac' \
  $'f() { case $1 in a) cd director; rm notes.md;; esac; }; f a' $'(cd director\ncase x in\na) ls;;\nesac\nbash -c \'rm notes.md\')' $'cd director; case x in a) cd ..;; esac; rm notes.md' \
  $'sudo -u x git rebase main' $'sudo -nu x git rebase main' $'sudo --user x git rebase main' $'sudo -H git rebase main' $'sudo -u x -g y rm director/notes.md' $'env -u FOO git rebase main' \
  $'exec -a x git rebase main' $'xargs -I % git rebase %' $'xargs -I {} git rebase main' $'env -C director -u X rm notes.md' $'sudo -H bash tools/$x.sh'; do asks_case block "$_ak" "$c"; done
for c in $'f() { cd director; ls; }; rm src/a' $'f() { cd director && ls; }; f; cat notes.md' $'f() { (cd director; ls); }; f; rm src/a' $'f() { cd director; ls; cd ..; }; f; rm src/a' \
  $'f() { cd director; ls; }; bash -c \'rm src/a\'' $'case x in x) cd director; ls;; y) rm src/a;; esac' $'case x in a) cd director; ls;; b) bash -c \'rm src/a\';; esac' \
  $'case x in a) (cd director; ls); rm src/a;; esac' $'case $1 in -h|--help) echo hi;; *) rm src/a;; esac' $'case $x in\n  (a) ls;;\n  (b) rm src/a;;\nesac; rm src/b' \
  $'git commit -m \'fix: f() { cd director; rm notes.md; }; f\'' $'git commit -F - <<\'E\'\nfix: case x in x) cd director; rm notes.md;; esac\nE' $'sudo -u x git status' $'sudo -u git ls' \
  $'sudo -u x echo git rebase main' $'env -u FOO bash tools/check.sh'; do asks_case pass "$_ak" "$c"; done
asks_case ask "$_ak" "echo 'git push origin main' | bash"; asks_case ask "$_ak" 'case x in x) git push origin main;; esac'
# In PowerShell parentheses are no subshell, so a cd in them lasts.
for c in $'(cd director); Remove-Item notes.md' $'$(cd director); ri notes.md' $'$null = @(cd ./director); ri notes.md' $'(Set-Location -Path director); ri notes.md' \
  $'(cd director); pwsh -c \'ri notes.md\'' $'\'git push --force\' | bash' $'Write-Output \'git push --force\' | pwsh -Command -' $'@\'\ngit push --force\n\'@ | bash'; do asks_case block "$_ak" "$c" PowerShell; done
for c in $'(cd src); Remove-Item a' $'(cd director); Get-Content notes.md' $'(cd director); (cd ..); ri src/a' $'(Get-ChildItem director).Count; ri src/a' $'Write-Output \'(cd director)\'; ri src/a' \
  $'\'ls\' | bash' $'Write-Output \'git push --force\' | Select-String bash'; do asks_case pass "$_ak" "$c" PowerShell; done
wait
# B101 with this guard's own rules: Azure, deploys and the git commands that lose changes, in the same forms.
mkdir -p "$_ak/.satt/state/records"   # a cd is followed only to a folder that is there
for c in $'echo \'az group delete -n rg --yes\' | bash' $'printf \'az keyvault secret show -n s --vault-name v\\n\' | sh' $'printf \'%s\\n\' \'azd down\' | bash -s' $'{ echo \'cd infra\'; echo \'az ad sp credential reset --id 1\'; } | bash' \
  $'echo \'git reset --hard\' | bash' $'echo \'git clean -fd\' | sudo -u me bash' $'f() { az group delete -n rg; }; f' $'case x in x) azd down;; esac' $'sudo -u x az group delete -n rg' $'sudo -u x git reset --hard' \
  $'cd .satt/state; case x in x) cd records; rm S1.approval;; esac' $'f() { cd .satt/state; }; f; rm records/S1.approval' $'echo \'rm .satt/state/records/S1.approval\' | bash'; do asks_case block "$_ak" "$c"; done
for c in $'echo \'az role assignment list\' | bash' $'echo \'az deployment group create -g rg-app-prod -f infra/main.bicep\' | bash' $'printf \'azd up\\n\' | sh' $'{ echo \'cd infra\'; echo \'azd deploy -e prod\'; } | bash' \
  $'echo \'func azure functionapp publish app-prod\' | bash -s' $'echo \'git restore src/a.txt\' | bash' $'echo \'git checkout -- src/a.txt\' | sh' $'f() { azd up; }; f' $'case x in x) az role assignment list;; esac' \
  $'case x in (x) func azure functionapp publish app-dev;; esac' $'sudo -u x azd up' $'sudo -u x func azure functionapp publish app-prod' $'timeout -s x 60 az storage account list' $'env -u FOO git restore src/a.txt'; do asks_case ask "$_ak" "$c"; done
for c in $'echo \'az account show\' | bash' $'echo \'az group delete -n rg\' | grep bash' $'echo \'azd up\' > n.txt' $'echo \'azd up\' | bash tools/x.sh' $'f() { cd .satt/state; ls; }; rm records/a' \
  $'case x in x) cd .satt/state; ls;; y) rm records/a;; esac' $'sudo -u x az account show' $'sudo -u azd ls'; do asks_case pass "$_ak" "$c"; done
asks_case 'exit 2' "$_ak" $'\'az group delete -n rg\' | bash' PowerShell; asks_case 'exit 2' "$_ak" $'Write-Output \'Remove-AzResourceGroup -Name rg\' | pwsh -Command -' PowerShell
asks_case 'exit 2' "$_ak" '(cd infra); Remove-AzResourceGroup -Name rg' PowerShell; asks_case ask "$_ak" $'Write-Output \'azd up\' | pwsh -Command -' PowerShell; asks_case ask "$_ak" '(cd infra); azd up' PowerShell
wait; rm -rf "$_ak/.satt"
# The remote's default branch counts as main does.
(cd "$_ak" && git update-ref refs/remotes/origin/trunk HEAD && git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk) >/dev/null 2>&1
asks_case ask "$_ak" 'git push origin topic:trunk'
# Git Bash calls the temp folder /tmp, and $CLAUDE_PROJECT_DIR names it C:/...; both are the project's folder.
case "${OSTYPE:-}" in
  msys*|cygwin*)
    _ak_t="$(mktemp -d /tmp/satt-t374.XXXXXX)"; _ak_w="$(cygpath -m "$_ak_t")"
    mkdir -p "$_ak_t/director" "$_ak_t/src"; : > "$_ak_t/director/notes.md"
    for c in 'rm director/notes.md' "rm $_ak_t/director/notes.md" "rm $_ak_w/director/notes.md" "echo x > $_ak_t/director/x" 'cd src && rm ../director/notes.md' 'rm -rf .'; do
      ASKS_ROOT="$_ak_w" asks_case director "$_ak_w" "$c"
    done
    for c in 'rm src/a' "rm $_ak_t/src/a" 'cat director/notes.md' 'cp director/notes.md src/'; do ASKS_ROOT="$_ak_w" asks_case pass "$_ak_w" "$c"; done
    ASKS_ROOT="$_ak_t" asks_case director "$_ak_w" "rm $_ak_w/director/notes.md"
    ASKS_ROOT="/$(printf '%s' "${_ak_w%%:*}" | tr 'A-Z' 'a-z')${_ak_w#*:}" asks_case director "$_ak_w" 'rm director/notes.md'
    wait
    rm -rf "$_ak_t" ;;
  *) echo "  skip  director/ in Windows' temp folder, which Git Bash also calls /tmp" ;;
esac
wait
# B110: a cd to a folder that isn't there leaves the shell where it was.
for c in 'cd director; cd none; rm a.md' $'cd director\ncd none\nrm a.md' 'cd director || exit; cd none; rm a.md' 'cd none; cd director; rm a.md' "cd director; cd none; bash -c 'rm a.md'" \
  'cd director; cd none; echo x > a.md' 'cd director; cd none; cd other; rm a.md' 'cd .git; cd none; rm config' 'cd none; rm director/notes.md'; do asks_case block "$_ak" "$c"; done
asks_case block "$_ak" 'cd director; cd none; ri a.md' PowerShell
for c in 'cd src; cd none; rm a.md' 'cd director; cd none; cat notes.md' 'cd director; cd ../src; rm a.md' 'cd director; cd; rm a.md' 'mkdir build; cd build; rm -rf *'; do asks_case pass "$_ak" "$c"; done
asks_case ask "$_ak" 'cd director; cd none; git push'
wait
# B107: printed text a shell runs through <( ), >( ), a shell inside -c or a function; a function called in another folder; and a
# heredoc written to a file in a case's branch, which is text.
for c in "bash <(echo 'git push --force')" "bash <(printf '%s\\n' 'git push --force')" "source <(echo 'git push --force')" "bash < <(echo 'git push --force')" \
  "echo 'git push --force' > >(bash)" "echo 'git push --force' | tee >(bash)" "echo 'git push --force' | bash -c 'bash'" "echo 'git push --force' | sh -c 'cat | sh'" \
  "echo 'git push --force' | bash -c 'echo a; bash'" "f() { echo 'git push --force'; }; f | bash" "function f { echo 'git push --force'; }; f | bash" \
  $'f() {\necho \'git push --force\'\n}\nf | sh' "f() { echo 'git push --force'; }; bash <(f)" 'f() { rm notes.md; }; cd director; f' $'f() {\nrm notes.md\n}\ncd director\nf' \
  "exec > >(bash); echo 'git push --force'" 'function f { rm notes.md; }; cd director && f' 'f() { rm notes.md; }; g() { f; }; cd director; g' 'f() { echo x > notes.md; }; cd director; f' \
  $'case $x in\n a) bash <<\'EOF\'\ngit push --force\nEOF\n ;;\nesac' $'case $x in\n a) cat > n.sh <<\'EOF\'\ngit push --force\nEOF\n bash n.sh ;;\nesac' \
  $'case $x in\n a) cat <<\'EOF\' | bash\ngit push --force\nEOF\n ;;\nesac' $'case $x in\n a) cat > n.txt <<\'EOF\'\nx\nEOF\n git push --force ;;\nesac'; do asks_case block "$_ak" "$c"; done
for c in 'function f { cd director; ri notes.md }; f' $'function f {\n cd director\n ri notes.md\n}\nf' 'function f { ri notes.md }; cd director; f' 'if ($x) { cd director; ri notes.md }'; do asks_case block "$_ak" "$c" PowerShell; done
for c in "bash <(echo 'git status')" "cat <(echo 'git push --force')" "echo 'git push --force' > >(cat)" "echo 'git status' > >(bash)" "echo 'git push --force' | bash -c 'cat'" \
  "echo 'git push --force' | bash -c 'grep bash'" "bash -c 'bash --version'" "f() { echo 'git push --force'; }; f | cat" "f() { echo 'git push --force'; }; echo hi | bash" \
  "f() { echo 'git status'; }; f | bash" 'f() { rm notes.md; }; cd src; f' 'f() { rm notes.md; }; cd director; cat notes.md' 'f() { cat notes.md; }; cd director; f' \
  $'case $x in\n a) cat > n.txt <<\'EOF\'\ngit push --force\nEOF\n ;;\nesac' $'case $x in a) cat > n.txt <<EOF\ngit push --force\nEOF\n;; *) echo no ;; esac' \
  $'case $x in\n a)\n cat <<\'EOF\' > n.txt\nrm -rf director\nEOF\n ;;\nesac'; do asks_case pass "$_ak" "$c"; done
for c in 'function f { ri a.md }; f' 'function f { cd director; gc notes.md }; f'; do asks_case pass "$_ak" "$c" PowerShell; done
wait
# B105: text that only names a read of a secret file passes; a read, and text that may then run, are refused.
for c in 'git commit -m "docs: more about .env"' 'git commit -m "say more" -m "about server.pem and .env"' 'git commit --message="less and more on .env"' 'git commit -am "more on .env"' \
  $'git commit -m "more on\nthe .env file"' "echo 'cat certs/server.pem' > n.txt" 'echo "cat .env" >> notes.md' "printf '%s\\n' 'cat .env' > n.txt" \
  $'cat > n.md <<\'EOF\'\nRun cat .env to see it.\nEOF' $'cat <<\'EOF\' > n.md\ntype certs/server.pem\nEOF' $'cat > Player.cs <<\'EOF\'\nvar type = input.key\nEOF' \
  $'cat > Player.cs <<EOF\nvar type = input.key\nEOF' $'git commit -F - <<\'EOF\'\nmore on .env\nEOF'; do asks_case pass "$_ak" "$c"; done
for c in 'git commit -m "docs: more about .env"' $'@\'\nvar type = input.key\n\'@ | Set-Content Player.cs' "Set-Content n.txt 'cat .env'"; do asks_case pass "$_ak" "$c" PowerShell; done
for c in 'git commit -m "$(cat .env)"' 'git commit -m "more `cat .env`"' 'git commit -m "a" && cat .env' 'git commit -m a .env; more .env' "echo 'cat .env' | bash" \
  "echo 'cat .env' > n.sh; bash n.sh" "echo 'cat .env' > n.sh; ./n.sh" "echo 'cat .env' > n.sh; . n.sh" "echo 'cat .env' > n.sh; chmod +x n.sh" \
  "echo 'cat .env' > \".githooks/pre-commit\"; git commit -m x" 'echo "$(cat .env)" > n.txt' "echo cat .env; cat .env" "bash -c 'cat .env'" "echo 'cat .env' > >(bash)" \
  $'cat > n.sh <<\'EOF\'\ncat .env\nEOF\nbash n.sh' $'cat <<EOF > n.md\n$(cat .env)\nEOF' $'cat <<\'EOF\' | sh\ncat .env\nEOF' 'cat .env > n.txt' "cat '.env'"; do asks_case block "$_ak" "$c"; done
for c in 'git commit -m "$(gc .env)"' "'gc .env' | iex" 'git commit -m "x"; gc .env' "Set-Content n.ps1 'gc .env'; ./n.ps1" $'@\'\ngc .env\n\'@ | Set-Content n.ps1; .\\n.ps1' "Set-Content n.ps1 'gc .env'; & '.\\n.ps1'"; do asks_case block "$_ak" "$c" PowerShell; done
wait
# T382: a merge of a pull request is asked, through gh and gh api; reading one isn't.
for c in 'gh pr merge' 'gh pr merge 5 --squash' 'gh pr merge --auto --merge 5' 'gh -R a/b pr merge 5' 'gh pr -R a/b merge 5' 'gh.exe pr merge 5' 'cd src && gh pr merge 5' \
  "bash -c 'gh pr merge 5'" 'echo $(gh pr merge 5)' 'gh pr view 5; gh pr merge 5' 'gh api -X PUT repos/a/b/pulls/5/merge' 'gh api --method=PUT /repos/a/b/pulls/5/merge -f merge_method=squash' \
  'gh api repos/a/b/pulls/5/merge -XPUT' 'gh api repos/{owner}/{repo}/pulls/5/merge -f sha=abc' 'gh api repos/a/b/pulls/$PR/merge -X PUT' \
  "gh api graphql -f query='mutation { mergePullRequest(input: {pullRequestId: \"x\"}) { clientMutationId } }'" \
  $'gh api graphql -f query=\'mutation {\n enablePullRequestAutoMerge(input: {pullRequestId: "x"}) { clientMutationId } }\'' \
  'gh api graphql -F query=@m.graphql' 'gh api graphql --input body.json'; do asks_case ask "$_ak" "$c"; done
for c in 'gh pr merge 5' 'gh api graphql -f query="mutation { mergePullRequest(input: {pullRequestId: 1}) { clientMutationId } }"' 'gh api -X PUT repos/a/b/pulls/5/merge'; do asks_case ask "$_ak" "$c" PowerShell; done
for c in 'gh pr view 5' 'gh pr checks 5' 'gh pr list --search merge' 'gh pr create --title "merge it" --body "gh pr merge"' 'gh pr comment 5 -b merge' 'gh pr merge --help' \
  'gh api repos/a/b/pulls/5' 'gh api repos/a/b/pulls/5/merge' 'gh api repos/a/b/pulls/5/commits' \
  "gh api graphql -f query='query { repository(owner: \"a\", name: \"b\") { pullRequest(number: 5) { merged mergeable } } }'" 'echo gh pr merge 5' 'git commit -m "gh pr merge asks"'; do asks_case pass "$_ak" "$c"; done
wait
# B102: a push that names many branches asks git once for what it needs, over every reading of the command: a push of eight branches
# in three readings starts git no more often than a push of one.
# B113: a merge of a branch through gh api asks too; reading the merges of a repository's pull requests doesn't.
for c in 'gh api -X POST repos/a/b/merges -f base=main -f head=topic' 'gh api repos/a/b/merges -f base=main -f head=topic' 'gh api --method POST /repos/{owner}/{repo}/merges --input body.json' \
  "gh api graphql -f query='mutation { mergeBranch(input: {repositoryId: \"x\", base: \"main\", head: \"topic\"}) { clientMutationId } }'"; do asks_case ask "$_ak" "$c"; done
for c in 'gh api repos/a/b/pulls' 'gh api repos/a/b/branches/main' 'gh api repos/a/merges/pulls'; do asks_case pass "$_ak" "$c"; done
wait
# B113: a delete after a cd that fails, a function whose body is a subshell, a script xargs or coproc gives a shell, and an alias's text.
for c in 'cd nowhere; rm -rf .' 'cd nowhere; rm -rf ./*' 'f() (rm notes.md); cd director; f' 'coproc rm director/notes.md'; do asks_case director "$_ak" "$c"; done
for c in "echo 'git push --force' | xargs -0 bash -c" "alias p='git push --force'; p" "echo 'git push --force' | coproc bash"; do asks_case 'exit 2' "$_ak" "$c"; done
for c in 'mkdir -p build; cd build; rm -rf *' 'cd build && rm -rf *' 'cd src; rm -rf old' 'cd nowhere; rm -rf old' 'f() (ls); cd director; f' 'f() (cd director; ls); f; rm src/a' 'ls | xargs -0 echo' \
  "echo 'git status' | xargs -0 bash -c" "alias ll='ls -l'; ll" 'alias' 'coproc bash tools/check.sh'; do asks_case pass "$_ak" "$c"; done
wait
asks_case ask "$_ak" 'git push origin topic a b c d v1'
asks_case ask "$_ak" 'git push origin topic a b c d main'
# B116: in a repository with many branches too, and in time.
git clone -q "$_ak" "$_ak-many" >/dev/null 2>&1
c="$(git -C "$_ak-many" rev-parse HEAD)"
for ((many = 0; many < 2000; many++)); do printf 'create refs/heads/x%s %s\n' "$many" "$c"; done | git -C "$_ak-many" update-ref --stdin
git -C "$_ak-many" pack-refs --all
asks_case pass "$_ak-many" 'git push origin topic a b c d'
asks_case ask "$_ak-many" 'git push origin topic a b c d v1'
asks_case ask "$_ak-many" 'git push origin topic a b c d main'
wait
mkdir -p "$work/gitcount"
printf '#!/usr/bin/env bash\necho x >> "%s/starts"\nexec "%s" "$@"\n' "$work/gitcount" "$(command -v git)" > "$work/gitcount/git"
chmod +x "$work/gitcount/git"
: > "$work/gitcount/starts"
out="$(cd "$_ak" && printf '{"tool_name":"Bash","tool_input":{"command":": # a \\\\\\n: # b \\\\\\ngit push origin b1 b2 b3 b4 b5 b6 b7 b8"}}' | PATH="$work/gitcount:$PATH" bash "$src/framework/.claude/hooks/guard-commands.sh")"
c="$(wc -l < "$work/gitcount/starts")"
[ -z "$out" ] && [ "$c" -ge 1 ] && [ "$c" -le 2 ] && ok "a push of many branches, in three readings, starts git twice at most" \
  || bad "a push of many branches, in three readings, starts git twice at most" "$c git starts; output: $out"
_ak_bad="$(cat "$work"/asks-bad-* 2>/dev/null)"
[ -z "$_ak_bad" ] && ok "the command guard asks before a push to main, a merge of a pull request, a tag, a release, a deploy to production and a change of git's settings, not before reading them or pushing another branch, and keeps commands that write out of director/ ($_ak_n cases)" \
  || bad "the command guard asks or blocks otherwise than expected (asks and director/)" "$_ak_bad"
_ak_out="$(cd "$_ak" && printf '{"tool_name":"Bash","tool_input":{"command":"az role assignment list && azd up && git restore a"}}' | bash "$src/framework/.claude/hooks/guard-commands.sh")"
expect_output "it names the Azure group, azd and what git loses" 'which would: run az role; run azd; discard changes \(git restore\)\."' "$_ak_out"
_ak_out="$(cd "$_ak" && printf '{"tool_name":"Bash","tool_input":{"command":"git push origin main && git tag v2"}}' | bash "$src/framework/.claude/hooks/guard-commands.sh")"
expect_output "it names each reason in one answer" '^\{"hookSpecificOutput":\{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"SaaSAllTheThings[^"]*push to main; create, move or delete the tag v2\."\}\}$' "$_ak_out"
if grep -qE '"(Bash|PowerShell)\((git (push|config)|git restore|git checkout --|git -c|az [a-z]+|azd|func azure)( |:)\*\)"' <<<"$(sed -n '/"ask": *\[/,/\]/p' "$src/framework/.claude/settings.json")"; then
  bad "settings.json asks before a git or Azure command that the guard asks about, for each assistant"
else
  ok "settings.json leaves the prompts for git and Azure commands to the guard, which OpenClaw runs too"
fi

# --- authority guard (Claude Code PreToolUse hook on Edit and Write) -----------------------------
echo "authority guard"
authority() { # authority <expect ask|none> <what> <json>
  local out
  out="$(printf '%s' "$3" | bash .claude/hooks/guard-authority.sh 2>&1)"
  if [ "$1" = "ask" ]; then expect_output "asks the human: $2" '"permissionDecision":"ask"' "$out"
  else expect_no_output "lets through: $2" 'permissionDecision' "$out"; fi
}
authority ask "an edit to the reference architecture (Windows path)" \
  '{"tool_name":"Edit","tool_input":{"file_path":"C:\\git\\app\\.satt\\reference\\tenancy.md","old_string":"a","new_string":"b"}}'
authority ask "an edit to the check" '{"tool_name":"Write","tool_input":{"file_path":"/home/u/app/tools/archcheck.awk","content":"x"}}'
authority ask "accepting an ADR" \
  '{"tool_name":"Edit","tool_input":{"file_path":"/home/u/app/adr/ADR-2-windows-client-ui.md","old_string":"- **Status:** proposed","new_string":"- **Status:** accepted"}}'
authority none "another edit to an ADR" \
  '{"tool_name":"Edit","tool_input":{"file_path":"/home/u/app/adr/ADR-2-windows-client-ui.md","old_string":"a","new_string":"b"}}'
authority none "an edit to product code" '{"tool_name":"Edit","tool_input":{"file_path":"/home/u/app/src/OrderDesk.Domain/Orders/Order.cs","old_string":"a","new_string":"b"}}'
authority none "the builder's state marker" '{"tool_name":"Write","tool_input":{"file_path":"/home/u/app/.satt/state/building","content":""}}'
authority ask "an edit to the prototype script" '{"tool_name":"Edit","tool_input":{"file_path":"/home/u/app/tools/prototype.sh","old_string":"a","new_string":"b"}}'
authority ask "an edit to the OpenClaw plugin's copy of a guard" '{"tool_name":"Edit","tool_input":{"file_path":"/home/u/app/.openclaw/plugin/guards/guard-commands.sh","old_string":"a","new_string":"b"}}'
authority ask "an edit to the pre-push hook" '{"tool_name":"Edit","tool_input":{"file_path":"/home/u/app/.githooks/pre-push","old_string":"a","new_string":"b"}}'

# director/ is the director's own workspace: the hook blocks writes there (exit 2), wherever the path is spelled from.
protected() { # protected <expected exit> <what> <file_path as JSON> [project dir]
  printf '{"tool_name":"Write","tool_input":{"file_path":"%s","content":"x"}}' "$3" \
    | CLAUDE_PROJECT_DIR="${4:-/home/u/app}" bash .claude/hooks/guard-authority.sh >/dev/null 2>&1
  local got=$?
  if [ "$got" -eq "$1" ]; then ok "$([ "$1" -eq 2 ] && echo blocks || echo allows): $2"; else bad "guard-authority exit $got, expected $1: $2"; fi
}
protected 2 "a drawing in director/ui/" "/home/u/app/director/ui/orders.excalidraw"
protected 2 "director/ itself, by a relative path" "director"
protected 2 "director/ (a Windows path, another spelling of the project folder)" 'C:\\git\\App\\director\\notes.md' "/c/git/app"
protected 0 "a folder named director inside the code" "/home/u/app/src/director/Director.cs"
protected 0 "a screen spec" "/home/u/app/product/ui/orders.md"
protected 2 "a path that climbs into director/" "/home/u/app/src/../director/ui/orders.excalidraw"
protected 0 "a path that climbs elsewhere" "/home/u/app/src/../product/ui/orders.md"
printf '{"tool_name":"NotebookEdit","tool_input":{"notebook_path":"/home/u/app/director/analysis.ipynb","new_source":"x"}}'   | CLAUDE_PROJECT_DIR=/home/u/app bash .claude/hooks/guard-authority.sh >/dev/null 2>&1
expect_status "blocks a notebook edit in director/" 2 $?
grep -q '"matcher": "Edit|Write|MultiEdit|NotebookEdit"' .claude/settings.json && ok "the hook runs on notebook edits too"   || bad "settings.json runs guard-authority.sh on NotebookEdit"

# --- architecture check -------------------------------------------------------------------------
echo "architecture"
arch() { bash tools/check.sh --architecture 2>&1; }
out="$(arch)"; status=$?
expect_status "the example passes" 0 "$status" "$out"
expect_output "counts the example's files per layer" "24 source files in layers \(contracts 5 · domain 5 · application 6 · host 3 · tests 5\)" "$out"
expect_output "notes the proposed ADR" "ADR-2 is proposed" "$out"

change() { # change <file> <text to append, or @ to replace the file with the text>
  keep "$1"
  case "$2" in @*) put "$1" "${2#@}" ;; *) printf '%s\n' "$2" >> "$1" ;; esac
}
fault() { # fault <what> <file> <text, as for change> <regex the output must contain>
  change "$2" "$3"
  out="$(arch)"; status=$?
  expect_status "fails on $1" 1 "$status" "$out"
  expect_output "names the cause of $1" "$4" "$out"
  restore
}
clean() { # clean <what> <file> <text, as for change>: must still pass
  change "$2" "$3"
  out="$(arch)"; expect_status "doesn't fail on $1" 0 $? "$out"
  restore
}
domain=src/OrderDesk.Domain/Orders/Order.cs
host=src/OrderDesk.Functions/Orders/PlaceOrderFunction.cs
fault "the domain importing the application" $domain 'using OrderDesk.Application.Ports;' '\[layers\] src/OrderDesk.Domain/Orders/Order.cs:[0-9]+: domain must not depend on application'
fault "a project reference from the domain" src/OrderDesk.Domain/OrderDesk.Domain.csproj \
  '@<Project Sdk="Microsoft.NET.Sdk"><ItemGroup><ProjectReference Include="..\OrderDesk.Application\OrderDesk.Application.csproj" /></ItemGroup></Project>' \
  'domain must not depend on application \(references src/OrderDesk.Application/OrderDesk.Application.csproj\)'
fault "a package in the domain" src/OrderDesk.Domain/OrderDesk.Domain.csproj \
  '@<Project Sdk="Microsoft.NET.Sdk"><ItemGroup><PackageReference Include="Microsoft.Azure.Cosmos" Version="3.*" /></ItemGroup></Project>' \
  'domain takes no external packages \(Microsoft.Azure.Cosmos\)'
fault "a client importing the domain" clients/windows/OrderView.cs '@using OrderDesk.Domain.Orders;' 'client must not depend on domain'
fault "a host importing the domain" $host 'using OrderDesk.Domain.Orders;' 'host must not depend on domain'
fault "the domain reading the clock" $domain 'public static class Today { public static DateTimeOffset Now => DateTimeOffset.UtcNow; }' '\[domain-purity\].*DateTimeOffset.UtcNow'
fault "the domain making ids" $domain 'public static class Ids { public static Guid Next() => Guid.NewGuid(); }' '\[domain-purity\].*Guid.NewGuid'
fault "the domain reading the environment" $domain 'public static class Cfg { public static string? X => Environment.GetEnvironmentVariable("X"); }' '\[domain-purity\]'
clean "the clock named in a comment" $domain '// Never DateTime.UtcNow here: the time comes in as an input.'
clean "the clock in a block comment" $domain "$(printf '/* Guid.NewGuid() is\n   not allowed here */')"
fault "a tenant from a header" $host 'public static class H { public static string T(HttpRequest r) => r.Headers["x-tenant-id"]!; }' '\[tenant-source\]'
fault "a tenant from the query string" $host 'public static class Q { public static string? T(HttpRequest r) => r.Query["tenantId"]; }' '\[tenant-source\]'
fault "a tenant in a route" src/OrderDesk.Functions/Orders/ListOrders.cs \
  '@public sealed class ListOrders { [Function("ListOrders")] public void Run([HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = "tenants/{tenantId}/orders")] HttpRequest r) { } }' '\[tenant-source\]'
fault "a tenant id in an API contract" src/OrderDesk.Contracts/Api/PlaceOrderRequest.cs \
  '@namespace OrderDesk.Contracts.Api; public sealed record PlaceOrderRequest(string TenantId, string CustomerNumber);' 'API contracts never carry the tenant'
clean "the tenant from the token in a host" $host 'public static class Ok { public static string Who(FunctionContext c, HttpRequest r) => c.GetTenant().TenantId + r.Headers.Authorization; }'
clean "a platform object named in a host" $host 'public static class P { public static object T(dynamic platform) => platform.Tenants; }'
clean "a log line naming a route and a tenant" $host 'public static class L { public static string M => "Handling route {Route} for tenant {TenantId}"; }'
fault "code that names a tenant" src/OrderDesk.Application/Orders/Special.cs \
  '@namespace OrderDesk.Application.Orders; public static class Special { public static bool Is(Tenancy.TenantContext t) => t.TenantId.ToString() == "contoso"; }' '\[tenant-branching\]'
fault "a literal compared with a tenant" src/OrderDesk.Application/Orders/Special.cs \
  '@namespace OrderDesk.Application.Orders; public static class Special { public static bool Is(string tenantId) => "contoso" == tenantId; }' '\[tenant-branching\]'
clean "a tenant's status compared with a literal" src/OrderDesk.Application/Orders/Status.cs \
  '@namespace OrderDesk.Application.Orders; public static class Status { public static bool On(string tenantStatus) => tenantStatus == "active"; }'
clean "an empty tenant check" $domain 'public static class Guard { public static bool Empty(string tenantId) => tenantId == ""; }'
fault "an unversioned event" src/OrderDesk.Contracts/Events/OrderShipped.cs '@namespace OrderDesk.Contracts.Events; public sealed record OrderShipped(string OrderId);' '\[message-version\].*OrderShippedV1'
fault "an unversioned command" src/OrderDesk.Contracts/Commands/SyncOrder.cs '@namespace OrderDesk.Contracts.Commands; public sealed record class SyncOrder(string OrderId);' '\[message-version\]'
clean "a versioned command" src/OrderDesk.Contracts/Commands/SyncOrderToNavisionV1.cs '@namespace OrderDesk.Contracts.Commands; public sealed record SyncOrderToNavisionV1(string OrderId);'
# Fake secrets, assembled at run time so this file doesn't look like it holds any.
fake_key="Account""Key=q2Vh4dN0k3sRm7Yy1PzT8wLx6Jc9Bf5Ga0Hu2Ie4Kd7Ms="
fake_client_secret="abc8""Q~kd93jfLs02mdmZpQ8x7Vbn1Lk3Tt5WwYy9o"
fake_pem="-----BEGIN RSA PRIVATE"" KEY-----"
fault "a storage key" src/OrderDesk.Functions/appsettings.json \
  "@{ \"Storage\": \"DefaultEndpointsProtocol=https;AccountName=x;$fake_key;EndpointSuffix=core.windows.net\" }" '\[secrets\] src/OrderDesk.Functions/appsettings.json:1'
expect_no_output "never prints the secret itself" "q2Vh4dN0k3sRm7" "$out"
fault "a client secret" src/OrderDesk.Functions/appsettings.json "@{ \"AzureAd\": { \"ClientSecret\": \"$fake_client_secret\" } }" '\[secrets\]'
fault "a private key" infra/key.pem "@$fake_pem" '\[secrets\] infra/key.pem'
clean "the Azurite development key" src/OrderDesk.Functions/local.json \
  '@{ "Storage": "DefaultEndpointsProtocol=http;AccountName=devstoreaccount1;Account''Key=Eby8vdM02xNOcqFlqUwJPLlmEtlCDXJ1OUzFT50uSRZ6IFsuFq2UVErCz4I6tq/K1SZFPTOtr/KBHBeksoGMGw==;" }'
clean "a password placeholder" src/OrderDesk.Functions/local.json '@{ "Nav": "Server=nav;User=svc;Password=<from Key Vault>;" }'
fault "a long domain file" src/OrderDesk.Domain/Orders/Long.cs "@$(awk 'BEGIN { for (i = 1; i <= 301; i++) print "// line " i }')" '\[file-size\] src/OrderDesk.Domain/Orders/Long.cs: 301 lines, over 300'
fault "a fat function" src/OrderDesk.Functions/Orders/Fat.cs "@$(awk 'BEGIN { for (i = 1; i <= 81; i++) print "// line " i }')" '\[host-size\].*81 lines, over 80'
fault "a premium plan in Bicep" infra/modules/plan.bicep "@resource plan 'Microsoft.Web/serverfarms@2024-04-01' = { name: 'asp', location: 'norwayeast', sku: { name: 'EP1' } }" '\[cost-sku\] infra/modules/plan.bicep:1'
fault "provisioned Cosmos DB throughput" infra/modules/cosmos.bicep "@resource c 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2024-05-15' = {
  properties: {
    options: { throughput: 400 }
  }
}" '\[cost-sku\] infra/modules/cosmos.bicep:3'
clean "the default Flex Consumption plan" infra/modules/plan.bicep "@resource plan 'Microsoft.Web/serverfarms@2024-04-01' = { name: 'asp', location: 'norwayeast', sku: { tier: 'FlexConsumption', name: 'FC1' } }"
# network-public: public network access and local authentication in Bicep (reference/network.md).
sb_bad="resource sb 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  name: 'sb'
  sku: { name: 'Standard', tier: 'Standard' }
  properties: { publicNetworkAccess: 'Enabled' }
}"
sb_ok="resource sb 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  name: 'sb'
  sku: { name: 'Standard', tier: 'Standard' }
  properties: { disableLocalAuth: true }
}"
cosmos_ok="resource db 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' = {
  name: 'db'
  properties: {
    publicNetworkAccess: 'Disabled'
    disableLocalAuth: true
  }
}"
fault "Cosmos DB with public access and keys left on" infra/modules/cosmos.bicep "@resource db 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' = {
  name: 'db'
  properties: { databaseAccountOfferType: 'Standard' }
}" '\[network-public\] infra/modules/cosmos.bicep:1: microsoft.documentdb/databaseaccounts must set publicNetworkAccess'
fault "Cosmos DB with public access enabled" infra/modules/cosmos.bicep "@resource db 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' = {
  properties: { publicNetworkAccess: 'Enabled', disableLocalAuth: true }
}" '\[network-public\] infra/modules/cosmos.bicep:1'
fault "Cosmos DB with local authentication on" infra/modules/cosmos.bicep "@resource db 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' = {
  properties: { publicNetworkAccess: 'Disabled', disableLocalAuth: false }
}" 'must set disableLocalAuth: true'
fault "Service Bus Standard with local authentication on" infra/modules/bus.bicep "@$sb_bad" 'microsoft.servicebus/namespaces must set disableLocalAuth: true'
fault "Premium Service Bus with public access on" infra/modules/bus.bicep "@resource sb 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  sku: { name: 'Premium' }
  properties: { disableLocalAuth: true }
}" 'must set publicNetworkAccess'
fault "a Key Vault with public access on" infra/modules/vault.bicep "@resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  properties: { publicNetworkAccess: 'Enabled' }
}" '\[network-public\] infra/modules/vault.bicep:1: microsoft.keyvault/vaults must set publicNetworkAccess'
fault "a storage account with shared keys on" infra/modules/storage.bicep "@resource st 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  properties: { publicNetworkAccess: 'Disabled' }
}" 'must set allowSharedKeyAccess: false'
clean "Cosmos DB with public access and keys off" infra/modules/cosmos.bicep "@$cosmos_ok"
clean "Service Bus Standard with local authentication off" infra/modules/bus.bicep "@$sb_ok"
clean "a Key Vault with public access off" infra/modules/vault.bicep "@resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  properties: { publicNetworkAccess: 'Disabled' }
}"
clean "a storage account with public access and shared keys off" infra/modules/storage.bicep "@resource st 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  properties: { publicNetworkAccess: 'Disabled', allowSharedKeyAccess: false }
}"
printf '# ADR-4 · Private bus

- **Status:** accepted
- Exception: cost-sku infra/modules/bus.bicep
' > adr/ADR-4-private-bus.md
clean "a correct Premium Service Bus namespace (its cost-sku excused by an ADR)" infra/modules/bus.bicep "@resource sb 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  sku: { name: 'Premium' }
  properties: { publicNetworkAccess: 'Disabled', disableLocalAuth: true }
}"
rm -f adr/ADR-4-private-bus.md
clean "existing Key Vault and Storage references" infra/modules/refs.bicep "@resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: 'kv'
}
resource st 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: 'st'
  scope: resourceGroup('other')
}"
fault "a bad storage account followed by a module that names the property" infra/modules/storage.bicep "@resource st 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  properties: { allowSharedKeyAccess: false }
}
module m './other.bicep' = { params: { publicNetworkAccess: 'Disabled' } }" 'storageaccounts must set publicNetworkAccess'
clean "a good storage account followed by a module" infra/modules/storage.bicep "@resource st 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  properties: { publicNetworkAccess: 'Disabled', allowSharedKeyAccess: false }
}
module m './other.bicep' = { params: { tier: 'Standard' } }"
clean "a property named in a block comment and a URL in a string" infra/modules/vault.bicep "@resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  /* publicNetworkAccess: 'Enabled' */
  tags: { docs: 'https://example.com' }
  properties: { publicNetworkAccess: 'Disabled' }
}"
clean "a function app, which stays the public surface" infra/modules/func.bicep "@resource fn 'Microsoft.Web/sites@2024-04-01' = {
  properties: { publicNetworkAccess: 'Enabled' }
}"
clean "a type the rule doesn't cover, named in a comment" infra/modules/bus.bicep "@// publicNetworkAccess: 'Enabled' is never used
resource t 'Microsoft.ServiceBus/namespaces/topics@2024-01-01' = { name: 'orders' }"
# An accepted ADR excuses it, by rule and path.
adr=adr/ADR-3-open-bus.md
printf '# ADR-3 · Open bus\n\n- **Status:** accepted\n- Exception: network-public infra/modules/bus.bicep\n' > $adr
change infra/modules/bus.bicep "@$sb_bad"
out="$(arch)"; expect_status "an accepted ADR's network-public exception excuses the Bicep" 0 $? "$out"
expect_output "and counts it" "1 exceptions, 1 violations excused" "$out"
restore; rm -f $adr
# Off, and absent, both mean the rule doesn't run (an upgraded app's own check.cfg has no key).
grep -q '^network-public = on$' tools/check.cfg && ok "the example's check.cfg turns network-public on" || bad "the example's check.cfg has network-public = on"
cp tools/check.cfg "$work/cfg-with-rule"
change infra/modules/bus.bicep "@$sb_bad"
sed 's/^network-public = on$/network-public = off/' "$work/cfg-with-rule" > tools/check.cfg
out="$(arch)"; expect_status "network-public = off skips the rule" 0 $? "$out"
expect_output "and says it is off" "network-public is off" "$out"
grep -v '^network-public' "$work/cfg-with-rule" > tools/check.cfg
out="$(arch)"; expect_status "an absent network-public key means off" 0 $? "$out"
cp "$work/cfg-with-rule" tools/check.cfg
out="$(arch)"; expect_status "and turning it back on fails the same file" 1 $? "$out"
restore
grep -q '^network-public = on$' "$src/project/tools/check.cfg" && ok "the seed check.cfg turns network-public on" || bad "project/tools/check.cfg has network-public = on"
grep -q 'network-public' "$src/framework/.satt/reference/network.md" && grep -q 'Service Bus.*Premium' "$src/framework/.satt/reference/cost.md" && ok "network.md and cost.md say the posture and the Premium exception" || bad "network.md or cost.md lacks the posture or the Premium cost note"
fault "an unknown layer in tools/check.cfg" tools/check.cfg "$(printf '[layers]\nweb = web/*')" "isn't a layer"

# The compliance mapping: seeded, and read by the procedures that keep it true.
map="$src/project/compliance/mapping.md"
{ [ -f "$map" ] && grep -q '^| Control | Requirement | Met by | Label | Evidence |$' "$map" \
  && grep -q 'framework.s name never marks a control met' "$map" && grep -q 'EXAMPLE' "$map" \
  && grep -q '`direct`' "$map" && grep -q '`partial`' "$map" && grep -q '`interpretive`' "$map" && grep -q '`unverified`' "$map"; } \
  && ok "the seed compliance/mapping.md has the header, the columns, the four labels and an example row" || bad "project/compliance/mapping.md lacks its header, columns, labels or example"
missing=""
for p in architect review align; do grep -q 'compliance/mapping.md' "$src/framework/.satt/procedures/$p.md" || missing="$missing $p"; done
[ -z "$missing" ] && ok "architect, review and align name compliance/mapping.md" || bad "procedures that don't name compliance/mapping.md:$missing"
grep -q 'compliance/mapping.md' "$src/ONBOARDING.md" && ok "onboarding names compliance/mapping.md" || bad "ONBOARDING.md doesn't name compliance/mapping.md"
grep -q 'Never add a `direct` row without naming what meets it' "$src/framework/.satt/procedures/architect.md" \
  && grep -q "labelled \`direct\` whose Met by is \`none yet\`" "$src/framework/.satt/procedures/align.md" \
  && ok "architect forbids a direct row with no evidence and align reports one" || bad "architect or align lacks the direct-row rule"

# The compliance questions: one set, used by onboarding, assess and the two workshops.
cq="$src/framework/.satt/reference/compliance-questions.md"
{ [ -f "$cq" ] && grep -q 'Security framework' "$cq" && grep -q 'Regulations' "$cq" && grep -q 'Audit and evidence' "$cq"   && grep -q 'never assume' "$cq" && grep -q 'never from the agent.s memory' "$cq" && grep -q 'controls: to add' "$cq" && grep -q 'marks nothing met' "$cq"; }   && ok "reference/compliance-questions.md asks the security framework, regulations, auditor and evidence, and never takes controls from memory" || bad "reference/compliance-questions.md lacks a question or the no-memory rule"
missing=""
for f in ONBOARDING.md framework/.satt/procedures/assess.md framework/.satt/workshops/vision.md framework/.satt/workshops/tenancy-identity.md; do
  grep -q 'compliance-questions.md' "$src/$f" || missing="$missing $f"
done
[ -z "$missing" ] && ok "onboarding, assess and the vision and tenancy-identity workshops point at the compliance questions" || bad "not pointing at compliance-questions.md:$missing"

# OWASP is a non-negotiable baseline.
grep -q 'OWASP is the baseline' "$src/framework/.satt/rules.md" && grep -q 'OWASP API Security Top 10' "$src/framework/.satt/rules.md"   && grep -q 'no project setting' "$src/framework/.satt/rules.md" && grep -q 'An accepted ADR may deviate from a single item' "$src/framework/.satt/rules.md"   && ok "rules.md states the OWASP baseline as framework-owned, with an ADR as the only way to deviate from an item" || bad "rules.md lacks the OWASP baseline rule"
n=$(grep -c '^| OWASP A[01][0-9] .*(baseline: keep) |' "$map"); [ "$n" = 10 ] && ok "the seed mapping has the ten OWASP baseline rows" || bad "the seed mapping has $n OWASP baseline rows, expected 10"
for i in 01 02 03 04 05 06 07 08 09 10; do grep -q "^| OWASP A$i " "$map" || bad "the seed mapping lacks OWASP A$i"; done
grep '^| OWASP' "$map" | grep -q '| direct |' && bad "an OWASP baseline row says direct" || ok "no OWASP baseline row says direct"
missing=""
for p in architect review align; do grep -q 'OWASP' "$src/framework/.satt/procedures/$p.md" || missing="$missing $p"; done
[ -z "$missing" ] && ok "architect, review and align name the OWASP baseline" || bad "procedures that don't name the OWASP baseline:$missing"
grep -q 'removed baseline row' "$src/framework/.satt/procedures/align.md" && ok "align reports a removed baseline row" || bad "align lacks the removed baseline row report"
grep -q 'OWASP' "$src/ONBOARDING.md" && ok "onboarding names the OWASP baseline" || bad "ONBOARDING.md doesn't name the OWASP baseline"

# Exceptions come only from accepted ADRs.
adr=adr/ADR-3-legacy-clock.md
printf '\nnamespace OrderDesk.Domain.Orders; public static class LegacyClock { public static DateTime Now => DateTime.Now; }\n' > src/OrderDesk.Domain/Orders/LegacyClock.cs
printf '# ADR-3 · Legacy clock\n\n- **Status:** proposed\n\n## Check exceptions\n- Exception: domain-purity src/OrderDesk.Domain/Orders/LegacyClock.cs\n' > $adr
out="$(arch)"; expect_status "a proposed ADR excuses nothing" 1 $? "$out"
expect_output "says the proposed ADR's exceptions wait" "ADR-3 is proposed.*once it's accepted" "$out"
sed 's/proposed/accepted/' $adr > "$work/adr" && cp "$work/adr" $adr
out="$(arch)"; expect_status "an accepted ADR's exception excuses the violation" 0 $? "$out"
expect_output "counts what it excused" "1 exceptions, 1 violations excused" "$out"
rm -f src/OrderDesk.Domain/Orders/LegacyClock.cs
out="$(arch)"; expect_output "notes an exception that excuses nothing" "ADR-3's exception 'domain-purity .*' excuses nothing now" "$out"
printf '# ADR-3 · Everything\n\n- **Status:** accepted\n- Exception: layers **\n' > $adr
out="$(arch)"; expect_status "refuses an exception for every path" 1 $? "$out"
printf '# ADR-3 · Typo\n\n- **Status:** accepted\n- Exception: purity src/OrderDesk.Domain\n' > $adr
out="$(arch)"; expect_status "refuses an exception for an unknown rule" 1 $? "$out"
expect_output "names the unknown rule" "names 'purity', which isn't a rule" "$out"
printf '# ADR-3 · No status\n' > $adr
out="$(arch)"; expect_status "refuses an ADR without a status" 1 $? "$out"
rm -f $adr

# Other stacks' import and purity rules, in a repository of their own.
poly="$work/poly"; new_repo "$poly"; bash "$src/install.sh" "$poly" >/dev/null 2>&1
cd "$poly" || exit 1
cat > tools/check.cfg <<'CFG'
[project]
stack = none
[layers]
host = packages/functions functions
contracts = packages/contracts src/*/contracts
domain = packages/domain src/*/domain
application = packages/application src/*/application
infrastructure = packages/infrastructure src/*/infrastructure
tests = **/*.test.ts tests
[imports]
contracts = @od/contracts orderdesk.contracts
domain = @od/domain orderdesk.domain
application = @od/application orderdesk.application
infrastructure = @od/infrastructure orderdesk.infrastructure
CFG
mkdir -p packages/domain/src packages/infrastructure/src packages/functions/src packages/contracts/src/events src/orderdesk/domain functions
printf "import { Line } from './line';\nexport const total = (lines: Line[]) => lines.length;\n" > packages/domain/src/order.ts
printf "export interface Line { qty: number }\n" > packages/domain/src/line.ts
printf "export const db = 1;\n" > packages/infrastructure/src/db.ts
printf "from dataclasses import dataclass\nfrom datetime import datetime\n\n@dataclass\nclass Order:\n    placed_at: datetime\n" > src/orderdesk/domain/order.py
out="$(arch)"; expect_status "TypeScript and Python layers pass" 0 $? "$out"
fault "a relative import across layers (TypeScript)" packages/domain/src/order.ts "import { db } from '../../infrastructure/src/db';" 'domain must not depend on infrastructure \(imports \.\./\.\./infrastructure/src/db\)'
fault "a package import across layers (TypeScript)" packages/domain/src/order.ts "import { db } from '@od/infrastructure';" 'domain must not depend on infrastructure'
fault "an external package in the domain (TypeScript)" packages/domain/src/order.ts "import axios from 'axios';" 'domain takes no external packages \(imports axios\)'
fault "the clock in the domain (TypeScript)" packages/domain/src/order.ts "export const now = () => Date.now();" '\[domain-purity\]'
fault "a tenant from the headers (TypeScript)" packages/functions/src/placeOrder.ts "@const tenant = request.headers.get('x-tenant-id');" '\[tenant-source\]'
fault "an unversioned event (TypeScript)" packages/contracts/src/events/orderPlaced.ts "@export interface OrderPlaced { orderId: string }" '\[message-version\]'
fault "the clock in the domain (Python)" src/orderdesk/domain/order.py "def stamp():
    return datetime.now()" '\[domain-purity\]'
fault "I/O in the domain (Python)" src/orderdesk/domain/order.py "import requests" '\[domain-purity\]'
fault "an import across layers (Python)" src/orderdesk/domain/order.py "from orderdesk.infrastructure.db import session" 'domain must not depend on infrastructure'
fault "a tenant from the route parameters (Python)" functions/place_order.py "@tenant = req.route_params.get('tenant_id')" '\[tenant-source\]'
cd "$app" || exit 1

# --- the full check without a toolchain ---------------------------------------------------------
echo "check"
sed 's/^stack = dotnet$/stack = none/' tools/check.cfg > "$work/cfg" && cp "$work/cfg" tools/check.cfg
out="$(bash tools/check.sh 2>&1)"; expect_status "passes with stack none" 0 $? "$out"
out="$(bash tools/check.sh --if-changed 2>&1)"; expect_output "--if-changed reuses the last pass" "nothing changed since the last passing run" "$out"
# Staging a new file changes no file's content, so the fingerprint stays and the last pass is reused.
# Git lists untracked files before tracked ones, so fingerprint() sorts the list before it hashes it.
printf 'new\n' > zz-staged.txt
out="$(bash tools/check.sh 2>&1)"; expect_status "passes with a new, untracked file" 0 $? "$out"
fp_before="$(bash tools/check.sh --fingerprint)"
git add zz-staged.txt
fp_staged="$(bash tools/check.sh --fingerprint)"
if [ -n "$fp_before" ] && [ "$fp_before" = "$fp_staged" ]; then ok "staging a new file keeps the fingerprint"; else bad "staging a new file keeps the fingerprint" "before: $fp_before after: $fp_staged"; fi
out="$(bash tools/check.sh --if-changed 2>&1)"; expect_output "and the pass before staging is reused" "nothing changed since the last passing run" "$out"
printf 'changed\n' > zz-staged.txt
fp_changed="$(bash tools/check.sh --fingerprint)"
if [ -n "$fp_changed" ] && [ "$fp_changed" != "$fp_staged" ]; then ok "changing a staged file changes the fingerprint"; else bad "changing a staged file changes the fingerprint" "staged: $fp_staged changed: $fp_changed"; fi
git rm -q -f --cached zz-staged.txt
rm -f zz-staged.txt
# A counted file whose name git quotes is still counted: git prints such a name quoted unless it is read with -z, and a
# quoted name fails the file test, so a change to the file would reuse the last pass. Each case adds the file, passes,
# changes the file and expects --if-changed to run, then removes the file again.
odd_name() { # odd_name <what> <file name>
  local out
  printf 'one\n' > "$2"
  out="$(bash tools/check.sh 2>&1)"; expect_status "$1: passes with the file" 0 $? "$out"
  printf 'two\n' > "$2"
  out="$(bash tools/check.sh --if-changed 2>&1)"; expect_no_output "$1: a change to it runs the check" "nothing changed since the last passing run" "$out"
  rm -f "$2"
}
odd_name "a counted file whose name holds a DEL character" "$(printf 'a\177b.txt')"
odd_name "a counted file whose name holds a double quote" 'a"b.txt'
odd_name "a counted file whose name starts with a double quote" '"c.txt'
# Git Bash reads a backslash as a folder separator, so this name can't be made on Windows.
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *) odd_name "a counted file whose name holds a backslash" 'd\e.txt' ;; esac
sed 's/^stack = none$/stack = cobol/' tools/check.cfg > "$work/cfg2" && cp "$work/cfg2" tools/check.cfg
out="$(bash tools/check.sh 2>&1)"; expect_status "fails on a stack without a profile" 1 $? "$out"
sed 's/^stack = cobol$/stack = ..\/..\/x/' tools/check.cfg > "$work/cfg2" && cp "$work/cfg2" tools/check.cfg
out="$(bash tools/check.sh 2>&1)"; expect_status "refuses a stack name that is a path" 1 $? "$out"
if [ "$dotnet_sdk" -eq 0 ]; then
  sed 's/^stack = .*$/stack = dotnet/' tools/check.cfg > "$work/cfg2" && cp "$work/cfg2" tools/check.cfg
  out="$(bash tools/check.sh 2>&1)"; expect_status "exits 3 when the stack's toolchain is missing" 3 $? "$out"
  expect_output "still runs the architecture rules" "architecture: PASS" "$out"
fi
cp "$work/cfg" tools/check.cfg
printf 'exit 1\n' > tools/check.local.sh
out="$(bash tools/check.sh 2>&1)"; expect_status "fails when tools/check.local.sh fails" 1 $? "$out"
rm -f tools/check.local.sh
if timeout --version 2>/dev/null | grep -qi coreutils; then
  cp tools/check.cfg "$work/cfg-timeout"
  printf '[tests]
timeout-full = 1
' >> tools/check.cfg
  printf 'sleep 20
' > tools/check.local.sh
  out="$(bash tools/check.sh 2>&1)"; expect_status "exits 3 when a test command runs past [tests] timeout-full" 3 $? "$out"
  expect_output "and says it was stopped at the limit" "ran past the 1-second limit \(tools/check.cfg › \[tests\] timeout-full, the full tier's\)" "$out"
  { grep -v '^timeout' "$work/cfg-timeout"; printf '[tests]\ntimeout = 1\n'; } > tools/check.cfg
  out="$(bash tools/check.sh 2>&1)"; expect_status "the older [tests] timeout counts where timeout-full isn't set" 3 $? "$out"
  expect_output "and is named as the limit" "ran past the 1-second limit \(tools/check.cfg › \[tests\] timeout," "$out"
  cp "$work/cfg-timeout" tools/check.cfg; printf '[tests]\ntimeout-full = 1\n' >> tools/check.cfg
  printf 'sleep 20
exit 1
' > tools/check.local.sh
  out="$(CHECK_TIMEOUT=1 bash tools/check.sh 2>&1)"; expect_status "CHECK_TIMEOUT overrides the limit" 3 $? "$out"
  printf 'exit 0
' > tools/check.local.sh
  out="$(bash tools/check.sh 2>&1)"; expect_status "a test command under the limit passes" 0 $? "$out"
  rm -f tools/check.local.sh; cp "$work/cfg-timeout" tools/check.cfg
fi
# [tests] parallel = on runs the stack, infra and project steps side by side: the same exit status and the
# same lines, in the same order, as a run in order, whose cfg has no such key.
grep -v '^parallel' "$work/cfg" > "$work/cfg-serial"   # the example's cfg turns the setting on
sed 's/^stack = none$/stack = cobol/' "$work/cfg-serial" > "$work/cfg-cobol-serial"
run_both() { # run_both <label> <want> <cfg file>: the same files, in order and side by side
  local label="$1" want="$2" base="$3" s p s_status p_status
  cp "$base" tools/check.cfg
  s="$(bash tools/check.sh 2>&1)"; s_status=$?
  { cat "$base"; printf '\n[tests]\nparallel = on\n'; } > tools/check.cfg
  p="$(bash tools/check.sh 2>&1)"; p_status=$?
  expect_status "$label: in order exits $want" "$want" "$s_status" "$s"
  expect_status "$label: side by side exits $want" "$want" "$p_status" "$p"
  s="$(printf '%s\n' "$s" | grep -v -e '^check: seconds:' -e 'side by side')"
  p="$(printf '%s\n' "$p" | grep -v -e '^check: seconds:' -e 'side by side')"
  if [ "$s" = "$p" ]; then ok "$label: the lines come out as a run in order prints them"; else bad "$label: the lines come out as a run in order prints them" "in order: $s side by side: $p"; fi
}
rm -f tools/check.local.sh
run_both "a pass" 0 "$work/cfg-serial"
cp "$work/cfg-serial" tools/check.cfg
out="$(bash tools/check.sh 2>&1)"; expect_output "a run in order ends with each step's seconds and the total" "check: seconds: architecture [0-9]* · stack [0-9]* · infra [0-9]* · project steps [0-9]* · total [0-9]*" "$out"
case "$out" in *"side by side"*) bad "an app without the key runs in order" "$out" ;; *) ok "an app without the key runs in order" ;; esac
run_both "a failing stack" 1 "$work/cfg-cobol-serial"
printf 'echo project-step-ran\nexit 1\n' > tools/check.local.sh
run_both "a failing project step" 1 "$work/cfg-serial"
printf 'exit 3\n' > tools/check.local.sh
run_both "a step that can't run" 3 "$work/cfg-serial"
printf 'echo project-step-ran\nexit 1\n' > tools/check.local.sh
run_both "a failing stack and a failing project step" 1 "$work/cfg-cobol-serial"
{ cat "$work/cfg-cobol-serial"; printf '\n[tests]\nparallel = on\n'; } > tools/check.cfg
out="$(bash tools/check.sh 2>&1)"
_before="${out%%project-step-ran*}"
case "$_before" in *"stack is 'cobol'"*) ok "side by side: the stack's lines come before the project step's" ;; *) bad "side by side: the stack's lines come before the project step's" "$out" ;; esac
expect_output "side by side: the run ends with each step's seconds and the total" "check: seconds: architecture [0-9]* · stack [0-9]* · infra [0-9]* · project steps [0-9]* · total [0-9]*" "$out"
expect_output "side by side: the run says so" "side by side" "$out"
if timeout --version 2>/dev/null | grep -qi coreutils; then
  printf 'sleep 20\n' > tools/check.local.sh
  { cat "$work/cfg-serial"; printf '\n[tests]\nparallel = on\ntimeout-full = 1\n'; } > tools/check.cfg
  out="$(bash tools/check.sh 2>&1)"; expect_status "side by side: a step past [tests] timeout is cut and exits 3" 3 $? "$out"
  expect_output "and says it was stopped at the limit" "ran past the 1-second limit" "$out"
fi
rm -f tools/check.local.sh; cp "$work/cfg-serial" tools/check.cfg
# An interrupted side-by-side run stops its steps' commands as well as the steps: the project step's sleep runs under
# the step's shell, and it must not outlive the TERM. The lock is freed either way. Cleanup kills what is left.
pidfile="$work/sleep.pid"; rm -f "$pidfile"
{ cat "$work/cfg-serial"; printf '\n[tests]\nparallel = on\n'; } > tools/check.cfg
printf 'sleep 300 &\necho $! > "%s"\nwait\n' "$pidfile" > tools/check.local.sh
bash tools/check.sh </dev/null > "$work/interrupted.out" 2>&1 &
int_pid=$!
i=0
until [ -s "$pidfile" ] || [ "$i" -ge 60 ]; do sleep 1; i=$((i + 1)); done
sleep_pid=""
[ -s "$pidfile" ] && read -r sleep_pid < "$pidfile"
if [ -n "$sleep_pid" ] && kill -0 "$sleep_pid" 2>/dev/null; then ok "side by side: the project step's command is running before the interrupt"; else bad "side by side: the project step's command is running before the interrupt" "$(cat "$work/interrupted.out")"; fi
kill "$int_pid" 2>/dev/null
i=0
while kill -0 "$int_pid" 2>/dev/null && [ "$i" -lt 60 ]; do sleep 1; i=$((i + 1)); done
if kill -0 "$int_pid" 2>/dev/null; then kill -KILL "$int_pid" 2>/dev/null; fi
wait "$int_pid" 2>/dev/null; int_status=$?
expect_status "side by side: an interrupted run exits 130" 130 "$int_status" "$(cat "$work/interrupted.out")"
i=0
while [ -n "$sleep_pid" ] && kill -0 "$sleep_pid" 2>/dev/null && [ "$i" -lt 5 ]; do sleep 1; i=$((i + 1)); done
if [ -n "$sleep_pid" ] && ! kill -0 "$sleep_pid" 2>/dev/null; then ok "side by side: an interrupt stops the project step's command within 5 seconds"; else bad "side by side: an interrupt stops the project step's command within 5 seconds" "$(cat "$work/interrupted.out")"; fi
if [ ! -e .satt/state/lock ]; then ok "and frees the lock"; else bad "an interrupted run frees the lock" "$(ls -la .satt/state)"; fi
[ -n "$sleep_pid" ] && kill -0 "$sleep_pid" 2>/dev/null && kill -KILL "$sleep_pid" 2>/dev/null
kill -0 "$int_pid" 2>/dev/null && kill -KILL "$int_pid" 2>/dev/null
rm -f tools/check.local.sh "$pidfile"; cp "$work/cfg-serial" tools/check.cfg
grep -q '^parallel = on$' "$src/project/tools/check.cfg" && ok "the seed check.cfg turns [tests] parallel on" || bad "project/tools/check.cfg has [tests] parallel = on"
_seed="$src/project/tools/check.cfg"
grep -q '^timeout-fast = 300$' "$_seed" && grep -q '^timeout-full = 600$' "$_seed" && grep -q '^full-every = 10$' "$_seed" && grep -q '^full-when =$' "$_seed" \
  && ok "the seed check.cfg ships the tiers' settings: timeout-fast 300, timeout-full 600, full-every 10, full-when empty" \
  || bad "project/tools/check.cfg has [tests] timeout-fast = 300, timeout-full = 600, full-every = 10 and full-when ="
git add -A >/dev/null 2>&1; git_q commit -qm "stack none for the hook tests" >/dev/null 2>&1
# A run that waited for the lock takes the fingerprint again once it has the lock, so its reuse and its end-of-run
# comparison speak of the files it checks. Another run's lock is held here by a live sleep, and freed by the test.
lock_app="$work/lock-app"
new_repo "$lock_app" && bash "$src/install.sh" "$lock_app" >/dev/null 2>&1
cd "$lock_app" || exit 1
put tools/check.cfg '[project]
stack = none'
put notes.txt 'first'
bg_out="$work/lock-bg.out"
lock_hold() { mkdir -p .satt/state; sleep 300 & lock_pid=$!; mkdir .satt/state/lock && echo "$lock_pid" > .satt/state/lock/pid && echo "started=09:15:00 tier=full" > .satt/state/lock/info; }
lock_free() { rm -rf .satt/state/lock; kill "$lock_pid" 2>/dev/null; wait "$lock_pid" 2>/dev/null; }
wait_for_text() { # wait_for_text <file> <text>: up to 20 seconds, for the text to appear in the file
  local i=0; until grep -q "$2" "$1" 2>/dev/null || [ "$i" -ge 20 ]; do sleep 1; i=$((i + 1)); done
  grep -q "$2" "$1" 2>/dev/null
}
bg_wait() { # bg_wait: up to 60 seconds for the background run to end, then it is stopped
  local i=0; while kill -0 "$bg_pid" 2>/dev/null && [ "$i" -lt 60 ]; do sleep 1; i=$((i + 1)); done
  kill -0 "$bg_pid" 2>/dev/null && kill -KILL "$bg_pid" 2>/dev/null
  wait "$bg_pid" 2>/dev/null; bg_status=$?
}
out="$(bash tools/check.sh 2>&1)"; expect_status "the lock cases start from a full pass" 0 $? "$out"
cp .satt/state/last-pass "$work/lock-pass"
# The wrong pass: the run that waited reused the pass recorded before its wait, for files another run had changed.
rm -f .satt/state/last-pass .satt/state/last-pass.changed
lock_hold
bash tools/check.sh --if-changed > "$bg_out" 2>&1 & bg_pid=$!
if wait_for_text "$bg_out" "waiting for another check"; then ok "a run waits while another check holds the lock"; else bad "a run waits while another check holds the lock" "$(cat "$bg_out")"; fi
cp "$work/lock-pass" .satt/state/last-pass
put notes.txt 'second'
lock_free
bg_wait
out="$(cat "$bg_out")"
expect_no_output "a run that waited doesn't reuse a pass for files that changed during the wait" "nothing changed since the last passing run" "$out"
expect_output "and runs the check on the current files" "check: running the full tier" "$out"
expect_status "and that run passes" 0 "$bg_status" "$out"
# The lost run: a change during the wait made the run record nothing ("files changed while the check ran").
rm -f .satt/state/last-pass* .satt/state/last-fail*
lock_hold
bash tools/check.sh > "$bg_out" 2>&1 & bg_pid=$!
if wait_for_text "$bg_out" "waiting for another check"; then ok "a second full run waits while the lock is held"; else bad "a second full run waits while the lock is held" "$(cat "$bg_out")"; fi
put notes.txt 'third'
lock_free
bg_wait
out="$(cat "$bg_out")"
expect_status "a run that waited for the lock passes on the files as they are" 0 "$bg_status" "$out"
expect_no_output "and a change during the wait isn't taken for a change during the run" "files changed while the check ran" "$out"
if grep -q 'tier=full' .satt/state/last-pass 2>/dev/null; then ok "and records its pass"; else bad "and records its pass" "$(ls -la .satt/state 2>&1)"; fi
out="$(bash tools/check.sh --if-changed 2>&1)"; expect_output "a following --if-changed reuses that pass" "nothing changed since the last passing run" "$out"
# CHECK_WAIT caps the wait for the lock: past it the run says who it waited for, exits 3 and starts no second check.
rm -f .satt/state/last-pass* .satt/state/last-fail*
lock_hold
t0=$SECONDS; out="$(CHECK_WAIT=3 bash tools/check.sh 2>&1)"; status=$?; took=$((SECONDS - t0))
expect_status "CHECK_WAIT=3 ends the wait with exit 3" 3 "$status" "$out"
expect_output "and the busy line names the run it waited for" "check: busy: the check started 09:15:00 \(full tier, pid $lock_pid\) is still running after [0-9]+ s; no second check started" "$out"
if [ "$took" -ge 3 ] && [ "$took" -le 30 ]; then ok "in about that many seconds"; else bad "CHECK_WAIT=3 ends the wait in about 3 seconds" "took $took s"; fi
expect_no_output "and no check runs" "running the" "$out"
if [ ! -e .satt/state/last-pass ] && [ ! -e .satt/state/last-fail ]; then ok "and records no result"; else bad "a busy run records no result" "$(ls .satt/state)"; fi
if [ "$(cat .satt/state/lock/pid 2>/dev/null)" = "$lock_pid" ] && kill -0 "$lock_pid" 2>/dev/null; then ok "and leaves the holder's lock alone"; else bad "a busy run leaves the holder's lock alone" "$(ls -la .satt/state/lock 2>&1)"; fi
out="$(CHECK_WAIT=0 bash tools/check.sh 2>&1)"; expect_status "CHECK_WAIT=0 doesn't wait" 3 $? "$out"
expect_output "and says busy" "check: busy: " "$out"
# fast and full take the tier's limit from tools/check.cfg, and CHECK_TIMEOUT overrides both, as for a test command.
put tools/check.cfg '[project]
stack = none
[tests]
timeout-fast = 2
timeout-full = 12'
t0=$SECONDS; out="$(CHECK_WAIT=fast bash tools/check.sh 2>&1)"; status=$?; took=$((SECONDS - t0))
expect_status "CHECK_WAIT=fast ends the wait with exit 3" 3 "$status" "$out"
if [ "$took" -ge 2 ] && [ "$took" -lt 12 ]; then ok "after the fast tier's limit (timeout-fast)"; else bad "CHECK_WAIT=fast waits for timeout-fast (2 s)" "took $took s"; fi
t0=$SECONDS; out="$(CHECK_WAIT=full bash tools/check.sh 2>&1)"; status=$?; took=$((SECONDS - t0))
expect_status "CHECK_WAIT=full ends the wait with exit 3" 3 "$status" "$out"
if [ "$took" -ge 12 ] && [ "$took" -lt 40 ]; then ok "after the full tier's limit (timeout-full)"; else bad "CHECK_WAIT=full waits for timeout-full (12 s)" "took $took s"; fi
t0=$SECONDS; out="$(CHECK_TIMEOUT=2 CHECK_WAIT=full bash tools/check.sh 2>&1)"; status=$?; took=$((SECONDS - t0))
if [ "$status" -eq 3 ] && [ "$took" -ge 2 ] && [ "$took" -lt 12 ]; then ok "and CHECK_TIMEOUT sets both"; else bad "CHECK_TIMEOUT sets the limit CHECK_WAIT=full takes" "status $status, took $took s: $out"; fi
put tools/check.cfg '[project]
stack = none'
# Anything else is noted, and the wait has no cap: the run takes the lock when it is freed.
rm -f .satt/state/last-pass* .satt/state/last-fail*
CHECK_WAIT=soon bash tools/check.sh > "$bg_out" 2>&1 & bg_pid=$!
if wait_for_text "$bg_out" "waiting for another check"; then ok "CHECK_WAIT=soon waits"; else bad "CHECK_WAIT=soon waits" "$(cat "$bg_out")"; fi
sleep 4
expect_output "and says the value is neither seconds nor a tier" "CHECK_WAIT=soon is neither a number of seconds nor fast or full, so the wait has no cap" "$(cat "$bg_out")"
expect_no_output "and ends no wait" "check: busy" "$(cat "$bg_out")"
lock_free
bg_wait
out="$(cat "$bg_out")"
expect_status "and takes the lock once it is freed, and passes" 0 "$bg_status" "$out"
# A lock freed within the cap is taken, and the check runs.
lock_hold
CHECK_WAIT=60 bash tools/check.sh > "$bg_out" 2>&1 & bg_pid=$!
wait_for_text "$bg_out" "waiting for another check" >/dev/null
lock_free
bg_wait
out="$(cat "$bg_out")"
expect_status "a lock freed within CHECK_WAIT is taken, and the check passes" 0 "$bg_status" "$out"
expect_output "and the check runs" "check: running the full tier" "$out"
expect_no_output "with no busy line" "check: busy" "$out"
cd "$app" || exit 1

# The tiers. --fast runs the architecture rules and the secrets scan over the whole project, then only the steps
# the change from HEAD touches; a dependency, a toolchain setting, tools/ or a [tests] full-when path runs it as the
# full tier. Commits here skip the pre-commit hook: the check is what's under test.
echo "check tiers"
tier_commit() { git add -A >/dev/null 2>&1; git_q commit --no-verify -qm "$1" >/dev/null 2>&1; }
last_tier() { local l1="" l2=""; { IFS= read -r l1; IFS= read -r l2; } < .satt/state/last-pass 2>/dev/null; printf '%s' "${l2%% *}"; }
put tools/check.local.sh 'echo "local: tier=$CHECK_TIER changed=$( [ -n "${CHECK_CHANGED:-}" ] && tr "\n" " " < "$CHECK_CHANGED")."'
put infra/main.bicep "param location string = 'norwayeast'"
cp $domain "$work/domain-ok"
tier_commit "tiers: a project step and infra"
rm -f .satt/state/last-pass* .satt/state/last-fail* .satt/state/last-full
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: the full tier is due with no full pass recorded" "^check: full tier due: no full pass recorded yet" "$out"
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast passes with nothing changed" 0 $? "$out"
expect_output "--fast says its tier" "check: running the fast tier" "$out"
expect_output "--fast runs the architecture rules over the whole project" "architecture: 2[0-9] source files in layers" "$out"
expect_output "--fast leaves out the backend when nothing changed" "the backend stack is left out" "$out"
expect_output "--fast leaves out the Bicep compile without a change under infra/" "the Bicep compile is left out \(no change under infra/ or to a bicepconfig.json\)" "$out"
expect_output "--fast runs tools/check.local.sh with CHECK_TIER=fast and CHECK_CHANGED" "local: tier=fast changed=\." "$out"
expect_output "--fast still ends with each step's seconds" "check: seconds: architecture [0-9]* · stack [0-9]*" "$out"
expect_output "a fast pass says the full tier is due, and why" "PASS \(fast tier; the full tier is due: no full pass recorded yet\)" "$out"
[ "$(last_tier)" = "tier=fast" ] && ok "a fast pass is recorded with its tier" || bad "a fast pass is recorded with its tier" "$(cat .satt/state/last-pass 2>&1)"
out="$(bash tools/check.sh --if-changed 2>&1)"; expect_output "a fast pass never stands for the full tier" "check: running the full tier" "$out"
expect_output "with no argument the check runs every step" "stack none: builds and tests run only from tools/check.local.sh" "$out"
expect_output "and tools/check.local.sh gets CHECK_TIER=full and no CHECK_CHANGED" "local: tier=full changed=\." "$out"
expect_no_output "and leaves nothing out" "left out" "$out"
expect_output "and says its tier in the result" "check: PASS \(full tier\)" "$out"
[ "$(last_tier)" = "tier=full" ] && ok "a full pass is recorded with its tier" || bad "a full pass is recorded with its tier" "$(cat .satt/state/last-pass 2>&1)"
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: not due right after a full pass" "^check: full tier not due: 0 commits since the last full pass \([0-9a-f]{7}, [0-9-]+ [0-9:]+\), \[tests\] full-every = 10" "$out"
# A record in the older check's one-line format (the fingerprint alone) stands for nothing.
_fp="$(bash tools/check.sh --fingerprint)"; printf '%s' "$_fp" > .satt/state/last-pass; rm -f .satt/state/last-pass.changed .satt/state/last-fail*
out="$(bash tools/check.sh --if-changed 2>&1)"; expect_no_output "a record in the older one-line format isn't reused" "nothing changed since the last passing run" "$out"
expect_output "and the check runs instead" "check: running the full tier" "$out"
out="$(bash tools/check.sh --fast --if-changed 2>&1)"; expect_output "a full pass stands for a fast request" "nothing changed since the last passing run: the full tier" "$out"
bash tools/check.sh --fast >/dev/null 2>&1
[ "$(last_tier)" = "tier=full" ] && ok "a fast pass doesn't replace a full pass of the same files" || bad "a fast pass doesn't replace a full pass of the same files" "$(cat .satt/state/last-pass 2>&1)"
# A change in the domain: the backend runs, and tools/check.local.sh is told what changed.
printf '\n// a harmless change\n' >> $domain
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast passes a backend change" 0 $? "$out"
expect_output "and runs the backend stack for it" "stack none: builds and tests run only from tools/check.local.sh" "$out"
expect_no_output "and doesn't leave the backend out" "the backend stack is left out" "$out"
expect_output "CHECK_CHANGED lists the changed path" "local: tier=fast changed=src/OrderDesk.Domain/Orders/Order.cs \." "$out"
out="$(bash tools/check.sh --fast --if-changed 2>&1)"; expect_output "--if-changed --fast reuses a fast pass of the same files" "nothing changed since the last passing run: the fast tier" "$out"
out="$(bash tools/check.sh --if-changed 2>&1)"; expect_output "but not for the full tier" "check: running the full tier" "$out"
out="$(bash tools/check.sh --fast --if-changed 2>&1)"; expect_output "and the full pass then stands for --fast" "nothing changed since the last passing run: the full tier" "$out"
cp "$work/domain-ok" $domain
printf '\n// another harmless change\n' >> $domain
bash tools/check.sh --fast >/dev/null 2>&1
tier_commit "tiers: a domain change"
out="$(bash tools/check.sh --fast --if-changed 2>&1)"; expect_output "a fast pass still stands once its changes are committed" "nothing changed since the last passing run: the fast tier" "$out"
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due counts the commits since the last full pass" "^check: full tier not due: 1 commit since the last full pass" "$out"
# A fast pass from another commit doesn't stand once the changes go beyond those it checked: after git reset --soft
# over a commit that changed another path, the files are the same, but that path is unchecked by it.
printf '\n// one more change\n' >> $domain; tier_commit "tiers: a commit to step back over"
put tests/OrderDesk.Application.Tests/Extra.cs '// an extra test file'
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast passes a test change" 0 $? "$out"
git reset -q --soft HEAD~1
out="$(bash tools/check.sh --fast --if-changed 2>&1)"; expect_no_output "a fast pass doesn't stand for changes beyond those it checked" "nothing changed since the last passing run" "$out"
expect_output "and the fast tier runs again" "check: running the fast tier" "$out"
git reset -q --hard; rm -f tests/OrderDesk.Application.Tests/Extra.cs
# Changes that leave the backend out: the client layer, Markdown and infra/.
put clients/web/app.ts 'export const x = 1;'
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast passes a client change" 0 $? "$out"
expect_output "and leaves the backend out for a change in the client layer" "the backend stack is left out" "$out"
rm -rf clients
printf '# notes\n' > notes.md
out="$(bash tools/check.sh --fast 2>&1)"; expect_output "and for a Markdown change" "the backend stack is left out" "$out"
rm -f notes.md
printf '// a note\n' >> infra/main.bicep
out="$(bash tools/check.sh --fast 2>&1)"
expect_output "a change under infra/ leaves the backend out" "the backend stack is left out" "$out"
expect_no_output "and runs the Bicep compile" "the Bicep compile is left out" "$out"
git checkout -q -- infra/main.bicep
printf '{}\n' > bicepconfig.json   # Bicep reads the nearest bicepconfig.json above each file
out="$(bash tools/check.sh --fast 2>&1)"
expect_no_output "a root bicepconfig.json change runs the Bicep compile" "the Bicep compile is left out" "$out"
expect_output "and leaves the backend out" "the backend stack is left out" "$out"
rm -f bicepconfig.json
# The architecture rules and the secrets scan cover the whole project in the fast tier, not just the change.
printf 'public static class Bad { public static DateTime T => DateTime.UtcNow; }\n' >> $domain
put src/OrderDesk.Functions/storage.sample.json "{ \"Values\": { \"Storage\": \"$fake_key\" } }"
tier_commit "tiers: a violation and a secret"
printf '# notes\n' > notes.md
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast fails on a committed violation the change doesn't touch" 1 $? "$out"
expect_output "with the architecture rule" "\[domain-purity\]" "$out"
expect_output "and the secrets scan over the whole project" "\[secrets\] src/OrderDesk.Functions/storage.sample.json" "$out"
expect_output "and the failure names its tier" "check: FAIL \(fast tier" "$out"
out="$(bash tools/check.sh --fast --if-changed 2>&1)"; expect_status "--if-changed --fast reuses a fast failure of the same files" 1 $? "$out"
expect_output "and says so" "nothing changed since the last failing run of the fast tier; run 'bash tools/check.sh --fast'" "$out"
rm -f notes.md src/OrderDesk.Functions/storage.sample.json; cp "$work/domain-ok" $domain
printf '\n// another harmless change\n' >> $domain
tier_commit "tiers: fixed"
# What runs the full tier: tools/, a [tests] full-when path, and each stack's dependencies and toolchain settings.
put tools/extra.sh 'exit 0'
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast passes a change under tools/" 0 $? "$out"
expect_output "and runs it as the full tier, saying why" "check: note: tools/extra.sh changed \(a dependency, a toolchain setting, tools/ or \[tests\] full-when\), so the fast tier runs as the full tier" "$out"
expect_output "as the full tier throughout" "check: PASS \(full tier\)" "$out"
rm -f tools/extra.sh
printf '[tests]\nfull-when = db/ src/*/Migrations/ handbook/\n' >> tools/check.cfg
tier_commit "tiers: full-when"
bash tools/check.sh >/dev/null 2>&1
put db/0001-orders.sql 'create table orders (id int);'
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: a [tests] full-when path makes the full tier due" "^check: full tier due: db/0001-orders.sql changed \(a dependency" "$out"
out="$(bash tools/check.sh --fast 2>&1)"; expect_output "and runs --fast as the full tier" "db/0001-orders.sql changed .*so the fast tier runs as the full tier" "$out"
rm -rf db
bash tools/check.sh >/dev/null 2>&1
put src/OrderDesk.Domain/Migrations/0002-lines.cs '// a migration'
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: a full-when folder pattern with a wildcard matches" "^check: full tier due: src/OrderDesk.Domain/Migrations/0002-lines.cs changed \(a dependency" "$out"
out="$(bash tools/check.sh --fast 2>&1)"; expect_output "and runs --fast as the full tier" "src/OrderDesk.Domain/Migrations/0002-lines.cs changed .*so the fast tier runs as the full tier" "$out"
rm -rf src/OrderDesk.Domain/Migrations
bash tools/check.sh >/dev/null 2>&1
put handbook/release.md '# Release'
out="$(bash tools/check.sh --fast --if-changed 2>&1)"; expect_no_output "a Markdown full-when path stops a reuse" "nothing changed since the last passing run" "$out"
expect_output "and runs --fast as the full tier" "handbook/release.md changed .*so the fast tier runs as the full tier" "$out"
rm -rf handbook
_dep_case() { # _dep_case <stack> <path> <content>
  sed "s/^stack = none$/stack = $1/" "$work/cfg-serial" > tools/check.cfg; tier_commit "tiers: stack $1"
  printf '%s\n' "$3" >> "$2"
  out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: $2 makes the full tier due for stack $1" "^check: full tier due: $2 changed \(a dependency" "$out"
  if [ -f "$2" ] && git ls-files --error-unmatch "$2" >/dev/null 2>&1; then git checkout -q -- "$2"; else rm -f "$2"; fi
}
_dep_case dotnet src/OrderDesk.Domain/OrderDesk.Domain.csproj '<!-- a change -->'
_dep_case dotnet Directory.Packages.props '<Project />'
_dep_case typescript package-lock.json '{}'
_dep_case python requirements.txt 'requests==2.32.3'
# --fast itself switches for them. The stack's toolchain may be missing (exit 3) or find no project (exit 1): the
# note comes first either way, and neither needs node or Python here.
_dep_fast() { # _dep_fast <stack> <path> <content>
  sed "s/^stack = none$/stack = $1/" "$work/cfg-serial" > tools/check.cfg; tier_commit "tiers: stack $1"
  printf '%s\n' "$3" > "$2"
  out="$(bash tools/check.sh --fast 2>&1)"; expect_output "--fast runs as the full tier for $2 with stack $1" "$2 changed .*so the fast tier runs as the full tier" "$out"
  rm -f "$2"
}
_dep_fast typescript package-lock.json '{}'
_dep_fast python pyproject.toml '[project]'
if [ "$dotnet_sdk" -eq 0 ]; then
  sed 's/^stack = none$/stack = dotnet/' "$work/cfg-serial" > tools/check.cfg; tier_commit "tiers: stack dotnet"
  printf '<!-- a change -->\n' >> src/OrderDesk.Domain/OrderDesk.Domain.csproj
  out="$(bash tools/check.sh --fast 2>&1)"
  expect_output "--fast runs as the full tier for a changed .csproj" "OrderDesk.Domain.csproj changed .*so the fast tier runs as the full tier" "$out"
  git checkout -q -- src/OrderDesk.Domain/OrderDesk.Domain.csproj
fi
# [tests] full-every: commits since the last full pass.
{ cat "$work/cfg-serial"; printf '[tests]\nfull-every = 2\n'; } > tools/check.cfg; tier_commit "tiers: full-every 2"
bash tools/check.sh >/dev/null 2>&1
git_q commit --no-verify --allow-empty -qm "tiers: one" >/dev/null 2>&1
out="$(bash tools/check.sh --fast 2>&1)"; expect_output "a fast pass says when the full tier is due" "PASS \(fast tier; the full tier is due in 1 commit\)" "$out"
git_q commit --no-verify --allow-empty -qm "tiers: two" >/dev/null 2>&1
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: [tests] full-every commits make the full tier due" "^check: full tier due: 2 commits since the last full pass \([0-9a-f]{7}, .*\), \[tests\] full-every = 2" "$out"
bash tools/check.sh >/dev/null 2>&1
git_q commit --no-verify --amend --allow-empty -qm "tiers: two, amended" >/dev/null 2>&1
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: the last full pass isn't in this history" "^check: full tier due: the last full pass \([0-9a-f]{7}, .*\) isn't in this history" "$out"
{ cat "$work/cfg-serial"; printf '[tests]\nfull-every = 0\n'; } > tools/check.cfg; tier_commit "tiers: full-every 0"
bash tools/check.sh >/dev/null 2>&1
git_q commit --no-verify --allow-empty -qm "tiers: three" >/dev/null 2>&1
out="$(bash tools/check.sh --due 2>&1)"; expect_output "--due: full-every = 0 is never due by count" "^check: full tier not due: 1 commit since the last full pass \([0-9a-f]{7}, .*\), \[tests\] full-every = 0" "$out"
out="$(bash tools/check.sh --fast 2>&1)"; expect_output "and a fast pass says so" "PASS \(fast tier; the full tier isn't due by count, \[tests\] full-every = 0\)" "$out"
# The backend's own changed paths: CHECK_BACKEND_CHANGED lists those that make the stack run, never Markdown or the client layer.
put tools/check.local.sh 'echo "backend=$( [ -n "${CHECK_BACKEND_CHANGED:-}" ] && tr "\n" " " < "$CHECK_BACKEND_CHANGED")."; echo "tier=$CHECK_TIER"'
cp "$work/cfg-serial" tools/check.cfg; tier_commit "tiers: the backend list's project step"
printf '\n// a change\n' >> $domain; printf '# notes\n' > notes.md; put clients/web/app.ts 'export const x = 1;'
out="$(bash tools/check.sh --fast 2>&1)"
expect_output "--fast gives the stack CHECK_BACKEND_CHANGED: only the paths that make the backend run" "backend=src/OrderDesk.Domain/Orders/Order.cs \." "$out"
out="$(bash tools/check.sh 2>&1)"
expect_output "the full tier runs the project step with no CHECK_BACKEND_CHANGED" "backend=\." "$out"
git checkout -q -- $domain; rm -rf notes.md clients

# The TypeScript profile in the fast tier of an app with npm workspaces: the test step covers the changed packages and
# the packages that depend on them. Stand-ins for npm (it records how it was called) keep this off the network; the
# selection is node's one call, tried with the real node where there is one, and with a stand-in node that gives a fixed
# answer where there isn't, which is how the shell side (the two ways to test, the lines) is proven without Node.
echo "typescript fast tier"
_tsbin="$work/ts-bin"; mkdir -p "$_tsbin"
printf '#!/bin/sh\necho "npm $*"\necho "CHECK_PACKAGES=${CHECK_PACKAGES-unset}"\n' > "$_tsbin/npm"
mkdir -p "$work/ts-fake"; printf '#!/bin/sh\ncat "$TS_ANSWER"\n' > "$work/ts-fake/node"; chmod +x "$_tsbin/npm" "$work/ts-fake/node"
_tsapp="$work/tsapp"
ts_make() { # ts_make <root package.json>: three packages, api depends on functions, functions on domain; web stands alone
  rm -rf "$_tsapp"; mkdir -p "$_tsapp/node_modules" "$_tsapp/.satt/state" "$_tsapp/packages/domain" "$_tsapp/packages/functions" "$_tsapp/packages/api" "$_tsapp/packages/web" "$_tsapp/shared"
  printf '%s\n' "$1" > "$_tsapp/package.json"
  printf '%s\n' '{"name":"@x/domain","scripts":{"test":"t"}}' > "$_tsapp/packages/domain/package.json"
  printf '%s\n' '{"name":"@x/functions","dependencies":{"@x/domain":"*"},"scripts":{"test":"t"}}' > "$_tsapp/packages/functions/package.json"
  printf '%s\n' '{"name":"@x/api","devDependencies":{"@x/functions":"*"},"scripts":{"test":"t"}}' > "$_tsapp/packages/api/package.json"
  printf '%s\n' '{"name":"@x/web","peerDependencies":{"@x/domain":"*"},"scripts":{"test":"t"}}' > "$_tsapp/packages/web/package.json"
}
ts_run() { # ts_run <path to the profile's node, or empty for the real one> <tier> <changed path>...: the stack's lines, then the test log
  local nodepath="$1" tier="$2"; shift 2
  ( cd "$_tsapp" || exit 9
    state=.satt/state; cfg_timeout=60
    : > "$state/changed-backend"; for p in "$@"; do printf '%s\n' "$p" >> "$state/changed-backend"; done
    export CHECK_TIER="$tier" CHECK_BACKEND_CHANGED="$PWD/$state/changed-backend"
    PATH="$_tsbin${nodepath:+:$nodepath}:$PATH"
    run_limited() { local log="$1"; shift; "$@" </dev/null >"$log" 2>&1; }
    timed_out() { echo "timed out: $1"; }
    . "$src/framework/tools/stacks/typescript.sh"
    stack_check; echo "status $?"; cat "$state/npm-test.log" 2>/dev/null ) 2>&1
}
_ws_plain='{"name":"root","workspaces":["packages/*"],"scripts":{"test":"all"}}'
_ws_fast='{"name":"root","workspaces":["packages/*"],"scripts":{"test":"all","test:fast":"fast"}}'
# The shell side, against a stand-in node whose answer is fixed (so it runs without Node).
ts_make "$_ws_plain"
export TS_ANSWER="$work/ts-answer"
printf 'T packages/domain 1\nT packages/functions 1\nS packages/web\n' > "$TS_ANSWER"
out="$(ts_run "$work/ts-fake" fast packages/domain/a.ts)"
expect_output "fast tier: the packages' own test scripts run, one npm call with a --workspace each" "npm run --silent test --workspace packages/domain --workspace packages/functions" "$out"
expect_output "and the run names the packages it tested" "fast tier: tested the packages packages/domain packages/functions" "$out"
expect_output "and the ones it left to the full tier" "left to the full tier: packages/web" "$out"
ts_make "$_ws_fast"
out="$(ts_run "$work/ts-fake" fast packages/domain/a.ts)"
expect_output "a root test:fast script runs instead, with the folders in CHECK_PACKAGES" "npm run --silent test:fast.*CHECK_PACKAGES=packages/domain packages/functions" "$(printf '%s' "$out" | tr '\n' ' ')"
printf 'T packages/domain 1\nT packages/api 0\nS packages/web\n' > "$TS_ANSWER"
ts_make "$_ws_plain"
out="$(ts_run "$work/ts-fake" fast packages/domain/a.ts)"
expect_output "a package without a test script and no test:fast: the root test runs whole" "the whole test runs: no test:fast script in package.json, and no test script in packages/api" "$out"
expect_output "and it is the root test that runs" "check: npm run test passed" "$out"
expect_no_output "and not the packages' own scripts" "--workspace" "$out"
printf 'W shared/x.ts is outside every package\n' > "$TS_ANSWER"
out="$(ts_run "$work/ts-fake" fast shared/x.ts)"
expect_output "a changed file outside every package: the whole test runs, and the check says why" "the whole test runs: shared/x.ts is outside every package" "$out"
printf 'N\n' > "$TS_ANSWER"
out="$(ts_run "$work/ts-fake" fast packages/domain/a.ts)"
expect_no_output "an app without workspaces runs as before, with no selection lines" "fast tier" "$out"
printf 'T packages/domain 1\n' > "$TS_ANSWER"
out="$(ts_run "$work/ts-fake" full packages/domain/a.ts)"
expect_no_output "the full tier runs the whole test as before" "fast tier|--workspace" "$out"
expect_output "and the root test passes" "check: npm run test passed" "$out"
printf '#!/bin/sh\nexit 1\n' > "$work/ts-fake/node"
out="$(ts_run "$work/ts-fake" fast packages/domain/a.ts)"
expect_output "a node call that fails runs the whole test and says so" "the whole test runs: node couldn't work out the packages" "$out"
expect_output "and the check still passes the test" "check: npm run test passed" "$out"
# The selection itself, with the real node.
if command -v node >/dev/null 2>&1; then
  ts_make "$_ws_fast"
  out="$(ts_run "" fast packages/domain/a.ts)"
  expect_output "a change in a package tests it and the packages that depend on it, directly or through others" "tested the packages packages/api packages/domain packages/functions packages/web" "$out"
  expect_output "and the folders go to test:fast in CHECK_PACKAGES" "CHECK_PACKAGES=packages/api packages/domain packages/functions packages/web" "$out"
  out="$(ts_run "" fast packages/functions/a.ts)"
  expect_output "a change in a package nothing depends on tests only the packages above it" "tested the packages packages/api packages/functions( |$)" "$out"
  expect_output "and the rest are left to the full tier" "left to the full tier: packages/domain packages/web" "$out"
  out="$(ts_run "" fast packages/web/a.ts packages/api/b.ts)"
  expect_output "two changed packages are both tested" "tested the packages packages/api packages/web" "$out"
  expect_output "dependencies are not followed downwards" "left to the full tier: packages/domain packages/functions" "$out"
  out="$(ts_run "" fast packages/api/a.ts shared/x.ts)"
  expect_output "one changed path outside every package runs the whole test" "the whole test runs: shared/x.ts is outside every package" "$out"
  ts_make '{"name":"root","workspaces":{"packages":["packages/*","!packages/web"]},"scripts":{"test":"all"}}'
  out="$(ts_run "" fast packages/domain/a.ts)"
  expect_output "an object with packages and an excluded folder: the excluded one is no package" "tested the packages packages/api packages/domain packages/functions" "$out"
  expect_output "and not listed either way" "left to the full tier: none" "$out"
  ts_make '{"name":"root","workspaces":["nothing/*"],"scripts":{"test":"all"}}'
  out="$(ts_run "" fast packages/domain/a.ts)"
  expect_output "a workspace pattern that matches nothing runs the whole test, and says so" "the whole test runs: the workspaces of package.json match no package folder" "$out"
  ts_make '{"name":"root","type":"module","workspaces":["packages/*"],"scripts":{"test":"all","test:fast":"fast"}}'
  out="$(ts_run "" fast packages/domain/a.ts)"
  expect_output "a root package.json with \"type\": \"module\" still selects the packages" "tested the packages packages/api packages/domain packages/functions packages/web" "$out"
  expect_no_output "and the selection doesn't fall back to the whole test" "node couldn't work out" "$out"
  _tsjs="$(/usr/bin/find "$_tsapp" -path "$_tsapp/node_modules" -prune -o -name '*.js' -print 2>/dev/null)"
  [ -z "$_tsjs" ] && ok "after a fast run no .js file is left in the app's tree for its own lint to find" || bad "a fast run left a .js file in the app's tree" "$_tsjs"
  ts_make '{"name":"root","scripts":{"test":"all"}}'
  out="$(ts_run "" fast packages/domain/a.ts)"
  expect_no_output "no workspaces key: no selection" "fast tier" "$out"
else
  echo "  skip  the package selection with the real node (node isn't installed)"
fi
unset TS_ANSWER

# The .NET profile in the fast tier: the test step covers the test projects that changed or reference a changed project,
# directly or through others, read from the ProjectReference entries of the project files tracked in git. A stand-in
# dotnet (it records how it was called) keeps this off the SDK, so these cases run on every machine; the real SDK's
# cases are in the .NET part at the end. The Python profile runs whole in both tiers and says so.
echo ".NET fast tier"
_dnbin="$work/dn-bin"; mkdir -p "$_dnbin"
printf '#!/bin/sh\necho "dotnet $*" >> "$DN_CALLS"\nif [ "$1" = test ]; then\n  case " ${DN_FAIL:-} " in *" $2 "*) echo "Failed! $2"; exit 1 ;; esac\n  echo "Passed! $2"\nfi\nexit 0\n' > "$_dnbin/dotnet"
printf '#!/bin/sh\nexit 0\n' > "$_dnbin/fakepy"; chmod +x "$_dnbin/dotnet" "$_dnbin/fakepy"
_dnapp="$work/dnapp"
dn_proj() { # dn_proj <path> <line>...: a project file with those lines inside <Project>
  mkdir -p "$(dirname "$_dnapp/$1")"
  { printf '%s\n' '<Project Sdk="Microsoft.NET.Sdk">'; [ $# -lt 2 ] || printf '%s\n' "${@:2}"; printf '%s\n' '</Project>'; } > "$_dnapp/$1"
}
dn_finish() { # dn_finish: App.sln lists every project but those under tests/Perf, and everything is staged
  ( cd "$_dnapp" || exit 1
    { printf 'Microsoft Visual Studio Solution File, Format Version 12.00\r\n'
      /usr/bin/find . -name '*.csproj' ! -path './tests/Perf/*' | /usr/bin/sort | while IFS= read -r f; do
        f="${f#./}"; printf 'Project("{FAE04EC0-301F-11D3-BF4B-00C04F79EFBC}") = "p", "%s", "{G}"\r\nEndProject\r\n' "${f//\//\\}"
      done; } > App.sln
    git add -A ) >/dev/null 2>&1
}
dn_make() { # dn_make: Domain <- Functions <- Api (two references on one line, one with a Condition), Web and Lonely stand alone; a test project each for Domain, Api (a multi-line reference), Web (IsTestProject, a reference in another case, CRLF and a byte order mark) and Generated (under a [scan] skip folder); Perf is a test project outside the solution
  rm -rf "$_dnapp"; mkdir -p "$_dnapp/tools" "$_dnapp/scripts"
  : > "$_dnapp/scripts/x.cs"
  printf '[scan]\nskip = **/bin **/obj **/Generated\n' > "$_dnapp/tools/check.cfg"
  printf '%s\n' '<Project />' > "$_dnapp/FooDirectory.Build.props"
  printf '%s\n' '<Project><ItemGroup><PackageVersion Include="xunit" Version="2.*" /></ItemGroup></Project>' > "$_dnapp/Directory.Packages.props"
  dn_proj src/Domain/Domain.csproj
  dn_proj src/Functions/Functions.csproj "<ItemGroup><ProjectReference Include='..\\Domain\\Domain.csproj' /></ItemGroup>"
  awk '{ printf "%s\r\n", $0 }' "$_dnapp/src/Functions/Functions.csproj" > "$_dnapp/fn.tmp"; mv "$_dnapp/fn.tmp" "$_dnapp/src/Functions/Functions.csproj"   # a source project with CRLF line ends
  dn_proj src/Api/Api.csproj '<ItemGroup>' "<ProjectReference Condition=\"'\$(X)' == 'y'\" Include=\"../Functions/Functions.csproj\" /><ProjectReference Include=\"../Tool/Tool.csproj\" />" '</ItemGroup>'
  dn_proj src/Web/Web.csproj
  dn_proj src/Tool/Tool.csproj
  dn_proj src/Lonely/Lonely.csproj
  dn_proj tests/Domain.Tests/Domain.Tests.csproj '<ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.*" /></ItemGroup>' '<ItemGroup><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>'
  dn_proj tests/Api.Tests/Api.Tests.csproj '<ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.*" /></ItemGroup>' '<ItemGroup>' '  <ProjectReference' '    Include="../../src/Api/Api.csproj"' '  />' '</ItemGroup>'
  dn_proj tests/Web.Tests/Web.Tests.csproj '<PropertyGroup><IsTestProject>true</IsTestProject></PropertyGroup>' '<ItemGroup><ProjectReference Include="..\..\src\WEB\Web.csproj" /></ItemGroup>'
  { printf '\357\273\277'; awk '{ printf "%s\r\n", $0 }' "$_dnapp/tests/Web.Tests/Web.Tests.csproj"; } > "$_dnapp/web.tmp"; mv "$_dnapp/web.tmp" "$_dnapp/tests/Web.Tests/Web.Tests.csproj"
  dn_proj tests/Generated/Generated.Tests.csproj '<ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" /><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>'
  dn_proj tests/Perf/Perf.Tests.csproj '<ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" /><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>'
  ( cd "$_dnapp" && git init -q . ) >/dev/null 2>&1
  dn_finish
}
dn_run() { # dn_run <tier> <changed path>...: the stack's lines, then the calls the stand-in dotnet recorded
  local tier="$1"; shift
  ( cd "$_dnapp" || exit 9
    state=.satt/state; mkdir -p "$state"; cfg_timeout="${_dn_limit:-60}"; cfg_target="${_dn_target:-App.sln}"
    DN_CALLS="$PWD/$state/calls"; : > "$DN_CALLS"; export DN_CALLS DN_FAIL="${_dn_fail:-}"
    : > "$state/changed-backend"; for p in "$@"; do printf '%s\n' "$p" >> "$state/changed-backend"; done
    export CHECK_TIER="$tier" CHECK_BACKEND_CHANGED="$PWD/$state/changed-backend"
    PATH="$_dnbin:$PATH"
    # run_limited records the limit it was given, and sleeps _dn_slow seconds when a case asks for it (to spend the budget)
    # _dn_hang names a project whose test runs past the limit (status 124); _dn_notimeout stands for no GNU timeout
    if [ -n "${_dn_notimeout:-}" ]; then timeout_cmd=""; else timeout_cmd=timeout; fi
    run_limited() {
      local log="$1"; shift; echo "limit $cfg_timeout" >> "$DN_CALLS"; [ -z "${_dn_slow:-}" ] || sleep "$_dn_slow"
      case " $* " in *" ${_dn_hang:-nothing-hangs} "*) return 124 ;; esac
      "$@" </dev/null >"$log" 2>&1
    }
    timed_out() { echo "timed out: $1"; }
    . "$src/framework/tools/stacks/dotnet.sh"
    stack_check; echo "status $?"; sed 's/^/call: /' "$DN_CALLS" ) 2>&1
}
dn_flat() { printf '%s' "$1" | tr '\n' '|'; }
_dn_api=tests/Api.Tests/Api.Tests.csproj; _dn_dom=tests/Domain.Tests/Domain.Tests.csproj; _dn_web=tests/Web.Tests/Web.Tests.csproj
_dn_gen=tests/Generated/Generated.Tests.csproj
dn_make
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a changed project tests the test projects that reference it, directly or through others" "fast tier: tested the test projects $_dn_api $_dn_dom $_dn_gen \(changed, or referencing a changed project\)\|" "$out"
expect_output "and the run names the test project it left to the full tier" "left to the full tier: $_dn_web\|" "$out"
expect_output "the build stays whole" "call: dotnet build App.sln " "$out"
expect_output "each test project gets its own dotnet test --no-build" "call: dotnet test $_dn_api --no-build .*call: dotnet test $_dn_dom --no-build " "$out"
expect_no_output "and the test project it left isn't run" "dotnet test $_dn_web|dotnet test App.sln" "$out"
expect_output "the tests pass" "check: dotnet test passed\|.*status 0" "$out"
expect_output "a project under a [scan] skip folder still counts" "dotnet test $_dn_gen --no-build" "$out"
expect_no_output "a test project outside the solution is neither tested nor listed" "Perf" "$out"
out="$(dn_flat "$(dn_run fast src/Domain/Deep/Deeper/C.cs)")"
expect_output "a changed file belongs to the nearest folder up that holds a project file" "tested the test projects $_dn_api $_dn_dom $_dn_gen \(" "$out"
out="$(dn_flat "$(dn_run fast src/Api/B.cs)")"
expect_output "a project nothing depends on tests only the test projects above it" "tested the test projects $_dn_api \(.*left to the full tier: $_dn_dom $_dn_gen $_dn_web\|" "$out"
expect_no_output "references aren't followed downwards" "dotnet test $_dn_dom" "$out"
out="$(dn_flat "$(dn_run fast src/Tool/t.cs)")"
expect_output "two references on one line, the first with a Condition, both count: Tool is under Api" "tested the test projects $_dn_api \(" "$out"
out="$(dn_flat "$(dn_run fast src/Web/W.cs)")"
expect_output "an IsTestProject project (CRLF, a byte order mark) is a test project, and a reference matches whatever its case" "tested the test projects $_dn_web \(.*left to the full tier: $_dn_api $_dn_dom $_dn_gen\|" "$out"
out="$(dn_flat "$(dn_run fast src/Web/W.cs src/Lonely/t.cs tests/Domain.Tests/T.cs)")"
expect_output "several changed paths: each one's test projects" "tested the test projects $_dn_dom $_dn_web \(.*left to the full tier: $_dn_api $_dn_gen\|" "$out"
out="$(dn_flat "$(dn_run fast scripts/x.cs)")"
expect_output "a changed file outside every project runs the whole test, and the check names the path" "the whole test runs: scripts/x.cs is outside every project" "$out"
expect_output "as dotnet test of the target" "call: dotnet test App.sln --no-build " "$out"
expect_no_output "and not the test projects one by one" "fast tier: tested|dotnet test tests/" "$out"
out="$(dn_flat "$(dn_run fast src/Lonely/t.cs)")"
expect_output "a change that reaches no test project runs no test and says so" "no test project is changed or references a changed project, so no test runs\|.*left to the full tier: $_dn_api $_dn_dom $_dn_gen $_dn_web\|" "$out"
expect_no_output "and no dotnet test call is made" "call: dotnet test" "$out"
expect_output "and the check still passes" "status 0" "$out"
out="$(dn_flat "$(dn_run full src/Domain/A.cs)")"
expect_output "the full tier runs dotnet test of the target as before" "call: dotnet build App.sln .*call: dotnet test App.sln --no-build -nologo -v:q" "$out"
expect_no_output "with no selection lines" "fast tier|dotnet test tests/" "$out"
# Each of these changes one thing in the tree and expects the whole test, with its reason.
dn_whole() { # dn_whole <what> <reason regex> <changed path>: the whole dotnet test of the target runs, and says why
  local o; o="$(dn_flat "$(dn_run fast "$3")")"
  expect_output "$1" "the whole test runs: $2.*call: dotnet test ${_dn_target:-App.sln} --no-build" "$o"
}
dn_make; printf '%s\n' '<Project>' '<ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" /></ItemGroup>' '</Project>' > "$_dnapp/Directory.Build.props"; dn_finish
dn_whole "a test SDK from a Directory.Build.props: the test projects can't be told, the whole test runs" "Directory.Build.props supplies a test SDK or test package, so the test projects can't be told" src/Domain/A.cs
dn_make; printf '%s\n' '<Project>' '<ItemGroup><GlobalPackageReference Include="xunit" Version="2.*" /></ItemGroup>' '</Project>' > "$_dnapp/Directory.Packages.props"; dn_finish
dn_whole "a global test package in Directory.Packages.props runs the whole test (a plain PackageVersion doesn't)" "Directory.Packages.props supplies a test SDK or test package" src/Domain/A.cs
dn_make; printf '%s\n' '{"test":{"runner":"Microsoft.Testing.Platform"}}' > "$_dnapp/global.json"; dn_finish
dn_whole "a global.json that names Microsoft.Testing.Platform runs the whole test" "global.json names Microsoft.Testing.Platform" src/Domain/A.cs
dn_make; dn_proj tests/Bare.Tests/Bare.Tests.csproj '<ItemGroup><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>'; dn_finish
dn_whole "a *.Tests project with no test marker runs the whole test, and is named" "tests/Bare.Tests/Bare.Tests.csproj looks like a test project but its file shows no test SDK" src/Domain/A.cs
dn_make; dn_proj src/Api/Api.csproj '<ItemGroup><ProjectReference Include="$(Root)\Functions\Functions.csproj" /></ItemGroup>'; dn_finish
dn_whole "a reference by an MSBuild property can't be read: the whole test runs" "a ProjectReference in src/Api/Api.csproj can't be resolved" src/Domain/A.cs
dn_make; dn_proj src/Api/Api.csproj '<ItemGroup><ProjectReference Include="..\Functions\Functions.csproj;..\Tool\Tool.csproj" /></ItemGroup>'; dn_finish
dn_whole "a reference with a ; list runs the whole test" "a ProjectReference in src/Api/Api.csproj can't be resolved" src/Domain/A.cs
dn_make; dn_proj src/Api/Api.csproj '<ItemGroup><ProjectReference Include="..\*\Functions.csproj" /></ItemGroup>'; dn_finish
dn_whole "a reference with a wildcard runs the whole test" "a ProjectReference in src/Api/Api.csproj can't be resolved" src/Domain/A.cs
dn_make; dn_proj src/Api/Api.csproj '<ItemGroup><ProjectReference Include="C:\repo\src\Functions\Functions.csproj" /></ItemGroup>'; dn_finish
dn_whole "a reference with a drive letter path runs the whole test" "a ProjectReference in src/Api/Api.csproj can't be resolved" src/Domain/A.cs
dn_make; dn_proj src/Api/Api.csproj '<ItemGroup><ProjectReference Include="/repo/src/Functions/Functions.csproj" /></ItemGroup>'; dn_finish
dn_whole "a reference with an absolute path runs the whole test" "a ProjectReference in src/Api/Api.csproj can't be resolved" src/Domain/A.cs
dn_make; dn_proj src/Tool/Tool.csproj '<ItemGroup><Compile Include="..\Shared\*.cs" Link="Shared.cs" /></ItemGroup>'; dn_finish
dn_whole "a source file linked from outside the project's folder runs the whole test" "src/Tool/Tool.csproj links a source file from outside its folder" src/Domain/A.cs
dn_make; rm -rf "$_dnapp/tests"; dn_finish
dn_whole "no project of the target with a test SDK: the whole test runs" "no project of the target shows a test SDK" src/Domain/A.cs
# More test projects the recogniser sees, each under the Domain change.
dn_make
printf '%s\n' '<Project Sdk="MSTest.Sdk/3.6.0">' '<ItemGroup><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>' '</Project>' > "$_dnapp/tests/Domain.Tests/Domain.Tests.csproj"
mkdir -p "$_dnapp/tests/V3.Tests"
printf '%s\n' '<Project Sdk="Microsoft.NET.Sdk">' '<ItemGroup><PackageReference Include="xunit.v3" Version="1.*" /><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>' '</Project>' > "$_dnapp/tests/V3.Tests/V3.Tests.csproj"
dn_finish
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "an MSTest.Sdk project and an xunit.v3 project, without Microsoft.NET.Test.Sdk, are test projects" "tested the test projects $_dn_api $_dn_dom $_dn_gen tests/V3.Tests/V3.Tests.csproj \(" "$out"
# The target's own projects: the selection stays inside them.
dn_make; _dn_target=build/App.slnx
mkdir -p "$_dnapp/build"; printf '%s\n' '<Solution>' '  <Project Path="../src/Domain/Domain.csproj" />' '  <Project Path="../src/Functions/Functions.csproj" />' '  <Project Path="../src/Api/Api.csproj" />' '  <Project Path="../src/Tool/Tool.csproj" />' '  <Project Path="../tests/Api.Tests/Api.Tests.csproj" />' '  <Project Path="../tests/Domain.Tests/Domain.Tests.csproj" />' '</Solution>' > "$_dnapp/build/App.slnx"; ( cd "$_dnapp" && git add -A ) >/dev/null 2>&1
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a .slnx target (in another folder, Path=\"..\") limits the selection to its projects" "tested the test projects $_dn_api $_dn_dom \(.*left to the full tier: none\|.*call: dotnet build build/App.slnx " "$out"
expect_no_output "and Generated, Web.Tests and Perf are neither tested nor listed" "Generated|Web.Tests|Perf" "$out"
_dn_target=App.slnf
printf '%s\n' '{"solution":{"path":"App.sln","projects":["src\\Domain\\Domain.csproj","src\\Functions\\Functions.csproj","src\\Api\\Api.csproj","tests\\Api.Tests\\Api.Tests.csproj","tests\\Web.Tests\\Web.Tests.csproj"]}}' > "$_dnapp/App.slnf"; ( cd "$_dnapp" && git add -A ) >/dev/null 2>&1
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a .slnf target (doubled backslashes) limits the selection to the projects it lists" "tested the test projects $_dn_api \(.*left to the full tier: $_dn_web\|" "$out"
expect_no_output "and the test projects it doesn't list are not run" "$_dn_dom|Generated" "$out"
_dn_target=tests/Api.Tests/Api.Tests.csproj
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a project-file target limits the selection to that project and what it references" "tested the test projects $_dn_api \(.*left to the full tier: none\|.*call: dotnet build $_dn_api " "$out"
_dn_target=missing.sln
dn_whole "a target whose projects can't be read runs the whole test" "the projects of missing.sln can't be read from it" src/Domain/A.cs
unset _dn_target
# One time budget for the test step: each project gets what is left of the limit, and a spent budget is a timeout.
dn_make; _dn_slow=2
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "the second test project gets less than the first: they share one limit" "call: limit (59|60)\|call: dotnet test $_dn_api --no-build [^|]*\|call: limit 5[0-8]\|call: dotnet test $_dn_dom" "$out"
_dn_limit=1
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a spent budget stops the step as a timeout (status 3)" "timed out: dotnet test\|status 3" "$out"
expect_no_output "before the next project starts" "dotnet test $_dn_dom" "$out"
unset _dn_slow _dn_limit
_dn_fail="$_dn_api $_dn_dom"
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "two failing test projects are both named, and the step fails" "check: dotnet test failed in $_dn_api\|.*check: dotnet test failed in $_dn_dom\|.*status 1" "$out"
expect_output "and the project after them still ran" "dotnet test $_dn_gen --no-build" "$out"
_dn_fail="$_dn_api"; _dn_hang="$_dn_dom"
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a failed project then a timeout is a failure (status 1), and the failure is named" "check: dotnet test failed in $_dn_api\|timed out: dotnet test\|status 1" "$out"
unset _dn_fail _dn_hang
_dn_notimeout=1; _dn_slow=2; _dn_limit=1
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_no_output "without GNU timeout the budget cuts nothing: no timeout is reported" "timed out" "$out"
expect_output "and every selected project runs" "dotnet test $_dn_api --no-build.*dotnet test $_dn_dom --no-build.*dotnet test $_dn_gen --no-build" "$out"
expect_output "and the step passes" "status 0" "$out"
unset _dn_notimeout _dn_slow _dn_limit
# The build runs under the tier's limit as its own command, as dotnet test does (B71): a build that waits is stopped at the
# limit and the check exits 3 without running a test; a build within the limit passes. The stand-in build waits with exec,
# so the limit stops the sleep itself. Real run_limited (as tools/check.sh has it) and GNU timeout, so it needs GNU timeout.
if timeout --version 2>/dev/null | grep -qi coreutils; then
  _dnhang="$work/dn-hang"; mkdir -p "$_dnhang"
  printf '#!/bin/sh\necho "dotnet $*" >> "$DN_CALLS"\nif [ "$1" = build ] && [ -n "${DN_BUILD_HANG:-}" ]; then exec sleep 15; fi\nexit 0\n' > "$_dnhang/dotnet"
  chmod +x "$_dnhang/dotnet"
  dn_make
  _dn_real() { # _dn_real <tier> <limit> <changed path>: the stack's lines under check.sh's run_limited, then the recorded calls
    ( cd "$_dnapp" || exit 9
      state=.satt/state; mkdir -p "$state"; cfg_timeout="$2"; cfg_target=App.sln; tier="$1"; timeout_cmd=timeout
      limit_name="tools/check.cfg › [tests] timeout-fast"
      DN_CALLS="$PWD/$state/calls"; : > "$DN_CALLS"; export DN_CALLS
      : > "$state/changed-backend"; printf '%s\n' "$3" >> "$state/changed-backend"
      export CHECK_TIER="$1" CHECK_BACKEND_CHANGED="$PWD/$state/changed-backend"
      PATH="$_dnhang:$PATH"
      run_limited() { local log="$1"; shift; "$timeout_cmd" "$cfg_timeout" "$@" </dev/null >"$log" 2>&1; }
      timed_out() { echo "check: $1 ran past the $cfg_timeout-second limit ($limit_name, the $tier tier's) and was stopped, so this isn't a pass"; }
      . "$src/framework/tools/stacks/dotnet.sh"
      stack_check; echo "status $?"; sed 's/^/call: /' "$DN_CALLS" ) 2>&1
  }
  _dn_t0=$SECONDS; export DN_BUILD_HANG=1
  out="$(dn_flat "$(_dn_real fast 2 src/Domain/A.cs)")"
  unset DN_BUILD_HANG
  expect_output "a build that runs past the limit is named as a timeout" "check: dotnet build ran past the 2-second limit" "$out"
  expect_output "and the check exits 3, as dotnet test does" "status 3" "$out"
  expect_no_output "and no test runs after a timed-out build" "dotnet test" "$out"
  if [ $((SECONDS - _dn_t0)) -lt 12 ]; then ok "the limit stops the build early (the stand-in would wait 15 seconds)"; else bad "the limit stops the build early (it took $((SECONDS - _dn_t0)) seconds)"; fi
  out="$(dn_flat "$(_dn_real fast 20 src/Domain/A.cs)")"
  expect_output "a build within the limit passes, and the tests run after it" "check: dotnet build passed.*check: dotnet test passed.*status 0" "$out"
  unset _dn_t0
fi
# An explicit IsTestProject false says a project is no test project; a Condition or an Import can't be told.
dn_make
dn_proj tests/Helpers/Helpers.csproj '<PropertyGroup><IsTestProject>false</IsTestProject></PropertyGroup>' '<ItemGroup><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>'
dn_proj tests/Util/Util.csproj '<PropertyGroup><IsTestProject>false</IsTestProject></PropertyGroup>' '<ItemGroup><PackageReference Include="xunit" /><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>'
dn_finish
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a helper project under tests/ with IsTestProject false keeps the selection on" "tested the test projects $_dn_api $_dn_dom $_dn_gen \(.*left to the full tier: $_dn_web\|" "$out"
expect_no_output "and it is neither tested nor listed, with or without an xunit reference" "Helpers|Util" "$out"
dn_make; dn_proj tests/Cond.Tests/Cond.Tests.csproj "<PropertyGroup><IsTestProject Condition=\"'\$(X)' == 'y'\">true</IsTestProject></PropertyGroup>"; dn_finish
dn_whole "an IsTestProject with a Condition can't be told: the whole test runs, naming the project" "tests/Cond.Tests/Cond.Tests.csproj has an IsTestProject with a Condition" src/Domain/A.cs
dn_make; dn_proj tests/Bare.Tests/Bare.Tests.csproj; dn_finish
dn_whole "a tests/ project with no marker still runs the whole test, and names the way out" "tests/Bare.Tests/Bare.Tests.csproj looks like a test project but its file shows no test SDK.*set IsTestProject false" src/Domain/A.cs
dn_make; dn_proj src/Lonely/Lonely.csproj '<Import Project="..\common.props" />'; dn_finish
dn_whole "a project that imports a file may get its test SDK there: the whole test runs, naming it" "src/Lonely/Lonely.csproj imports a file" src/Domain/A.cs
# More shapes of the target and of the project files.
dn_make
dn_proj tests/Domain.Tests/Domain.Tests.csproj '<ItemGroup>' '  <PackageReference' '    Include="xunit"' '    Version="2.*" />' '</ItemGroup>' '<ItemGroup><ProjectReference Include="..\..\src\Domain\Domain.csproj" /></ItemGroup>'
{ printf '%s\r\n' 'Microsoft Visual Studio Solution File, Format Version 12.00'
  printf '%s\r\n' 'Project("{2150E333-8FDC-42A3-9474-1A3956D46DE8}") = "src", "src", "{11111111-1111-1111-1111-111111111111}"' 'EndProject'
  for _f in src\\Domain\\Domain.csproj src\\Functions\\Functions.csproj src\\Api\\Api.csproj src\\Tool\\Tool.csproj tests\\Api.Tests\\Api.Tests.csproj tests\\Domain.Tests\\Domain.Tests.csproj; do
    printf 'Project("{FAE04EC0-301F-11D3-BF4B-00C04F79EFBC}") = "P", "%s", "{22222222-2222-2222-2222-222222222222}"\r\nEndProject\r\n' "$_f"
  done; } > "$_dnapp/Classic.sln"
( cd "$_dnapp" && git add -A ) >/dev/null 2>&1
_dn_target=Classic.sln
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a classic .sln (a solution folder entry, GUIDs, backslashes) names its projects, and a PackageReference with its Include on its own line is a test project" "tested the test projects $_dn_api $_dn_dom \(.*left to the full tier: none\|" "$out"
expect_no_output "and the projects it doesn't name are not run" "Generated|Web.Tests" "$out"
mkdir -p "$_dnapp/build"; printf '%s\n' '{"solution":{"path":"..\\App.sln","projects":["..\\src\\Domain\\Domain.csproj"]}}' > "$_dnapp/build/App.slnf"; ( cd "$_dnapp" && git add -A ) >/dev/null 2>&1
_dn_target=build/App.slnf
dn_whole "a .slnf in a subfolder that names its solution with .. runs the whole test, with the reason" "build/App.slnf names its solution with \.\., which the selection doesn't follow" src/Domain/A.cs
_dn_target='build\App.slnf'
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a target written with backslashes is read as with slashes" "the whole test runs: build/App.slnf names its solution" "$out"
printf '%s\n' '<Solution>' '  <Project Path="../src/Domain/Domain.csproj" />' '  <Project Path="../tests/Domain.Tests/Domain.Tests.csproj" />' '</Solution>' > "$_dnapp/build/App.slnx"; ( cd "$_dnapp" && git add -A ) >/dev/null 2>&1
_dn_target='build\App.slnx'
out="$(dn_flat "$(dn_run fast src/Domain/A.cs)")"
expect_output "a .slnx target written with backslashes (as tools/check.cfg may have it) selects within its projects" "tested the test projects $_dn_dom \(.*left to the full tier: none\|" "$out"
unset _dn_target _dn_fail
# The Python profile runs whole in both tiers.
_pyrun() { # _pyrun <tier>
  ( cd "$work" || exit 9
    state="$work/py-state"; mkdir -p "$state"; cfg_timeout=60; py="$_dnbin/fakepy"; export CHECK_TIER="$1"
    run_limited() { local log="$1"; shift; "$@" </dev/null >"$log" 2>&1; }
    timed_out() { echo "timed out: $1"; }
    . "$src/framework/tools/stacks/python.sh"
    stack_check; echo "status $?" ) 2>&1
}
out="$(_pyrun fast)"
expect_output "the Python stack says in the fast tier that it runs whole" "check: fast tier: the Python stack runs whole in both tiers, with no test selection" "$out"
expect_output "and pytest passes" "check: pytest passed" "$out"
out="$(_pyrun full)"
expect_no_output "the full tier prints no selection line" "fast tier" "$out"

# A step that can't run in the fast tier exits 3, with or without GNU timeout.
put tools/check.local.sh '[ "$CHECK_TIER" = fast ] && exit 3; exit 0'
cp "$work/cfg-serial" tools/check.cfg; tier_commit "tiers: a project step that can't run fast"
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast exits 3 when a step can't run" 3 $? "$out"
expect_output "and says its tier" "UNVERIFIED \(fast tier\)" "$out"
out="$(bash tools/check.sh 2>&1)"; expect_status "while the full tier passes" 0 $? "$out"
# Each tier has its own time limit.
if timeout --version 2>/dev/null | grep -qi coreutils; then
  put tools/check.local.sh 'sleep 3'
  { cat "$work/cfg-serial"; printf '[tests]\ntimeout-fast = 1\ntimeout-full = 30\n'; } > tools/check.cfg; tier_commit "tiers: limits"
  out="$(bash tools/check.sh --fast 2>&1)"; expect_status "--fast exits 3 past [tests] timeout-fast" 3 $? "$out"
  expect_output "and names the fast tier's limit" "ran past the 1-second limit \(tools/check.cfg › \[tests\] timeout-fast, the fast tier's\)" "$out"
  out="$(bash tools/check.sh 2>&1)"; expect_status "the full tier keeps its own limit" 0 $? "$out"
fi
out="$(bash tools/check.sh --quick 2>&1)"; expect_status "an unknown flag exits 3" 3 $? "$out"
expect_output "and shows the usage" "usage: bash tools/check.sh \[--full \| --fast\]" "$out"
out="$(bash tools/check.sh --fast --full 2>&1)"; expect_status "--fast and --full together exit 3" 3 $? "$out"
# Before the first commit and outside a git repository there is no change to select by: the full tier runs.
_fresh="$work/tier-fresh"; mkdir -p "$_fresh/tools/stacks"
cp "$src/framework/tools/check.sh" "$src/framework/tools/archcheck.awk" "$src/framework/tools/cfg.sh" "$_fresh/tools/"
cp "$src/framework/tools/stacks/none.sh" "$_fresh/tools/stacks/"; cp "$work/cfg-serial" "$_fresh/tools/check.cfg"
(cd "$_fresh" && git init -q && git config core.autocrlf false)
out="$(cd "$_fresh" && bash tools/check.sh --fast 2>&1)"; expect_status "--fast passes before the first commit" 0 $? "$out"
expect_output "as the full tier, saying why" "there's no commit yet, so the fast tier runs as the full tier" "$out"
rm -rf "$_fresh/.git"
out="$(cd "$_fresh" && bash tools/check.sh --fast 2>&1)"; expect_output "--fast outside a git repository runs as the full tier" "this isn't a git repository, so the fast tier runs as the full tier" "$out"
out="$(cd "$_fresh" && bash tools/check.sh --due 2>&1)"; expect_output "--due outside a git repository: due" "^check: full tier due: no full pass recorded yet" "$out"
rm -rf infra; rm -f tools/check.local.sh; cp "$work/cfg-serial" tools/check.cfg; cp "$work/domain-ok" $domain
tier_commit "tiers: done"

# --- Stop hook ----------------------------------------------------------------------------------
echo "stop hook"
hook() { echo '{}' | CLAUDE_PROJECT_DIR="$app" bash .claude/hooks/stop-check.sh 2>&1; }
out="$(hook)"; expect_status "does nothing when code is unchanged" 0 $? "$out"
printf '# notes\n' > notes.md
out="$(hook)"; expect_status "does nothing for a docs-only change" 0 $? "$out"
rm -f notes.md
put product/research/2026-10-15-azure-region.md '# Norway East or West Europe
R1 · Informs: Q4 · Verified as of 2026-10-15 · Size: M'
out="$(hook)"; expect_status "does nothing for a research note" 0 $? "$out"
rm -f product/research/2026-10-15-azure-region.md
printf '\n// a harmless change\n' >> $domain
out="$(hook)"; expect_status "lets a passing change through" 0 $? "$out"
cp $domain "$work/passing"
printf 'public static class Bad { public static DateTime T => DateTime.UtcNow; }\n' >> $domain
cp $domain "$work/failing"
out="$(hook)"; status=$?
expect_status "blocks a failing change" 2 "$status" "$out"
expect_output "gives Claude the check output" 'domain-purity' "$out"
expect_output "and runs only the fast tier" 'check: running the fast tier' "$out"
expect_output "and says so" 'fails on the current files \(fast tier\)' "$out"
expect_no_output "never the full tier" 'running the full tier' "$out"
out="$(hook)"; expect_status "reports the same failing state only once" 0 $? "$out"
rm -f .satt/state/last-reported
: > .satt/state/building
out="$(hook)"; expect_status "leaves a builder's half-built files alone" 0 $? "$out"
rm -f .satt/state/building
out="$(hook)"; expect_status "blocks again once the builder is done" 2 $? "$out"
cp "$work/passing" $domain
out="$(hook)"; expect_status "lets the fixed state through" 0 $? "$out"
git checkout -q -- $domain
# Another check still running past the fast tier's limit: the hook asks with CHECK_WAIT=fast and ends the turn on the
# busy line, with a note, and records nothing as reported.
printf '\n// a harmless change\n' >> $domain
rm -f .satt/state/last-reported .satt/state/last-pass* .satt/state/last-fail*
lock_hold
out="$(CHECK_TIMEOUT=2 hook)"; status=$?
expect_status "ends the turn when another check outlasts the fast tier's limit" 0 "$status" "$out"
expect_output "and says the check didn't run, naming the run" "end-of-turn check didn't run: check: busy: the check started 09:15:00 \(full tier, pid $lock_pid\)" "$out"
if [ ! -e .satt/state/last-reported ] && [ ! -e .satt/state/last-pass ] && kill -0 "$lock_pid" 2>/dev/null; then ok "and records nothing, leaving the other check's lock"; else bad "a busy end of turn records nothing" "$(ls -a .satt/state)"; fi
lock_free
printf 'public static class Bad { public static DateTime T => DateTime.UtcNow; }\n' >> $domain
out="$(hook)"; expect_status "a failing check still blocks the turn once the lock is free" 2 $? "$out"
git checkout -q -- $domain; rm -f .satt/state/last-reported
# Which changed paths count is the check's rule (--unignored), not the hook's: a Markdown path that runs the full tier
# ([tests] full-when) counts, so the hook runs the check for it, which runs as the full tier and fails on the violation.
printf '[tests]\nfull-when = handbook/\n' >> tools/check.cfg; tier_commit "stop hook: full-when handbook/"
printf 'public static class Bad { public static DateTime T => DateTime.UtcNow; }\n' >> $domain
git add $domain; git_q commit --no-verify -qm "stop hook: a committed violation" >/dev/null 2>&1
rm -f .satt/state/last-reported .satt/state/last-pass* .satt/state/last-fail*
put handbook/release.md '# Release'
out="$(hook)"; expect_status "runs the check for a Markdown path that runs the full tier, and blocks on its failure" 2 $? "$out"
expect_output "where the fast tier runs as the full tier, saying why" "handbook/release.md changed .*so the fast tier runs as the full tier" "$out"
rm -rf handbook; rm -f .satt/state/last-reported
printf '# notes\n' > notes.md
out="$(hook)"; expect_status "while other Markdown still starts no check" 0 $? "$out"
rm -f notes.md
git reset -q --hard HEAD~2; rm -f .satt/state/last-reported
# With no commit yet the fast tier would be the full one: the turn ends, and the first commit's hook gates the work.
_nocommit="$work/stop-no-commit"; mkdir -p "$_nocommit/tools" "$_nocommit/src"
put "$_nocommit/tools/check.sh" ': > ran; exit 1'
put "$_nocommit/src/A.cs" 'class A {}'
git -C "$_nocommit" init -q
out="$(echo '{}' | CLAUDE_PROJECT_DIR="$_nocommit" bash .claude/hooks/stop-check.sh 2>&1)"; expect_status "ends the turn in a repository with no commit yet" 0 $? "$out"
[ ! -e "$_nocommit/ran" ] && ok "and runs no check there" || bad "the Stop hook ran the check before the first commit"

# --- Stop hook, per session ---------------------------------------------------------------------
# Two sessions can share one working folder (a design session and a build session, no worktree). The Stop hook runs the
# check only for a session that wrote or edited a source file itself: session-touched.sh keeps that record by the
# session_id in the hook input (a file tool's PostToolUse; for Bash and PowerShell the git status before and after the
# command). So a design session that edits only Markdown never waits for, or is blocked by, another session's
# uncommitted code. A throwaway repository holds it, with a stand-in check that records that it ran and fails while
# .satt/state/fail exists, and scripted hook inputs.
echo "stop hook, per session"
sr="$work/session-stop"; new_repo "$sr"
sr_hooks="$src/framework/.claude/hooks"
mkdir -p "$sr/tools" "$sr/src"
cat > "$sr/tools/check.sh" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  --fingerprint) cat src/*.cs 2>/dev/null | git hash-object --stdin; exit 0 ;;
  --unignored) grep -v '\.md$'; exit 0 ;;
esac
: > .satt/state/check-ran
if [ -f .satt/state/fail ]; then echo "domain-purity: src/Billing.cs reads the clock"; exit 1; fi
exit 0
EOF
printf '/.satt/state/\n' > "$sr/.gitignore"
git -C "$sr" add -A >/dev/null 2>&1; git_q -C "$sr" commit -qm "a stand-in check" >/dev/null 2>&1
sr_state="$sr/.satt/state"
sr_nl=$'\n'
_sr_wrote() { # _sr_wrote <session> <tool> <path> [path key] [event]: a file tool's PostToolUse input, through the tracker
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"%s","tool_name":"%s","tool_input":{"%s":"%s","content":"x"},"tool_response":{"success":true}}' \
    "$1" "$sr" "${5:-PostToolUse}" "$2" "${4:-file_path}" "$3" | CLAUDE_PROJECT_DIR="$sr" bash "$sr_hooks/session-touched.sh" after 2>&1
}
_sr_cmd() { # _sr_cmd <session> before|after <tool> [event]: a Bash or PowerShell command's PreToolUse or PostToolUse input
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"%s","tool_name":"%s","tool_input":{"command":"make"}}' \
    "$1" "$sr" "${4:-PostToolUse}" "$3" | CLAUDE_PROJECT_DIR="$sr" bash "$sr_hooks/session-touched.sh" "$2" 2>&1
}
_sr_stop() { # _sr_stop <hook input>: the Stop hook's output; the exit status is the hook's
  printf '%s' "$1" | CLAUDE_PROJECT_DIR="$sr" bash "$sr_hooks/stop-check.sh" 2>&1
}
_sr_stop_as() { _sr_stop "{\"session_id\":\"$1\",\"transcript_path\":\"/x/y.jsonl\",\"hook_event_name\":\"Stop\",\"stop_hook_active\":false}"; }
_sr_rec() { cat "$sr_state/sessions/$1.touched" 2>/dev/null; }
_sr_ran() { [ -e "$sr_state/check-ran" ]; }

# 1. A design session that edits only Markdown, while a build session has uncommitted source in the same folder.
put "$sr/src/Billing.cs" 'class Billing {}'
_sr_wrote build Write "$sr/src/Billing.cs" >/dev/null
_sr_wrote design Write "$sr/docs/notes.md" >/dev/null
_sr_wrote design Edit "$sr/TASKS.md" >/dev/null
_sr_wrote design MultiEdit "$sr/product/prd.md" >/dev/null
out="$(_sr_rec build)"; expect_output "records the source file a session wrote, from the project root" '^src/Billing\.cs$' "$out"
if [ ! -e "$sr_state/sessions/design.touched" ]; then ok "records nothing for a session that edited only Markdown"; else bad "records nothing for a session that edited only Markdown" "$(_sr_rec design)"; fi
: > "$sr_state/fail"   # a check that would fail, as the other session's unfinished code makes it
out="$(_sr_stop_as design)"; status=$?
expect_status "the Stop hook exits 0 for a design session while another session has uncommitted source in the folder" 0 "$status" "$out"
if _sr_ran; then bad "the check doesn't run for the session that edited only Markdown"; else ok "the check doesn't run for the session that edited only Markdown"; fi
_sr_wrote kinds Write "$sr/adr/ADR-9-x.md" >/dev/null
_sr_wrote kinds NotebookEdit "$sr/analysis/model.ipynb" notebook_path >/dev/null
_sr_wrote kinds Write "$sr/.satt/state/building" >/dev/null
_sr_wrote kinds Write "/elsewhere/Outside.cs" >/dev/null
_sr_wrote kinds Write "$sr/README.md" >/dev/null
out="$(_sr_rec kinds)"
[ "$out" = "adr/ADR-9-x.md${sr_nl}analysis/model.ipynb" ] && ok "records an ADR and a notebook as source, and skips Markdown, the state folder and a file outside the project" \
  || bad "records an ADR and a notebook as source, and skips Markdown, the state folder and a file outside the project" "$out"

# 2. The build session that wrote source gets the check, is blocked once for a failure, and not twice for the same one.
: > "$sr_state/fail"
out="$(_sr_stop_as build)"; status=$?
expect_status "the session that wrote source gets the check, and is blocked when it fails" 2 "$status" "$out"
expect_output "and is given the check's output" 'domain-purity' "$out"
if _sr_ran; then ok "the check ran for it"; else bad "the check ran for it"; fi
rm -f "$sr_state/check-ran"
out="$(_sr_stop_as build)"; status=$?
expect_status "the same failure isn't reported twice" 0 "$status" "$out"
if _sr_ran; then bad "and the check isn't run again for it"; else ok "and the check isn't run again for it"; fi

# 3. A Bash or PowerShell command is read from git's list of changed files before and after it.
_sr_cmd shell before Bash >/dev/null
sleep 1
put "$sr/src/Made.cs" 'class Made {}'
put "$sr/notes.md" '# notes'
_sr_cmd shell after Bash >/dev/null
out="$(_sr_rec shell)"
[ "$out" = "src/Made.cs" ] && ok "a Bash command that creates a source file is recorded, and a Markdown file and a file already changed before it are not" \
  || bad "a Bash command that creates a source file is recorded, and a Markdown file and a file already changed before it are not" "$out"
_sr_cmd shell2 before PowerShell PreToolUse >/dev/null
sleep 1
printf '// edited by a command\n' >> "$sr/src/Billing.cs"
_sr_cmd shell2 after PowerShell PostToolUseFailure >/dev/null
out="$(_sr_rec shell2)"
[ "$out" = "src/Billing.cs" ] && ok "a PowerShell command that modifies a file changed before it is recorded, one that fails too" \
  || bad "a PowerShell command that modifies a file changed before it is recorded, one that fails too" "$out"
_sr_cmd shell3 before Bash >/dev/null; _sr_cmd shell3 after Bash >/dev/null
if [ ! -e "$sr_state/sessions/shell3.touched" ]; then ok "a command that changes nothing records nothing"; else bad "a command that changes nothing records nothing" "$(_sr_rec shell3)"; fi
_sr_cmd shell4 after Bash >/dev/null
if [ ! -e "$sr_state/sessions/shell4.touched" ]; then ok "a command with no snapshot before it records nothing"; else bad "a command with no snapshot before it records nothing" "$(_sr_rec shell4)"; fi

# 4. A passing check removes the session's record, and not another session's.
rm -f "$sr_state/fail" "$sr_state/check-ran"
_sr_cmd build before Bash >/dev/null
printf '// the fix\n' >> "$sr/src/Billing.cs"
out="$(_sr_stop_as build)"; status=$?
expect_status "a session whose code passes the check ends its turn" 0 "$status" "$out"
if _sr_ran; then ok "the check ran for it"; else bad "the check ran for it"; fi
if [ ! -e "$sr_state/sessions/build.touched" ] && [ ! -e "$sr_state/sessions/build.before" ]; then ok "a passing check removes the session's record"; else bad "a passing check removes the session's record" "$(ls "$sr_state/sessions")"; fi
if [ -s "$sr_state/sessions/shell.touched" ]; then ok "and leaves another session's"; else bad "and leaves another session's"; fi

# 5. A record older than a day is ignored, and deleted with any other session's that old.
: > "$sr_state/fail"; rm -f "$sr_state/check-ran" "$sr_state/last-reported"
_sr_wrote old Write "$sr/src/Billing.cs" >/dev/null
_sr_wrote stale Write "$sr/src/Billing.cs" >/dev/null
touch -t 202001010000 "$sr_state/sessions/old.touched" "$sr_state/sessions/stale.touched"
out="$(_sr_stop_as old)"; status=$?
expect_status "a record older than a day is ignored" 0 "$status" "$out"
if _sr_ran; then bad "and the check doesn't run for it"; else ok "and the check doesn't run for it"; fi
if [ ! -e "$sr_state/sessions/old.touched" ] && [ ! -e "$sr_state/sessions/stale.touched" ]; then ok "and it is deleted, as is another session's that old"; else bad "and it is deleted, as is another session's that old" "$(ls "$sr_state/sessions")"; fi

# 6. No session_id, or one that can't be a file name, behaves as before: uncommitted source runs the check once.
out="$(_sr_stop '{"hook_event_name":"Stop"}')"; status=$?
expect_status "with no session_id the hook decides from git alone: uncommitted source runs the check, and a failure blocks" 2 "$status" "$out"
if _sr_ran; then ok "and the check ran"; else bad "and the check ran"; fi
out="$(_sr_stop '{"hook_event_name":"Stop"}')"; expect_status "and the same failure isn't reported twice" 0 $? "$out"
printf '// another change\n' >> "$sr/src/Billing.cs"; rm -f "$sr_state/check-ran"
out="$(_sr_stop_as '../../escape')"; status=$?
expect_status "a session_id that isn't a plain name behaves the same" 2 "$status" "$out"
printf '// and another\n' >> "$sr/src/Billing.cs"
out="$(_sr_stop '{"session_id":"","hook_event_name":"Stop"}')"; expect_status "so does an empty one" 2 $? "$out"

# 7. What stays as it was: the builder marker, SATT_STOP_CHECK=0 and a project with no tools/check.sh.
printf '// once more\n' >> "$sr/src/Billing.cs"; rm -f "$sr_state/check-ran"
_sr_wrote marked Write "$sr/src/Billing.cs" >/dev/null
: > "$sr_state/building"
out="$(_sr_stop_as marked)"; status=$?
expect_status "a session with a record leaves a builder's half-built files alone" 0 "$status" "$out"
rm -f "$sr_state/building"
out="$(SATT_STOP_CHECK=0 _sr_stop_as marked)"; expect_status "SATT_STOP_CHECK=0 turns the Stop hook off for it" 0 $? "$out"
SATT_STOP_CHECK=0 _sr_wrote off Write "$sr/src/Billing.cs" >/dev/null
if [ ! -e "$sr_state/sessions/off.touched" ]; then ok "and the record with it"; else bad "and the record with it"; fi
mv "$sr/tools/check.sh" "$sr/tools/check.sh.away"
out="$(_sr_stop_as marked)"; expect_status "a project with no tools/check.sh ends the turn" 0 $? "$out"
mv "$sr/tools/check.sh.away" "$sr/tools/check.sh"
if _sr_ran; then bad "the check isn't run while the builder marker, the switch or a missing script excuses it"; else ok "the check isn't run while the builder marker, the switch or a missing script excuses it"; fi
out="$(_sr_stop_as marked)"; expect_status "and the record still blocks once those are gone" 2 $? "$out"

# 8. Work that is committed ends the record: the check passed in the commit, and what differs later is another's.
rm -f "$sr_state/fail" "$sr_state/check-ran"
git -C "$sr" add -A >/dev/null 2>&1; git_q -C "$sr" commit -qm "the build session's work" >/dev/null 2>&1
out="$(_sr_stop_as marked)"; status=$?
expect_status "a session whose source is all committed ends its turn" 0 "$status" "$out"
if [ ! -e "$sr_state/sessions/marked.touched" ] && ! _sr_ran; then ok "and its record is removed without running the check"; else bad "and its record is removed without running the check" "$(ls "$sr_state/sessions")"; fi
put "$sr/docs/more.md" '# more'
out="$(_sr_stop '{"hook_event_name":"Stop"}')"; expect_status "with no session_id, a Markdown-only change ends the turn, as before" 0 $? "$out"

# The hooks are wired in settings.json: the snapshot before a command, the record after a file tool or a command
# (a failing one too), and the hook runs under macOS's bash 3.2 and BSD tools, so it holds none of the forms they lack.
wiring="$(awk '/^    "[A-Za-z]+": \[/ { ev = $1; m = ""; gsub(/[":]/, "", ev) } /"matcher"/ { split($0, a, "\""); m = a[4] }
  /session-touched\.sh/ { print ev ";" m ";" ($0 ~ / before"/ ? "before" : "after") }' "$src/framework/.claude/settings.json")"
[ "$wiring" = "PreToolUse;Bash|PowerShell;before${sr_nl}PostToolUse;Edit|Write|MultiEdit|NotebookEdit;after${sr_nl}PostToolUse;Bash|PowerShell;after${sr_nl}PostToolUseFailure;Bash|PowerShell;after" ] \
  && ok "settings.json runs the record hook before Bash and PowerShell, after them (a failing one too) and after Edit, Write, MultiEdit and NotebookEdit" \
  || bad "settings.json runs the record hook before Bash and PowerShell, after them (a failing one too) and after Edit, Write, MultiEdit and NotebookEdit" "$wiring"
bash4=$(grep -nE '^[^#]*(\$\{[A-Za-z_0-9]+(\[[^]]*\])?(,,|\^\^)\}|(declare|local|typeset) +-[a-zA-Z]*A|(^|[;&| ])(mapfile|readarray) +|(^|[;&| ])coproc +[A-Za-z]|[[:space:]]\|&[[:space:]]|\$\{[A-Za-z_0-9@*]+(\[[^]]*\])?: -[0-9]|stat +-c|date +-d|sed +-i|readlink +-f|-printf|-delete)' \
  "$sr_hooks/session-touched.sh" "$sr_hooks/stop-check.sh" "$sr_hooks/release-check.sh" "$sr_hooks/orphan-report.sh" || true)
if [ -z "$bash4" ]; then ok "the Stop hook, the record hook, the release check and the orphan report use no bash 4 form and no GNU-only tool flag"
else bad "the Stop hook, the record hook, the release check and the orphan report use no bash 4 form and no GNU-only tool flag" "$bash4"; fi

# --- Release check hook -------------------------------------------------------------------------
# A SessionStart hook says when the installed version is older than the latest release tag on GitHub. The tests run it
# in a throwaway project with stubs first on PATH: a git that records its calls and prints a scripted tag list, and a
# timeout that records its arguments. No request leaves the machine.
echo "release check hook"
rc_hook="$src/framework/.claude/hooks/release-check.sh"
rc="$work/release-check"; rc_proj="$rc/proj"; rc_state="$rc_proj/.satt/state"
mkdir -p "$rc_proj/.satt" "$rc/bin" "$rc/bin_nt" "$rc/bin_none"
put "$rc/bin/git" '#!/bin/bash
printf "%s\n" "git $* prompt=${GIT_TERMINAL_PROMPT:-unset}" >> "$RC_LOG"
if [ -n "${RC_GIT_FAIL:-}" ]; then exit "$RC_GIT_FAIL"; fi
while IFS= read -r l; do printf "%s\n" "$l"; done < "$RC_TAGS"'
put "$rc/bin/timeout" '#!/bin/bash
printf "%s\n" "timeout $*" >> "$RC_LOG"
shift
exec "$@"'
cp "$rc/bin/git" "$rc/bin_nt/git"
chmod +x "$rc/bin/git" "$rc/bin/timeout" "$rc/bin_nt/git"
rc_tags() { # rc_tags <tag>…: what the stub git lists, each as a line of git ls-remote
  : > "$rc/tags"
  for t in "$@"; do printf '8cb76061505469ebdd9a3488e9892e4e36f398ba\trefs/tags/%s\n' "$t" >> "$rc/tags"; done
}
rc_project() { # rc_project <manifest version line text>: a fresh project, with no cache and no recorded calls
  rm -rf "$rc_state" "$rc/calls"
  printf '# saasallthethings %s\n# source abc1234\n# tools claude\n0000\t.satt/rules.md\n' "$1" > "$rc_proj/.satt/manifest"
}
rc_run() { # rc_run [VAR=value…]: the hook from outside the project (CLAUDE_PROJECT_DIR names it), stubs first on PATH
  (cd "$rc" && printf '{"hook_event_name":"SessionStart","source":"startup"}' \
    | env CLAUDE_PROJECT_DIR="$rc_proj" PATH="$rc/bin:$PATH" RC_LOG="$rc/calls" RC_TAGS="$rc/tags" "$@" "$BASH" "$rc_hook" 2>&1)
}
rc_git_calls() { local n; n="$(grep -c '^git ' "$rc/calls" 2>/dev/null)"; echo "${n:-0}"; }
rc_says() { # rc_says <installed> <latest>: the hook's one line of JSON
  local t="SaaSAllTheThings $1 is installed, and the latest release is $2. Ask the agent to upgrade it when it suits you."
  printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s Tell the human this once, in your first reply."}}' "$t" "$t"
}
rc_expect_silent() { # rc_expect_silent <what> <output> <status>
  if [ -z "$2" ] && [ "$3" -eq 0 ]; then ok "$1"; else bad "$1 (exit $3)" "$2"; fi
  return 0
}

rc_tags v0.14.0 v0.15.0 v0.16.0
rc_project "0.15.0"
out="$(rc_run)"; status=$?
[ "$out" = "$(rc_says 0.15.0 0.16.0)" ] && [ "$status" -eq 0 ] && ok "a project behind the latest release is told so, as one line of JSON for the human and for Claude" \
  || bad "a project behind the latest release is told so, as one line of JSON for the human and for Claude (exit $status)" "$out"
if command -v node >/dev/null 2>&1; then
  if printf '%s' "$out" | node -e 'const j = JSON.parse(require("fs").readFileSync(0, "utf8")); process.exit(j.systemMessage.indexOf("0.15.0") > 0 && j.systemMessage.indexOf("0.16.0") > 0 && j.hookSpecificOutput.hookEventName === "SessionStart" && j.hookSpecificOutput.additionalContext.indexOf(j.systemMessage) === 0 ? 0 : 1)' 2>/dev/null; then
    ok "and the line parses as JSON, with the installed and the latest version in the message and the instruction in Claude's text"
  else bad "and the line parses as JSON, with the installed and the latest version in the message and the instruction in Claude's text" "$out"; fi
fi
expect_output "the instruction to Claude is to say it once, in the first reply" 'additionalContext":"[^"]* Tell the human this once, in your first reply\."' "$out"
[ -s "$rc_state/latest-release" ] && [ "$(cat "$rc_state/latest-release")" = "0.16.0" ] && ok "the version found is kept in .satt/state/latest-release" \
  || bad "the version found is kept in .satt/state/latest-release" "$(cat "$rc_state/latest-release" 2>/dev/null)"
expect_output "the lookup is git ls-remote of the release tags, with no prompt, under timeout 5" \
  '^timeout 5 git ls-remote --tags --refs https://github.com/Freakling/SaaSAllTheThings.git refs/tags/v\*'$'\n''git ls-remote --tags --refs https://github.com/Freakling/SaaSAllTheThings.git refs/tags/v\* prompt=0$' "$(cat "$rc/calls")"

rc_tags v1.14.0; rc_project "1.9.0"
out="$(rc_run)"; [ "$out" = "$(rc_says 1.9.0 1.14.0)" ] && ok "1.9.0 is below 1.14.0: the versions are compared as numbers" || bad "1.9.0 is below 1.14.0: the versions are compared as numbers" "$out"
rc_tags v1.9.0; rc_project "1.14.0"
out="$(rc_run)"; status=$?; rc_expect_silent "1.14.0 is not below 1.9.0" "$out" "$status"
rc_tags v0.9.0 v0.9.1 v0.10.0 v0.2.0; rc_project "0.9.1"
out="$(rc_run)"; [ "$out" = "$(rc_says 0.9.1 0.10.0)" ] && ok "the highest tag is chosen by numeric fields: v0.10.0 is above v0.9.1" || bad "the highest tag is chosen by numeric fields: v0.10.0 is above v0.9.1" "$out"

rc_tags v0.15.0 v0.16.0; rc_project "0.16.0"
out="$(rc_run)"; status=$?; rc_expect_silent "an install at the latest release is silent" "$out" "$status"
rc_project "0.17.0"
out="$(rc_run)"; status=$?; rc_expect_silent "an install newer than the latest release is silent" "$out" "$status"
rc_project "0.15.0 + unreleased (abc1234)"
out="$(rc_run)"; [ "$out" = "$(rc_says 0.15.0 0.16.0)" ] && ok "' + unreleased (abc)' is read as its version" || bad "' + unreleased (abc)' is read as its version" "$out"
rc_project "0.16.0 + unreleased (abc1234)"
out="$(rc_run)"; status=$?; rc_expect_silent "an unreleased install of the latest version is silent" "$out" "$status"
printf '# saasallthethings 0.15.0\r\n# tools claude\r\n' > "$rc_proj/.satt/manifest"; rm -rf "$rc_state"
out="$(rc_run)"; [ "$out" = "$(rc_says 0.15.0 0.16.0)" ] && ok "a manifest with CRLF line ends is read" || bad "a manifest with CRLF line ends is read" "$out"

# The answer is looked up at most once a day.
rc_project "0.15.0"; mkdir -p "$rc_state"; printf '0.16.0\n' > "$rc_state/latest-release"
out="$(rc_run)"; status=$?
[ "$out" = "$(rc_says 0.15.0 0.16.0)" ] && [ "$(rc_git_calls)" -eq 0 ] && ok "a cache less than a day old answers without calling git" \
  || bad "a cache less than a day old answers without calling git (exit $status, $(rc_git_calls) calls)" "$out"
touch -t 202001010000 "$rc_state/latest-release"; rc_tags v0.15.0 v0.17.0
out="$(rc_run)"
[ "$out" = "$(rc_says 0.15.0 0.17.0)" ] && [ "$(rc_git_calls)" -eq 1 ] && ok "a cache a day old calls git once and takes the new answer" \
  || bad "a cache a day old calls git once and takes the new answer ($(rc_git_calls) calls)" "$out"
out="$(rc_run)"
[ "$out" = "$(rc_says 0.15.0 0.17.0)" ] && [ "$(rc_git_calls)" -eq 1 ] && ok "and the next session that day calls it no more" \
  || bad "and the next session that day calls it no more ($(rc_git_calls) calls)" "$out"
rc_project "0.15.0"; mkdir -p "$rc_state"; printf 'rubbish\n' > "$rc_state/latest-release"
out="$(rc_run)"; status=$?; rc_expect_silent "a cache that holds no version is silent" "$out" "$status"
[ "$(rc_git_calls)" -eq 0 ] && ok "and is not looked up again that day" || bad "and is not looked up again that day ($(rc_git_calls) calls)"

# A lookup that fails prints nothing, exits 0 and is not tried again that day.
rc_project "0.15.0"
out="$(rc_run RC_GIT_FAIL=128)"; status=$?
rc_expect_silent "a failed git prints nothing and exits 0" "$out" "$status"
[ -f "$rc_state/latest-release" ] && [ ! -s "$rc_state/latest-release" ] && ok "and leaves an empty cache, so the next try is tomorrow" || bad "and leaves an empty cache, so the next try is tomorrow"
out="$(rc_run RC_GIT_FAIL=128)"; status=$?
[ "$(rc_git_calls)" -eq 1 ] && rc_expect_silent "and git isn't called again that day" "$out" "$status" || bad "and git isn't called again that day ($(rc_git_calls) calls)"
rc_project "0.15.0"
out="$(rc_run RC_GIT_FAIL=124)"; status=$?; rc_expect_silent "a git that times out prints nothing and exits 0" "$out" "$status"
rc_project "0.15.0"; mkdir -p "$rc_state"; printf '0.16.0\n' > "$rc_state/latest-release"; touch -t 202001010000 "$rc_state/latest-release"
out="$(rc_run RC_GIT_FAIL=128)"
[ "$out" = "$(rc_says 0.15.0 0.16.0)" ] && [ "$(cat "$rc_state/latest-release")" = "0.16.0" ] && ok "a failed lookup keeps the old value" || bad "a failed lookup keeps the old value" "$out"
out="$(rc_run RC_GIT_FAIL=128)"
[ "$(rc_git_calls)" -eq 1 ] && ok "and touches the file, so the next try is tomorrow" || bad "and touches the file, so the next try is tomorrow ($(rc_git_calls) calls)"
rc_project "0.15.0"; mkdir -p "$rc_state"   # the state folder exists, as PATH holds no mkdir below
out="$(cd "$rc" && printf '{}' | env CLAUDE_PROJECT_DIR="$rc_proj" PATH="$rc/bin_none" "$BASH" "$rc_hook" 2>&1)"; status=$?
rc_expect_silent "no git on the machine prints nothing and exits 0" "$out" "$status"
[ -f "$rc_state/latest-release" ] && [ ! -s "$rc_state/latest-release" ] && ok "and leaves an empty cache" || bad "and leaves an empty cache"
rc_tags v0.16.0; rc_project "0.15.0"; mkdir -p "$rc_state"
out="$(cd "$rc" && printf '{}' | env CLAUDE_PROJECT_DIR="$rc_proj" PATH="$rc/bin_nt" RC_LOG="$rc/calls" RC_TAGS="$rc/tags" "$BASH" "$rc_hook" 2>&1)"
[ "$out" = "$(rc_says 0.15.0 0.16.0)" ] && ok "without timeout on the machine the lookup still runs" || bad "without timeout on the machine the lookup still runs" "$out"

# Tags of another shape are ignored.
rc_tags v2.0.0-rc1 latest v1.0 v1.2.3.4 v3.0.0x vv4.0.0 'v9.9.9^{}' v0.16.0 v0.15.0
rc_project "0.15.0"
out="$(rc_run)"; [ "$out" = "$(rc_says 0.15.0 0.16.0)" ] && ok "tags such as v2.0.0-rc1, latest and v1.0 are ignored" || bad "tags such as v2.0.0-rc1, latest and v1.0 are ignored" "$out"
rc_tags v2.0.0-rc1 latest v1.0
rc_project "0.15.0"
out="$(rc_run)"; status=$?
rc_expect_silent "a list with no v<major>.<minor>.<patch> tag is silent" "$out" "$status"
[ -f "$rc_state/latest-release" ] && [ ! -s "$rc_state/latest-release" ] && ok "and keeps no version" || bad "and keeps no version" "$(cat "$rc_state/latest-release" 2>/dev/null)"

# The switch, a missing manifest, and a manifest with no version.
rc_tags v0.16.0
rc_project "0.15.0"
out="$(rc_run SATT_RELEASE_CHECK=0)"; status=$?
if [ ! -e "$rc/calls" ] && [ ! -e "$rc_state" ]; then rc_expect_silent "SATT_RELEASE_CHECK=0 turns it off: silent, no request and no state" "$out" "$status"
else bad "SATT_RELEASE_CHECK=0 turns it off: silent, no request and no state" "$(cat "$rc/calls" 2>/dev/null)"; fi
rc_project "0.15.0"; rm -f "$rc_proj/.satt/manifest"
out="$(rc_run)"; status=$?
[ ! -e "$rc/calls" ] && rc_expect_silent "no .satt/manifest is silent and makes no request" "$out" "$status" || bad "no .satt/manifest is silent and makes no request"
printf '# tools claude\n0000\t.satt/rules.md\n' > "$rc_proj/.satt/manifest"
out="$(rc_run)"; status=$?
[ ! -e "$rc/calls" ] && rc_expect_silent "a manifest with no version line is silent and makes no request" "$out" "$status" || bad "a manifest with no version line is silent and makes no request"
rc_project "dev"
out="$(rc_run)"; status=$?
[ ! -e "$rc/calls" ] && rc_expect_silent "a version line that isn't a version is silent and makes no request" "$out" "$status" || bad "a version line that isn't a version is silent and makes no request"
out="$(cd "$rc" && printf '{}' | env CLAUDE_PROJECT_DIR="$rc/nowhere" PATH="$rc/bin:$PATH" RC_LOG="$rc/calls" RC_TAGS="$rc/tags" "$BASH" "$rc_hook" 2>&1)"; status=$?
rc_expect_silent "a project folder that doesn't exist is silent" "$out" "$status"

# The hook is not part of the check, so a warning can't fail it; it is wired at session start, and installed.
if grep -rqF 'release-check' "$src/framework/tools" "$src/framework/.githooks" "$src/framework/.claude/hooks/stop-check.sh"; then
  bad "the check, the git hooks and the Stop hook don't run the release check, so a warning never fails them"
else ok "the check, the git hooks and the Stop hook don't run the release check, so a warning never fails them"; fi
wiring="$(awk '/^    "[A-Za-z]+": \[/ { ev = $1; m = ""; gsub(/[":]/, "", ev) } /"matcher"/ { split($0, a, "\""); m = a[4] }
  /release-check\.sh/ { hit = 1 } hit && /"timeout"/ { t = $0; gsub(/[^0-9]/, "", t); print ev ";" m ";" t; hit = 0 }' "$src/framework/.claude/settings.json")"
[ "$wiring" = "SessionStart;startup|resume;10" ] && ok "settings.json runs the release check at SessionStart, on startup and resume, with a 10 second timeout" \
  || bad "settings.json runs the release check at SessionStart, on startup and resume, with a 10 second timeout" "$wiring"
expect_output "the hook says what it is in the header the other hooks use" '^# SaaSAllTheThings release check · Claude Code hook · framework-owned: replaced on upgrade\.' "$(sed -n 2p "$rc_hook")"
expect_output "and how to turn it off" 'SATT_RELEASE_CHECK=0 turns it off' "$(cat "$rc_hook")"
grep -qF 'release check' "$src/PRIVACY.md" && grep -qF 'SATT_RELEASE_CHECK=0' "$src/PRIVACY.md" && grep -qF 'apart from the release check below' "$src/PRIVACY.md" \
  && ok "PRIVACY.md says what the release check reads, and how to turn it off" || bad "PRIVACY.md says what the release check reads, and how to turn it off"

# --- Orphan report hook -------------------------------------------------------------------------
# A SessionStart hook lists long-running processes whose parent is gone. The tests run it with stubs first on PATH: a
# uname that names the system, a ps and a powershell.exe that print scripted process rows, a timeout that records its
# first argument, and a kill, a taskkill and a pkill that record any call (there must be none). No real process list is
# read, and nothing is stopped.
echo "orphan report hook"
op_hook="$src/framework/.claude/hooks/orphan-report.sh"
op="$work/orphan-report"; op_cwd="$op/cwd"
mkdir -p "$op/bin" "$op/bin_nt" "$op/bin_nops" "$op/bin_none" "$op_cwd"
put "$op/bin/uname" '#!/bin/bash
printf "%s\n" "uname $*" >> "$OP_LOG"
printf "%s\n" "$OP_UNAME"'
put "$op/bin/ps" '#!/bin/bash
printf "%s\n" "ps $*" >> "$OP_LOG"
while IFS= read -r l; do printf "%s\n" "$l"; done < "$OP_ROWS"
exit "${OP_EXIT:-0}"'
put "$op/bin/powershell.exe" '#!/bin/bash
printf "%s\n" "powershell.exe $*" >> "$OP_LOG"
while IFS= read -r l; do printf "%s\r\n" "$l"; done < "$OP_ROWS"
exit "${OP_EXIT:-0}"'
put "$op/bin/timeout" '#!/bin/bash
printf "%s\n" "timeout $1" >> "$OP_LOG"
if [ -n "${OP_TIMED_OUT:-}" ]; then exit 124; fi
shift
exec "$@"'
for s in kill taskkill pkill; do put "$op/bin/$s" '#!/bin/bash
printf "%s\n" "$0 $*" >> "$OP_SIGNALS"'; done
cp "$op/bin/uname" "$op/bin_nt/uname"; cp "$op/bin/powershell.exe" "$op/bin_nt/powershell.exe"; cp "$op/bin/uname" "$op/bin_nops/uname"
chmod +x "$op/bin/"* "$op/bin_nt/"* "$op/bin_nops/"*
op_rows() { # op_rows <row>…: the process list the stubs print
  : > "$op/rows"
  local l; for l in "$@"; do printf '%s\n' "$l" >> "$op/rows"; done
}
op_run() { # op_run <win|ps> [VAR=value…]: the hook from an empty folder, stubs first on PATH
  local u=Linux; [ "$1" = win ] && u="MINGW64_NT-10.0-26300"; shift
  rm -f "$op/calls"
  (cd "$op_cwd" && printf '{"hook_event_name":"SessionStart","source":"startup"}' \
    | env PATH="$op/bin:$PATH" OP_LOG="$op/calls" OP_ROWS="$op/rows" OP_UNAME="$u" OP_SIGNALS="$op/signals" "$@" "$BASH" "$op_hook" 2>&1)
}
op_says() { # op_says <list>: the hook's one line of JSON for that list of processes
  local t="Processes that outlived the shell that started them (parent gone, over an hour old): $1. They may be left over from an ended session. Stopping them is your call."
  printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s Tell the human this once, in your first reply, and don'"'"'t stop them unless the human asks."}}' "$t" "$t"
}
op_expect_silent() { # op_expect_silent <what> <output> <status>
  if [ -z "$2" ] && [ "$3" -eq 0 ]; then ok "$1"; else bad "$1 (exit $3)" "$2"; fi
  return 0
}

# Windows: the rows are pid, ppid, age in seconds and name, as the PowerShell script prints them (CRLF line ends).
op_rows "4 0 90000 System" "35660 8000 50400 python3.13.exe" "100 4 999999 Registry"
out="$(op_run win)"; status=$?
[ "$out" = "$(op_says 'pid 35660 python3.13 (14 h)')" ] && [ "$status" -eq 0 ] && ok "an hour-old python3.13.exe whose parent row is gone is listed, as one line of JSON for the human and for Claude" \
  || bad "an hour-old python3.13.exe whose parent row is gone is listed, as one line of JSON for the human and for Claude (exit $status)" "$out"
expect_output "on Windows the list is read with PowerShell's Get-CimInstance Win32_Process, under timeout 8" \
  '^uname -s'$'\n''timeout 8'$'\n''powershell.exe -NoProfile -NonInteractive -Command [^'$'\n'']*Get-CimInstance Win32_Process[^'$'\n'']*CreationDate' "$(cat "$op/calls")"
op_rows "500 4 90000 explorer.exe" "35660 500 50400 python3.13.exe"
out="$(op_run win)"; status=$?; op_expect_silent "a process whose parent is alive and older is not listed" "$out" "$status"
op_rows "35660 8000 3540 python3.13.exe"
out="$(op_run win)"; status=$?; op_expect_silent "one that is 59 minutes old is not listed" "$out" "$status"
op_rows "35660 8000 3600 python3.13.exe"
out="$(op_run win)"; [ "$out" = "$(op_says 'pid 35660 python3.13 (1 h)')" ] && ok "and one an hour old is" || bad "and one an hour old is" "$out"
op_rows "500 4 600 cmd.exe" "35660 500 50400 python3.13.exe"
out="$(op_run win)"; [ "$out" = "$(op_says 'pid 35660 python3.13 (14 h)')" ] && ok "a process whose parent row is younger than it (a reused id) is listed" || bad "a process whose parent row is younger than it (a reused id) is listed" "$out"
op_rows "700 0 7200 node.exe"
out="$(op_run win)"; [ "$out" = "$(op_says 'pid 700 node (2 h)')" ] && ok "a ppid of 0 counts as a parent that is gone" || bad "a ppid of 0 counts as a parent that is gone" "$out"
op_rows "21 9 90000 notepad.exe" "22 9 90000 explorer.exe" "23 9 90000 pythonista.exe" "24 9 90000 python2.exe" "25 9 90000 nodemon.exe" "26 9 90000 shell.exe" "27 9 90000 godo.exe" "28 9 90000 python3.x.exe" "29 9 90000 chrome.exe"
out="$(op_run win)"; status=$?; op_expect_silent "notepad.exe, explorer.exe and names that only look like a listed one (pythonista, python2, nodemon, shell, godo, chrome) are not listed" "$out" "$status"
op_rows "31 9 72060 PYTHON.EXE" "32 9 68460 pythonw.exe" "33 9 64860 py.exe" "34 9 61260 Node.exe" "35 9 57660 bash.exe" "36 9 54060 sh.exe" \
  "37 9 50460 Godot_v4.5-stable_win64.exe" "38 9 46860 chrome-headless-shell.exe" "39 9 43260 python3.9.exe" "40 9 39660 python3.exe"
out="$(op_run win)"
[ "$out" = "$(op_says 'pid 31 PYTHON (20 h), pid 32 pythonw (19 h), pid 33 py (18 h), pid 34 Node (17 h), pid 35 bash (16 h), pid 36 sh (15 h), pid 37 Godot_v4.5-stable_win64 (14 h), pid 38 chrome-headless-shell (13 h), pid 39 python3.9 (12 h), pid 40 python3 (11 h)')" ] \
  && ok "python, pythonw, py, node, bash, sh, godot*, chrome-headless-shell, python3 and python3.<n> are listed, in any case and without .exe" \
  || bad "python, pythonw, py, node, bash, sh, godot*, chrome-headless-shell, python3 and python3.<n> are listed, in any case and without .exe" "$out"

# Eleven orphans print the oldest ten, oldest first, and how many more there are.
op_list=(); op_want=""; i=0
while [ $i -le 10 ]; do op_list+=("$((31 + i)) 9 $(((3 + i) * 3600 + 60)) node.exe"); i=$((i + 1)); done
i=10; while [ $i -ge 1 ]; do op_want="${op_want:+$op_want, }pid $((31 + i)) node ($((3 + i)) h)"; i=$((i - 1)); done
op_rows "${op_list[@]}"
out="$(op_run win)"
[ "$out" = "$(op_says "$op_want, and 1 more")" ] && ok "eleven orphans print the oldest ten, oldest first, and \"and 1 more\"" || bad "eleven orphans print the oldest ten, oldest first, and \"and 1 more\"" "$out"
op_rows "${op_list[@]}" "50 9 7200 node.exe" "51 9 7200 node.exe"
out="$(op_run win)"
[ "$out" = "$(op_says "$op_want, and 3 more")" ] && ok "and with thirteen, \"and 3 more\"" || bad "and with thirteen, \"and 3 more\"" "$out"
op_rows "41 9 172800 node.exe" "42 9 176400 node.exe" "43 9 259200 node.exe" "44 9 3599 node.exe"
out="$(op_run win)"
[ "$out" = "$(op_says 'pid 43 node (3 d), pid 42 node (2 d), pid 41 node (48 h)')" ] && ok "ages read as hours up to 48 and as days after" || bad "ages read as hours up to 48 and as days after" "$out"

# A name with odd characters is reduced to [A-Za-z0-9._-] and can't break the JSON.
op_rows '777 8000 7200 Godot"}],"a":"\x'$'\x01''.exe' '778 8000 7300 no"de'
out="$(op_run win)"
[ "$out" = "$(op_says 'pid 778 node (2 h), pid 777 Godotax (2 h)')" ] && ok "a name with quotes, brackets, a backslash and a control character is reduced to its safe characters" \
  || bad "a name with quotes, brackets, a backslash and a control character is reduced to its safe characters" "$out"
if command -v node >/dev/null 2>&1; then
  if printf '%s' "$out" | node -e 'const j = JSON.parse(require("fs").readFileSync(0, "utf8")); process.exit(j.systemMessage.indexOf("Godotax") > 0 && j.hookSpecificOutput.hookEventName === "SessionStart" && j.hookSpecificOutput.additionalContext.indexOf(j.systemMessage) === 0 ? 0 : 1)' 2>/dev/null; then
    ok "and the line parses as JSON, with the same text for the human and for Claude"
  else bad "and the line parses as JSON, with the same text for the human and for Claude" "$out"; fi
fi

# Elsewhere: ps -A -o pid=,ppid=,etime=,comm=, with [[dd-]hh:]mm:ss read into seconds and comm reduced to its base name.
op_rows "  35660     1 14:00:00 python3.13" "  25748     1 2-03:00:00 node" "   4000     1    59:59 bash" "   4001     1 1-00:00:00 sh" \
  "   4002     1 02:00:00 /usr/bin/python3" "   4003     1 2-00:00:00 /Applications/Godot.app/Contents/MacOS/Godot" \
  "   4004     1 2-01:00:00 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "   4005     1 03:00:00 sshd" "   4006     1 2-01:00:00 python"
out="$(op_run ps)"; status=$?
[ "$out" = "$(op_says 'pid 25748 node (2 d), pid 4006 python (2 d), pid 4003 Godot (48 h), pid 4001 sh (24 h), pid 35660 python3.13 (14 h), pid 4002 python3 (2 h)')" ] && [ "$status" -eq 0 ] \
  && ok "ps rows are read: dd-hh:mm:ss, hh:mm:ss and mm:ss (59:59 is under the hour), a path in comm is cut to its base name, sshd and a browser are not listed" \
  || bad "ps rows are read: dd-hh:mm:ss, hh:mm:ss and mm:ss (59:59 is under the hour), a path in comm is cut to its base name, sshd and a browser are not listed (exit $status)" "$out"
expect_output "elsewhere the list is read with ps -A -o pid=,ppid=,etime=,comm=" '^uname -s'$'\n''ps -A -o pid=,ppid=,etime=,comm=$' "$(cat "$op/calls")"
op_rows "  100     1 10-00:00:00 launchd" "  200   100       05:00 zsh" "  201   200 03:00:00 python3" "  300   100 10:00:00 bash" "  301   300 09:00:00 node" "  302   999 08:00:00 py"
out="$(op_run ps)"
[ "$out" = "$(op_says 'pid 302 py (8 h), pid 201 python3 (3 h)')" ] && ok "with ps: a live older parent keeps its child out, a younger parent row and a missing one put it in" \
  || bad "with ps: a live older parent keeps its child out, a younger parent row and a missing one put it in" "$out"

# Silent, and exit 0: the off switch, a list that is empty or garbled, a tool that fails or times out, or is missing.
op_rows "35660 8000 50400 python3.13.exe"
out="$(op_run win SATT_ORPHAN_REPORT=0)"; status=$?
if [ ! -e "$op/calls" ]; then op_expect_silent "SATT_ORPHAN_REPORT=0 turns it off: silent, and the process list isn't read" "$out" "$status"
else bad "SATT_ORPHAN_REPORT=0 turns it off: silent, and the process list isn't read" "$(cat "$op/calls")"; fi
op_rows "35660 8000 50400 python3.13.exe"
out="$(op_run win OP_EXIT=1)"; status=$?; op_expect_silent "a PowerShell that fails prints nothing and exits 0, whatever it printed" "$out" "$status"
out="$(op_run ps OP_EXIT=1)"; status=$?; op_expect_silent "a ps that fails prints nothing and exits 0" "$out" "$status"
out="$(op_run win OP_TIMED_OUT=1)"; status=$?; op_expect_silent "a PowerShell that times out prints nothing and exits 0" "$out" "$status"
op_rows
out="$(op_run win)"; status=$?; op_expect_silent "an empty list is silent" "$out" "$status"
op_rows "not a process list" "x y z" "1 2 notatime python3" "-5 1 99999 node.exe"
out="$(op_run ps)"; status=$?; op_expect_silent "rows that aren't rows are skipped" "$out" "$status"
op_rows "35660 8000 50400 python3.13.exe"
out="$(cd "$op_cwd" && printf '{}' | env PATH="$op/bin_nops" OP_LOG="$op/calls" OP_UNAME=MINGW64_NT-10.0-26300 "$BASH" "$op_hook" 2>&1)"; status=$?
op_expect_silent "no powershell.exe on a Windows machine is silent, and exits 0" "$out" "$status"
out="$(cd "$op_cwd" && printf '{}' | env PATH="$op/bin_nops" OP_LOG="$op/calls" OP_UNAME=Linux "$BASH" "$op_hook" 2>&1)"; status=$?
op_expect_silent "no ps elsewhere is silent, and exits 0" "$out" "$status"
out="$(cd "$op_cwd" && printf '{}' | env PATH="$op/bin_none" "$BASH" "$op_hook" 2>&1)"; status=$?
op_expect_silent "no uname, no ps and no PowerShell is silent, and exits 0" "$out" "$status"
out="$(cd "$op_cwd" && printf '{}' | env PATH="$op/bin_nt" OP_LOG="$op/calls" OP_ROWS="$op/rows" OP_UNAME=MINGW64_NT-10.0-26300 "$BASH" "$op_hook" 2>&1)"
[ "$out" = "$(op_says 'pid 35660 python3.13 (14 h)')" ] && ok "without timeout on the machine the list is still read" || bad "without timeout on the machine the list is still read" "$out"

# It stops nothing and writes nothing.
[ ! -e "$op/signals" ] && ok "a stub kill, taskkill and pkill on PATH are never called" || bad "a stub kill, taskkill and pkill on PATH are never called" "$(cat "$op/signals")"
if [ -z "$(ls -A "$op_cwd")" ]; then ok "the hook writes no file in the folder it runs from"; else bad "the hook writes no file in the folder it runs from" "$(ls -A "$op_cwd")"; fi
sig="$(grep -vE '^[[:space:]]*#' "$op_hook" | grep -iE '(^|[^A-Za-z_-])(kill|taskkill|pkill|killall|Stop-Process|Set-Process|wmic)([^A-Za-z_-]|$)')"
[ -z "$sig" ] && ok "the hook's code names no command that stops or changes a process" || bad "the hook's code names no command that stops or changes a process" "$sig"

# The hook is not part of the check, so a report can't fail it; it is wired at session start, and installed.
if grep -rqF 'orphan-report' "$src/framework/tools" "$src/framework/.githooks" "$src/framework/.claude/hooks/stop-check.sh"; then
  bad "the check, the git hooks and the Stop hook don't run the orphan report, so it never fails them"
else ok "the check, the git hooks and the Stop hook don't run the orphan report, so it never fails them"; fi
wiring="$(awk '/^    "[A-Za-z]+": \[/ { ev = $1; m = ""; gsub(/[":]/, "", ev) } /"matcher"/ { split($0, a, "\""); m = a[4] }
  /orphan-report\.sh/ { hit = 1 } hit && /"timeout"/ { t = $0; gsub(/[^0-9]/, "", t); print ev ";" m ";" t; hit = 0 }' "$src/framework/.claude/settings.json")"
[ "$wiring" = "SessionStart;startup|resume;10" ] && ok "settings.json runs the orphan report at SessionStart, on startup and resume, with a 10 second timeout" \
  || bad "settings.json runs the orphan report at SessionStart, on startup and resume, with a 10 second timeout" "$wiring"
wiring="$(awk '/^    "SessionStart": \[/ { on = 1 } on && /"matcher"/ { n++ } on && /\.claude\/hooks\// { h++ } on && /^    \],?$/ { print n ";" h; on = 0 }' "$src/framework/.claude/settings.json")"
[ "$wiring" = "1;2" ] && ok "and it shares the release check's session-start entry: one matcher, two hooks" || bad "and it shares the release check's session-start entry: one matcher, two hooks" "$wiring"
expect_output "the hook says what it is in the header the other hooks use" '^# SaaSAllTheThings orphan report · Claude Code hook · framework-owned: replaced on upgrade\.' "$(sed -n 2p "$op_hook")"
expect_output "and how to turn it off" 'SATT_ORPHAN_REPORT=0' "$(cat "$op_hook")"
grep -qF 'names, ids and ages of the processes' "$src/PRIVACY.md" && grep -qF 'SATT_ORPHAN_REPORT=0' "$src/PRIVACY.md" && ! grep -qF "Only your app's repository" "$src/PRIVACY.md" \
  && ok "PRIVACY.md says the hook reads process names, ids and ages, stores and sends nothing, and how to turn it off" \
  || bad "PRIVACY.md says the hook reads process names, ids and ages, stores and sends nothing, and how to turn it off"

# --- pre-commit hook ----------------------------------------------------------------------------
echo "pre-commit hook"
out="$(bash tools/setup-clone.sh 2>&1)"; expect_status "setup-clone succeeds" 0 $? "$out"
grep -qs "SaaSAllTheThings" "$(git rev-parse --git-path hooks)/pre-commit" && ok "installs the pre-commit hook" || bad "installs the pre-commit hook" "$out"
grep -qs "SaaSAllTheThings" "$(git rev-parse --git-path hooks)/pre-push" && ok "installs the pre-push hook" || bad "installs the pre-push hook" "$out"
expect_output "setup-clone says it installed both hooks" "setup: pre-push hook installed" "$out"
printf 'public static class Bad { public static Guid G => Guid.NewGuid(); }\n' >> $domain
git add $domain
out="$(git_q commit -qm "broken" 2>&1)"; expect_status "blocks a commit that fails the check" 1 $? "$out"
git reset -q HEAD -- $domain && git checkout -q -- $domain
printf '\n// a harmless change\n' >> $domain
git add $domain
out="$(git_q commit -qm "fine" 2>&1)"; expect_status "allows a commit that passes" 0 $? "$out"
printf '# notes\n' > notes.md && git add notes.md
out="$(git_q commit -qm "docs only" 2>&1)"; expect_status "allows a docs-only commit" 0 $? "$out"
expect_no_output "doesn't run the check for a docs-only commit" "running the project check" "$out"
# A research item changes no code: its note and the records commit without the check.
put product/research/2026-10-15-azure-region.md '# Norway East or West Europe
R1 · Informs: Q4 · Verified as of 2026-10-15 · Size: M'
git add product/research/2026-10-15-azure-region.md
out="$(git_q commit -qm "docs: research the Azure region (R1)" 2>&1)"; status=$?
expect_status "allows a commit with only a research note" 0 "$status" "$out"
expect_no_output "doesn't run the check for a research note" "running the project check" "$out"
printf '# ADR-3 · x\n\n- **Status:** proposed\n' > adr/ADR-3-x.md && git add adr/ADR-3-x.md
out="$(git_q commit -qm "an ADR" 2>&1)"; expect_output "runs the check for an ADR" "running the project check" "$out"
printf 'x\n' > tools/check.sh.satt-new
printf '\n// another change\n' >> $domain && git add $domain
out="$(git_q commit -qm "with satt-new" 2>&1)"; expect_status "refuses while a .satt-new file is unmerged" 1 $? "$out"
rm -f tools/check.sh.satt-new
git reset -q HEAD -- $domain && git checkout -q -- $domain
# B93: in a commit's check only the staged ADRs excuse a violation; a check run by hand reads the ones on disk, and its pass
# is not reused by the commit.
_sa_base="$(git rev-parse HEAD)"; _sa=adr/ADR-8-staged.md; _sa_note="only the staged ones count in a commit"
_sa_adr() { printf '# ADR-8 · x\n\n- **Status:** %s\n- Exception: domain-purity %s\n- Exception: secrets docs/adr8.md\n' "$1" "$domain" > $_sa; }
_sa_refused() { # _sa_refused <what>: the staged change is refused by the check, for the violation, and nothing is committed
  out="$(git_q commit -qm "staged ADRs" 2>&1)"; status=$?
  { [ "$status" -ne 0 ] && [[ $out == *"[domain-purity]"* && $out == *"$_sa_note"* ]] && [ "$(git rev-parse HEAD)" = "$_sa_head" ]; } \
    && ok "a commit is refused when its exception is in $1" || bad "a commit is refused when its exception is in $1 (exit $status)" "$out"
}
printf 'public static class Bad { public static Guid G => Guid.NewGuid(); }\n' >> $domain; git add $domain
_sa_adr accepted; _sa_head="$_sa_base"
out="$(bash tools/check.sh 2>&1)"; expect_status "an accepted ADR on disk excuses a violation in a check run by hand" 0 $? "$out"
expect_no_output "and that check says nothing of staged ADRs" "$_sa_note" "$out"
_sa_refused "an untracked ADR, though a check by hand just passed"
git reset -q -- $domain; _sa_adr proposed; git add $_sa; git_q commit -q --no-verify -m "a proposed ADR"; _sa_head="$(git rev-parse HEAD)"
git add $domain; _sa_adr accepted
_sa_refused "an ADR accepted on disk only"
git update-index --assume-unchanged $_sa
_sa_refused "an ADR whose change git was told to overlook"
git update-index --no-assume-unchanged $_sa
git add $_sa
out="$(CHECK_ADRS=staged bash tools/check.sh --fast --if-changed 2>&1)"; expect_status "a staged accepted ADR excuses the violation" 0 $? "$out"
_sa_adr proposed
out="$(CHECK_ADRS=staged bash tools/check.sh --fast 2>&1)"; expect_status "and it is the staged one that counts, not the one on disk" 0 $? "$out"
expect_output "which the check says" "$_sa_note" "$out"
out="$(arch)"; expect_status "while a check by hand reads the one on disk" 1 $? "$out"
_sa_adr accepted; git reset -q -- $domain; git_q commit -q --no-verify -m "the ADR is accepted"
git add $domain
out="$(git_q commit -qm "code a committed ADR excuses" 2>&1)"; expect_status "a commit passes once its ADR is committed" 0 $? "$out"
# The secrets scan, which a Markdown-only commit gets alone, reads the staged ones too.
git reset -q --hard "$_sa_base"; _sa_adr accepted
put docs/adr8.md "Storage: $fake_key"; git add docs/adr8.md
out="$(git_q commit -qm "docs: a key" 2>&1)"; expect_status "an uncommitted ADR doesn't excuse a secret in a commit" 1 $? "$out"
expect_output "and the commit says why" "$_sa_note" "$out"
git add $_sa
out="$(CHECK_ADRS=staged bash tools/check.sh --secrets 2>&1)"; expect_status "a staged one does" 0 $? "$out"
git reset -q --hard "$_sa_base"; rm -f $_sa docs/adr8.md

# The hook asks the check which staged paths count (--unignored, the fingerprint's one rule) and which tier is due
# (--due): the full tier when it's due, the fast tier otherwise, saying which and why, and it reuses a pass of the
# same files, a builder's for one.
echo "pre-commit tiers"
out="$(printf 'notes.md\nadr/ADR-3-x.md\nsrc/A.cs\nhandbook/r.md\n' | bash tools/check.sh --unignored 2>&1)"
[ "$out" = "adr/ADR-3-x.md"$'\n'"src/A.cs" ] && ok "--unignored keeps the paths the check counts: not Markdown, but an ADR" \
  || bad "--unignored keeps the paths the check counts: not Markdown, but an ADR" "$out"
_pc_base="$(git rev-parse HEAD)"
rm -f .satt/state/last-full
printf '\n// a change while the full tier is due\n' >> $domain; git add $domain
out="$(git_q commit -qm "tiers: due" 2>&1)"; expect_status "commits when the full tier is due" 0 $? "$out"
expect_output "runs the full tier then, saying why" "pre-commit: running the project check, full tier: no full pass recorded yet" "$out"
expect_output "and the check runs it" "check: PASS \(full tier\)" "$out"
printf '\n// a builder change\n' >> $domain
out="$(bash tools/check.sh --fast 2>&1)"; expect_status "a builder's fast pass" 0 $? "$out"
git add $domain
out="$(git_q commit -qm "tiers: not due" 2>&1)"; expect_status "commits when the full tier isn't due" 0 $? "$out"
expect_output "runs the fast tier then, saying why" "pre-commit: running the project check, fast tier: the full tier isn't due, 1 commit since the last full pass \([0-9a-f]{7}, [^)]*\), \[tests\] full-every = 10"$'\n' "$out"
expect_output "and reuses the builder's pass of the same files" "check: PASS \(nothing changed since the last passing run: the fast tier" "$out"
printf '[tests]\nfull-when = handbook/\n' >> tools/check.cfg; git add tools/check.cfg
out="$(git_q commit -qm "tiers: full-when" 2>&1)"
expect_output "a change under tools/ makes the full tier due for its commit" "pre-commit: running the project check, full tier: tools/check.cfg changed \(a dependency" "$out"
put handbook/release.md '# Release'; git add handbook/release.md
out="$(git_q commit -qm "docs: the release handbook" 2>&1)"; expect_status "commits a Markdown full-when path" 0 $? "$out"
expect_output "and runs the check for it, as the full tier" "pre-commit: running the project check, full tier: handbook/release.md changed \(a dependency" "$out"
printf '# notes\n' > notes2.md; git add notes2.md
out="$(git_q commit -qm "docs: other notes" 2>&1)"; expect_no_output "while other Markdown still starts no check" "running the project check" "$out"
printf '\n// after the full-when commits\n' >> $domain; git add $domain
out="$(git_q commit -qm "tiers: after full-when" 2>&1)"; expect_status "commits after the commits that carried full-tier paths" 0 $? "$out"
expect_output "and the next commit gets the fast tier: --due reads the path rule from the changes from HEAD only" "pre-commit: running the project check, fast tier: the full tier isn't due, 2 commits since the last full pass" "$out"
# The check can't run (exit 3): the commit is blocked, and the hook says what to do.
put tools/check.local.sh 'exit 3'
printf '\n// while a step cannot run\n' >> $domain; git add $domain
out="$(git_q commit -qm "tiers: unverified" 2>&1)"; expect_status "pre-commit blocks a commit while the check can't run" 1 $? "$out"
expect_output "and says nothing was committed" "pre-commit: the check couldn't run \(the reason is above\), so nothing was committed" "$out"
git reset -q -- $domain; git checkout -q -- $domain; rm -f tools/check.local.sh
bash tools/check.sh >/dev/null 2>&1   # a full run before the push, as rules.md says
# The pre-push hook runs the full tier, reusing a full pass of the same files and never a fast one; a failure blocks
# the push, and a push that only deletes runs nothing.
echo "pre-push hook"
git init -q --bare "$work/app-origin.git"; git remote add origin "$work/app-origin.git"
out="$(git push -q origin HEAD:refs/heads/main 2>&1)"; expect_status "pre-push lets a passing push through" 0 $? "$out"
expect_output "after the full tier" "pre-push: running the project check, full tier: a push gets the full check" "$out"
expect_output "reusing a full pass of the same files" "nothing changed since the last passing run: the full tier" "$out"
printf '\n// not pushed yet\n' >> $domain
bash tools/check.sh --fast >/dev/null 2>&1
git_q commit -q --no-verify -am "a source change to push"   # a push checks what its commits change: this one changes a source file
out="$(git push -q origin HEAD:refs/heads/other 2>&1)"; expect_status "pre-push passes again" 0 $? "$out"
expect_output "but never on a fast pass: the full tier runs" "check: running the full tier" "$out"
printf 'public static class Bad { public static Guid G => Guid.NewGuid(); }\n' >> $domain
git_q commit -q --no-verify -am "a source change that fails the check"
out="$(git push -q origin HEAD:refs/heads/third 2>&1)"; expect_status "pre-push blocks a push while the full check fails" 1 $? "$out"
expect_output "and says nothing was pushed" "pre-push: the full check fails, so nothing was pushed" "$out"
[ -z "$(git --git-dir="$work/app-origin.git" for-each-ref refs/heads/third)" ] && ok "and the ref doesn't reach the remote" || bad "a blocked push reached the remote"
out="$(git push -q origin :refs/heads/other 2>&1)"; expect_status "a push that only deletes goes through" 0 $? "$out"
expect_no_output "without the check" "running the project check" "$out"
git reset -q --hard HEAD~1   # the commit that fails the check goes; the one before it is still unpushed
put tools/check.local.sh 'exit 3'
out="$(git push -q origin HEAD:refs/heads/fourth 2>&1)"; expect_status "pre-push blocks a push while the check can't run" 1 $? "$out"
expect_output "and says nothing was pushed" "pre-push: the check couldn't run \(the reason is above\), so nothing was pushed" "$out"
rm -f tools/check.local.sh; git remote remove origin
git reset -q --hard "$_pc_base"; rm -f .satt/state/last-reported

# Without tools/cfg.sh the check can't read its settings: every mode exits 3, so --secrets never reads as a secret found.
_nocfg="$work/no-cfg"; new_repo "$_nocfg"; mkdir -p "$_nocfg/tools"
cp "$src/framework/tools/check.sh" "$src/framework/tools/archcheck.awk" "$_nocfg/tools/"
out="$(cd "$_nocfg" && bash tools/check.sh --secrets 2>&1)"; expect_status "--secrets exits 3 without tools/cfg.sh" 3 $? "$out"
expect_output "and says tools/cfg.sh is missing" "check: tools/cfg.sh is missing" "$out"
out="$(cd "$_nocfg" && bash tools/check.sh --fingerprint 2>&1)"; expect_status "and so does --fingerprint" 3 $? "$out"

# The hooks' fallbacks, with a stand-in check that records how it was run: --due with no answer runs the full tier, a
# check.sh that can't answer --unignored leaves every staged path counted, and the pre-push hook refuses a push of
# commits from a prototype's checkout (B76) and runs nothing without tools/check.sh. Marker files switch the stand-in's answers.
_hk="$work/hook-standin"; new_repo "$_hk"; mkdir -p "$_hk/tools"
put "$_hk/tools/check.sh" 'case "${1:-}" in
  --secrets) exit 0 ;;
  --unignored) [ -f unignored-fails ] && exit 3; grep -v "\.md$"; exit 0 ;;
  --due) [ -f due-silent ] && exit 0; echo "check: full tier not due: 1 commit since the last full pass (abc1234, x), [tests] full-every = 10"; exit 0 ;;
esac
echo "$*" > ran; exit 0'
_pc_in() { (cd "$_hk" && bash "$src/framework/.githooks/pre-commit" 2>&1); }
_pp_in() { (cd "$_hk" && printf 'refs/heads/x %s refs/heads/x 0000000000000000000000000000000000000000\n' "$(git rev-parse HEAD)" \
  | bash "$src/framework/.githooks/pre-push" 2>&1); }
_hk_ran() { cat "$_hk/ran" 2>/dev/null; }
(cd "$_hk" && printf 'x\n' > a.cs && git add a.cs && : > due-silent)
out="$(_pc_in)"; expect_status "pre-commit: --due with no answer still lets a passing commit through" 0 $? "$out"
expect_output "and runs the full tier, saying why" "pre-commit: running the project check, full tier: 'bash tools/check.sh --due' gave no answer" "$out"
[ "$(_hk_ran)" = "--full --if-changed" ] && ok "the full tier is what it asks for" || bad "pre-commit asked for: $(_hk_ran)"
(cd "$_hk" && rm -f due-silent ran && git reset -q -- a.cs && printf '# n\n' > n.md && git add n.md)
out="$(_pc_in)"; expect_no_output "pre-commit: a Markdown-only commit starts no check" "running the project check" "$out"
: > "$_hk/unignored-fails"
out="$(_pc_in)"; expect_output "but when check.sh can't answer --unignored, every staged path counts and the check runs" "running the project check, fast tier" "$out"
[ "$(_hk_ran)" = "--fast --if-changed" ] && ok "on the tier --due names" || bad "pre-commit asked for: $(_hk_ran)"
rm -f "$_hk/ran" "$_hk/unignored-fails"
out="$(_pp_in)"; expect_status "pre-push runs the stand-in check" 0 $? "$out"
[ "$(_hk_ran)" = "--full --if-changed" ] && ok "pre-push asks for the full tier" || bad "pre-push asked for: $(_hk_ran)"
rm -f "$_hk/ran"; put "$_hk/tools/prototype.sh" 'exit 0'
out="$(_pp_in)"; expect_status "pre-push in a prototype refuses a push of commits (B76)" 1 $? "$out"
expect_output "and says why and what to do" "pre-push: a push from a prototype is refused; nothing was pushed\." "$out"
[ -z "$(_hk_ran)" ] && [[ $out != *"running the project check"* ]] && ok "and runs no check there" || bad "pre-push ran the check in a prototype" "$out"
# A documentation-only commit (the HEAD here changes only Markdown) is refused in a prototype too.
(cd "$_hk" && printf '# doc\n' > doc.md && git add doc.md && git_q commit -qm "docs only") >/dev/null 2>&1
rm -f "$_hk/ran"; out="$(_pp_in)"; expect_status "pre-push in a prototype refuses a push of documentation only" 1 $? "$out"
[ -z "$(_hk_ran)" ] && [[ $out != *"no check runs"* ]] && ok "and runs no check for it" || bad "pre-push ran a check for documentation in a prototype" "$out"
# A push that only deletes a ref sends no commit, so it goes through in a prototype.
out="$(cd "$_hk" && printf 'refs/heads/x 0000000000000000000000000000000000000000 refs/heads/x %s\n' "$(git rev-parse HEAD)" | bash "$src/framework/.githooks/pre-push" 2>&1)"
expect_status "pre-push in a prototype lets a push that only deletes a ref through" 0 $? "$out"
rm -f "$_hk/tools/prototype.sh"; mv "$_hk/tools/check.sh" "$_hk/check.sh.away"
out="$(_pp_in)"; expect_status "pre-push without tools/check.sh lets the push through" 0 $? "$out"
[ -z "$(_hk_ran)" ] && [[ $out != *"running the project check"* ]] && ok "and runs no check" || bad "pre-push ran a check without tools/check.sh" "$out"

# A push that changes only paths the check doesn't count runs no check, so a clone without the toolchain can push
# documentation; a push whose changes the hook can't read runs it. Real pushes to a bare remote, with a check that fails
# (check-fails) or can't run (check-cant) and the real --unignored, which reads [tests] full-when from tools/check.cfg.
echo "pre-push: documentation only"
_pq="$work/push-docs"; _pqo="$work/push-docs-origin.git"; new_repo "$_pq"; mkdir -p "$_pq/tools"
cp "$src/framework/tools/check.sh" "$_pq/tools/real-check.sh"; cp "$src/framework/tools/cfg.sh" "$src/framework/tools/archcheck.awk" "$_pq/tools/"
put "$_pq/tools/check.cfg" $'[project]\nstack = none\n[tests]\nfull-when = handbook/'
put "$_pq/tools/check.sh" 'case "${1:-}" in
  --unignored) [ -f unignored-fails ] && exit 3; exec bash tools/real-check.sh --unignored ;;
esac
echo "$*" > ran
[ -f check-fails ] && exit 1
[ -f check-cant ] && exit 3
exit 0'
put "$_pq/.git/hooks/pre-push" '#!/bin/sh'$'\n''exec bash "'"$src"'/framework/.githooks/pre-push" "$@"'; chmod +x "$_pq/.git/hooks/pre-push"
git init -q --bare "$_pqo"; git -C "$_pq" remote add origin "$_pqo"; git -C "$_pq" branch -M main
_pq_commit() { # _pq_commit <message> <path>...: a commit of each path, without the hooks
  (cd "$_pq" && m="$1"; shift; for f in "$@"; do mkdir -p "$(dirname "$f")"; printf '%s\n' "$f $RANDOM" >> "$f"; git add "$f"; done; git_q commit -q --no-verify -m "$m")
}
_pq_push() { out="$(cd "$_pq" && git push -q origin "$@" 2>&1)"; status=$?; }   # the output and exit status of a push
_pq_ran() { cat "$_pq/ran" 2>/dev/null; }
_pq_runs() { # _pq_runs <what>: the last push ran the full tier and was blocked by the failing check
  { [ "$status" -ne 0 ] && [ "$(_pq_ran)" = "--full --if-changed" ] && [[ $out == *"pre-push: the full check fails"* ]]; } \
    && ok "pre-push runs the full tier for $1" || bad "pre-push runs the full tier for $1 (exit $status, ran: $(_pq_ran))" "$out"
  rm -f "$_pq/ran"
}
_pq_quiet() { # _pq_quiet <what>: the last push went through with no check, and said why
  { [ "$status" -eq 0 ] && [ -z "$(_pq_ran)" ] && [[ $out == *"pre-push: no check runs: the commits it sends change only paths the check doesn't count"* ]]; } \
    && ok "pre-push runs no check for $1, and says why" || bad "pre-push runs no check for $1 (exit $status, ran: $(_pq_ran))" "$out"
  rm -f "$_pq/ran"
}
: > "$_pq/check-fails"
_pq_push main; _pq_runs "a first push, with no remote-tracking ref to compare with"
rm -f "$_pq/check-fails" "$_pq/ran"
_pq_push main; expect_status "a first push passes once the check does" 0 "$status" "$out"
: > "$_pq/check-fails"; rm -f "$_pq/ran"
_pq_commit "docs" docs/a.md
_pq_push main; _pq_quiet "a push of one Markdown file, while the check fails"
_pq_commit "a source file" src/A.cs
_pq_push main; _pq_runs "a push that changes a source file"
rm -f "$_pq/check-fails" "$_pq/ran"; _pq_push main; expect_status "and the source file goes through once the check passes" 0 "$status" "$out"
: > "$_pq/check-fails"; rm -f "$_pq/ran"
: > "$_pq/check-cant"; rm -f "$_pq/check-fails"
_pq_commit "docs" docs/b.md
_pq_push main; _pq_quiet "Markdown while the check can't run either"
rm -f "$_pq/check-cant"; : > "$_pq/check-fails"
git -C "$_pq" checkout -q -b notes
_pq_commit "docs on a new branch" docs/n.md
_pq_push notes; _pq_quiet "a new branch that carries only documentation"
git -C "$_pq" checkout -q main
_pq_commit "a handbook the check reads" handbook/r.md
_pq_push main; _pq_runs "Markdown under [tests] full-when"
git -C "$_pq" reset -q --hard HEAD~1
_pq_commit "a decision record" adr/ADR-1-x.md
_pq_push main; _pq_runs "Markdown in adr/"
git -C "$_pq" reset -q --hard HEAD~1
(cd "$_pq" && git mv src/A.cs docs/renamed.md && git_q commit -q --no-verify -m "a source file becomes a note")
_pq_push main; _pq_runs "a rename from a source file to Markdown, counted by the old name"
git -C "$_pq" reset -q --hard HEAD~1
git -C "$_pq" checkout -q -b side main
_pq_commit "a source file on another branch" src/C.cs
git -C "$_pq" checkout -q main
_pq_commit "docs on main" docs/c.md
_pq_push main side; _pq_runs "two refs when one carries a source change"
[ -z "$(git --git-dir="$_pqo" for-each-ref refs/heads/side)" ] && ok "and neither ref reaches the remote" || bad "a blocked push reached the remote"
rm -f "$_pq/ran"; _pq_push main; _pq_quiet "the ref that carries only Markdown, pushed alone"
# The remote's commit isn't in this clone: someone else pushed, so the hook can't tell what differs.
_pq2="$work/push-docs-other"; git clone -q "$_pqo" "$_pq2" 2>/dev/null
(cd "$_pq2" && printf 'x\n' > elsewhere.txt && git add elsewhere.txt && git_q commit -q -m "elsewhere" && git push -q origin HEAD:main) >/dev/null 2>&1
_pq_commit "docs here" docs/d.md
_pq_push main; _pq_runs "a push whose remote commit this clone doesn't have"
git -C "$_pq" fetch -q origin; git -C "$_pq" reset -q --hard origin/main; rm -f "$_pq/ran"
_pq_commit "docs after the fetch" docs/e.md
_pq_push main; _pq_quiet "Markdown once the remote's commit is here"
: > "$_pq/unignored-fails"
_pq_commit "docs while the check can't say what counts" docs/f.md
_pq_push main; _pq_runs "Markdown when check.sh can't answer --unignored"
rm -f "$_pq/unignored-fails" "$_pq/check-fails" "$_pq/ran"

# A nested clone in an ignored folder is listed by ls-files as a directory. It doesn't block a
# commit, but a real upgrade file still does while the clone is there.
printf '/clones/\n' >> .git/info/exclude
mkdir -p clones/nested && (cd clones/nested && git init -q && git_q commit -q --allow-empty -m nested) >/dev/null 2>&1
out="$(git_q commit -q --allow-empty -m "with a nested clone" 2>&1)"
expect_status "a nested clone in an ignored folder doesn't block a commit" 0 $? "$out"
printf 'x\n' > tools/check.sh.satt-new
out="$(git_q commit -q --allow-empty -m "with a nested clone and satt-new" 2>&1)"
expect_status "a real upgrade file still blocks with a nested clone present" 1 $? "$out"
expect_no_output "names the upgrade file, not the nested clone" "clones/" "$out"
rm -f tools/check.sh.satt-new

# The secrets scan (the check's secrets rule alone: tools/check.sh --secrets) runs on every commit,
# whatever is staged, while the whole check runs only when a commit stages more than documentation. So a
# token pasted into a Markdown page is caught before it enters history, and the whole check isn't run
# for it. A throwaway repository holds it: the framework installed and the hook shim setup-clone.sh
# installed in $app above. The secret is assembled at run time ($fake_key) and never written into a
# file of this repository.
sec_repo="$work/secret-commit"; new_repo "$sec_repo"
bash "$src/install.sh" "$sec_repo" >/dev/null 2>&1
(cd "$sec_repo" && git add -A >/dev/null 2>&1 && git_q commit -qm "install" >/dev/null 2>&1)
cp "$app/.git/hooks/pre-commit" "$sec_repo/.git/hooks/pre-commit"
cd "$sec_repo" || exit 1
sec_commits="$(git rev-list --count HEAD)"
put docs/setup.md "# Setup
Storage: $fake_key"
git add docs/setup.md
out="$(git_q commit -qm "docs: setup" 2>&1)"; status=$?
expect_status "blocks a Markdown-only commit that holds a secret" 1 "$status" "$out"
expect_output "names the file and line of the secret" '\[secrets\] docs/setup\.md:2' "$out"
expect_output "says a secret blocked the commit" 'a secret was found; commit blocked' "$out"
expect_no_output "doesn't run the whole check for a Markdown-only commit" "running the project check" "$out"
expect_no_output "never prints the secret itself" "q2Vh4dN0k3sRm7" "$out"
[ "$(git rev-list --count HEAD)" = "$sec_commits" ] && ok "the blocked commit is not made" || bad "the blocked commit is not made"
out="$(bash tools/check.sh --secrets 2>&1)"; status=$?
expect_status "check.sh --secrets fails on the same secret" 1 "$status" "$out"
# An accepted ADR excuses it, as it does in the whole check.
put adr/ADR-9-fixture.md '# ADR-9 · A fixture page holds an example key

- **Status:** accepted
- Exception: secrets docs/setup.md'
out="$(bash tools/check.sh --secrets 2>&1)"; expect_status "an accepted ADR exception excuses it, as in the whole check" 0 $? "$out"
rm -f adr/ADR-9-fixture.md
put docs/setup.md "# Setup
Storage: Account""Key=<from Key Vault>"
git add docs/setup.md
out="$(git_q commit -qm "docs: setup" 2>&1)"; status=$?
expect_status "allows a Markdown-only commit without a secret" 0 "$status" "$out"
expect_output "scans for secrets on every commit" "scanning for secrets" "$out"
expect_no_output "and still doesn't run the whole check for it" "running the project check" "$out"
# A scan that can't run blocks the commit, a Markdown-only one too: with the check's rules file missing, awk
# can't run them.
mv tools/archcheck.awk "$work/archcheck.saved"
put docs/other.md "# Other"
git add docs/other.md
out="$(git_q commit -qm "docs: other" 2>&1)"; status=$?
expect_status "blocks a Markdown-only commit while the secrets scan can't run" 1 "$status" "$out"
expect_output "and says the scan couldn't run" "the secrets scan couldn't run; commit blocked" "$out"
mv "$work/archcheck.saved" tools/archcheck.awk
git reset -q -- docs/other.md && rm -f docs/other.md
# The scan reads the index too: a secret that is staged and then edited out of the file on disk is still in the
# commit that would carry it.
put docs/staged.md "# Staged
Storage: $fake_key"
git add docs/staged.md
put docs/staged.md "# Staged
Storage: <from Key Vault>"
out="$(bash tools/check.sh --secrets 2>&1)"; status=$?
expect_status "check.sh --secrets finds a secret that is staged but edited out on disk" 1 "$status" "$out"
expect_output "and names the file and line" '\[secrets\] docs/staged\.md:2' "$out"
out="$(git_q commit -qm "docs: staged" 2>&1)"; status=$?
expect_status "the pre-commit hook blocks the commit that would carry it" 1 "$status" "$out"
expect_no_output "and never prints the secret" "q2Vh4dN0k3sRm7" "$out"
git reset -q -- docs/staged.md && rm -f docs/staged.md
out="$(bash tools/check.sh --secrets 2>&1)"; expect_status "and passes once it is unstaged" 0 $? "$out"
# A git grep that fails didn't look: --secrets exits 3, never 0 (here the index is unreadable).
_gg="$work/grep-fails"; new_repo "$_gg"; bash "$src/install.sh" "$_gg" >/dev/null 2>&1
(cd "$_gg" && git add -A >/dev/null 2>&1 && git_q commit -qm "install" >/dev/null 2>&1)
printf 'junk' > "$_gg/.git/index"
out="$(cd "$_gg" && bash tools/check.sh --secrets 2>&1)"; status=$?
expect_status "check.sh --secrets exits 3 when git grep fails" 3 "$status" "$out"
expect_output "and says nothing was checked" "git grep couldn't scan the files, so nothing was checked" "$out"
# setup-clone installs both hooks even when the stack has no profile (exit 3): neither needs the toolchain, and
# the pre-commit hook still blocks a secret there.
_sc="$work/setup-exit3"; new_repo "$_sc"; bash "$src/install.sh" "$_sc" >/dev/null 2>&1
sed 's/^stack = dotnet$/stack = cobol/' "$_sc/tools/check.cfg" > "$work/cfg-cobol" && cp "$work/cfg-cobol" "$_sc/tools/check.cfg"
out="$(cd "$_sc" && bash tools/setup-clone.sh 2>&1)"; status=$?
expect_status "setup-clone exits 3 when the stack has no profile" 3 "$status" "$out"
grep -qs "SaaSAllTheThings" "$_sc/.git/hooks/pre-commit" && grep -qs "SaaSAllTheThings" "$_sc/.git/hooks/pre-push" \
  && ok "and still installs the pre-commit and pre-push hooks" || bad "setup-clone installs the hooks even when it exits 3" "$out"
(cd "$_sc" && git add -A >/dev/null 2>&1 && git_q commit -qm "install" --no-verify >/dev/null 2>&1 && put docs/setup.md "# Setup
Storage: $fake_key" && git add docs/setup.md)
out="$(cd "$_sc" && git_q commit -qm "docs: setup" 2>&1)"; status=$?
expect_status "the hooks block a secret there" 1 "$status" "$out"
expect_output "and name the file" '\[secrets\] docs/setup\.md:2' "$out"
cd "$app" || exit 1

# --- /ui-design -----------------------------------------------------------------------------------
echo "ui-design"
# Everything here runs in the installed example ($app). The reader and the capture checks need Node;
# the capture of the fixture web app (tests/ui-web) also needs Playwright and Chromium, found in
# tests/ui-web/node_modules (npm install there, then npx playwright install chromium) or in the
# node_modules folder $SATT_PLAYWRIGHT names. Without them those tests are skipped.
cd "$app" || exit 1
helpers="$work/ui-helpers"
mkdir -p "$helpers"
# compare <actual> <expected>: the same reading, apart from where it came from.
cat > "$helpers/compare.mjs" <<'EOF'
import { readFileSync } from "node:fs";
const load = (path) => { const value = JSON.parse(readFileSync(path, "utf8")); delete value.source; delete value.sha1; return value; };
const same = (a, b) => {
  if (typeof a === "number" && typeof b === "number") return a === b;
  if (Array.isArray(a) || Array.isArray(b)) return Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every((item, index) => same(item, b[index]));
  if (a && b && typeof a === "object" && typeof b === "object") {
    const keys = Object.keys(a).sort();
    return same(keys, Object.keys(b).sort()) && keys.every((key) => same(a[key], b[key]));
  }
  return a === b;
};
const [actual, expected] = [load(process.argv[2]), load(process.argv[3])];
console.log(same(actual, expected) ? "SAME" : "DIFFERENT\n" + JSON.stringify(actual) + "\n" + JSON.stringify(expected));
EOF
# validate <starter> <screen> <W> <H> <drawing.mjs>: valid Excalidraw (types.ts in excalidraw/excalidraw) that reads back empty.
cat > "$helpers/validate.mjs" <<'EOF'
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { pathToFileURL } from "node:url";
const [path, screen, width, height, reader] = process.argv.slice(2);
const { readDrawing } = await import(pathToFileURL(reader).href);
const TYPES = ["rectangle", "text", "image", "frame", "line", "arrow", "freedraw", "ellipse", "diamond"];
const problems = [];
const doc = JSON.parse(readFileSync(path, "utf8"));
if (doc.type !== "excalidraw" || doc.version !== 2) problems.push("type excalidraw, version 2");
if (!Array.isArray(doc.elements) || typeof doc.appState !== "object" || typeof doc.files !== "object") { console.log("elements, appState and files are required"); process.exit(1); }
for (const [key, file] of Object.entries(doc.files)) {
  if (file.id !== key || file.mimeType !== "image/png" || !String(file.dataURL).startsWith("data:image/png;base64,") || typeof file.created !== "number") problems.push("file " + key);
}
const ids = new Map();
const frames = [];
let previous = "";
for (const e of doc.elements) {
  if (!e.id || ids.has(e.id)) problems.push(`id '${e.id}' is empty or repeated`);
  ids.set(e.id, e);
  if (e.type === "frame") frames.push(e.id);
  if (!TYPES.includes(e.type)) problems.push(e.id + ": type");
  for (const key of ["x", "y", "width", "height", "angle", "strokeWidth", "roughness", "opacity", "updated"]) if (typeof e[key] !== "number") problems.push(`${e.id}: ${key} must be a number`);
  for (const key of ["seed", "version", "versionNonce"]) if (!Number.isInteger(e[key])) problems.push(`${e.id}: ${key} must be an integer`);
  for (const key of ["strokeColor", "backgroundColor", "index"]) if (typeof e[key] !== "string") problems.push(`${e.id}: ${key} must be a string`);
  if (!["hachure", "cross-hatch", "solid", "zigzag"].includes(e.fillStyle) || !["solid", "dashed", "dotted"].includes(e.strokeStyle)) problems.push(e.id + ": fillStyle or strokeStyle");
  if (!Array.isArray(e.groupIds) || typeof e.isDeleted !== "boolean" || typeof e.locked !== "boolean") problems.push(e.id + ": groupIds, isDeleted or locked");
  for (const key of ["frameId", "roundness", "boundElements", "link"]) if (!(key in e)) problems.push(`${e.id}: ${key} is missing (null is fine)`);
  if (!(String(e.index) > previous)) problems.push(e.id + ": index must grow with the array order");
  previous = String(e.index);
  if (e.type === "text" && (typeof e.text !== "string" || typeof e.originalText !== "string" || typeof e.fontSize !== "number" || typeof e.fontFamily !== "number"
      || typeof e.lineHeight !== "number" || typeof e.autoResize !== "boolean" || !["left", "center", "right"].includes(e.textAlign)
      || !["top", "middle", "bottom"].includes(e.verticalAlign) || !("containerId" in e))) problems.push(e.id + ": text fields");
  if (e.type === "image" && (!(e.fileId in doc.files) || e.status !== "saved" || !Array.isArray(e.scale) || e.scale.length !== 2 || !("crop" in e))) problems.push(e.id + ": fileId, status, scale or crop");
  if (e.type === "frame" && typeof e.name !== "string") problems.push(e.id + ": name");
}
if (frames.length !== 1) problems.push("one frame is expected");
else {
  const frame = ids.get(frames[0]);
  const background = ids.get("ddd-background") || {};
  if (frame.name !== screen || frame.width !== Number(width) || frame.height !== Number(height)) problems.push("the frame is named after the screen and is the size of the capture");
  if (background.type !== "image" || background.locked !== true || background.frameId !== frames[0] || background.width !== Number(width) || background.height !== Number(height)) problems.push("the screenshot is a locked image filling the frame");
  for (const [id, e] of ids) {
    if (e.type !== "frame" && e.frameId !== frames[0] && id !== "ddd-legend") problems.push(id + ": frameId");
    if (id.startsWith("ddd-existing") && (e.locked !== false || e.opacity !== 25 || JSON.stringify(e.groupIds) !== '["ddd-existing"]')) problems.push(id + ": the existing group is unlocked (it can be dragged), at 25% opacity");
  }
  if (ids.has("ddd-legend") && ids.get("ddd-legend").frameId !== null) problems.push("the legend is outside the frame");
}
const read = readDrawing(readFileSync(path, "utf8"), path, "", screen, join(dirname(path), "captures"));
if (read.error) problems.push("reading it back: " + read.error);
else {
  const back = read.drawing.frames[0];
  if (back.boxes.length || back.unparsed.length || back.notes.length || back.removed.length) problems.push("saving the starter unchanged and reading it back must give no boxes, notes or unparsed entries");
}
console.log(problems.length === 0 ? "VALID" : problems.join("\n"));
EOF

if ! command -v node >/dev/null 2>&1; then
  echo "  skip  /ui-design reader and capture tests (Node isn't installed)"
else
  # Drawings. The fixture drawing (tests/ui-drawing/, shared with Godot Director) has a green box with
  # bound text and click:, a blue box over an existing element, a red X over an element, an arrowed
  # comment, a box inside a box, a note outside the frame and a freehand squiggle; its expected
  # reading was worked out by hand. The scaled copy has the background image and everything over it
  # moved and scaled to 50% (the frame stays). The *.godot.drawing.json files are what Godot
  # Director's reader (tools/ui_drawing.gd) writes for them: the port must write the same text.
  drawings="$work/drawings"
  mkdir -p "$drawings/drawing_fixtures/read" "$drawings/drawing_fixtures/moved"
  cp "$src"/tests/ui-drawing/* "$drawings/drawing_fixtures/"
  for variant in fixture:read fixture-scaled:moved; do
    name="${variant%%:*}"; folder="${variant#*:}"
    cp "$src/tests/ui-drawing/fixture.elements.json" "$drawings/drawing_fixtures/$folder/hero_room@1000x500.elements.json"
    out="$(cd "$drawings" && node "$app/tools/ui/drawing.mjs" "drawing_fixtures/$name.excalidraw" "drawing_fixtures/$folder/hero_room.drawing.json" 2>&1)"
    expect_status "the reader reads $name.excalidraw" 0 $? "$out"
    out="$(node "$helpers/compare.mjs" "$drawings/drawing_fixtures/$folder/hero_room.drawing.json" "$src/tests/ui-drawing/fixture.expected.json" 2>&1)"
    case "$name" in
      fixture) expect_output "the fixture drawing gives exactly the expected boxes, intents, parent, comment, removal, note and one unparsed entry, to 0.1%" "^SAME" "$out" ;;
      *) expect_output "the same drawing with the background image moved and scaled 50% gives the same percentages" "^SAME" "$out" ;;
    esac
    cmp -s "$drawings/drawing_fixtures/$folder/hero_room.drawing.json" "$src/tests/ui-drawing/$name.godot.drawing.json" \
      && ok "and exactly the drawing.json Godot Director's reader writes for $name.excalidraw" \
      || bad "the reader writes the drawing.json Godot Director's reader writes for $name.excalidraw" \
        "$(diff "$drawings/drawing_fixtures/$folder/hero_room.drawing.json" "$src/tests/ui-drawing/$name.godot.drawing.json" | head -n 10)"
  done
  out="$(cd "$drawings" && node "$app/tools/ui/drawing.mjs" drawing_fixtures/fixture.excalidraw drawing_fixtures/read/hero_room.drawing.json 2>&1)"
  case "$out" in *claimed*) bad "the fixture has no claimed element" "$out" ;; *) ok "the fixture has no claimed element" ;; esac
  out="$(cd "$drawings" && node "$app/tools/ui/drawing.mjs" drawing_fixtures/fixture-conflict.excalidraw drawing_fixtures/read/conflict.drawing.json 2>&1)"
  expect_output "an element claimed by a moved grey box and a blue box is named in one note" "note: hero_room: element 4 \(GearList\) is claimed by a moved grey box and a blue box named after it" "$out"
  mkdir -p "$drawings/drawing_fixtures/nomap"
  out="$(cd "$drawings" && node "$app/tools/ui/drawing.mjs" drawing_fixtures/fixture.excalidraw drawing_fixtures/nomap/hero_room.drawing.json 2>&1)"
  expect_output "with no element map the moved grey boxes are skipped with one note per frame" "note: hero_room: no element map hero_room@1000x500.elements.json, so the moved grey boxes are ignored" "$out"
  [ "$(printf '%s
' "$out" | grep -c 'no element map')" = "1" ] && ok "and it is one note" || bad "and it is one note" "$out"
  out="$(node tools/ui/drawing.mjs "$drawings/nowhere.excalidraw" "$drawings/read.json" 2>&1)"; expect_status "the reader refuses a missing drawing" 1 $? "$out"
  printf '{ not json' > "$drawings/broken.excalidraw"
  out="$(node tools/ui/drawing.mjs "$drawings/broken.excalidraw" "$drawings/read.json" 2>&1)"; expect_status "the reader refuses invalid JSON" 1 $? "$out"
  expect_output "and says so" "isn't valid JSON" "$out"
  printf '{"type":"excalidraw","version":2,"elements":[],"files":{}}' > "$drawings/empty.excalidraw"
  out="$(node tools/ui/drawing.mjs "$drawings/empty.excalidraw" "$drawings/read.json" 2>&1)"; expect_status "the reader refuses a drawing with no frame" 1 $? "$out"
  expect_output "and says so" "has no frame" "$out"
  out="$(node tools/ui/drawing.mjs starter "$drawings/drawing_fixtures/fixture" "$drawings/hero_room.starter.excalidraw" 2>&1)"
  expect_status "the starter drawing is written from a capture's files" 0 $? "$out"
  cmp -s "$drawings/hero_room.starter.excalidraw" "$src/tests/ui-drawing/starter.expected.excalidraw" \
    && ok "the starter matches the hand-checked fixture that Godot Director's starter matches" \
    || bad "the starter matches the hand-checked fixture" "$(diff "$drawings/hero_room.starter.excalidraw" "$src/tests/ui-drawing/starter.expected.excalidraw" | head -n 10)"
  out="$(node "$helpers/validate.mjs" "$drawings/hero_room.starter.excalidraw" hero_room 1000 500 "$app/tools/ui/drawing.mjs" 2>&1)"
  expect_output "the starter is valid Excalidraw, and saved unchanged it reads back with no boxes and no unparsed entries" "^VALID" "$out"

  # What capture needs, and what it says without it. Nothing may be written when it can't run.
  cp tools/ui_capture.cfg "$work/saved-ui-cfg"; cp tools/ui/screens.mjs "$work/saved-catalog"; cp tools/check.cfg "$work/saved-check-cfg"
  rm -rf product/ui/captures
  out="$(bash tools/ui_capture.sh --list 2>&1)"; expect_status "lists the catalog with Node alone" 0 $? "$out"
  expect_output "a line per screen: id, title, states, route, drawing and spec" "home · Home · states: default · opens / · drawing: no · spec: no" "$out"
  printf 'export default { screens: [\n  { id: "a", title: "A", route: "/" },\n  { id: "a", title: "Again", route: "/again" },\n  { id: "b", title: "B", route: "b", scene: "x" },\n] };\n' > tools/ui/screens.mjs
  out="$(bash tools/ui_capture.sh --list 2>&1)"; expect_status "fails a catalog with broken entries" 1 $? "$out"
  expect_output "and names each problem" "the id 'a' is used twice" "$out"
  expect_output "and an unknown key and a route that isn't a path" "unknown key 'scene'.*route must be a path" "$out"
  cp "$work/saved-catalog" tools/ui/screens.mjs
  mkdir -p clients/web/src/screens
  printf 'export const HomeScreen = () => `<h1 data-testid="home-title">Home</h1>`;\n' > clients/web/src/screens/HomeScreen.ts
  out="$(bash tools/ui_capture.sh --missing 2>&1)"; expect_status "--missing never fails" 0 $? "$out"
  expect_output "it lists a screen file the catalog doesn't name as a source" "missing: clients/web/src/screens/HomeScreen.ts" "$out"
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "exits 3 for a product with no web client to open" 3 $? "$out"
  expect_output "and says capture isn't available for its clients yet" "capture isn't available for this product's clients yet" "$out"
  printf '# Home\n\n## Layout (at 1280x720)\n| # | Element | Name | Where (x, y, w, h %%) | Shows | Does | Size |\n|---|---|---|---|---|---|---|\n| 1 | Title | home-title | 2, 2, 20, 5 | - | - | fit |\n| 2 | Menu | home-menu | 2, 10, 20, 5 | - | - | fit |\n' > product/ui/home.md
  out="$(bash tools/ui_capture.sh home --verify 2>&1)"; expect_status "verify without capture exits 3: unverified" 3 $? "$out"
  expect_output "but checks the spec's names in the source" "\| Title \| home-title \| clients/web/src/screens/HomeScreen.ts \|" "$out"
  expect_output "and names one that isn't there" "\| Menu \| home-menu \| not found \|" "$out"
  sed 's#^base_url =.*#base_url = https://example.com#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "refuses a host that isn't this machine (exit 3)" 3 $? "$out"
  expect_output "and says why" "refusing \[web\] base_url: example.com isn't this machine" "$out"
  sed 's#^base_url =.*#base_url = http://127.0.0.1:9#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "exits 3 without Playwright" 3 $? "$out"
  expect_output "and gives the command that installs it" "cd tools/ui && npm install && npx playwright install chromium" "$out"
  sed -e 's#^base_url =.*#base_url = https://orderdesk-dev.azurewebsites.net#' -e 's#^allow_hosts =.*#allow_hosts = orderdesk-dev.azurewebsites.net#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "refuses a deployed environment on Azure, even in allow_hosts (exit 3)" 3 $? "$out"
  expect_output "and says why" "orderdesk-dev.azurewebsites.net is a hosted environment on Azure and isn't \[web\] dev_url" "$out"

  # The dev environment, named in [web] dev_url, is the one hosted address capture opens.
  dev_cfg() { sed -e 's#^dev_url =.*#dev_url = https://orderdesk-dev.azurestaticapps.net#' "$@" "$work/saved-ui-cfg" > tools/ui_capture.cfg; }
  dev_cfg
  out="$(bash tools/ui_capture.sh --list --dev 2>&1)"; expect_status "lists the catalog for the dev environment" 0 $? "$out"
  expect_output "and says each screen opens in dev" "home · Home · states: default · opens / · drawing: no · spec: [a-z]+ · env: dev" "$out"
  out="$(bash tools/ui_capture.sh --all --dev 2>&1)"; expect_status "allows the dev host (it stops only for want of Playwright)" 3 $? "$out"
  expect_output "and says it captures dev" "capturing the dev environment \(orderdesk-dev.azurestaticapps.net\)" "$out"
  dev_cfg -e 's#^base_url =.*#base_url = https://orderdesk-prod.azurewebsites.net#'
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "still refuses another Azure host with dev named" 3 $? "$out"
  expect_output "and says why" "orderdesk-prod.azurewebsites.net is a hosted environment on Azure and isn't \[web\] dev_url" "$out"
  dev_cfg -e 's#^base_url =.*#base_url = https://app.orderdesk.com#'
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "and a production-looking host" 3 $? "$out"
  expect_output "and says it never opens prod" "app.orderdesk.com isn't this machine .* or the dev environment \(\[web\] dev_url\); capture never opens prod" "$out"
  sed -e 's#^base_url =.*#base_url = http://127.0.0.1:9#' -e 's#^allow_hosts =.*#allow_hosts = example.com#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "refuses an allow_hosts name that isn't this machine or a private address" 3 $? "$out"
  expect_output "and says allow_hosts is for this machine's names" "refusing \[web\] allow_hosts: example.com .*names for this machine only" "$out"
  cp "$work/saved-ui-cfg" tools/ui_capture.cfg
  out="$(bash tools/ui_capture.sh --all --dev 2>&1)"; expect_status "--dev without dev_url can't run" 3 $? "$out"
  expect_output "and says so" "\[web\] dev_url is empty" "$out"

  # A tenant's screen opens as a test user of a seeded test tenant: the catalog says which, and the
  # saved sign-in must be there before anything is opened.
  printf 'export default { screens: [\n  { id: "orders", title: "Orders", route: "/orders", tenant: "test-tenant-a" },\n  { id: "customers", title: "Customers", route: "/customers", tenant: "contoso", auth: "contoso-user" },\n] };\n' > tools/ui/screens.mjs
  sed 's#^tenants =.*#tenants = test-tenant-a test-tenant-b#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
  out="$(bash tools/ui_capture.sh --list 2>&1)"; expect_status "fails a catalog entry with a tenant but no test user's sign-in, or a tenant that isn't seeded" 1 $? "$out"
  expect_output "a tenant goes with its test user's sign-in" "orders: a tenant's screen opens signed in as a test user of that tenant: give both tenant and auth" "$out"
  expect_output "and only seeded test tenants" "customers: tenant 'contoso' isn't in tools/ui_capture.cfg › \[web\] tenants \(test-tenant-a, test-tenant-b\): capture opens seeded test tenants only" "$out"
  printf 'export default { screens: [\n  { id: "orders", title: "Orders", route: "/orders", tenant: "test-tenant-a", auth: "tenant-a-user",\n    states: { default: null, other_tenant: { tenant: "test-tenant-b", auth: "tenant-b-user" } } },\n] };\n' > tools/ui/screens.mjs
  out="$(bash tools/ui_capture.sh --list 2>&1)"; expect_status "lists a screen per test tenant" 0 $? "$out"
  printf 'export default { screens: [\n  { id: "orders", title: "Orders", route: "/orders", tenant: "test-tenant-a", auth: "tenant-a-user",\n    states: { default: null, other_tenant: { tenant: "test-tenant-b" } } },\n] };\n' > tools/ui/screens.mjs
  out2="$(bash tools/ui_capture.sh --list 2>&1)"; expect_status "fails a state that names a tenant without its own sign-in" 1 $? "$out2"
  expect_output "a state never opens as one tenant with another's sign-in" "the state 'other_tenant': a tenant's screen opens signed in as a test user of that tenant: give both tenant and auth" "$out2"
  printf 'export default { screens: [\n  { id: "orders", title: "Orders", route: "/orders", tenant: "test-tenant-a", auth: "tenant-a-user",\n    states: { default: null, other_tenant: { tenant: "test-tenant-b", auth: "tenant-b-user" } } },\n] };\n' > tools/ui/screens.mjs
  expect_output "with the test tenant each state opens as" "orders · Orders · states: default \(tenant test-tenant-a\), other_tenant \(tenant test-tenant-b\) · opens /orders" "$out"
  sed -e 's#^base_url =.*#base_url = http://127.0.0.1:9#' -e 's#^tenants =.*#tenants = test-tenant-a test-tenant-b#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
  out="$(bash tools/ui_capture.sh --all 2>&1)"; expect_status "exits 3 when a test user's sign-in isn't saved" 3 $? "$out"
  expect_output "and says what to set up" "a test user's sign-in isn't saved: tools/ui/.auth/tenant-a-user.json \(a test user of the test tenant test-tenant-a\), tools/ui/.auth/tenant-b-user.json .*npx playwright codegen --save-storage=.auth/tenant-a-user.json http://127.0.0.1:9.*never a real account or token" "$out"
  cp "$work/saved-catalog" tools/ui/screens.mjs
  sed 's#^base_url =.*#base_url = http://127.0.0.1:9#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
  _no_node_path=""
  for _dir in $(printf '%s' "$PATH" | tr ':' '\n'); do
    [ -x "$_dir/node" ] || [ -x "$_dir/node.exe" ] || _no_node_path="${_no_node_path:+$_no_node_path:}$_dir"
  done
  out="$(PATH="$_no_node_path" bash tools/ui_capture.sh --all 2>&1)"; expect_status "exits 3 without Node" 3 $? "$out"
  expect_output "and says it needs Node 20" "needs Node 20 or newer" "$out"
  # The floor is Node 20, the lowest that Playwright 1.64.1 declares: a Node 19 is refused, not run.
  mkdir -p "$work/node19" && printf '#!/bin/sh\ncase "$1" in -p) echo 19 ;; --version) echo v19.9.0 ;; esac\n' > "$work/node19/node" && chmod +x "$work/node19/node"
  out="$(PATH="$work/node19:$PATH" bash tools/ui_capture.sh --all 2>&1)"; expect_status "exits 3 on Node 19, below the floor" 3 $? "$out"
  expect_output "and says it needs Node 20 or newer, and which Node it found" "needs Node 20 or newer; this is v19.9.0" "$out"
  [ ! -e product/ui/captures ] && ok "writes nothing when it can't run" || bad "writes nothing when it can't run" "$(ls product/ui/captures)"
  out="$(PATH="$_no_node_path" bash tools/check.sh 2>&1)"; expect_status "the check passes without Node" 0 $? "$out"
  fingerprint="$(bash tools/check.sh --fingerprint)"
  mkdir -p product/ui/captures && printf '{}\n' > product/ui/captures/home@1280x720.elements.json && printf 'x' > product/ui/captures/home@1280x720.png
  [ "$(bash tools/check.sh --fingerprint)" = "$fingerprint" ] && ok "captures don't change the check's fingerprint (they're gitignored)" \
    || bad "captures don't change the check's fingerprint (they're gitignored)"
  rm -rf product/ui/captures product/ui/home.md

  # An upgrade from the release before /ui-design: an app without its files gets the stubs, the
  # .gitignore lines and the manifest entries, and keeps its own AGENTS.md and check.cfg.
  upgraded="$work/upgraded"
  new_repo "$upgraded"
  bash "$src/install.sh" "$upgraded" >/dev/null 2>&1
  (cd "$upgraded" && rm -rf .satt/procedures/ui-design.md .claude/skills/ui-design tools/ui_capture.sh tools/ui tools/ui_capture.cfg product/ui \
    && grep -v -e '/product/ui/captures/' -e '/tools/ui/' .gitignore > .gitignore.new && mv .gitignore.new .gitignore \
    && grep -v -e 'tools/ui' -e 'ui-design' .satt/manifest > manifest.new && mv manifest.new .satt/manifest \
    && printf '# My app\nOur own AGENTS.md\n' > AGENTS.md && printf '[project]\nstack = none\n[layers]\nclient = web/*\n' > tools/check.cfg \
    && mkdir -p web/admin/pages && printf 'export default () => "<main>Orders</main>";\n' > web/admin/pages/orders.tsx)
  out="$(bash "$src/install.sh" "$upgraded" 2>&1)"; expect_status "upgrades an app from before /ui-design" 0 $? "$out"
  if [ -f "$upgraded/tools/ui/screens.mjs" ] && [ -f "$upgraded/tools/ui_capture.cfg" ] && [ -f "$upgraded/product/ui/README.md" ] \
      && [ -x "$upgraded/tools/ui_capture.sh" ] && grep -qx '/product/ui/captures/' "$upgraded/.gitignore" && grep -qx '/tools/ui/node_modules/' "$upgraded/.gitignore" \
      && grep -q "$(printf '\t')tools/ui/capture.mjs$" "$upgraded/.satt/manifest" && grep -q "$(printf '\t').satt/procedures/ui-design.md$" "$upgraded/.satt/manifest"; then
    ok "it gets the catalog, the settings, the tools, the .gitignore lines and the manifest entries"
  else
    bad "the upgrade gets the catalog, the settings, the tools, the .gitignore lines and the manifest entries" "$out"
  fi
  grep -q "Our own AGENTS.md" "$upgraded/AGENTS.md" && grep -q "client = web/\*" "$upgraded/tools/check.cfg" \
    && ok "and keeps its own AGENTS.md and check.cfg" || bad "the upgrade keeps the app's own AGENTS.md and check.cfg"
  out="$(cd "$upgraded" && bash tools/ui_capture.sh --missing 2>&1)"; expect_status "align's screen check lists without failing" 0 $? "$out"
  expect_output "the app's screens the catalog doesn't cover yet" "missing: web/admin/pages/orders.tsx" "$out"

  # Capture of the fixture web app (tests/ui-web), served on this machine by its start_command.
  pw="${SATT_PLAYWRIGHT:-$src/tests/ui-web/node_modules}"
  chromium_ok=0
  if [ -d "$pw/playwright" ] && [ -d "$pw/playwright-core" ]; then
    mkdir -p tools/ui/node_modules && cp -R "$pw/playwright" "$pw/playwright-core" tools/ui/node_modules/
    (cd tools/ui && node --input-type=module -e 'import { chromium } from "playwright"; import { existsSync } from "node:fs"; process.exit(existsSync(chromium.executablePath()) ? 0 : 1);') >/dev/null 2>&1 && chromium_ok=1
  fi
  if [ "$chromium_ok" -eq 0 ]; then
    echo "  skip  capture of the fixture web app (no Playwright with Chromium in tests/ui-web/node_modules or \$SATT_PLAYWRIGHT)"
  else
    rm -rf uifixture && cp -R "$src/tests/ui-web" uifixture && rm -rf uifixture/node_modules
    port=$((40000 + $$ % 20000))
    sed -e "s#^base_url =.*#base_url = http://127.0.0.1:$port#" -e "s#^start_command =.*#start_command = node uifixture/serve.mjs $port#" \
      -e 's#^list = .*#list = 1280x720 800x600#' -e 's#^setup_timeout = .*#setup_timeout = 3#' \
      -e 's#^tenants =.*#tenants = test-tenant-a test-tenant-b#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
    # The test users' saved sign-ins: empty, as the fixture app has no sign-in to keep.
    mkdir -p tools/ui/.auth && for user in tenant-a-user tenant-b-user; do printf '{"cookies":[],"origins":[]}\n' > "tools/ui/.auth/$user.json"; done
    cat > tools/ui/screens.mjs <<'EOF'
export default {
  screens: [
    { id: "clean", title: "Hero room", route: "/", source: "uifixture/site/index.html",
      states: {
        default: null,
        busy: async (page, api, screen) => { await screen.open(); await page.evaluate(() => { document.querySelector("h2").textContent = "Ada (busy)"; }); },
      } },
    { id: "lint", title: "Lint fixture", route: "/lint" },
    { id: "order", title: "Tab order", route: "/order" },
    { id: "broken", title: "Throws", route: "/broken" },
    { id: "gone", title: "Missing route", route: "/missing" },
    { id: "stuck", title: "A state that never finishes", route: "/", states: { default: () => new Promise(() => undefined) } },
    { id: "away", title: "Calls a hosted backend", route: "/away" },
    { id: "apiaway", title: "Seeds through a redirect off this machine", route: "/", states: { default: async (page, api) => { await api.get("/redirect-away"); } } },
    { id: "modal", title: "A modal dialog", route: "/modal" },
    { id: "reload", title: "Reloads when focused", route: "/reload" },
    { id: "bad", title: "A broken entry", route: "nope" },
    { id: "tenanted", title: "As a test tenant's user", route: "/order", tenant: "test-tenant-a", auth: "tenant-a-user",
      states: { default: null, other_tenant: { tenant: "test-tenant-b", auth: "tenant-b-user" } } },
    { id: "private", title: "Behind the sign-in", route: "/private" },
    { id: "signin", title: "Sent away to sign in", route: "/redirect-away" },
    { id: "msal", title: "Sent away to sign in by a script", route: "/signin" },
    { id: "denied", title: "Its API refuses without a sign-in", route: "/denied" },
  ],
};
EOF
    captures=product/ui/captures
    out="$(bash tools/ui_capture.sh --all 2>&1)"; status=$?
    expect_status "a screen that fails fails the run (exit 1), and the others are captured" 1 "$status" "$out"
    missing=""
    for base in clean clean.busy lint order away modal; do
      for size in 1280x720 800x600; do
        for ext in png elements.json map.png lint.txt; do [ -f "$captures/$base@$size.$ext" ] || missing="$missing $base@$size.$ext"; done
      done
    done
    [ -z "$missing" ] && ok "writes a PNG, element map, map image and lint file per screen, state and size" || bad "capture outputs missing:$missing" "$out"
    [ "$(od -An -tu1 -j16 -N8 "$captures/clean@800x600.png" | tr -s ' ' | sed 's/^ //;s/ $//')" = "0 0 3 32 0 0 2 88" ] \
      && ok "a capture has the requested size (800x600)" || bad "a capture has the requested size (800x600)"
    (cd "$captures" && ls -- *.starter.excalidraw 2>/dev/null | tr '\n' ' ') > "$work/starters"
    [ "$(cat "$work/starters")" = "away.starter.excalidraw broken.starter.excalidraw clean.starter.excalidraw lint.starter.excalidraw modal.starter.excalidraw order.starter.excalidraw tenanted.starter.excalidraw " ] \
      && ok "writes a starter drawing for the default state at the default size" || bad "writes a starter drawing for the default state at the default size" "$(cat "$work/starters")"
    grep -q '"schema": 1, "adapter": "playwright"' "$captures/clean@1280x720.elements.json" \
      && grep -q '"id":"change","stable":true,"path":"\[data-testid=\\"change\\"\]","kind":"button","name":"Change",' "$captures/clean@1280x720.elements.json" \
      && ok "the element map lists the data-testid elements with their role and name" || bad "the element map lists the data-testid elements with their role and name" "$(head -n 8 "$captures/clean@1280x720.elements.json")"
    grep -q 'Ada (busy)' "$captures/clean.busy@1280x720.elements.json" && ! grep -q 'Ada (busy)' "$captures/clean@1280x720.elements.json" \
      && ok "a state prepares the page after opening it" || bad "a state prepares the page after opening it"
    [ -z "$(cat "$captures"/clean@*.lint.txt "$captures"/clean.busy@*.lint.txt)" ] && ok "the clean page is lint-clean at every size" \
      || bad "the clean page is lint-clean at every size" "$(cat "$captures"/clean*.lint.txt)"
    lint="$(cat "$captures/lint@1280x720.lint.txt")"
    for rule in 'squeezed-text element [0-9]* \[data-testid="squeezed"\]' 'stretched-control element [0-9]* \[data-testid="stretched"\]' \
        'off-screen element [0-9]* \[data-testid="far"\]' 'overlap element [0-9]* \[data-testid="link-one"\]: element [0-9]* \(Two\)' \
        'unreachable element [0-9]* \[data-testid="skipped"\]' 'no-default-focus element [0-9]* \[data-testid="ok"\]' \
        'hard-coded-position element [0-9]* \[data-testid="pinned"\].*\(warning\)'; do
      expect_output "lint: ${rule%% *} on the element built to break it" "$rule" "$lint"
    done
    [ "$(printf '%s\n' "$lint" | grep -c .)" = "7" ] && ok "and nothing else on that page" || bad "the lint page has exactly seven findings" "$lint"
    order="$(node -e 'const m = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); console.log(m.elements.map((e) => e.id + "=" + e.focus_order).join(" "));' "$captures/order@1280x720.elements.json")"
    [ "$order" = "first=3 third=2 second=1 trap=4 after=null" ] && ok "Tab order follows tabindex, and stops at the focus trap" || bad "Tab order follows tabindex, and stops at the focus trap" "$order"
    [ "$(cat "$captures/order@1280x720.lint.txt")" = 'unreachable element 5 [data-testid="after"]: Tab never reaches it from the default focus' ] \
      && ok "the element after the trap is the one unreachable element" || bad "the element after the trap is the one unreachable element" "$(cat "$captures/order@1280x720.lint.txt")"
    head -n 1 "$captures/broken@1280x720.lint.txt" | grep -q '^error: a page error: selftest page error' && [ -f "$captures/broken@1280x720.png" ] \
      && ok "a page error fails its screen, which is still captured, with the error at the top of its lint file" || bad "a page error fails its screen, with the error at the top of its lint file" "$out"
    grep -q '^error: /missing answered 404' "$captures/gone@1280x720.lint.txt" && [ ! -f "$captures/gone@1280x720.png" ] \
      && ok "a route that answers 404 fails its screen and leaves only the error" || bad "a route that answers 404 fails its screen and leaves only the error" "$out"
    expect_output "a state that doesn't finish fails only its screen" "FAIL: stuck@1280x720: the setup didn't finish within 3 seconds" "$out"
    expect_output "a broken catalog entry is named" "FAIL: bad: its route must be a path" "$out"
    grep -q '"tenant": "test-tenant-a"' "$captures/tenanted@1280x720.elements.json" && grep -q '"tenant": "test-tenant-b"' "$captures/tenanted.other_tenant@1280x720.elements.json" \
      && ! grep -q '"tenant"' "$captures/clean@1280x720.elements.json" \
      && ok "a tenant's screen opens as each state's test tenant, and its element map names the tenant" || bad "a tenant's screen opens as each state's test tenant, and its element map names the tenant" "$out"
    expect_output "a screen sent off this machine to sign in fails only its screen and says why" "FAIL: signin@1280x720: /redirect-away was sent off this machine to 203\.0\.113\.9, usually to sign in: it needs a sign-in" "$out"
    expect_output "a page sent to sign in by a script after it loaded fails only its screen" "FAIL: msal@1280x720: /signin was sent off this machine to 203\.0\.113\.9, usually to sign in: it needs a sign-in" "$out"
    [ ! -f "$captures/msal@1280x720.png" ] && [ ! -f "$captures/msal@1280x720.elements.json" ] && ok "and nothing of it is written but the error" \
      || bad "a screen sent to sign in leaves only its error"
    expect_output "a page whose API answers 401 fails only its screen" "FAIL: denied@1280x720: /denied: /api/private answered 401: it needs a sign-in" "$out"
    expect_output "a screen behind the sign-in, without a test user, fails only its screen and says why" "FAIL: private@1280x720: /private answered 401: it needs a sign-in: give the entry a seeded test tenant and its test user's saved sign-in" "$out"
    away="$(cat "$captures/away@1280x720.lint.txt")"
    expect_output "a request to a host that isn't this machine is blocked and noted" "note: blocked requests to 192\.0\.2\.1: not this machine" "$away"
    expect_output "so is a redirect off this machine, which capture doesn't follow" "note: blocked requests to 203\.0\.113\.9:" "$away"
    expect_output "and a WebSocket to another host" "note: blocked requests to 198\.51\.100\.7:" "$away"
    grep -q '"name":"local data"' "$captures/away@1280x720.elements.json" && ok "while the page's own requests to this machine go through" \
      || bad "the page's own requests to this machine go through" "$(head -n 8 "$captures/away@1280x720.elements.json")"
    expect_output "the api helper doesn't follow a redirect (it fails the state)" "FAIL: apiaway@1280x720: api: GET http://127\.0\.0\.1:$port/redirect-away answered 302" "$out"
    [ -z "$(cat "$captures/modal@1280x720.lint.txt")" ] && ok "behind an open modal dialog, nothing counts as unreachable" \
      || bad "behind an open modal dialog, nothing counts as unreachable" "$(cat "$captures/modal@1280x720.lint.txt")"
    expect_output "a page that reloads while it is mapped fails only its screen" "FAIL: reload@1280x720: the page changed while it was mapped" "$out"
    expect_output "capture starts the app with start_command" "starting the app: node uifixture/serve.mjs $port" "$out"
    node -e 'require("http").get(process.argv[1], () => process.exit(1)).on("error", () => process.exit(0));' "http://127.0.0.1:$port/" \
      && ok "and stops it afterwards" || bad "capture stops the app it started"
    cp "$captures/clean@1280x720.elements.json" "$work/first-map"; cp "$captures/clean@1280x720.png" "$work/first-png"
    out="$(bash tools/ui_capture.sh clean --state default --size 1280x720 2>&1)"; expect_status "captures one screen, state and size" 0 $? "$out"
    cmp -s "$captures/clean@1280x720.elements.json" "$work/first-map" && ok "a second capture gives the same element map" || bad "a second capture gives the same element map" "$out"
    cmp -s "$captures/clean@1280x720.png" "$work/first-png" && ok "and the same image" || bad "a second capture gives the same image"
    out="$(node "$helpers/validate.mjs" "$captures/clean.starter.excalidraw" clean 1280 720 "$app/tools/ui/drawing.mjs" 2>&1)"
    expect_output "a captured starter drawing is valid Excalidraw and reads back empty" "^VALID" "$out"

    # verify: a spec written from the capture matches it; moving one element 10% reports exactly it.
    node -e '
      const m = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
      const rows = m.elements.filter((e) => ["back", "hero-sheet", "gear-list", "change"].includes(e.id))
        .map((e, i) => `| ${i + 1} | ${e.id} | ${e.id} | ${e.rect_pct.join(", ")} | - | - | fit |`);
      require("fs").writeFileSync(process.argv[2], "# Hero room\n\n## Layout (at 1280x720)\n| # | Element | Name | Where (x, y, w, h %) | Shows | Does | Size |\n|---|---|---|---|---|---|---|\n" + rows.join("\n") + "\n");
    ' "$captures/clean@1280x720.elements.json" product/ui/clean.md
    mkdir -p "$work/director-ui" && cp "$captures/clean.starter.excalidraw" "$work/director-ui/clean.excalidraw"
    node tools/ui/drawing.mjs "$work/director-ui/clean.excalidraw" "$captures/clean.drawing.json" clean >/dev/null 2>&1
    out="$(bash tools/ui_capture.sh clean --verify --size 1280x720 2>&1)"; expect_status "verify passes a screen built as its spec says" 0 $? "$out"
    expect_output "with no deviations" "4 elements checked, 0 deviations" "$out"
    expect_output "a broken entry elsewhere in the catalog doesn't stop it" "note: another entry in tools/ui/screens.mjs has a problem: bad:" "$out"
    expect_output "it names the compare image" "compare image: product/ui/captures/clean.compare@1280x720.png" "$out"
    [ "$(od -An -tu1 -j16 -N8 "$captures/clean.compare@1280x720.png" 2>/dev/null | tr -s ' ' | sed 's/^ //;s/ $//')" = "0 0 10 8 0 0 2 208" ] \
      && ok "and writes it: the drawing's screenshot and the capture side by side (2568x720)" || bad "the compare image is the drawing's screenshot and the capture side by side (2568x720)" "$out"
    sed 's#<section class="panel" data-testid="hero-sheet">#<section class="panel" data-testid="hero-sheet" style="margin-left:128px">#' "$src/tests/ui-web/site/index.html" > uifixture/site/index.html
    out="$(bash tools/ui_capture.sh clean --verify --size 1280x720 2>&1)"; expect_status "verify fails a screen with an element moved 10%" 1 $? "$out"
    if [ "$(printf '%s\n' "$out" | grep -c '^ui_verify: | .* | moved: ')" = "1" ]; then
      expect_output "and reports exactly that element" "\| hero-sheet \| hero-sheet \| .* \| moved: left edge" "$out"
    else
      bad "verify reports exactly the moved element" "$out"
    fi
    cp "$src/tests/ui-web/site/index.html" uifixture/site/index.html

    # The dev environment: [web] dev_url names it (here this machine under another name, so the test
    # stays local). Capture neither starts nor stops it, and --list and the element map say env: dev.
    cp tools/ui_capture.cfg "$work/fixture-cfg-base"
    node uifixture/serve.mjs "$port" >/dev/null 2>&1 &
    dev_server=$!
    waited=0
    until node -e 'require("http").get(process.argv[1], () => process.exit(0)).on("error", () => process.exit(1));' "http://localhost:$port/"; do
      waited=$((waited + 1)); [ "$waited" -ge 30 ] && break; sleep 1
    done
    sed -e "s#^dev_url =.*#dev_url = http://localhost:$port#" -e 's#^list = .*#list = 1280x720#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
    out="$(bash tools/ui_capture.sh clean --dev --state default 2>&1)"; expect_status "captures the dev environment" 0 $? "$out"
    expect_no_output "without starting anything" "starting the app" "$out"
    grep -q '"env": "dev"' "$captures/clean@1280x720.elements.json" && ok "its element map says env: dev"       || bad "a capture of dev says env: dev in its element map" "$(head -n 6 "$captures/clean@1280x720.elements.json")"
    out="$(bash tools/ui_capture.sh --list --dev 2>&1)"; expect_output "and --list says env: dev" "clean · Hero room · .* · env: dev" "$out"
    kill "$dev_server" 2>/dev/null; wait "$dev_server" 2>/dev/null
    cp "$work/fixture-cfg-base" tools/ui_capture.cfg

    # A capture killed mid-run leaves the app it started running; the next capture stops it first,
    # instead of taking it for an app the human started.
    answers() { node -e 'require("http").get(process.argv[1], () => process.exit(0)).on("error", () => process.exit(1));' "http://127.0.0.1:$port/"; }
    cp tools/ui_capture.cfg "$work/fixture-cfg"
    sed 's#^setup_timeout = .*#setup_timeout = 120#' "$work/fixture-cfg" > tools/ui_capture.cfg
    rm -f .satt/state/ui_app.pid
    bash tools/ui_capture.sh stuck > "$work/stuck.log" 2>&1 &
    waited=0
    until [ -f .satt/state/ui_app.pid ] && answers; do
      waited=$((waited + 1)); [ "$waited" -ge 60 ] && break; sleep 1
    done
    sleep 1
    capture_pid="$(cut -d' ' -f2 .satt/state/ui_app.pid 2>/dev/null)"
    case "$(uname -s)" in
      MINGW*|MSYS*|CYGWIN*) taskkill //PID "$capture_pid" //F >/dev/null 2>&1 ;;
      *) kill -9 "$capture_pid" 2>/dev/null ;;
    esac
    wait 2>/dev/null
    sleep 1
    if answers; then ok "a capture killed mid-run leaves the app it started running"; else bad "a capture killed mid-run leaves the app it started running" "$(cat "$work/stuck.log")"; fi
    cp "$work/fixture-cfg" tools/ui_capture.cfg
    out="$(bash tools/ui_capture.sh clean --state default --size 1280x720 2>&1)"; expect_status "the next capture runs" 0 $? "$out"
    expect_output "it stops the app the killed capture left running" "stopping the app an interrupted capture left running" "$out"
    expect_output "and starts its own" "starting the app: node uifixture/serve.mjs $port" "$out"
    if answers; then bad "and stops it afterwards: nothing is left running" "$out"; else ok "and stops it afterwards: nothing is left running"; fi
    [ ! -f .satt/state/ui_app.pid ] && ok "and clears its record of the app" || bad "capture clears its record of the app it started"

    sed -e "s#^base_url =.*#base_url = http://127.0.0.1:$((port + 1))#" -e 's#^start_command =.*#start_command = node -e "process.exit(4)"#' "$work/saved-ui-cfg" > tools/ui_capture.cfg
    out="$(bash tools/ui_capture.sh clean 2>&1)"; expect_status "exits 3 when the start command ends before the app answers" 3 $? "$out"
    expect_output "and says so, naming the app's output" "ended with exit 4 before the app answered at .* \(its output: \.satt/state/ui_app\.log\)" "$out"
  fi
  cp "$work/saved-ui-cfg" tools/ui_capture.cfg; cp "$work/saved-catalog" tools/ui/screens.mjs; cp "$work/saved-check-cfg" tools/check.cfg
  rm -rf product/ui/captures product/ui/clean.md uifixture tools/ui/node_modules tools/ui/.auth clients/web
fi

# --- security assessment ---------------------------------------------------------------------------
echo "security assessment"
sec="$satt/procedures/security.md"; owasp="$satt/reference/owasp.md"; map="$src/project/compliance/mapping.md"
missing=""
for file in framework/.satt/procedures/security.md framework/.satt/reference/owasp.md framework/.claude/skills/security/SKILL.md \
    tests/security/README.md tests/security/vulnerable/tools/check.cfg tests/security/clean/tools/check.cfg \
    tests/security/vulnerable/src/Shop.Functions/Shop.Functions.csproj.fixture tests/security/clean/src/Shop.Functions/Shop.Functions.csproj.fixture \
    tests/security/vulnerable/clients/web/package-lock.fixture.json tests/security/clean/clients/web/package-lock.fixture.json \
    tests/security/vulnerable/clients/web/package.fixture.json tests/security/clean/clients/web/package.fixture.json; do
  [ -f "$src/$file" ] || missing="$missing $file"
done
[ -z "$missing" ] && ok "the security assessment's files exist" || bad "security assessment files missing:$missing"
manifests="$(cd "$src/tests/security" && git ls-files -co --exclude-standard -- '*package.json' '*package-lock.json' '*.csproj')"
[ -z "$manifests" ] && ok "the fixture's manifests carry .fixture names, so the repository's dependency graph doesn't read them" \
  || bad "real manifest names under tests/security:" "$manifests"
# The checklist: each Top 10 category under the name of its baseline row, each API Security Top 10 category under
# the row it belongs to, every check marked code, config or people, the tools table and the severity rubric.
wired=""
for i in 01 02 03 04 05 06 07 08 09 10; do
  name="$(sed -n "s/^### A$i \(.*\)$/\1/p" "$owasp")"
  [ -n "$name" ] && grep -qF "| OWASP A$i $name (baseline: keep) |" "$map" || wired="$wired A$i"
done
for i in 1 2 3 4 5 6 7 8 9 10; do grep -q "^### API$i .* (row A[01][0-9])$" "$owasp" || wired="$wired API$i"; done
unmarked="$(awk '/^## OWASP Top 10 \(2025\)$/ { on = 1 } /^## Severity$/ { on = 0 } on && /^- / && !/^- `(code|config|people)` / { n++ } END { print n + 0 }' "$owasp")"
[ "$unmarked" = 0 ] || wired="$wired $unmarked-unmarked-checks"
for s in 'access reviews' 'incident response' 'on call' 'rotation' 'ASVS' 'nothing here is copied' 'A tool passing never verifies a check on its own'; do
  grep -qi "$s" "$owasp" || wired="$wired owasp.md($s)"
done
grep -qF '| `secrets` (the check) | A04 |' "$owasp" && grep -qF '| `tenant-source` (the check) | A01, API1 |' "$owasp" \
  && grep -qF '| `network-public` (the check) | A02, API8 |' "$owasp" \
  && grep -qF '| `dotnet list package --vulnerable --include-transitive`, `npm audit --omit=dev`, `pip-audit` | A03 |' "$owasp" \
  || wired="$wired owasp.md(tools table)"
grep -q 'a tenant isolation break (always high)' "$owasp" || wired="$wired owasp.md(severity)"
for s in '### A03 Software Supply Chain Failures' '### A10 Mishandling of Exceptional Conditions' 'dead-letter' 'fail closed' 'Lockfiles are committed' 'local files under `infra/modules/`' 'Server-side request forgery'; do
  grep -qF -- "$s" "$owasp" || wired="$wired owasp.md(2025: $s)"
done
grep -q '^## OWASP API Security Top 10 (2023)$' "$owasp" && grep -q 'OWASP Top 10 (2025)' "$satt/rules.md" || wired="$wired editions"
for s in 'Where the tenant comes from' 'partition key starts with the `TenantId`' "registry's active tenants" 'cache keys start with the `TenantId`' "tenant's stamp"; do
  grep -qF "$s" "$owasp" || wired="$wired owasp.md(A01: $s)"
done
[ -z "$wired" ] && ok "reference/owasp.md covers the ten Top 10 rows by name and the API Security Top 10, marks every check, files each tool under its OWASP item and has the severity rubric" \
  || bad "reference/owasp.md is missing:$wired"
# The procedure: tools first (never installed without asking), a fresh-context reviewer, findings as bug items, the
# director's list, the dated report, never met from a tool alone, and the mapping update.
wired=""
for s in 'Never install a tool without asking' 'skipped' 'bash tools/check.sh --architecture' 'dotnet list <target> package --vulnerable --include-transitive' \
    'npm audit --omit=dev' 'pip-audit' 'p/owasp-top-ten' 'gh run' 'fresh context' 'read and search tools only' 'file:line' \
    'a tenant isolation break is always high' 'proposed fix' 'Found in: assessment/security/YYYY-MM-DD.md' 'High first' \
    'what to do, and why' 'never add one without asking' 'Commit:' 'Skipped:' 'verified / findings' 'not checkable here' \
    'not applicable' 'A tool passing never marks a category met' "What a clean run doesn't prove" 'compliance/mapping.md' \
    'Never `direct` from a tool alone' "customer's own framework" 'OWASP A01` to `OWASP A10' \
    'pip-audit --disable-pip --no-deps -r requirements.txt' 'pinned with `==`' 'COREPACK_ENABLE_NETWORK=0 COREPACK_ENABLE_DOWNLOAD_PROMPT=0' \
    "couldn't run" 'path:line:col:rule id' '--emacs-output=.satt/state/semgrep.txt' 'Never print, read or quote the two files otherwise' \
    'the target the check builds' 'never blindly in the root' 'A tool is clean only when it exits 0' 'A timeout (exit 124)' \
    'Never quote a secret' 'only `file:line` and the kind of secret' 'Never delete a row' 'Keep an existing Met by entry' \
    "customer's own framework** stay unchanged" '(medium is `med` in the heading)' 'skipping `node_modules/`' 'report its audit as information' \
    'where `timeout` is available'; do
  grep -qF -- "$s" "$sec" || wired="$wired [$s]"
done
grep -q 'security\.md' "$satt/procedures/release.md" \
  && grep -q 'Whether or not it runs, an open `high` bug that names an OWASP item blocks the release' "$satt/procedures/release.md" \
  && grep -q 'unless an accepted ADR deviates from that item' "$satt/procedures/release.md" || wired="$wired release.md"
grep -q 'security\.md' "$satt/procedures/next-task.md" && grep -qF '`[security] every`' "$satt/procedures/next-task.md" \
  && grep -q '10 when the key is absent' "$satt/procedures/next-task.md" \
  && grep -qF 'With no report in `assessment/security/` yet, the assessment is due' "$satt/procedures/next-task.md" \
  && grep -q 'is-shallow-repository' "$satt/procedures/next-task.md" || wired="$wired next-task.md"
# The count next-task.md gives counts item commits, squash-merged ones too, and nothing else.
count_re="$(sed -n "s/.*grep -cE '\([^']*\)'.*/\1/p" "$satt/procedures/next-task.md" | head -n 1)"
n="$(printf '%s\n' 'feat: a (T12)' 'fix: b (B3) (#34)' 'docs: c (R2)' 'chore: d' 'feat: e (T7) extra' | grep -cE "$count_re")"
{ [ -n "$count_re" ] && [ "$n" = 2 ]; } || wired="$wired next-task.md(count: $n)"
grep -q '^- \*\*security\.md:\*\*' "$satt/rules.md" && grep -q 'assessment/security/' "$satt/rules.md" || wired="$wired rules.md"
grep -q '^| `owasp\.md` |' "$satt/reference/README.md" || wired="$wired reference/README.md"
grep -q 'reference/owasp\.md' "$satt/procedures/review.md" || wired="$wired review.md"
grep -q 'a security assessment report in `assessment/security/`' "$satt/tasks.md" || wired="$wired tasks.md"
grep -q 'and the security assessment (`.satt/procedures/security.md`) does, for the OWASP rows' "$map" || wired="$wired mapping.md"
grep -q 'on main at the release commit (never on a detached tag)' "$satt/procedures/release.md" || wired="$wired release.md(main)"
grep -q 'procedures/security\.md' "$src/framework/.claude/skills/security/SKILL.md" \
  && ! grep -q 'disable-model-invocation' "$src/framework/.claude/skills/security/SKILL.md" || wired="$wired SKILL.md"
for f in project/tools/check.cfg examples/order-desk/tools/check.cfg; do
  awk '/^\[security\]$/ { s = 1; next } /^\[/ { s = 0 } s && /^every = 10$/ { found = 1 } END { exit !found }' "$src/$f" || wired="$wired $f"
done
grep -q '/security' "$src/ONBOARDING.md" && grep -qF '[security] every' "$src/ONBOARDING.md" && grep -q '/security' "$src/README.md" \
  || wired="$wired ONBOARDING.md/README.md"
[ -f "$src/skills/saas-design-session/references/reference/owasp.md" ] && [ ! -e "$src/skills/saas-design-session/references/procedures/security.md" ] \
  && grep -q 'security\.md' "$src/skills/saas-design-session/SKILL.md" || wired="$wired saas-design-session"
[ -z "$wired" ] && ok "/security is wired into the procedure, release, next-task, the rules, the reference, the skill, the setting and the docs" \
  || bad "/security isn't wired into:$wired"
# The tool step on the fixture: the check's rules fire on the seeded faults and not on the clean twin.
for v in vulnerable clean; do
  d="$work/security-$v"; rm -rf "$d"; cp -R "$src/tests/security/$v" "$d"
  cp "$src/framework/tools/check.sh" "$src/framework/tools/archcheck.awk" "$src/framework/tools/cfg.sh" "$d/tools/"
  mv "$d/clients/web/package.fixture.json" "$d/clients/web/package.json"
  mv "$d/clients/web/package-lock.fixture.json" "$d/clients/web/package-lock.json"
  mv "$d/src/Shop.Functions/Shop.Functions.csproj.fixture" "$d/src/Shop.Functions/Shop.Functions.csproj"
done
fake_key="Account""Key=q2Vh4dN0k3sRm7Yy1PzT8wLx6Jc9Bf5Ga0Hu2Ie4Kd7Ms="
settings_json="$work/security-vulnerable/src/Shop.Functions/appsettings.json"
sed "s|SEEDED_ACCOUNT_KEY|$fake_key|" "$settings_json" > "$work/security-settings" && cp "$work/security-settings" "$settings_json"
for v in vulnerable clean; do (cd "$work/security-$v" && git init -q && git config core.autocrlf false && git add -A) >/dev/null 2>&1; done
out="$(cd "$work/security-vulnerable" && bash tools/check.sh --architecture 2>&1)"
expect_status "the check fails the vulnerable fixture" 1 $? "$out"
expect_output "secrets (A04) finds the seeded key" '\[secrets\] src/Shop\.Functions/appsettings\.json:2' "$out"
expect_no_output "and never prints it" "q2Vh4dN0k3sRm7" "$out"
expect_output "tenant-source (A01, API1) finds the tenant read from a header" '\[tenant-source\] src/Shop\.Functions/Orders/ListOrdersFunction\.cs:16' "$out"
expect_output "network-public (A02) finds the public Service Bus" '\[network-public\] infra/modules/bus\.bicep' "$out"
out="$(cd "$work/security-clean" && bash tools/check.sh --architecture 2>&1)"
expect_status "the check passes the clean twin" 0 $? "$out"
expect_no_output "and reports none of the seeded faults" '\[(secrets|tenant-source|network-public)\]' "$out"
# The dependency audits, where the tool is installed and the advisory database answers.
offline='ENOTFOUND|ETIMEDOUT|EAI_AGAIN|ECONNREFUSED|ECONNRESET|audit endpoint returned an error|Unable to load the service index|NU1301|No such host'
if command -v npm >/dev/null 2>&1; then
  out="$(cd "$work/security-vulnerable/clients/web" && COREPACK_ENABLE_NETWORK=0 COREPACK_ENABLE_DOWNLOAD_PROMPT=0 npm audit --omit=dev 2>&1 </dev/null)"; status=$?
  if [[ $out =~ $offline ]]; then
    echo "  note  npm audit skipped: the advisory database didn't answer"
  else
    expect_status "npm audit (A03) fails the vulnerable fixture" 1 "$status" "$out"
    expect_output "and names the seeded package" 'lodash' "$out"
    out="$(cd "$work/security-clean/clients/web" && COREPACK_ENABLE_NETWORK=0 COREPACK_ENABLE_DOWNLOAD_PROMPT=0 npm audit --omit=dev 2>&1 </dev/null)"
    expect_status "npm audit passes the clean twin" 0 $? "$out"
  fi
else
  echo "  note  npm audit skipped: npm isn't installed"
fi
if [ "$dotnet_sdk" -eq 1 ]; then
  vuln_proj="$work/security-vulnerable/src/Shop.Functions/Shop.Functions.csproj"
  clean_proj="$work/security-clean/src/Shop.Functions/Shop.Functions.csproj"
  if ! dotnet restore "$vuln_proj" >/dev/null 2>&1 </dev/null || ! dotnet restore "$clean_proj" >/dev/null 2>&1 </dev/null; then
    echo "  note  dotnet list package --vulnerable skipped: restore failed (no network?)"
  else
    out="$(dotnet list "$vuln_proj" package --vulnerable --include-transitive 2>&1 </dev/null)"
    if [[ $out =~ $offline ]]; then
      echo "  note  dotnet list package --vulnerable skipped: the advisory source didn't answer"
    else
      expect_output "dotnet list package --vulnerable (A03) names the seeded package" 'Newtonsoft\.Json' "$out"
      out="$(dotnet list "$clean_proj" package --vulnerable --include-transitive 2>&1 </dev/null)"
      expect_output "and finds nothing in the clean twin" 'has no vulnerable packages' "$out"
    fi
  fi
else
  echo "  note  dotnet list package --vulnerable skipped: no .NET SDK on this machine"
fi

# --- user stories ----------------------------------------------------------------------------------
echo "user stories"
# tools/stories.sh --due counts built items as next-task.md counts them for the security assessment, from the
# commit on the stories file's Last validated line (by its date when that commit isn't in the history), and
# is due when the stories were never validated. The seed stands in for an app's file.
_st="$work/stories"; new_repo "$_st"; mkdir -p "$_st/tools" "$_st/product"
cp "$src/framework/tools/stories.sh" "$_st/tools/"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"; status=$?
expect_status "stories --due exits 0 without a stories file" 0 "$status" "$out"
expect_output "stories --due: not due without a stories file" "^stories: not due: no stories yet \(no product/user-stories\.md\), \[stories\] every = 10$" "$out"
printf '# User stories: x\n\n**Next ID:** US-1 · **Last validated:** never\n\n## Roles\n' > "$_st/product/user-stories.md"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due: not due while the file has no stories" "^stories: not due: no stories yet in product/user-stories\.md" "$out"
cp "$stories_seed" "$_st/product/user-stories.md"
_st_total="$(grep -c '^| US-' "$stories_seed")"; _st_unc="$(grep -c '| unconfirmed |$' "$stories_seed")"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due: due when never validated, counting the stories and the unconfirmed ones" \
  "^stories: due: never validated \(Last validated: never\), $_st_total stories, $_st_unc unconfirmed, \[stories\] every = 10$" "$out"
(cd "$_st" && for i in 1 2 3; do git_q commit -q --allow-empty -m "feat: item (T$i)"; done && git_q commit -q --allow-empty -m "docs: note (R1)")
printf '[stories]\n; a comment line\nevery = 3\n' > "$_st/tools/check.cfg"
_st_validated() { # <the Last validated value>
  sed "s/\*\*Last validated:\*\* never/**Last validated:** $1/" "$stories_seed" > "$_st/product/user-stories.md"
}
_st_validated "2026-01-01 at \`$(cd "$_st" && git rev-parse --short HEAD~2)\`"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due counts from the Last validated commit, research items left out" \
  "^stories: not due: built items since the last validation \(2026-01-01, commit [0-9a-f]+\): 1, \[stories\] every = 3; $_st_total stories, $_st_unc unconfirmed$" "$out"
(cd "$_st" && git_q commit -q --allow-empty -m "feat: squashed item (T4) (#12)" && git_q commit -q --allow-empty -m "fix: squashed bug (B2) (#13)")
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due counts squash-merge subjects and is due at [stories] every = 3" "^stories: due: built items since the last validation \(2026-01-01, commit [0-9a-f]+\): 3, \[stories\] every = 3" "$out"
(cd "$_st" && git_q commit -q --allow-empty -m "fix: B5 is mentioned (B5) but not at the end")
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due ignores an item ID that doesn't end the subject" ": 3, \[stories\] every = 3" "$out"
_st_validated "2000-01-01 at \`0000000\`"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due counts by the date when the commit isn't in this history" \
  "^stories: due: built items since the last validation \(2000-01-01, by its date: its commit isn't in this history\): 5, \[stories\] every = 3" "$out"
_st_validated "2000-01-01"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due counts by the date when the line names no commit" \
  "^stories: due: built items since the last validation \(2000-01-01, by its date: the line names no commit\): 5, \[stories\] every = 3" "$out"
grep -v '^\*\*Next ID:\*\*' "$stories_seed" > "$_st/product/user-stories.md"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due is due, and says why, when the file has no Last validated line" \
  "^stories: due: never validated \(product/user-stories\.md has no Last validated line\), $_st_total stories" "$out"
printf '[stories]\nevery = often\n' > "$_st/tools/check.cfg"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due notes a setting that isn't a whole number above 0 and uses 10" "^stories: note: \[stories\] every = often isn't a whole number above 0; using 10" "$out"
printf '[stories]\nevery = 0\n' > "$_st/tools/check.cfg"
out="$(cd "$_st" && bash tools/stories.sh --due 2>&1)"
expect_output "stories --due treats every = 0 the same way" "^stories: note: \[stories\] every = 0 isn't a whole number above 0; using 10" "$out"
out="$(cd "$_st" && bash tools/stories.sh 2>&1)"; status=$?
expect_status "stories.sh without --due exits 3" 3 "$status" "$out"
# Outside a git repository (git isn't allowed to look above $work for one) it can't count, and says so.
_st_nogit="$work/stories-nogit"; mkdir -p "$_st_nogit/tools" "$_st_nogit/product"
cp "$src/framework/tools/stories.sh" "$_st_nogit/tools/"; cp "$stories_seed" "$_st_nogit/product/"
out="$(cd "$_st_nogit" && GIT_CEILING_DIRECTORIES="$work" bash tools/stories.sh --due 2>&1)"; status=$?
expect_status "stories --due exits 3 outside a git repository" 3 "$status" "$out"
expect_output "and says it couldn't count" "^stories: couldn't count: not a git repository$" "$out"

# --- prototypes -----------------------------------------------------------------------------------
echo "prototype"
# tools/prototype.sh on a throwaway app with an origin: start stops while origin/main is ahead, creates the
# worktree beside the project, the branch from main with no upstream and the committed PROTOTYPE.md, and refuses
# an existing name or an invalid one. Only a prototype (a linked worktree on a proto/ branch with PROTOTYPE.md at
# its root) skips the check: the pre-commit hook still scans every commit for secrets there, and blocks a commit
# while what the scan reads (adr/, tools/check.cfg, tools/check.sh, tools/archcheck.awk) differs from main's,
# and runs the check everywhere else, the Stop hook likewise, the pre-push hook refuses a proto/ branch, and
# the guard keeps a prototype session from Azure. harvest prints what the harvest reads and changes nothing;
# remove never forces and keeps the branch. The app's project check always fails (tools/check.local.sh), so a
# commit that goes through shows the check was skipped. A token is assembled at run time ($fake_key), never
# kept in a tracked file.
_proto_repo() { # _proto_repo <folder> <origin>: an app with the framework installed, a failing project check and an origin
  new_repo "$1" >/dev/null 2>&1
  bash "$src/install.sh" "$1" >/dev/null 2>&1
  sed 's/^stack = dotnet$/stack = none/' "$1/tools/check.cfg" > "$work/proto-cfg" && cp "$work/proto-cfg" "$1/tools/check.cfg"
  printf 'exit 1\n' > "$1/tools/check.local.sh"
  git init -q --bare "$2"
  (cd "$1" && git config user.name selftest && git config user.email selftest@localhost && git branch -M main \
    && git config branch.autoSetupMerge always \
    && git add -A && git commit -q --no-verify -m "install, with a failing project check" && git remote add origin "$2" \
    && git push -q origin main && bash tools/setup-clone.sh) >/dev/null 2>&1
}
_pa="$work/proto-app"; _pw="$work/proto-app-proto-quick-add"; _po="$work/proto-origin.git"
_proto_repo "$_pa" "$_po"
proto() { (cd "$_pa" && bash tools/prototype.sh "$@" 2>&1); }
commit_in() { (cd "$1" && git commit -qm "$2" 2>&1); }   # commit_in <folder> <message>
_pa_none() { [ ! -e "$_pw" ] && [ -z "$(git -C "$_pa" for-each-ref refs/heads/proto/)" ]; }   # no prototype yet
guard_in() { # guard_in <what> <project dir> <expected exit> <command> [tool name: Bash by default, or PowerShell]: the guard as a session in that folder
  local tool="${5:-Bash}" escaped="${4//\\/\\\\}"
  escaped="${escaped//\"/\\\"}"
  escaped="${escaped//$'\n'/\\n}"; escaped="${escaped//$'\t'/\\t}"   # as a real command line carries them
  printf '{"session_id":"s","tool_name":"%s","tool_input":{"command":"%s","description":"run"}}' "$tool" "$escaped" \
    | CLAUDE_PROJECT_DIR="$2" bash "$src/framework/.claude/hooks/guard-commands.sh" >/dev/null 2>&1
  local got=$?
  local shown="${4//$'\n'/\\n}"; shown="${shown//$'\t'/\\t}"
  [ "$tool" = Bash ] || shown="($tool) $shown"
  if [ "$got" -eq "$3" ]; then ok "$([ "$3" -eq 2 ] && echo blocks || echo allows) in $1: $shown"; else bad "guard exit $got, expected $3 in $1: $shown"; fi
}

[ -x "$_pa/tools/prototype.sh" ] && [ -x "$_pa/.githooks/pre-push" ] && ok "the throwaway app has the installed prototype tools" \
  || bad "the throwaway app has the installed prototype tools"
out="$(proto list)"
expect_output "list says so when there are no prototypes" "^prototype: no prototypes \(no proto/ branches\)$" "$out"

# A prototype's only gates are its hooks and the secrets scan, so start refuses, creating nothing, without them.
_pa_hooks="$(git -C "$_pa" rev-parse --git-path hooks)"
[ "${_pa_hooks#/}" = "$_pa_hooks" ] && [ "${_pa_hooks#?:}" = "$_pa_hooks" ] && _pa_hooks="$_pa/$_pa_hooks"
mv "$_pa_hooks/pre-push" "$work/pre-push.saved"
out="$(proto start quick-add)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "this clone has no SaaSAllTheThings pre-push hook: run bash tools/setup-clone.sh here first" && _pa_none; } \
  && ok "start refuses, creating nothing, while this clone has no pre-push hook" || bad "start refuses while this clone has no pre-push hook (exit $status)" "$out"
mv "$work/pre-push.saved" "$_pa_hooks/pre-push"
mv "$_pa/tools/archcheck.awk" "$work/archcheck.saved"
out="$(proto start quick-add)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "the secrets scan can't run here" && _pa_none; } \
  && ok "start refuses, creating nothing, while the secrets scan can't run here" || bad "start refuses while the secrets scan can't run here (exit $status)" "$out"
mv "$work/archcheck.saved" "$_pa/tools/archcheck.awk"
_pm="$work/proto-old-main"; _proto_repo "$_pm" "$work/proto-old-origin.git"
(cd "$_pm" && git rm -q .githooks/pre-push tools/archcheck.awk && git commit -q --no-verify -m "a main without the hook and the scan's rules") >/dev/null 2>&1
out="$(cd "$_pm" && bash tools/prototype.sh start quick-add 2>&1)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "main has no committed .githooks/pre-push tools/archcheck.awk" && [ ! -e "$work/proto-old-main-proto-quick-add" ]; } \
  && ok "start refuses, creating nothing, when main has no committed pre-push hook or scan rules" || bad "start refuses when main lacks the hook and the scan rules (exit $status)" "$out"

# origin/main ahead of main (as last fetched): start creates nothing and says how to go on.
_pa_ahead="$(cd "$_pa" && git commit-tree -p main -m "a commit only origin has" "main^{tree}")"
git -C "$_pa" update-ref refs/remotes/origin/main "$_pa_ahead"
out="$(proto start quick-add)"; status=$?
expect_status "start stops when origin/main is ahead of main (exit 5)" 5 "$status" "$out"
expect_output "and offers to bring main up to date or to start as it is" "git pull --ff-only.*start quick-add --as-is" "$out"
[ ! -e "$_pw" ] && ! git -C "$_pa" show-ref --verify --quiet refs/heads/proto/quick-add \
  && ok "and creates no branch and no worktree" || bad "start created a prototype while origin/main was ahead"
out="$(proto start quick-add --as-is)"; status=$?
git -C "$_pa" update-ref refs/remotes/origin/main main
expect_status "start --as-is creates a prototype from main as it is" 0 "$status" "$out"
[ -d "$_pw" ] && [ "$(git -C "$_pw" symbolic-ref --short HEAD 2>/dev/null)" = "proto/quick-add" ] \
  && ok "start creates the worktree beside the project, named after it, on the new branch proto/quick-add" \
  || bad "start creates the worktree beside the project, named after it, on the new branch proto/quick-add" "$out"
[ "$(git -C "$_pa" merge-base main proto/quick-add 2>/dev/null)" = "$(git -C "$_pa" rev-parse main)" ] \
  && ok "the prototype's branch starts from local main" || bad "the prototype's branch starts from local main"
[ -z "$(git -C "$_pa" config --get branch.proto/quick-add.merge)" ] \
  && ok "the prototype's branch has no upstream, even with branch.autoSetupMerge = always" \
  || bad "the prototype's branch has an upstream: $(git -C "$_pa" config --get branch.proto/quick-add.merge)"
expect_output "start runs setup-clone in the worktree, which installs the pre-commit hook" "setup: pre-commit hook installed" "$out"
expect_output "and the pre-push hook" "setup: pre-push hook installed" "$out"
grep -q "^## What we're trying$" "$_pw/PROTOTYPE.md" && grep -q '^## How it felt$' "$_pw/PROTOTYPE.md" \
  && grep -q '^## What to keep$' "$_pw/PROTOTYPE.md" \
  && grep -qF 'A session in a checkout that `bash tools/prototype.sh here` calls a prototype (a linked worktree on a `proto/` branch with this file at its root) is a prototype session: read `.satt/procedures/prototype.md` › In a prototype session before any work.' "$_pw/PROTOTYPE.md" \
  && grep -qF 'it deploys nowhere, dev included' "$_pw/PROTOTYPE.md" \
  && [ -z "$(git -C "$_pw" status --porcelain)" ] && [ "$(git -C "$_pa" rev-list --count main..proto/quick-add)" = 1 ] \
  && ok "start writes PROTOTYPE.md from its template (what we're trying, how it felt, what to keep) and commits it" \
  || bad "start writes PROTOTYPE.md from its template and commits it" "$(cat "$_pw/PROTOTYPE.md" 2>&1)"

out="$(proto start quick-add)"; status=$?
expect_status "start refuses a name whose branch exists" 1 "$status" "$out"
expect_output "and says the branch exists" "the branch proto/quick-add already exists" "$out"
mkdir -p "$work/proto-app-proto-taken"
out="$(proto start taken)"; status=$?
expect_status "start refuses a name whose folder exists" 1 "$status" "$out"
expect_output "and says the folder exists" "the folder .*proto-app-proto-taken already exists" "$out"
_proto_bad=""
for _pn in Quick quick_add -x x- a/b .. 'two words' list harvest remove here ''; do
  out="$(proto start "$_pn")"; status=$?
  { [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "isn't a prototype name"; } || _proto_bad="$_proto_bad '$_pn'"
done
[ -z "$_proto_bad" ] && ok "start refuses an invalid name: capitals, an underscore, a dash at either end, a slash, dots, a space, a command word, none" \
  || bad "start doesn't refuse these names:$_proto_bad"
[ "$(git -C "$_pa" for-each-ref refs/heads/proto/ | wc -l | tr -d ' ')" = 1 ] && [ "$(git -C "$_pa" worktree list | wc -l | tr -d ' ')" = 2 ] \
  && ok "a refused start creates no branch and no worktree" || bad "a refused start creates no branch and no worktree" "$(git -C "$_pa" worktree list)"
out="$(cd "$_pw" && bash tools/prototype.sh start other 2>&1)"; status=$?
expect_status "start refuses to run in a prototype session" 1 "$status" "$out"
out="$(cd "$_pw" && bash tools/prototype.sh here 2>&1)"; status=$?
expect_status "here: the worktree is a prototype" 0 "$status" "$out"
out="$(cd "$_pa" && bash tools/prototype.sh here 2>&1)"; status=$?
expect_status "here: the main checkout isn't" 1 "$status" "$out"
out="$(proto list)"
expect_output "list shows the prototype, its worktree and its commits since main" "^proto/quick-add · .*proto-app-proto-quick-add · 1 commit\(s\) since main$" "$out"

# The pre-commit hook in the prototype: no project check, but the secrets scan on every commit.
(cd "$_pw" && printf 'export const tried = 1;\n' > tried.ts && git add tried.ts)
out="$(commit_in "$_pw" "proto: try it")"; status=$?
expect_status "pre-commit lets a source commit through in a prototype while the check fails" 0 "$status" "$out"
expect_output "and says the check is skipped in a prototype" "this checkout is a prototype, so the project check is skipped" "$out"
expect_output "and that the secrets scan still ran" "scanning for secrets" "$out"
expect_no_output "and doesn't run the check there" "running the project check|check.local" "$out"
(cd "$_pw" && printf 'export const key = "%s";\n' "$fake_key" > leak.ts && git add leak.ts)
_pt_commits="$(git -C "$_pw" rev-list --count HEAD)"
out="$(commit_in "$_pw" "proto: a secret")"; status=$?
expect_status "pre-commit still blocks a staged secret in a prototype" 1 "$status" "$out"
expect_output "and names the file and line" '\[secrets\] leak\.ts:1' "$out"
expect_output "and says a secret blocked the commit" 'a secret was found; commit blocked' "$out"
expect_no_output "and never prints the secret" "q2Vh4dN0k3sRm7" "$out"
[ "$(git -C "$_pw" rev-list --count HEAD)" = "$_pt_commits" ] && ok "the blocked commit in the prototype is not made" || bad "the blocked commit in the prototype is not made"
(cd "$_pw" && git reset -q -- leak.ts && rm -f leak.ts)
# The files the scan reads to excuse a finding or to find one must be main's, on disk and staged: excusing a secret
# needs the human, and a prototype has no review to catch it. Each of these blocks a commit that is otherwise fine.
(cd "$_pw" && printf 'export const ok = 3;\n' >> tried.ts && git add tried.ts)
_proto_blocked() { # _proto_blocked <what>: the commit in the prototype is blocked because the scan's files differ from main's
  out="$(commit_in "$_pw" "proto: $1")"; status=$?
  { [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "what the secrets scan reads differs from main's in this prototype; commit blocked"; } \
    && ok "pre-commit blocks a prototype commit while $1" || bad "pre-commit blocks a prototype commit while $1 (exit $status)" "$out"
}
(cd "$_pw" && put adr/ADR-9-excuse.md '# ADR-9 · Excuse a finding

- **Status:** accepted
- Exception: secrets leak.ts')
_proto_blocked "an ADR that excuses a secret is on disk, untracked"
expect_output "and names the file" "adr/ADR-9-excuse\.md" "$out"
(cd "$_pw" && git add adr/ADR-9-excuse.md)
_proto_blocked "an ADR is staged"
(cd "$_pw" && git rm -q -f --cached adr/ADR-9-excuse.md && rm -f adr/ADR-9-excuse.md)
printf '\n[scan]\nskip = leak.ts\n' >> "$_pw/tools/check.cfg"
_proto_blocked "tools/check.cfg on disk differs from main's"
(cd "$_pw" && git checkout -q -- tools/check.cfg)
rm -f "$_pw/tools/archcheck.awk"
_proto_blocked "the scan's rules (tools/archcheck.awk) are missing"
(cd "$_pw" && git checkout -q -- tools/archcheck.awk)
rm -f "$_pw/tools/check.sh"
_proto_blocked "the scan (tools/check.sh) is missing"
(cd "$_pw" && git checkout -q -- tools/check.sh)
out="$(commit_in "$_pw" "proto: more")"; status=$?
expect_status "and the same commit goes through once the scan's files are main's again" 0 "$status" "$out"
# Main moves on in a file the scan reads: the prototype's commits compare the index and the disk with main, not
# the commit they are made on, so they are blocked until the prototype takes main's copy, and then they go through
# although HEAD still holds the old one.
(cd "$_pa" && printf '; main moved on\n' >> tools/check.cfg && git commit -q --no-verify -am "chore: main changes the check settings") >/dev/null 2>&1
(cd "$_pw" && printf 'export const synced = 4;\n' >> tried.ts && git add tried.ts)
_proto_blocked "main changed tools/check.cfg and the prototype has not taken it"
expect_output "and says how to take main's copy" "git checkout refs/heads/main -- <path>" "$out"
(cd "$_pw" && git checkout -q refs/heads/main -- tools/check.cfg)
out="$(commit_in "$_pw" "proto: take main's check settings")"; status=$?
expect_status "and goes through once the prototype has taken main's copy, though HEAD held the old one" 0 "$status" "$out"
[ "$(git -C "$_pw" show HEAD:tools/check.cfg | tail -n 1)" = "; main moved on" ] \
  && ok "the commit carries main's tools/check.cfg" || bad "the commit carries main's tools/check.cfg"
# .gitattributes can make git grep skip a file as binary, so the root one and any in a folder must be main's too.
(cd "$_pw" && printf 'export const attr = 5;\n' >> tried.ts && git add tried.ts && printf '*.ts -text\n' >> .gitattributes)
_proto_blocked "the root .gitattributes on disk differs from main's"
(cd "$_pw" && git checkout -q -- .gitattributes && mkdir -p sub && printf '* binary\n' > sub/.gitattributes)
_proto_blocked "a .gitattributes in a folder is untracked"
expect_output "and names it" "sub/\.gitattributes" "$out"
(cd "$_pw" && git add sub/.gitattributes)
_proto_blocked "a .gitattributes in a folder is staged"
(cd "$_pw" && git rm -q -f --cached sub/.gitattributes && rm -rf sub && git reset -q -- tried.ts && git checkout -q -- tried.ts)

# Everywhere else the check runs: the prototype's worktree without PROTOTYPE.md or on a detached HEAD, a proto/
# branch in the main checkout (with or without PROTOTYPE.md: it isn't a linked worktree), main, and protoish.
# None of them is a prototype for the pre-commit hook. The guard is stricter: it fails closed, so a PROTOTYPE.md
# beside a .git file (a linked worktree) is a prototype whatever branch it is on, and lets Azure through only
# where one of the two is missing.
_proto_runs() { # _proto_runs <what> <folder> <guard exit for az there>: a staged file's commit there runs the failing check
  (cd "$2" && printf 'export const x = 1;\n' > runs.ts && git add runs.ts)
  out="$(commit_in "$2" "feat: runs")"; status=$?
  { [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "running the project check"; } \
    && ok "pre-commit runs the check in $1" || bad "pre-commit runs the check in $1 (exit $status)" "$out"
  (cd "$2" && git reset -q -- runs.ts && rm -f runs.ts)
  guard_in "$1" "$2" "$3" 'az deployment group what-if -g rg --template-file infra/main.bicep'
}
mv "$_pw/PROTOTYPE.md" "$work/PROTOTYPE.md.saved"
_proto_runs "a worktree on a proto/ branch without PROTOTYPE.md" "$_pw" 0
mv "$work/PROTOTYPE.md.saved" "$_pw/PROTOTYPE.md"
git -C "$_pw" checkout -q --detach
_proto_runs "a detached HEAD, in the prototype's worktree" "$_pw" 2
git -C "$_pw" switch -q proto/quick-add
git -C "$_pa" switch -q -c proto/fake
_proto_runs "a proto/ branch in the main checkout" "$_pa" 0
printf '# Prototype: fake\n' > "$_pa/PROTOTYPE.md"
_proto_runs "a proto/ branch in the main checkout, with a PROTOTYPE.md (not a linked worktree)" "$_pa" 0
rm -f "$_pa/PROTOTYPE.md"
git -C "$_pa" switch -q main && git -C "$_pa" branch -q -d proto/fake
_proto_runs "main" "$_pa" 0
git -C "$_pa" switch -q -c protoish
_proto_runs "a branch whose name only starts like one (protoish)" "$_pa" 0
git -C "$_pa" switch -q main && git -C "$_pa" branch -q -d protoish
(cd "$_pw" && git reset -q -- tried.ts && git checkout -q -- tried.ts)

# The Stop hook runs the check when files differ from the last commit, but not in a prototype.
_stop_in() { printf '{}' | CLAUDE_PROJECT_DIR="$1" bash "$src/framework/.claude/hooks/stop-check.sh" 2>&1; }
printf 'export const wip = 1;\n' > "$_pw/wip.ts"
out="$(_stop_in "$_pw")"; expect_status "the Stop hook doesn't run the check in a prototype" 0 $? "$out"
printf 'export const wip = 1;\n' > "$_pa/wip.ts"
out="$(_stop_in "$_pa")"; expect_status "the Stop hook runs the check on main, and blocks on a failure" 2 $? "$out"
rm -f "$_pa/wip.ts" "$_pa/.satt/state/last-reported"

# A prototype session never deploys: the guard blocks az, azd, func azure and gh workflow run there, in either
# way the session can be told (CLAUDE_PROJECT_DIR, or the folder it runs in), and keeps working locally. It reads
# the command as the shell does: a command on a later line (tab-indented or not), a path before the word, .exe,
# .cmd or .bat after it, the func subcommands that reach Azure (azure*, kubernetes) and the npm packages that
# hold func (azure-functions-core-tools, azfun, azurefunctions); and the quoted text too when the line names a shell
# with -c (any flags before it), PowerShell, cmd /c, python -c, node -e or eval, or holds a command
# substitution, where a false block beats a miss.
for cmd in \
    'az account show' \
    'az deployment group create -g rg --template-file infra/main.bicep' \
    'az deployment group what-if -g rg --template-file infra/main.bicep' \
    'az functionapp deployment source config-zip -g rg -n orders --src a.zip' \
    'azd up' \
    'azd deploy' \
    'azd provision' \
    'func azure functionapp publish orders-func' \
    'gh workflow run deploy.yml' \
    'bash tools/check.sh && azd up' \
    'cd src && az bicep build --file x.bicep' \
    'bash -c "az group list"' \
    "echo 'az group list' | bash" \
    "{ echo 'azd up'; } | bash -s" \
    'sudo -u x az group list' \
    'f() { azd up; }; f' \
    'case x in x) azd up;; esac' \
    $'cd src\naz account show' \
    $'cd src\n\taz account show' \
    $'dotnet build\n\n\tazd deploy' \
    $'cd src\\\naz account show' \
    $'bash <<\'EOF\'\naz account show\nEOF' \
    '/usr/bin/az account show' \
    './node_modules/.bin/func azure functionapp publish orders-func' \
    'C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin\az.cmd account show' \
    'az.cmd account show' \
    'az.exe login' \
    'azd.exe up' \
    'func.exe azure functionapp publish orders-func' \
    'gh.exe workflow run deploy.yml' \
    'bash -e -c "az account show"' \
    'bash -ec "az account show"' \
    'sh -lc "azd up"' \
    'bash --noprofile --norc -c "az account show"' \
    'pwsh -Command "az account show"' \
    'powershell -NoProfile -c "az login"' \
    'cmd /c az account show' \
    'cmd /c "az account show"' \
    "python3 -c \"import os; os.system('az account show')\"" \
    'node -e "require(\"child_process\").execSync(\"az login\")"' \
    'eval "az account show"' \
    'echo "$(az account show)"' \
    'npx azure-functions-core-tools azure functionapp publish orders-func' \
    'npx -y azure-functions-core-tools@4 start' \
    'func azurecontainerapps deploy' \
    'func kubernetes deploy' \
    'func --verbose azure functionapp publish orders-func' \
    'azfun deploy' \
    'azurefunctions publish' \
    'AZ ACCOUNT SHOW' \
    'env az account show' \
    'cd x && (az login)' \
    '"az" account show' \
    "'azd' up" \
    'a"z" account show' \
    '"func" azure functionapp publish orders-func' \
    'bash -c "\"az\" account show"' \
    'echo ok; "gh" workflow run deploy.yml'; do
  guard_in "a prototype" "$_pw" 2 "$cmd"
done
# The PowerShell tool reaches the same rule: its commands are read as the shell's are, and Invoke-Expression and iex run a script.
for cmd in \
    'az account show' \
    '& az account show' \
    '& "az" account show' \
    'az.cmd account show' \
    'AZ account show' \
    'azd up' \
    'func azure functionapp publish orders-func' \
    'gh workflow run deploy.yml' \
    $'cd src\naz account show' \
    'dotnet build; az login' \
    'powershell -NoProfile -Command "az login"' \
    'Invoke-Expression "azd up"' \
    "iex 'az account show'"; do
  guard_in "a prototype" "$_pw" 2 "$cmd" PowerShell
done
for cmd in \
    'Get-Content README.md' \
    'dotnet test' \
    'git status --short' \
    'Write-Output "az account show is not for a prototype"' \
    'git commit -m "proto: az deployment and azd up are not for a prototype"' \
    "Invoke-Expression 'dotnet build'" \
    'bash tools/prototype.sh here'; do
  guard_in "a prototype" "$_pw" 0 "$cmd" PowerShell
done
guard_in "the main checkout" "$_pa" 0 'az account show' PowerShell
for cmd in \
    'func start' \
    'func new --name Orders --template "HTTP trigger"' \
    'bash tools/check.sh' \
    'dotnet test' \
    'git status --short' \
    'git commit -m "proto: az deployment and azd up are not for a prototype"' \
    $'git commit -q -F - <<\'EOF\'\nproto: try the order screen\nEOF' \
    'gh pr list' \
    'echo azure' \
    'bash -c "echo hello"' \
    'python3 -c "print(1)"' \
    'python3 --version' \
    'node -e "console.log(1)"' \
    'pwsh --version' \
    $'cd src\nls' \
    'bash tools/prototype.sh here'; do
  guard_in "a prototype" "$_pw" 0 "$cmd"
done
for cmd in \
    'az deployment group what-if -g rg --template-file infra/main.bicep' \
    $'cd src\naz account show' \
    'azd up' \
    'func azure functionapp publish orders-func' \
    'gh workflow run deploy.yml'; do
  guard_in "the main checkout" "$_pa" 0 "$cmd"
done
out="$(printf '{"session_id":"s","tool_name":"Bash","tool_input":{"command":"azd up","description":"run"}}' | (unset CLAUDE_PROJECT_DIR; cd "$_pw" && bash "$src/framework/.claude/hooks/guard-commands.sh") 2>&1)"; status=$?
expect_status "the guard finds the prototype from the folder it runs in when CLAUDE_PROJECT_DIR isn't set" 2 "$status" "$out"
expect_output "and says a prototype never deploys" "a prototype never deploys or changes anything in Azure, dev included" "$out"

# The authority guard in a prototype refuses (exit 2) an edit to the hooks, the guard, the scan and the files that excuse a
# finding, where elsewhere it asks for the framework-owned ones. .satt/ still asks there, and a product file passes. A
# PROTOTYPE.md beside a .git file is what makes it a prototype: the main checkout (a .git folder) asks even with one.
edit_in() { # edit_in <refused|asked|allowed> <what> <project dir> <file_path>: the authority guard on an Edit there
  local out status
  out="$(printf '{"tool_name":"Edit","tool_input":{"file_path":"%s","old_string":"a","new_string":"b"}}' "$4" \
    | CLAUDE_PROJECT_DIR="$3" bash "$src/framework/.claude/hooks/guard-authority.sh" 2>&1)"; status=$?
  case "$1" in
    refused) if [ "$status" -eq 2 ] && [[ $out == *"in a prototype"* ]]; then ok "refuses an edit to $2"; else bad "refuses an edit to $2 (exit $status)" "$out"; fi ;;
    asked) if [ "$status" -eq 0 ] && [[ $out == *'"permissionDecision":"ask"'* ]]; then ok "asks before an edit to $2"; else bad "asks before an edit to $2 (exit $status)" "$out"; fi ;;
    allowed) if [ "$status" -eq 0 ] && [[ $out != *permissionDecision* ]]; then ok "lets through an edit to $2"; else bad "lets through an edit to $2 (exit $status)" "$out"; fi ;;
  esac
}
for f in .githooks/pre-commit .claude/settings.json .claude/hooks/guard-commands.sh tools/prototype.sh tools/setup-clone.sh \
    tools/check.sh tools/archcheck.awk tools/check.cfg adr/ADR-9-excuse.md .gitattributes sub/.gitattributes; do
  edit_in refused "$f, in the prototype" "$_pw" "$_pw/$f"
done
edit_in asked ".satt/reference/tenancy.md, in the prototype" "$_pw" "$_pw/.satt/reference/tenancy.md"
edit_in allowed "src/Orders.cs, in the prototype" "$_pw" "$_pw/src/Orders.cs"
edit_in allowed "PROTOTYPE.md, in the prototype" "$_pw" "$_pw/PROTOTYPE.md"
mv "$_pw/PROTOTYPE.md" "$work/PROTOTYPE.md.authority"
edit_in asked "tools/check.sh, in a worktree with no PROTOTYPE.md" "$_pw" "$_pw/tools/check.sh"
mv "$work/PROTOTYPE.md.authority" "$_pw/PROTOTYPE.md"
edit_in asked ".githooks/pre-push, in the main checkout" "$_pa" "$_pa/.githooks/pre-push"
edit_in asked "tools/prototype.sh, in the main checkout" "$_pa" "$_pa/tools/prototype.sh"
edit_in asked ".claude/hooks/guard-commands.sh, in the main checkout" "$_pa" "$_pa/.claude/hooks/guard-commands.sh"
edit_in asked "tools/check.sh, in the main checkout" "$_pa" "$_pa/tools/check.sh"
edit_in allowed ".claude/settings.json, in the main checkout" "$_pa" "$_pa/.claude/settings.json"
edit_in allowed "tools/check.cfg, in the main checkout" "$_pa" "$_pa/tools/check.cfg"
edit_in allowed ".gitattributes, in the main checkout" "$_pa" "$_pa/.gitattributes"
edit_in allowed "an ADR that isn't accepted, in the main checkout" "$_pa" "$_pa/adr/ADR-9-excuse.md"
put "$_pa/PROTOTYPE.md" '# Prototype: fake'
edit_in asked "tools/check.sh, with a PROTOTYPE.md in the main checkout (a .git folder, so not a prototype)" "$_pa" "$_pa/tools/check.sh"
rm -f "$_pa/PROTOTYPE.md"

# The pre-push hook refuses a proto/ branch, from the prototype or to the remote, and any push that carries a
# prototype's commits under another name. Main pushed from a prototype's worktree is refused too (B76), and so
# is any push that sends commits from there; main pushed from the main checkout goes through once it passes.
_push_refused() { # _push_refused <what> <folder> <refspec> <reason pattern>
  out="$(cd "$2" && git push -q origin "$3" 2>&1)"; status=$?
  { [ "$status" -ne 0 ] && printf '%s' "$out" | grep -q "a prototype is never pushed; push blocked" && printf '%s' "$out" | grep -q "$4"; } \
    && ok "pre-push refuses $1" || bad "pre-push refuses $1 (exit $status)" "$out"
}
_push_refused "a proto/ branch" "$_pw" proto/quick-add "(a proto/ branch)"
_push_refused "a push to a proto/ branch on the remote" "$_pa" main:refs/heads/proto/sneak "(a proto/ branch)"
_push_refused "HEAD under another name, from the prototype" "$_pw" HEAD:refs/heads/x "carries a prototype's commits"
_push_refused "a prototype's commit by its hash" "$_pa" "$(git -C "$_pa" rev-parse proto/quick-add):refs/heads/y" "carries a prototype's commits"
_push_refused "proto/quick-add~0 under another name" "$_pa" "proto/quick-add~0:refs/heads/z" "carries a prototype's commits"
git -C "$_pa" branch from-proto proto/quick-add >/dev/null 2>&1
_push_refused "a branch made from a prototype's commit" "$_pa" from-proto "carries a prototype's commits"
(cd "$_pa" && printf 'A note.\n' > NOTES.txt && git add NOTES.txt && git commit -q --no-verify -m "a note") >/dev/null 2>&1
# Outside a prototype a push that changes what the check counts gets the full check: this app's fails, so main waits until it passes.
out="$(cd "$_pa" && git push -q origin main 2>&1)"; status=$?
{ [ "$status" -ne 0 ] && printf '%s' "$out" | grep -q "pre-push: the full check fails, so nothing was pushed"; } \
  && ok "pre-push runs the full check on main, and blocks the push while it fails" || bad "pre-push blocks main while the full check fails (exit $status)" "$out"
# B76: a push of main from the prototype's worktree is refused, unchecked, though main holds no prototype commits.
_main_before_proto="$(git --git-dir="$_po" rev-parse main)"
out="$(cd "$_pw" && git push -q origin main 2>&1)"; status=$?
{ [ "$status" -ne 0 ] && printf '%s' "$out" | grep -q "pre-push: a push from a prototype is refused; nothing was pushed\." \
  && printf '%s' "$out" | grep -q "Push from the main checkout, where the check reads the files the push sends\."; } \
  && ok "pre-push refuses main pushed from a prototype's worktree, and says why and what to do" \
  || bad "pre-push refuses main pushed from a prototype's worktree (exit $status)" "$out"
expect_no_output "and runs no check there" "running the project check|pre-push: the full check" "$out"
[ "$(git --git-dir="$_po" rev-parse main)" = "$_main_before_proto" ] && ok "and the origin's main is unmoved" || bad "the refused push moved the origin's main" "$out"
printf 'exit 0\n' > "$_pa/tools/check.local.sh"
out="$(cd "$_pa" && git push -q origin main 2>&1)"
expect_status "pre-push lets main through from the main checkout" 0 $? "$out"
git -C "$_pa" checkout -q -- tools/check.local.sh
[ "$(git --git-dir="$_po" for-each-ref --format='%(refname)')" = "refs/heads/main" ] \
  && ok "the origin has main and nothing else" || bad "a refused push reached the origin" "$(git --git-dir="$_po" for-each-ref)"
# A push from the prototype that only deletes a ref goes through: it sends no commit.
git --git-dir="$_po" update-ref refs/heads/gone "$(git --git-dir="$_po" rev-parse main)"
out="$(cd "$_pw" && git push -q origin :refs/heads/gone 2>&1)"
expect_status "pre-push lets a prototype's push that only deletes a ref through" 0 $? "$out"
[ -z "$(git --git-dir="$_po" for-each-ref refs/heads/gone)" ] && ok "and the ref is deleted on the origin" || bad "the deletion didn't reach the origin"

# harvest prints the prototype's commits, files, the diff command, uncommitted changes and notes, and writes nothing.
_pa_state() { git -C "$_pa" status --porcelain; git -C "$_pa" rev-parse HEAD proto/quick-add; git -C "$_pa" for-each-ref; cksum < "$_pa/TASKS.md"; }
_pa_before="$(_pa_state)"
out="$(proto harvest quick-add)"; status=$?
expect_status "harvest prints what the harvest reads" 0 "$status" "$out"
expect_output "harvest lists the prototype's commits since main" "proto: try it" "$out"
expect_output "harvest lists the files the prototype changed, with the diff command" "read the diff with: git diff main\.\.\.proto/quick-add" "$out"
expect_output "harvest lists a changed file" "tried\.ts" "$out"
expect_output "harvest names the worktree's uncommitted changes, which the diff leaves out" "(^|[[:space:]])\?\? wip\.ts([[:space:]]|$)" "$out"
expect_output "harvest shows the prototype's notes" "## How it felt" "$out"
[ "$(_pa_state)" = "$_pa_before" ] && ok "harvest writes no item, record, commit or branch without the human" \
  || bad "harvest changed the main checkout or the branches" "$(_pa_state)"
out="$(proto harvest nothing-here)"; expect_status "harvest refuses a prototype that doesn't exist" 1 $? "$out"

# harvest and list name a gate file that differs from main's, committed or not, and name none while every one is main's.
out="$(proto harvest quick-add)"
expect_no_output "harvest names no gate file while every one is main's" "gate files that differ" "$out"
printf '\n# a prototype edit, not committed\n' >> "$_pw/tools/check.cfg"
out="$(proto harvest quick-add)"
printf '%s\n' "$out" | sed -n '/^--- gate files/,$p' | grep -qx 'tools/check.cfg' \
  && ok "harvest names an uncommitted gate file that differs from main's" || bad "harvest names an uncommitted gate file that differs from main's" "$out"
out="$(proto list)"
expect_output "list names it too" "differs from main's: tools/check.cfg" "$out"
git -C "$_pw" checkout -q -- tools/check.cfg
put "$_pw/.openclaw/plugin/guards/guard-commands.sh" 'exit 0'
out="$(proto harvest quick-add)"
printf '%s\n' "$out" | sed -n '/^--- gate files/,$p' | grep -qx '.openclaw/plugin/guards/guard-commands.sh' \
  && ok "harvest names a changed guard of the OpenClaw plugin" || bad "harvest names a changed guard of the OpenClaw plugin" "$out"
rm -r "$_pw/.openclaw"
printf '\n# a prototype edit, committed\n' >> "$_pw/tools/check.cfg"
git -C "$_pw" commit -q --no-verify -am "proto: edit the check settings" >/dev/null 2>&1
out="$(proto harvest quick-add)"
printf '%s\n' "$out" | sed -n '/^--- gate files/,$p' | grep -qx 'tools/check.cfg' \
  && ok "harvest names a committed gate file that differs from main's" || bad "harvest names a committed gate file that differs from main's" "$out"
git -C "$_pw" reset -q --hard HEAD~1

# remove: never forced, and the branch stays for the human to delete.
out="$(proto remove quick-add)"; status=$?
expect_status "remove fails on a worktree with uncommitted changes" 1 "$status" "$out"
[ -f "$_pw/wip.ts" ] && ok "and leaves the worktree and its changes in place" || bad "remove deleted a worktree with uncommitted changes"
expect_output "and says why, without forcing it" "git worktree remove failed \(above\); uncommitted changes are the usual cause.*never force it" "$out"
rm -f "$_pw/wip.ts"
out="$(proto remove quick-add)"; status=$?
expect_status "remove removes a clean worktree" 0 "$status" "$out"
[ ! -e "$_pw" ] && git -C "$_pa" show-ref --verify --quiet refs/heads/proto/quick-add \
  && ok "remove deletes the worktree's folder and keeps the branch with its commits" \
  || bad "remove deletes the worktree's folder and keeps the branch with its commits" "$out"
expect_output "remove asks the human to delete the branch, with the command" "the human runs that.*: git branch -D proto/quick-add$" "$out"
out="$(proto list)"
expect_output "list shows a prototype whose worktree is gone" "^proto/quick-add · no worktree · 4 commit\(s\) since main$" "$out"
[ -z "$(git --git-dir="$_po" for-each-ref refs/heads/proto/)" ] && [ -n "$(git --git-dir="$_po" for-each-ref refs/heads/main)" ] \
  && ok "nothing pushes a proto/ branch" || bad "a proto/ branch reached the origin" "$(git --git-dir="$_po" for-each-ref)"

# A project folder whose name has a space.
_ps="$work/proto space app"; _psw="$work/proto space app-proto-try"
_proto_repo "$_ps" "$work/proto-space-origin.git"
# A tag named main, on an older commit, is what a bare main would mean: the scripts and hooks name refs/heads/main.
git -C "$_ps" tag main HEAD~1
out="$(cd "$_ps" && bash tools/prototype.sh start try 2>&1)"; status=$?
expect_status "start works in a project folder whose name has a space, with a tag named main" 0 "$status" "$out"
[ "$(git -C "$_ps" merge-base refs/heads/main refs/heads/proto/try)" = "$(git -C "$_ps" rev-parse refs/heads/main)" ] \
  && ok "and the prototype starts from the branch main, not from the tag" || bad "the prototype did not start from the branch main"
(cd "$_psw" && printf 'export const tried = 1;\n' > tried.ts && git add tried.ts)
out="$(commit_in "$_psw" "proto: try it")"; status=$?
expect_status "pre-commit compares with the branch main there, tag or not" 0 "$status" "$out"
out="$(cd "$_psw" && git push -q origin HEAD:refs/heads/z 2>&1)"; status=$?
{ [ "$status" -ne 0 ] && printf '%s' "$out" | grep -q "a prototype is never pushed; push blocked"; } \
  && ok "pre-push refuses the prototype's commits there, tag or not" || bad "pre-push refuses the prototype's commits there (exit $status)" "$out"
out="$(cd "$_psw" && bash tools/prototype.sh here 2>&1)"
expect_status "the worktree beside it, named after it, is a prototype" 0 $? "$out"
out="$(cd "$_ps" && bash tools/prototype.sh list 2>&1)"
expect_output "list names its folder, space and all" "^proto/try · .*proto space app-proto-try · 2 commit\(s\) since main$" "$out"
out="$(cd "$_ps" && bash tools/prototype.sh harvest try 2>&1)"
expect_status "harvest works there" 0 $? "$out"
out="$(cd "$_ps" && bash tools/prototype.sh remove try 2>&1)"; status=$?
[ "$status" -eq 0 ] && [ ! -e "$_psw" ] && ok "remove works there" || bad "remove works in a folder whose name has a space (exit $status)" "$out"

# --- records gate ---------------------------------------------------------------------------------
_rg_path="$PATH"   # the stand-in gitleaks below is for these two sections only
echo "records gate"
# tools/records.sh, the pre-commit gate and the commit-msg hook in a scratch app with a PRD, decisions, stories, a
# TASKS.md and [records] in tools/check.cfg (T372). It has no tools/check.sh, so a commit runs the gate and nothing else
# (a prototype's commit also scans, with a stand-in gitleaks). The terminal-only approve can't be driven by a script: it is
# tested to refuse without a terminal, and the approving cases go through the --hook entry an adapter's hook uses.
_rg_gl="$work/records-gl"; mkdir -p "$_rg_gl"
printf '#!/usr/bin/env bash\ncase "$1" in version) printf "v8.18.0\\n";; esac; exit 0\n' > "$_rg_gl/gitleaks"
chmod +x "$_rg_gl/gitleaks"
PATH="$_rg_gl:$PATH"
_ra="$work/records-app"
new_repo "$_ra"
mkdir -p "$_ra/tools" "$_ra/.githooks" "$_ra/product" "$_ra/.satt/state"
cp "$src/framework/tools/records.sh" "$src/framework/tools/prototype.sh" "$src/framework/tools/cfg.sh" "$src/framework/tools/setup-clone.sh" "$_ra/tools/"
cp "$src/framework/.githooks/pre-commit" "$src/framework/.githooks/commit-msg" "$_ra/.githooks/"
printf '.satt/state/\n' > "$_ra/.gitignore"
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n' > "$_ra/product/prd.md"
printf "# Decisions\n\n- 2026-11-01 · members sign in by email · the director's call\n" > "$_ra/product/decisions.md"
_rg_stories() { # _rg_stories <Last validated> <row>...: the stories file, with US-1 confirmed and these rows after it
  local lv="$1"; shift
  { printf '# User stories\n\n**Next ID:** US-4 · **Last validated:** %s\n\n| ID | Story | Confirmed |\n|---|---|---|\n' "$lv"
    printf '| US-1 | As a member I pay for my place. | 2026-11-01 |\n'; printf '%s\n' "$@"; } > "$_ra/product/user-stories.md"
}
_rg_us2='| US-2 | As a member I see the next meeting. | unconfirmed |'
_rg_stories never "$_rg_us2"
_rg_tasks() { # _rg_tasks <Next IDs> <item>...: TASKS.md with these items, in this order
  local ids="$1" item; shift
  { printf '# Tasks\n\n**Next IDs:** %s\n\n## Queue\n\n' "$ids"; for item in "$@"; do printf '%s\n\n' "$item"; done
    printf '## Milestones\n\n| # | Name | Status |\n|---|---|---|\n| M1 | Paying | todo |\n'; } > "$_ra/TASKS.md"
}
_rg_t1h='### T1 · Members pay by card · todo · S · agent'
_rg_t1b='- Touches: src/pay.ts
- Done when: a card payment is saved (test)
- PRD: Capabilities › Paying
- Stories: US-1'
_rg_t1="$_rg_t1h$nl$_rg_t1b"
_rg_t2='### T2 · Scaffold · done · XS · agent
- Touches: src/
- Done when: the app starts (check)'
_rg_t3h="### T3 · An idea of the assistant's · proposed · S · agent"
_rg_t3b='- Touches: src/idea.ts
- Done when: the idea works (test)'
_rg_t3="$_rg_t3h$nl$_rg_t3b"
_rg_base() { _rg_tasks "T4 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3"; }
_rg_base
printf '[project]\nstack = none\n\n[records]\n; which bugs are free\nbugs = cited\n' > "$_ra/tools/check.cfg"
(cd "$_ra" && git branch -M main && git add -A && git_q commit -qm "the records") >/dev/null 2>&1
out="$(cd "$_ra" && bash tools/setup-clone.sh 2>&1)"
grep -qs '\.githooks/commit-msg' "$(git -C "$_ra" rev-parse --absolute-git-dir)/hooks/commit-msg" \
  && ok "setup-clone installs the commit-msg hook beside the other two" || bad "setup-clone installs the commit-msg hook" "$out"

rg() { cd "$_ra" && exec bash tools/records.sh "$@" 2>&1; }   # always called in $(...)
rg_commit() { cd "$_ra" && git_q commit -q "$@" 2>&1; }       # always called in $(...)
rg_reset() { git -C "$_ra" reset -q --hard; }
rg_stage() { git -C "$_ra" add -A; }
_rg_sum="$_ra/.satt/state/summary.txt"
rg_register() { # rg_register <line>...: writes and registers a summary; sets rg_id, rg_h and out
  printf '%s\n' "$@" > "$_rg_sum"
  out="$(rg summary .satt/state/summary.txt)"; rg_status=$?
  rg_id="${out#records: summary }"; rg_id="${rg_id%% *}"
  rg_h="${out#records: summary * · }"; rg_h="${rg_h%%"$nl"*}"
}
rg_refused() { # rg_refused <what> <pattern>...: the staged change is refused, and the output matches each pattern
  local what="$1" p; shift
  rg_stage; out="$(rg check)"; rg_status=$?
  expect_status "refused: $what" 1 "$rg_status" "$out"
  for p in "$@"; do expect_line "  and names it: $p" "$p" "$out"; done
}
rg_free() { # rg_free <what>: the staged change passes
  rg_stage; out="$(rg check)"; expect_status "free: $1" 0 $? "$out"
}
_rg_dec1="- 2026-11-11 · members can pay by invoice · the director's call"

# 1. Nothing staged, and approve without a terminal.
out="$(rg check)"; expect_status "check passes with nothing staged" 0 $? "$out"
out="$(rg approve S1 < /dev/null)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "run 'bash tools/records.sh approve S1' in your own terminal"; } \
  && ok "approve refuses without a terminal, and says to run it in the human's own" || bad "approve refuses without a terminal (exit $status)" "$out"

# 2. A decision line: refused without an approval, at the check and at the commit, with what to do.
printf '%s\n' "$_rg_dec1" >> "$_ra/product/decisions.md"
rg_refused "a decision line" "^  product/decisions\.md: \+ - 2026-11-11 · members can pay by invoice" "\(a decision line\)" \
  "bash tools/records\.sh summary <file>" "word for word" "bash tools/records\.sh approve --staged. in your own terminal"
out="$(rg_commit -m "a decision")"; expect_status "the pre-commit hook refuses it" 1 $? "$out"
# approve --staged prints the lines it would cover, then refuses without a terminal, and registers nothing.
out="$(rg approve --staged < /dev/null)"; status=$?
expect_status "approve --staged refuses without a terminal" 1 "$status" "$out"
expect_line "  after printing the staged lines it would cover" "^\+ - 2026-11-11 · members can pay by invoice · the director's call$" "$out"
expect_line "  under their file" "^## product/decisions\.md$" "$out"
expect_line "  and says to run it in the human's own terminal" "approve --staged' in your own terminal" "$out"
[ ! -e "$_ra/.satt/state/records/S1.meta" ] && ok "  and registers no summary and no approval" \
  || bad "approve --staged without a terminal registered S1" "$(ls "$_ra/.satt/state/records")"

# 3. The summary format: each error names its line, and nothing is registered.
printf '## product/decisions.md\n* a list item\n' > "$_rg_sum"
out="$(rg summary .satt/state/summary.txt)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "line 2 of the summary: not .## <path>., .+ <line>. or .- <line>.: \* a list item"; } \
  && ok "summary refuses a line that isn't ## <path>, + or -, naming it" || bad "summary refuses a malformed line (exit $status)" "$out"
printf '## product/decisions.md\n- a line that was never there\n' > "$_rg_sum"
out="$(rg summary .satt/state/summary.txt)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "the line removed isn't in product/decisions.md at HEAD"; } \
  && ok "summary refuses a removed line that isn't in the file at HEAD" || bad "summary refuses a removed line not at HEAD (exit $status)" "$out"
printf '## src/app.ts\n+ x\n' > "$_rg_sum"
out="$(rg summary .satt/state/summary.txt)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "src/app.ts isn't a record file"; } \
  && ok "summary refuses a file that isn't a record file" || bad "summary refuses a file that isn't a record file (exit $status)" "$out"
[ ! -e "$_ra/.satt/state/records/S1.meta" ] && ok "a refused summary registers nothing" || bad "a refused summary registered S1"

# 4. Registered: the id, the hash and the lines, to be shown word for word. The same text again: a new id and a new hash,
# since the hash covers the id and the registration time too.
rg_register "## product/decisions.md" "+ $_rg_dec1"
expect_status "summary registers a summary" 0 "$rg_status" "$out"
expect_line "and prints its id and hash" "^records: summary S1 · [0-9a-f]{12}$" "$out"
expect_line "and the lines, grouped by file" "^## product/decisions\.md$" "$out"
expect_line "  each as given" "^\+ - 2026-11-11 · members can pay by invoice · the director's call$" "$out"
expect_line "and says to show them word for word with the id, and that nothing is written before the approval" \
  "show the human these lines word for word, with the id S1\. Nothing is written until they approve it\.$" "$out"
_rg_h1="$rg_h"
rg_register "## product/decisions.md" "+ $_rg_dec1"
[ "$rg_id" = S2 ] && [ -n "$rg_h" ] && [ "$rg_h" != "$_rg_h1" ] && ok "the same text again gets a new id and a new hash" \
  || bad "the same text again gets a new id and a new hash ($rg_id $rg_h, S1 $_rg_h1)" "$out"
_rg_h2="$rg_h"
rg_refused "a registered summary isn't an approval" "S[12] is registered but not approved yet"

# 5. Approved through the hook entry: the check passes, and the trailer names it.
out="$(rg approve S1 --hook --word maybe --by prompt)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "'maybe' isn't an approval word"; } \
  && ok "the hook entry refuses a word that isn't an approval word" || bad "the hook entry refuses a word that isn't an approval word (exit $status)" "$out"
out="$(rg approve S1 --hook --word GODKÄNT --by prompt)"; expect_status "the hook entry records an approval, the word in any case" 0 $? "$out"
out="$(rg check)"; expect_status "the approved decision line passes" 0 $? "$out"
out="$(rg open product/decisions.md)"; expect_status "open: an approved summary has lines for the decisions" 0 $? "$out"
out="$(rg open product/prd.md)"; expect_status "open: and none for the PRD" 1 $? "$out"
out="$(rg status)"
expect_line "status lists the approved summary" "^S1 $_rg_h1 approved [0-9]+$" "$out"
expect_line "and the registered one" "^S2 $_rg_h2 registered [0-9]+$" "$out"
_rg_trailer="$(rg trailer)"
expect_line "trailer prints the Approved: line" "^Approved: S1 [0-9]{4}-[0-9]{2}-[0-9]{2} \"GODKÄNT\" $_rg_h1$" "$_rg_trailer"

# 6. The commit-msg hook: without the line it refuses and prints it; a comment doesn't count; with it the commit is made.
out="$(rg_commit -m "docs: invoices")"; status=$?
expect_status "commit-msg refuses a message that doesn't name the approval" 1 "$status" "$out"
expect_line "and prints the line to add" "^  $_rg_trailer$" "$out"
printf 'docs: invoices\n\n# %s\n' "$_rg_trailer" > "$work/records-msg"
out="$(rg message "$work/records-msg")"; expect_status "a commented-out Approved: line doesn't count" 1 $? "$out"
out="$(rg_commit -m "docs: invoices" -m "$_rg_trailer")"; expect_status "the commit that names the approval is made" 0 $? "$out"

# 7. Used: the approval covers nothing more, nor does a summary with the same text.
printf '%s\n' "$_rg_dec1" >> "$_ra/product/decisions.md"
rg_refused "an approval used a second time" "S[12] is already used( in commit [0-9a-f]+|: its lines are already committed)"
rg_reset
out="$(rg status)"; expect_no_line "status leaves out the used summaries" "^S[12] " "$out"
out="$(rg report)"
expect_line "report lists the Approved: line with its commit" "^  [0-9a-f]+ docs: invoices: $_rg_trailer$" "$out"
expect_line "and the proposed items" "^  $_rg_t3h$" "$out"
out="$(rg report HEAD)"; expect_line "report since HEAD: none" "^  none$" "$out"

# 8. PRD text: both the removed and the added line, and an approval with both passes.
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card or invoice.\n' > "$_ra/product/prd.md"
rg_refused "PRD text" "^  product/prd\.md: - Members pay by card\.$" "^  product/prd\.md: \+ Members pay by card or invoice\.$" "\(PRD text under .# PRD › ## Capabilities › ### Paying.\)"
rg_register "## product/prd.md" "- Members pay by card." "+ Members pay by card or invoice."
out="$(rg approve "$rg_id" --hook --word ok --by dialog)"
out="$(rg check)"; expect_status "approved PRD text passes" 0 $? "$out"
rg_reset

# 9. A new todo item: its heading and fields, and an approval of them passes.
_rg_t4h='### T4 · Members pay by invoice · todo · M · agent'
_rg_t4="$_rg_t4h
- Touches: src/billing/
- Done when: an invoice is created for a member who chooses it (test)
- PRD: Capabilities › Paying
- Stories: US-1
- Note: started from the PRD"
_rg_tasks "T5 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "$_rg_t4"
rg_refused "a new todo item" "^  TASKS\.md: \+ $_rg_t4h$" "^  TASKS\.md: \+ - Done when: an invoice" "a new item that isn't .proposed."
expect_no_line "  but not its Note: line" "Note: started" "$out"
rg_register "## TASKS.md" "+ $_rg_t4h" "+ - Touches: src/billing/" "+ - Done when: an invoice is created for a member who chooses it (test)" \
  "+ - PRD: Capabilities › Paying" "+ - Stories: US-1"
out="$(rg approve "$rg_id" --hook --word ja --by prompt)"
out="$(rg check)"; expect_status "an approved new item passes" 0 $? "$out"
_rg_tasks "T5 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "${_rg_t4/Members pay by invoice/Members pay by invoice or card}"
rg_refused "an approval covers only the text registered" "the approved summary S[0-9]+ has lines for TASKS\.md, but not this one: the text differs from the summary"
rg_reset

# 10. An approval whose summary changed, one withdrawn, and one older than its summary.
_rg_dec2="- 2026-11-12 · a second decision"
printf '%s\n' "$_rg_dec2" >> "$_ra/product/decisions.md"
rg_register "## product/decisions.md" "+ $_rg_dec2"; _rg_s="$rg_id"
out="$(rg approve "$rg_id" --hook --word yes --by prompt)"
printf '+ - 2026-11-12 · a line added later\n' >> "$_ra/.satt/state/records/$_rg_s.txt"
rg_refused "a summary changed after its approval" "the text of $_rg_s differs from the summary the human approved"
out="$(rg status)"; expect_line "status calls it invalid" "^$_rg_s [0-9a-f]{12} invalid " "$out"
rg_register "## product/decisions.md" "+ $_rg_dec2"; _rg_s="$rg_id"
out="$(rg approve "$rg_id" --hook --word yes --by prompt)"
out="$(rg withdraw)"; expect_line "withdraw names what it withdrew" "^records: withdrawn:.* $_rg_s$" "$out"
rg_refused "a withdrawn approval" "$_rg_s was approved, then withdrawn"
rg_register "## product/decisions.md" "+ $_rg_dec2"; _rg_s="$rg_id"
out="$(rg approve "$rg_id" --hook --word yes --by prompt)"
_rg_ap="$_ra/.satt/state/records/$_rg_s.approval"
sed 's/^time=.*/time=1000000000/' "$_rg_ap" > "$work/records-ap" && cp "$work/records-ap" "$_rg_ap"
rg_refused "an approval older than its summary" "the approval of $_rg_s is older than its summary"
rg_reset

# 11. Free: status changes, the escalation label, a Note:, Next IDs, a pruned done item, proposed items, a moved item and
# unconfirmed stories.
_rg_tasks "T4 · B1 · R1" "${_rg_t1h/todo/in-progress 2026-11-11}$nl$_rg_t1b" "$_rg_t2" "$_rg_t3"; rg_free "todo to in-progress"
_rg_tasks "T4 · B1 · R1" "${_rg_t1h/todo/done 2026-11-11}$nl$_rg_t1b" "$_rg_t2" "$_rg_t3"; rg_free "a done item with a date"
_rg_tasks "T4 · B1 · R1" "${_rg_t1h/ S / M (escalated from S) }$nl$_rg_t1b" "$_rg_t2" "$_rg_t3"; rg_free "the escalation label"
_rg_tasks "T4 · B1 · R1" "$_rg_t1$nl- Note: halfway; the card form is next$nl  and a line under it" "$_rg_t2" "$_rg_t3"; rg_free "a Note: line"
_rg_tasks "T9 · B4 · R2" "$_rg_t1" "$_rg_t2" "$_rg_t3"; rg_free "the Next IDs line"
_rg_tasks "T4 · B1 · R1" "$_rg_t1" "$_rg_t3"; rg_free "a pruned done item"
_rg_tasks "T5 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3h$nl- Touches: src/idea.ts$nl- Done when: the idea works better (test)" \
  "### T4 · Another idea · proposed · S · agent$nl- Done when: it works (test)"; rg_free "a proposed item edited and one added"
_rg_tasks "T4 · B1 · R1" "$_rg_t1" "$_rg_t2"; rg_free "a proposed item removed"
_rg_tasks "T4 · B1 · R1" "$_rg_t3" "$_rg_t2" "$_rg_t1"; rg_free "items moved"
rg_reset
_rg_stories never "$_rg_us2" '| US-3 | As a member I suggest a book. | unconfirmed |'; rg_free "an unconfirmed story added"
_rg_stories never '| US-2 | As a member I see the next meeting and its book. | unconfirmed |'; rg_free "an unconfirmed story edited"
_rg_stories never; rg_free "an unconfirmed story removed"
rg_reset

# 12. Protected in the stories and the items.
_rg_stories never '| US-2 | As a member I see the next meeting. | 2026-11-11 |'
rg_refused "a story confirmed" "^  product/user-stories\.md: \+ \| US-2 .*\| 2026-11-11 \|$" "\(a confirmed story under .# User stories.\)"
_rg_stories "2026-11-11 at \`abc1234\`" "$_rg_us2"
rg_refused "the Last validated line" "^  product/user-stories\.md: \+ \*\*Next ID:\*\* US-4 · \*\*Last validated:\*\* 2026-11-11" "\(the Last validated line\)"
rg_reset
sed 's/I pay for my place\./I pay for my place and a guest./' "$_ra/product/user-stories.md" > "$work/records-us" && cp "$work/records-us" "$_ra/product/user-stories.md"
rg_refused "a confirmed story's text changed" "^  product/user-stories\.md: - \| US-1 \| As a member I pay for my place\. \|" \
  "^  product/user-stories\.md: \+ \| US-1 \| As a member I pay for my place and a guest\. \|"
rg_reset
grep -v '^| US-1 ' "$_ra/product/user-stories.md" > "$work/records-us" && cp "$work/records-us" "$_ra/product/user-stories.md"
rg_refused "a confirmed story's row removed" "^  product/user-stories\.md: - \| US-1 \| As a member I pay for my place\. \| 2026-11-01 \|$"
rg_reset
grep -v 'Last validated' "$_ra/product/user-stories.md" > "$work/records-us" && cp "$work/records-us" "$_ra/product/user-stories.md"
rg_refused "the Last validated line removed" "^  product/user-stories\.md: - \*\*Next ID:\*\* US-4 · \*\*Last validated:\*\* never$"
rg_reset
printf '# User stories\n\n**Next ID:** US-4 · **Last validated:** never\n\n| ID | Story | Confirmed |\n|---|---|---|\n%s\n\n## Meetings\n\n| ID | Story | Confirmed |\n|---|---|---|\n| US-1 | As a member I pay for my place. | 2026-11-01 |\n' \
  "$_rg_us2" > "$_ra/product/user-stories.md"
rg_refused "a confirmed story's row moved to another area's table" "^  product/user-stories\.md: \+ \| US-1 " \
  "^  product/user-stories\.md: - \| US-1 " "\(a confirmed story under .# User stories › ## Meetings.\)" "\(a confirmed story under .# User stories.\)"
rg_reset
_rg_tasks "T4 · B1 · R1" "${_rg_t1/a card payment is saved/a card payment is saved and receipted}" "$_rg_t2" "$_rg_t3"
rg_refused "Done when changed on a todo item" "^  TASKS\.md: \+ - Done when: a card payment is saved and receipted \(test\)$" \
  "^  TASKS\.md: - - Done when: a card payment is saved \(test\)$" "a changed .Done when."
_rg_tasks "T4 · B1 · R1" "$_rg_t2" "$_rg_t3"
rg_refused "a todo item removed" "^  TASKS\.md: - $_rg_t1h$" "an item removed that isn't .done."
_rg_tasks "T4 · B1 · R1" "$_rg_t1" "$_rg_t2" "${_rg_t3h/proposed/todo}$nl$_rg_t3b"
rg_refused "a proposed item moved on" "^  TASKS\.md: \+ ${_rg_t3h/proposed/todo}$" "a .proposed. item moved on"
_rg_tasks "T4 · B1 · R1" "${_rg_t1h/todo/proposed}$nl$_rg_t1b" "$_rg_t2" "$_rg_t3"
rg_refused "an item moved back to proposed" "an item moved back to .proposed."
_rg_tasks "T6 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### T4 · Bare · todo · S · agent"
rg_refused "a new todo item with no fields" "^  TASKS\.md: \+ ### T4 · Bare · todo · S · agent$"
_rg_tasks "T6 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3$nl#### T5 · Hidden under a proposed item · todo · S · agent$nl- Done when: it ships (test)"
rg_refused "a level-4 item heading under a proposed item" "^  TASKS\.md: \+ #### T5 · Hidden under a proposed item · todo · S · agent$" "^  TASKS\.md: \+ - Done when: it ships \(test\)$"
_rg_tasks "T6 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### T4 · Do X · todo · S · agent · proposed$nl- Done when: X is done (test)"
rg_refused "a heading whose tail isn't severity, owner, size, status (a trailing proposed)" "^  TASKS\.md: \+ ### T4 · Do X · todo · S · agent · proposed$"
_rg_tasks "T6 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### T4 · Prose · todo · S · agent${nl}Members can pay twice.$nl- Note: the next step${nl}  continues here"
rg_refused "a new item's every line but its Note:" "^  TASKS\.md: \+ Members can pay twice\.$"
expect_no_line "  and not the Note: line or its continuation" "Note: the next step|continues here" "$out"
rg_reset
# Fields written another way: two spaces, a star, bold, indented. A changed value is refused in each.
_rg_tasks "T8 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### T4 · Four · todo · S · agent$nl-  Done when: four (test)" \
  "### T5 · Five · todo · S · agent$nl* Done when: five (test)" "### T6 · Six · todo · S · agent$nl- **Done when:** six (test)" \
  "### T7 · Seven · todo · S · agent$nl  - Done when: seven (test)"
rg_stage; out="$(rg_commit --no-verify -m "items with fields written another way")"
sed -e 's/four (test)/four, changed (test)/' -e 's/five (test)/five, changed (test)/' -e 's/six (test)/six, changed (test)/' \
  -e 's/seven (test)/seven, changed (test)/' "$_ra/TASKS.md" > "$work/records-t" && cp "$work/records-t" "$_ra/TASKS.md"
rg_refused "a changed Done when written another way" "^  TASKS\.md: \+ -  Done when: four, changed" "^  TASKS\.md: \+ \* Done when: five, changed" \
  "^  TASKS\.md: \+ - \*\*Done when:\*\* six, changed" "^  TASKS\.md: \+   - Done when: seven, changed"
rg_reset
_rg_base; rg_stage; out="$(rg_commit --no-verify -m "back to the base items")"
# Item headings in other forms are items, judged as not proposed; a heading like B2B pricing isn't one.
_rg_tasks "T13 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "## T9 · Level two · todo · S · agent" "### T10 - Hyphen · todo · S · agent" \
  "### T11: Colon" "### T12 ·Tight · todo · S · agent"
rg_refused "item headings in other forms" "^  TASKS\.md: \+ ## T9 · Level two" "^  TASKS\.md: \+ ### T10 - Hyphen" "^  TASKS\.md: \+ ### T11: Colon$" "^  TASKS\.md: \+ ### T12 ·Tight"
_rg_tasks "T4 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### B2B pricing$nl- Done when: we sell to companies (test)"
rg_free "a heading that starts like a bug ID but isn't one (B2B pricing)"
# Headings as Markdown renders them: indented by up to three spaces, or setext (a line of - or = under the text).
_rg_tasks "T17 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3$nl ### T14 · Pay twice · todo · S · agent" "## Notes$nl$nl   ### T15 · Pay thrice · todo · S · agent" \
  "T16 · Setext · todo · S · agent$nl---"
rg_refused "indented and setext item headings" "^  TASKS\.md: \+  ### T14 · Pay twice · todo · S · agent$" "^  TASKS\.md: \+    ### T15 · Pay thrice" \
  "^  TASKS\.md: \+ T16 · Setext · todo · S · agent$"
# A line with no indent straight after a field continues it.
_rg_tasks "T4 · B1 · R1" "${_rg_t1/saved (test)/saved (test)${nl}and refunds are issued (test)}" "$_rg_t2" "$_rg_t3"
rg_refused "a line with no indent under Done when" "^  TASKS\.md: \+ and refunds are issued \(test\)$" "a changed .Done when."
# Inside an item: an indented line with a colon continues the field above it; a deeper heading doesn't end the item.
_rg_tasks "T4 · B1 · R1" "${_rg_t1/saved (test)/saved (test)$nl  Also: refunds work (test)}" "$_rg_t2" "$_rg_t3"
rg_refused "an indented continuation with a colon under Done when" "^  TASKS\.md: \+   Also: refunds work \(test\)$" "a changed .Done when."
_rg_tasks "T4 · B1 · R1" "$_rg_t1$nl#### Notes$nl- Done when: and a receipt (test)" "$_rg_t2" "$_rg_t3"
rg_refused "a Done when under a deeper heading inside an item" "^  TASKS\.md: \+ - Done when: and a receipt \(test\)$"
rg_reset
# The older form, ID · title · size · status: a done item prunes, a todo item removed is refused, a proposed one is free.
_rg_tasks "T23 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### T20 · Old done · XS · done${nl}Touches: src/" "### T21 · Old todo · S · todo${nl}Done when: it works"
rg_stage; out="$(rg_commit --no-verify -m "items in the older form")"
_rg_tasks "T23 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### T21 · Old todo · S · todo${nl}Done when: it works" "### T22 · Old idea · S · proposed${nl}Done when: maybe"
rg_free "the older form: a done item pruned, a proposed item added"
_rg_tasks "T23 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### T20 · Old done · XS · done${nl}Touches: src/"
rg_refused "the older form: a todo item removed" "^  TASKS\.md: - ### T21 · Old todo · S · todo$" "an item removed that isn't .done."
rg_reset; _rg_base; rg_stage; out="$(rg_commit --no-verify -m "back to the base items")"

# 13. The bugs setting, with a bug that cites a PRD heading, one that cites a confirmed story and one that cites nothing.
_rg_bugs() {
  _rg_tasks "T4 · B4 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" \
    "### B1 · A card payment is saved twice · todo · S · agent · high$nl- Repro: pay → one payment / two$nl- PRD: Capabilities › Paying$nl- Stories: -" \
    "### B2 · The pay button is hidden · todo · S · agent · med$nl- Repro: open → a button / none$nl- PRD: -$nl- Stories: US-1" \
    "### B3 · Something looks off · todo · S · agent · low$nl- Repro: look → fine / off$nl- PRD: -$nl- Stories: -"
}
_rg_bugs; rg_refused "bugs = cited: the bug that cites nothing" "^  TASKS\.md: \+ ### B3 · "
expect_no_line "  and frees the bugs that cite a PRD heading and a confirmed story" "TASKS\.md: \+ ### B[12] " "$out"
rg_reset
# Citations that don't free a bug: Open Questions and a heading under it, the title, a heading that isn't there, a path
# whose parts aren't each under the one before, a story ID that only starts like a confirmed one, an unconfirmed story.
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n\n## Open questions\n\n### Reminders\n\n- Who sends them?\n' > "$_ra/product/prd.md"
_rg_fb() { printf '### B%s · Cites %s · todo · S · agent · low\n- Repro: a → b / c\n- PRD: %s\n- Stories: %s' "$1" "$2" "$3" "$4"; }
_rg_tasks "T4 · B12 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "$(_rg_fb 4 oq 'Open questions' -)" "$(_rg_fb 5 oqsub 'Open questions › Reminders' -)" \
  "$(_rg_fb 6 title PRD -)" "$(_rg_fb 7 pitch Pitch -)" "$(_rg_fb 8 nonsense 'Nonsense › Paying' -)" "$(_rg_fb 9 order 'Paying › Capabilities' -)" \
  "$(_rg_fb 10 us10 - US-10)" "$(_rg_fb 11 us2 - US-2)" "$(_rg_fb 1 path 'Capabilities › Paying' -)"
rg_refused "bugs = cited: false citations" "^  TASKS\.md: \+ ### B4 · Cites oq " "^  TASKS\.md: \+ ### B5 · Cites oqsub " "^  TASKS\.md: \+ ### B6 · Cites title " \
  "^  TASKS\.md: \+ ### B7 · Cites pitch " "^  TASKS\.md: \+ ### B8 · Cites nonsense " "^  TASKS\.md: \+ ### B9 · Cites order " \
  "^  TASKS\.md: \+ ### B10 · Cites us10 " "^  TASKS\.md: \+ ### B11 · Cites us2 "
expect_no_line "  and the path whose parts are each under the one before frees its bug" "TASKS\.md: \+ ### B1 · " "$out"
rg_reset
# A changed Repro on a todo bug and a changed Question on a todo research item.
_rg_rq() { _rg_tasks "T4 · B2 · R2" "$_rg_t1" "$_rg_t2" "$_rg_t3" "### B1 · Paid twice · todo · S · agent · high$nl- Repro: $1" \
  "### R1 · Which card provider · todo · S · agent$nl- Question: $2"; }
_rg_rq "pay → one / two" "Which provider is cheapest?"; rg_stage; out="$(rg_commit --no-verify -m "a bug and a research item")"
_rg_rq "pay twice → one / two" "Which provider is cheapest?"
rg_refused "a changed Repro" "^  TASKS\.md: \+ - Repro: pay twice → one / two$" "^  TASKS\.md: - - Repro: pay → one / two$"
_rg_rq "pay → one / two" "Which provider is cheapest in Sweden?"
rg_refused "a changed Question" "^  TASKS\.md: \+ - Question: Which provider is cheapest in Sweden\?$" "^  TASKS\.md: - - Question: Which provider is cheapest\?$"
rg_reset; _rg_base; rg_stage; out="$(rg_commit --no-verify -m "back to the base items")"
printf '[project]\nstack = none\n\n[records]\n; which bugs are free\nbugs = all\n' > "$_ra/tools/check.cfg"
rg_refused "a [records] setting changed" "^  tools/check\.cfg: \+ bugs = all$" "^  tools/check\.cfg: - bugs = cited$" "\(a \[records\] setting\)"
out="$(rg_commit --no-verify -m "the human sets bugs = all")"
_rg_bugs; rg_free "bugs = all: every bug"
rg_reset
printf '[project]\nstack = none\n\n[records]\nbugs = none\n' > "$_ra/tools/check.cfg"; rg_stage; out="$(rg_commit --no-verify -m "bugs = none")"
_rg_bugs; rg_refused "bugs = none: every bug" "^  TASKS\.md: \+ ### B1 · " "^  TASKS\.md: \+ ### B2 · " "^  TASKS\.md: \+ ### B3 · "
rg_reset
printf '[project]\nstack = none\n\n[records]\nbugs = cited\n' > "$_ra/tools/check.cfg"; rg_stage; out="$(rg_commit --no-verify -m "bugs = cited")"
printf '[project]\nstack = python\n\n[records]\nbugs = cited\n' > "$_ra/tools/check.cfg"; rg_free "a change outside [records] and [approval]"
rg_reset
printf '[project]\nstack = none\n\n[records]\nbugs = cited\n\n[approval]\nwords = ok\n' > "$_ra/tools/check.cfg"
rg_refused "an [approval] setting added" "^  tools/check\.cfg: \+ words = ok$" "\(a \[approval\] setting\)"
rg_reset
printf '[project]\nstack = none\n\n[records]\nbugs = cited\n\n[deploy]\ndev-apps = func-orders-dev\n' > "$_ra/tools/check.cfg"
rg_refused "a [deploy] setting added" "^  tools/check\.cfg: \+ dev-apps = func-orders-dev$" "\(a \[deploy\] setting\)"
rg_reset
# A section header with a comment reads the same to the settings and to the judge.
printf '[project]\nstack = none\n\n[records] ; the gate\nbugs = cited\n' > "$_ra/tools/check.cfg"; rg_stage; out="$(rg_commit --no-verify -m "a commented header")"
printf '[project]\nstack = none\n\n[records] ; the gate\nbugs = cited\ntasks = work.md\n' > "$_ra/tools/check.cfg"
rg_refused "a setting under a section header with a comment" "^  tools/check\.cfg: \+ tasks = work\.md$" "\(a \[records\] setting\)"
rg_reset
# Paths written another way still name the file: a leading ./, a backslash, a trailing slash.
printf '[project]\nstack = none\n\n[records]\nbugs = cited\nprd = ./product/prd.md/\ndecisions = product\\decisions.md\n' > "$_ra/tools/check.cfg"
rg_stage; out="$(rg_commit --no-verify -m "paths written another way")"
printf '%s\n' "$_rg_dec2" >> "$_ra/product/decisions.md"; printf 'Members also pay by invoice.\n' >> "$_ra/product/prd.md"
rg_refused "record paths with ./, a backslash and a trailing slash" "^  product/decisions\.md: \+ - 2026-11-12" "^  product/prd\.md: \+ Members also pay by invoice\.$"
rg_reset
printf '[project]\nstack = none\n\n[records]\nbugs = cited\n' > "$_ra/tools/check.cfg"; rg_stage; out="$(rg_commit --no-verify -m "bugs = cited")"

# 14. Paths from [records] (and the defaults above): a record file first added there is judged, as each change to it is, and
# the default file stops counting. A tools/check.cfg with CRLF line endings reads the same.
printf '[records]\r\nbugs = cited\r\ndecisions = docs/decisions.md\r\ntasks = work.md\r\n' > "$_ra/tools/check.cfg"
rg_stage; out="$(rg_commit --no-verify -m "the human moves the records")"
mkdir -p "$_ra/docs" && printf '# Decisions\n\n%s\n' "$_rg_dec2" > "$_ra/docs/decisions.md"
cp "$_ra/TASKS.md" "$_ra/work.md"
rg_refused "record files first added at the paths [records] was moved to (CRLF settings)" "^  docs/decisions\.md: \+ - 2026-11-12" "^  work\.md: \+ $_rg_t1h$"
out="$(rg_commit --no-verify -m "first commit of the records")"
printf '%s\n' "$_rg_dec1" >> "$_ra/docs/decisions.md"; printf '%s\n' "$_rg_dec1" >> "$_ra/product/decisions.md"
_rg_tasks "T5 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "$_rg_t4"
rg_refused "the decisions path from [records] (CRLF settings)" "^  docs/decisions\.md: \+ "
expect_no_line "  and the default path no longer counts" "product/decisions\.md:" "$out"
expect_no_line "  nor the default tasks file" "^  TASKS\.md:" "$out"
rg_reset; cp "$_ra/TASKS.md" "$_ra/work.md"
printf '\n%s\n' "$_rg_t4" >> "$_ra/work.md"
rg_refused "the tasks path from [records] (CRLF settings)" "^  work\.md: \+ $_rg_t4h$"
rg_reset
printf '[project]\nstack = none\n\n[records]\nbugs = cited\n' > "$_ra/tools/check.cfg"; rg_stage; out="$(rg_commit --no-verify -m "back to the defaults")"

# 15. The working tree: an unstaged decision line is reported there, and the staged check doesn't see it.
printf '%s\n' "$_rg_dec2" >> "$_ra/product/decisions.md"
out="$(rg check --worktree)"; expect_status "check --worktree reports an unstaged decision line" 1 $? "$out"
out="$(rg check)"; expect_status "and the staged check doesn't see it" 0 $? "$out"
rg_reset

# 16. Lines are placed by the heading above them in the PRD: a line moved under another heading is a removal and an
# addition, and a line moved under the same heading is free.
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n\n## Open Questions\n\n- Members may pay by invoice.\n- Who sends the reminders?\n' > "$_ra/product/prd.md"
rg_stage; out="$(rg_commit --no-verify -m "open questions")"
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n- Members may pay by invoice.\n\n## Open Questions\n\n- Who sends the reminders?\n' > "$_ra/product/prd.md"
rg_refused "an open question moved into a flow" "^  product/prd\.md: \+ - Members may pay by invoice\.$" "^  product/prd\.md: - - Members may pay by invoice\.$" \
  "\(PRD text under .# PRD › ## Capabilities › ### Paying.\)" "\(PRD text under .# PRD › ## Open Questions.\)"
rg_register "## product/prd.md" "- - Members may pay by invoice." "+ - Members may pay by invoice."
out="$(rg approve "$rg_id" --hook --word ok --by prompt)"
out="$(rg check)"; expect_status "  and passes with a summary of the - and the + line" 0 $? "$out"
out="$(rg withdraw)"
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n\n## Open Questions\n\n- Who sends the reminders?\n- Members may pay by invoice.\n' > "$_ra/product/prd.md"
rg_free "a line moved under the same heading"
rg_reset
# The path of headings places a line: two headings of the same name in different sections are different places. A
# renamed heading changes only its own line; a line moved out of a section that still exists is a move.
_rg_b2() { printf '# PRD\n\n## Capabilities\n\n### %s\n\nMembers pay by card.\nMembers get a receipt.\n%s\n## Open Questions\n\n### Payments\n\n%s' "$1" "$2" "$3" > "$_ra/product/prd.md"; }
_rg_b2 Payments "" "- By invoice?$nl"; rg_stage; out="$(rg_commit --no-verify -m "two Payments headings")"
_rg_b2 Payments "- By invoice?$nl" ""
rg_refused "a line moved between two headings of the same name" "^  product/prd\.md: \+ - By invoice\?$" "^  product/prd\.md: - - By invoice\?$" \
  "under .# PRD › ## Capabilities › ### Payments." "under .# PRD › ## Open Questions › ### Payments."
_rg_b2 "Paying money" "" "- By invoice?$nl"
rg_refused "a renamed heading" "^  product/prd\.md: \+ ### Paying money$" "^  product/prd\.md: - ### Payments$"
expect_no_line "  needs only its own two lines, not the lines under it" "Members pay by card|Members get a receipt" "$out"
printf '# PRD\n\n## Capabilities\n\nMembers get a receipt.\n\n### Payments\n\nMembers pay by card.\n\n## Open Questions\n\n### Payments\n\n- By invoice?\n' > "$_ra/product/prd.md"
rg_refused "a line moved out of a section that still exists" "^  product/prd\.md: - Members get a receipt\.$" "^  product/prd\.md: \+ Members get a receipt\.$"
rg_reset
# A rename in the same commit as a move out of the renamed section still names the moved line; a heading added above
# existing lines names those lines.
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n\n## Open Questions\n\n- By invoice?\n- Who sends reminders?\n' > "$_ra/product/prd.md"
rg_stage; out="$(rg_commit --no-verify -m "an open question to move")"
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n- By invoice?\n\n## Open questions\n\n- Who sends reminders?\n' > "$_ra/product/prd.md"
rg_refused "a rename with a move out of the renamed section" "^  product/prd\.md: - - By invoice\?$" "^  product/prd\.md: \+ - By invoice\?$" \
  "^  product/prd\.md: \+ ## Open questions$"
expect_no_line "  but not the line that stays under the renamed heading" "Who sends reminders" "$out"
printf '# PRD\n\n## Capabilities\n\n### Paying\n\n#### Cards\n\nMembers pay by card.\n\n## Open Questions\n\n- By invoice?\n- Who sends reminders?\n' > "$_ra/product/prd.md"
rg_refused "a heading added above existing lines" "^  product/prd\.md: \+ #### Cards$" "^  product/prd\.md: - Members pay by card\.$" \
  "^  product/prd\.md: \+ Members pay by card\.$"
rg_reset

# 17. Used by its effect: an approval whose lines were committed without the Approved: line (the commit-msg hook absent)
# covers nothing more. The same text registered and approved again covers a later commit.
_rg_hooks="$(git -C "$_ra" rev-parse --absolute-git-dir)/hooks"
_rg_dec3="- 2026-11-14 · members get a receipt"
printf '%s\n' "$_rg_dec3" >> "$_ra/product/decisions.md"
rg_register "## product/decisions.md" "+ $_rg_dec3"; out="$(rg approve "$rg_id" --hook --word ok --by prompt)"; _rg_s="$rg_id"
mv "$_rg_hooks/commit-msg" "$_rg_hooks/commit-msg.off"
rg_stage; out="$(rg_commit -m "a decision without the Approved: line")"; expect_status "a commit without the commit-msg hook is made" 0 $? "$out"
mv "$_rg_hooks/commit-msg.off" "$_rg_hooks/commit-msg"
printf '%s\n' "$_rg_dec3" >> "$_ra/product/decisions.md"
rg_refused "the same line again, after its approval's lines were committed" "$_rg_s is already used: its lines are already committed"
out="$(rg approve "$_rg_s" --hook --word ok --by prompt)"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "its lines are already committed"; } \
  && ok "  and it can't be approved again" || bad "an approval whose lines are committed can't be approved again (exit $status)" "$out"
rg_reset
_rg_cfg() { printf '[project]\nstack = none\n\n[records]\nbugs = %s\n' "$1" > "$_ra/tools/check.cfg"; }
_rg_set() { # _rg_set <from> <to>: registers and approves the change, stages it, and commits it with the Approved: line
  _rg_cfg "$2"; rg_register "## tools/check.cfg" "- bugs = $1" "+ bugs = $2"
  out="$(rg approve "$rg_id" --hook --word ok --by prompt)"; rg_stage
  out="$(rg_commit -m "bugs = $2" -m "$(rg trailer)")"
}
_rg_set cited all; expect_status "bugs set to all, with an approval" 0 $? "$out"
_rg_set all cited; expect_status "  set back, with another" 0 $? "$out"
_rg_set cited all; expect_status "  and set again with the same text registered and approved again" 0 $? "$out"
_rg_cfg cited; rg_stage; out="$(rg_commit --no-verify -m "bugs = cited")"

# 18. An approval covers its summary whole, one line each: a commit that applies part of it is refused, naming what's
# missing, and a line added twice needs two summary lines.
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\nMembers pay by invoice.\n' > "$_ra/product/prd.md"
rg_stage; out="$(rg_commit --no-verify -m "two ways to pay")"
rg_register "## product/prd.md" "- Members pay by invoice." "+ Members pay by bank transfer."
out="$(rg approve "$rg_id" --hook --word ok --by prompt)"; _rg_s="$rg_id"
printf 'Members pay by bank transfer.\n' >> "$_ra/product/prd.md"
rg_refused "a commit that applies only part of a summary" "the commit applies only part of summary $_rg_s" "^  product/prd\.md: - Members pay by invoice\.$"
out="$(rg withdraw)"; rg_reset
_rg_dec4="- 2026-11-15 · the same line, twice"
printf '%s\n%s\n' "$_rg_dec4" "$_rg_dec4" >> "$_ra/product/decisions.md"
rg_register "## product/decisions.md" "+ $_rg_dec4"; out="$(rg approve "$rg_id" --hook --word ok --by prompt)"
rg_refused "a line added twice, with one summary line" "^  product/decisions\.md: \+ - 2026-11-15 · the same line, twice$"
rg_register "## product/decisions.md" "+ $_rg_dec4" "+ $_rg_dec4"; out="$(rg approve "$rg_id" --hook --word ok --by prompt)"
out="$(rg check)"; expect_status "  and passes with two" 0 $? "$out"
rg_reset; out="$(rg withdraw)"

# 19. report <since> over a range that holds an approval.
_rg_since="$(git -C "$_ra" rev-parse HEAD~3)"
out="$(rg report "$_rg_since")"
expect_line "report <since> lists the approvals used in the range" "^  [0-9a-f]+ bugs = all: Approved: S[0-9]+ [0-9-]+ \"ok\" [0-9a-f]{12}$" "$out"

# 19b. Overlapping approvals apply whole, the largest first: S1 = {+a, +b} and S2 = {+a} with a commit that adds a and b
# pass, naming S1 only, and S2 stays open.
_rg_da="- 2026-11-17 · line a"; _rg_db="- 2026-11-17 · line b"
printf '%s\n%s\n' "$_rg_da" "$_rg_db" >> "$_ra/product/decisions.md"
rg_register "## product/decisions.md" "+ $_rg_da" "+ $_rg_db"; out="$(rg approve "$rg_id" --hook --word ok --by prompt)"; _rg_sab="$rg_id"
rg_register "## product/decisions.md" "+ $_rg_da"; out="$(rg approve "$rg_id" --hook --word ok --by prompt)"; _rg_sa="$rg_id"
rg_stage; out="$(rg check)"; expect_status "overlapping approvals: the larger one applies whole and the commit passes" 0 $? "$out"
out="$(rg trailer)"
expect_line "  the trailer names the larger one" "^Approved: $_rg_sab " "$out"
expect_no_line "  and not the smaller one" "^Approved: $_rg_sa " "$out"
out="$(rg status)"; expect_line "  the smaller one stays open" "^$_rg_sa [0-9a-f]{12} approved " "$out"
out="$(rg_commit -m "lines a and b" -m "$(rg trailer)")"; expect_status "  and the commit is made" 0 $? "$out"
out="$(rg withdraw)"

# 19c. Used only through the Approved: line: a summary whose + line is already at HEAD (a duplicate decision line) is
# registered with effect=0, so committed lines can't show it used. It covers its commit, and once that commit names it,
# the same line again is refused as already used in commit.
printf '%s\n' "$_rg_da" >> "$_ra/product/decisions.md"
rg_register "## product/decisions.md" "+ $_rg_da"; _rg_s="$rg_id"
grep -qx 'effect=0' "$_ra/.satt/state/records/$_rg_s.meta" && ok "a summary whose lines are already at HEAD is registered with effect=0" \
  || bad "a summary whose lines are already at HEAD is registered with effect=0" "$(cat "$_ra/.satt/state/records/$_rg_s.meta")"
out="$(rg approve "$_rg_s" --hook --word ok --by prompt)"
rg_stage; out="$(rg check)"; expect_status "  it covers the duplicate line though the line is already at HEAD" 0 $? "$out"
out="$(rg_commit -m "line a again" -m "$(rg trailer)")"; expect_status "  and the commit naming it is made" 0 $? "$out"
printf '%s\n' "$_rg_da" >> "$_ra/product/decisions.md"
rg_refused "the line a third time, once the commit named the approval" "$_rg_s is already used in commit [0-9a-f]+"
rg_reset

# 20. A deleted tools/records.sh: refused while the install manifest lists it, not judged for an app installed before.
printf 'abc123\ttools/records.sh\n' > "$_ra/.satt/manifest"
git -C "$_ra" rm -q tools/records.sh
out="$(rg_commit -m "no gate")"; status=$?
{ [ "$status" -eq 1 ] && printf '%s' "$out" | grep -q "git checkout HEAD -- tools/records.sh"; } \
  && ok "a commit that deletes tools/records.sh is refused, and says how to restore it" || bad "a commit that deletes tools/records.sh is refused (exit $status)" "$out"
printf 'x\n' > "$work/records-msg"
out="$(cd "$_ra" && bash .githooks/commit-msg "$work/records-msg" 2>&1)"; expect_status "  and so does the commit-msg hook" 1 $? "$out"
rm -f "$_ra/.satt/manifest"
out="$(cd "$_ra" && bash .githooks/commit-msg "$work/records-msg" 2>&1)"; expect_status "  without the manifest line, nothing is judged" 0 $? "$out"
git -C "$_ra" reset -q HEAD -- tools/records.sh; git -C "$_ra" checkout -q -- tools/records.sh

# 21. A merge: the lines a parent already has pass; a line added during the open merge that neither parent has is
# refused, passes with an approval, and the merge commit names it.
git -C "$_ra" branch side
git -C "$_ra" checkout -q side && printf '%s\n' "$_rg_dec2" >> "$_ra/product/decisions.md" && rg_stage \
  && out="$(rg_commit --no-verify -m "a decision on a branch")" && git -C "$_ra" checkout -q main
printf 'more\n' >> "$_ra/README.md"; rg_stage; out="$(rg_commit -m "a readme line")"
git -C "$_ra" merge -q --no-commit --no-ff side >/dev/null 2>&1
out="$(rg check)"; expect_status "a merge that brings a parent's committed decision line passes" 0 $? "$out"
_rg_dec5="- 2026-11-16 · a line added during the merge"
printf '%s\n' "$_rg_dec5" >> "$_ra/product/decisions.md"
rg_refused "a line added during an open merge that neither parent has" "^  product/decisions\.md: \+ - 2026-11-16 · a line added during the merge$"
expect_no_line "  but not the line the merge brings" "a second decision" "$out"
rg_register "## product/decisions.md" "+ $_rg_dec5"; out="$(rg approve "$rg_id" --hook --word ok --by prompt)"
out="$(rg check)"; expect_status "  and passes with an approval" 0 $? "$out"
out="$(rg_commit -m "merge side")"; expect_status "  and the merge commit must name the approval" 1 $? "$out"
out="$(rg_commit -m "merge side" -m "$(rg trailer)")"; expect_status "the merge commit that names it is made" 0 $? "$out"
# A parent that never had a line isn't one that removed it: a decision main added after the fork, deleted during the
# merge, is refused; so is a line main removed that the branch still has, put back by hand.
_rg_fork() { # _rg_fork <branch>: a branch from main with one commit of its own (a readme line)
  git -C "$_ra" branch "$1" && git -C "$_ra" checkout -q "$1" && printf '%s\n' "$1" >> "$_ra/README.md" && rg_stage \
    && out="$(rg_commit --no-verify -m "a readme line on $1")" && git -C "$_ra" checkout -q main
}
_rg_dec7="- 2026-11-18 · decision seven"
_rg_fork fork7
printf '%s\n' "$_rg_dec7" >> "$_ra/product/decisions.md"; rg_stage; out="$(rg_commit --no-verify -m "decision seven")"
git -C "$_ra" merge -q --no-commit --no-ff fork7 >/dev/null 2>&1
grep -vxF -- "$_rg_dec7" "$_ra/product/decisions.md" > "$work/records-dec" && cp "$work/records-dec" "$_ra/product/decisions.md"
rg_refused "a merge that deletes a line main added after the fork" "^  product/decisions\.md: - - 2026-11-18 · decision seven$"
git -C "$_ra" merge --abort
_rg_fork fork8
grep -vxF -- "$_rg_dec7" "$_ra/product/decisions.md" > "$work/records-dec" && cp "$work/records-dec" "$_ra/product/decisions.md"
rg_stage; out="$(rg_commit --no-verify -m "decision seven removed")"
git -C "$_ra" merge -q --no-commit --no-ff fork8 >/dev/null 2>&1
printf '%s\n' "$_rg_dec7" >> "$_ra/product/decisions.md"
rg_refused "a merge that puts back by hand a line main removed and the branch still has" "^  product/decisions\.md: \+ - 2026-11-18 · decision seven$"
git -C "$_ra" merge --abort
# A merge git merge completes itself (only commit-msg runs) with a branch's committed record lines is made, with no
# Approved: line asked for; so is one of two branches at once.
git -C "$_ra" branch fork9 && git -C "$_ra" checkout -q fork9 && printf '%s\n' "- 2026-11-19 · on fork9" >> "$_ra/product/decisions.md" \
  && rg_stage && out="$(rg_commit --no-verify -m "a decision on fork9")" && git -C "$_ra" checkout -q main
printf 'main\n' >> "$_ra/README.md"; rg_stage; out="$(rg_commit --no-verify -m "a readme line on main")"
out="$(cd "$_ra" && git_q merge -q --no-edit fork9 2>&1)"; expect_status "a merge git merge completes, carrying a branch's decision line" 0 $? "$out"
git -C "$_ra" branch fork10a && git -C "$_ra" checkout -q fork10a && printf '%s\n' "- 2026-11-20 · on fork10a" >> "$_ra/product/decisions.md" \
  && rg_stage && out="$(rg_commit --no-verify -m "a decision on fork10a")" && git -C "$_ra" checkout -q main
git -C "$_ra" branch fork10b && git -C "$_ra" checkout -q fork10b && printf 'Members pay by voucher.\n' >> "$_ra/product/prd.md" \
  && rg_stage && out="$(rg_commit --no-verify -m "PRD text on fork10b")" && git -C "$_ra" checkout -q main
printf 'main again\n' >> "$_ra/README.md"; rg_stage; out="$(rg_commit --no-verify -m "another readme line on main")"
out="$(cd "$_ra" && git_q merge -q --no-edit fork10a fork10b 2>&1)"; expect_status "a merge of two branches at once, each with committed record lines" 0 $? "$out"
# What a branch brought is compared by file, sign and text: a line it added under a heading main renamed passes. A
# removed item is compared by its ID: a todo item the branch removed, which main moved to in-progress, passes removed.
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n' > "$_ra/product/prd.md"; rg_stage; out="$(rg_commit --no-verify -m "the PRD")"
git -C "$_ra" branch fork11 && git -C "$_ra" checkout -q fork11 && printf 'Members pay by cheque.\n' >> "$_ra/product/prd.md" \
  && rg_stage && out="$(rg_commit --no-verify -m "cheques on fork11")" && git -C "$_ra" checkout -q main
printf '# PRD\n\n## Capabilities\n\n### Payments\n\nMembers pay by card.\n' > "$_ra/product/prd.md"; rg_stage; out="$(rg_commit --no-verify -m "Paying renamed")"
git -C "$_ra" merge -q --no-commit --no-ff fork11 >/dev/null 2>&1
printf '# PRD\n\n## Capabilities\n\n### Payments\n\nMembers pay by card.\nMembers pay by cheque.\n' > "$_ra/product/prd.md"
rg_free "a merge: a line the branch added under a heading main renamed"
git -C "$_ra" merge --abort
_rg_t30() { printf '### T30 · Receipts · %s · S · agent\n- Done when: a receipt is sent (test)' "$1"; }
_rg_tasks "T31 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "$(_rg_t30 todo)"; rg_stage; out="$(rg_commit --no-verify -m "T30")"
git -C "$_ra" branch fork12 && git -C "$_ra" checkout -q fork12 && _rg_tasks "T31 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" \
  && rg_stage && out="$(rg_commit --no-verify -m "T30 removed on fork12")" && git -C "$_ra" checkout -q main
_rg_tasks "T31 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3" "$(_rg_t30 "in-progress 2026-11-20")"; rg_stage; out="$(rg_commit --no-verify -m "T30 claimed")"
git -C "$_ra" merge -q --no-commit --no-ff fork12 >/dev/null 2>&1
_rg_tasks "T31 · B1 · R1" "$_rg_t1" "$_rg_t2" "$_rg_t3"
rg_free "a merge: a todo item the branch removed, which main moved to in-progress"
git -C "$_ra" merge --abort; git -C "$_ra" reset -q --hard
_rg_pw="$work/records-app-proto-try"
printf '#!/usr/bin/env bash\nexit 0\n' > "$_ra/tools/check.sh"   # its secrets scan is the only gate in a prototype, so main has it
rg_stage; out="$(rg_commit -m "a stand-in check")"
git -C "$_ra" worktree add -q -b proto/try "$_rg_pw" main >/dev/null 2>&1 && printf '# Prototype: try\n' > "$_rg_pw/PROTOTYPE.md"
printf '%s\n' "- 2026-11-13 · tried in a prototype" >> "$_rg_pw/product/decisions.md"
out="$(cd "$_rg_pw" && git add product/decisions.md && git_q commit -qm "a prototype's decision" 2>&1)"
expect_status "a prototype's commit isn't judged" 0 $? "$out"
_rg_new="$work/records-new"; mkdir -p "$_rg_new/tools" && (cd "$_rg_new" && git init -q) && cp "$src/framework/tools/records.sh" "$_rg_new/tools/"
printf '# Decisions\n- a line\n' > "$_rg_new/decisions.md"
out="$(cd "$_rg_new" && bash tools/records.sh check 2>&1)"; expect_status "a repository with no commit has nothing to judge" 0 $? "$out"

# 22. The stories and tools/check.cfg added after the gate are judged against an empty file, and settings and paths
# written another way still guard.
_rl="$work/records-later"; new_repo "$_rl"; mkdir -p "$_rl/tools" "$_rl/product"
cp "$src/framework/tools/records.sh" "$_rl/tools/"
printf '.satt/state/\n' > "$_rl/.gitignore"
printf '# PRD\n\n## Core\n\nPay by card.\n' > "$_rl/product/prd.md"
printf '# Decisions\n\n- a\n' > "$_rl/product/decisions.md"
(cd "$_rl" && git add -A && git_q commit -qm "gate, no stories or settings") >/dev/null 2>&1
rl() { cd "$_rl" && git add -A && bash tools/records.sh check 2>&1; }   # always called in $(...)
rl_commit() { (cd "$_rl" && git add -A && git_q commit -q --no-verify -m "$1") >/dev/null 2>&1; }
rl_back() { git -C "$_rl" reset -q --hard; git -C "$_rl" clean -qfd; }
rl_stories() { mkdir -p "$_rl/product"; printf '# User stories\n\n**Next ID:** US-2 · **Last validated:** never\n\n| ID | Story | Confirmed |\n|---|---|---|\n| US-1 | As a member I pay. | %s |\n' "$1" > "$_rl/product/user-stories.md"; }
rl_cfg() { mkdir -p "$_rl/tools"; printf "$1" > "$_rl/tools/check.cfg"; }
rl_stories unconfirmed; out="$(rl)"; expect_status "a stories file added later, unconfirmed and never validated, is free" 0 $? "$out"
rl_stories 2026-11-01; out="$(rl)"; expect_status "  with a confirmed story it is refused" 1 $? "$out"
expect_line "  naming the story" "^  product/user-stories\.md: \+ \| US-1 " "$out"
rl_back
cp "$src/project/tools/check.cfg" "$_rl/tools/check.cfg"; out="$(rl)"; expect_status "the seed's tools/check.cfg added later is free" 0 $? "$out"
rl_cfg '[records]\nbugs = all\n'; out="$(rl)"; expect_status "  one with bugs = all is refused" 1 $? "$out"
expect_line "  naming the setting" "^  tools/check\.cfg: \+ bugs = all$" "$out"
rl_cfg '[deploy]\ndev-apps = func-orders-dev\n'; out="$(rl)"; expect_status "  and so is one that lets a deploy go without asking" 1 $? "$out"
rl_cfg '[records]\nbugs = cited\n'; rl_commit "settings"
rm "$_rl/tools/check.cfg"; out="$(rl)"; expect_status "removing a tools/check.cfg with settings is refused" 1 $? "$out"
rl_commit "no settings"
rl_cfg '[records]\nbugs = all\n\n[approval]\nwords = sure\n'; out="$(rl)"; expect_status "  and so is adding it back with other ones" 1 $? "$out"
expect_line "  naming the approval words" "^  tools/check\.cfg: \+ words = sure$" "$out"
git -C "$_rl" rm -q --cached tools/records.sh; (cd "$_rl" && git reset -q -- tools/check.cfg && git_q commit -q --no-verify -m "without the script") >/dev/null 2>&1
out="$(cd "$_rl" && git add tools/check.cfg && bash tools/records.sh check 2>&1)"
expect_status "  also after a commit that leaves tools/records.sh out" 1 $? "$out"
rl_back; mkdir -p "$_rl/tools"; cp "$src/framework/tools/records.sh" "$_rl/tools/"; rl_commit "the script again"
# A form feed or a vertical tab around a section header or a key doesn't hide it from the judge.
rl_cfg '[tests]\nfast = all\n'; rl_commit "no records section"
for _rl_c in '\f[records]\nbugs = all\n' '\v[records]\v\n\fbugs = all\n'; do
  rl_cfg "$_rl_c"; out="$(rl)"; expect_status "refused: a section header behind $_rl_c" 1 $? "$out"
done
rl_back
# . and .. in a configured path name the same file; a path that leaves the project leaves the default guarded.
for _rl_p in 'product/./prd.md' './product//prd.md' 'product/../product/prd.md' '../elsewhere.md' 'product/../../prd.md' '/tmp/prd.md' 'C:/x/prd.md'; do
  rl_cfg "[records]\nprd = $_rl_p\n"; rl_commit "prd at $_rl_p"
  printf 'More.\n' >> "$_rl/product/prd.md"; out="$(rl)"; expect_status "refused: a PRD line with prd = $_rl_p" 1 $? "$out"
  expect_line "  naming the PRD" "^  product/prd\.md: \+ More\.$" "$out"
  case "$_rl_p" in ../*|*/../../*|/*|C:*) expect_line "  and says the path isn't used" "outside the project, which isn't used.*prd = " "$out" ;; esac
  out="$(. "$src/framework/.claude/hooks/record-paths.sh"; rp_cfg "$_rl/tools/check.cfg" t_; printf '%s' "$t_prd")"
  expect_line "  and the file guard reads it the same" "^product/prd\.md$" "$out"
  rl_back
done
printf '\f[records]\f\n\vprd =\fdocs/prd.md\v\n' > "$work/records-ff.cfg"
out="$(. "$src/framework/.claude/hooks/record-paths.sh"; rp_cfg "$work/records-ff.cfg" t_; printf '%s' "$t_prd")"
expect_line "the file guard reads a setting between form feeds and vertical tabs" "^docs/prd\.md$" "$out"
# The PRD, the decisions and TASKS.md are judged the same way: one added after the gate, or removed and added back.
rl_back; rm -f "$_rl/product/decisions.md"
rl_commit "no decisions"; printf '# Decisions\n\n- sneaked in\n' > "$_rl/product/decisions.md"
out="$(rl)"; expect_status "a decisions file removed and added back is judged" 1 $? "$out"
expect_line "  naming its line" "^  product/decisions\.md: \+ - sneaked in$" "$out"
rl_back; rm -f "$_rl/product/prd.md"; rl_commit "no PRD"; mkdir -p "$_rl/product"; printf '# PRD\n\nPay by invoice.\n' > "$_rl/product/prd.md"
out="$(cd "$_rl" && bash tools/records.sh check --worktree 2>&1)"; expect_status "  and so is a PRD, before git tracks it" 1 $? "$out"
expect_line "  naming its line" "^  product/prd\.md: \+ Pay by invoice\.$" "$out"
out="$(rl)"; expect_status "  and once it is staged" 1 $? "$out"
expect_line "  naming its line" "^  product/prd\.md: \+ Pay by invoice\.$" "$out"
rl_back; printf '# Tasks\n\n### T1 · An idea · proposed · S · agent\n- Done when: it works (test)\n' > "$_rl/TASKS.md"
out="$(rl)"; expect_status "a TASKS.md with only a proposed item added after the gate is free" 0 $? "$out"
printf '# Tasks\n\n### T1 · Pay twice · todo · S · agent\n- Done when: it works (test)\n' > "$_rl/TASKS.md"
out="$(rl)"; expect_status "  one with a todo item is refused" 1 $? "$out"
expect_line "  naming the item" "^  TASKS\.md: \+ ### T1 · Pay twice · todo · S · agent$" "$out"
rl_back
# A first install, or an upgrade from a version without the gate, adds both files freely.
_rl2="$work/records-first"; new_repo "$_rl2"; printf 'x\n' > "$_rl2/README.md"; (cd "$_rl2" && git add -A && git_q commit -qm one) >/dev/null 2>&1
mkdir -p "$_rl2/tools" "$_rl2/product"; cp "$src/framework/tools/records.sh" "$_rl2/tools/"
printf '[records]\nbugs = all\n' > "$_rl2/tools/check.cfg"; cp "$_ra/product/user-stories.md" "$_rl2/product/user-stories.md"
out="$(cd "$_rl2" && git add -A && bash tools/records.sh check 2>&1)"
expect_status "an install that adds settings and confirmed stories is free" 0 $? "$out"
printf '# Decisions\n\n- a decision\n' > "$_rl2/product/decisions.md"; printf '# PRD\n\nPay by card.\n' > "$_rl2/product/prd.md"
printf '# Tasks\n\n### T1 · Pay · todo · S · agent\n' > "$_rl2/TASKS.md"
out="$(cd "$_rl2" && git add -A && bash tools/records.sh check 2>&1)"
expect_status "  and so are the PRD, the decisions and the items it adds" 0 $? "$out"

# 23. The ADRs in adr/: a proposed one is a draft, free to write, change and delete; one that is accepted, rejected,
# superseded or without a status is the human's, so each of its lines needs an approval.
_rd="$work/records-adr"; new_repo "$_rd"; mkdir -p "$_rd/tools" "$_rd/product" "$_rd/adr" "$_rd/.satt/state"
cp "$src/framework/tools/records.sh" "$_rd/tools/"
printf '.satt/state/\n' > "$_rd/.gitignore"
printf '# Decisions\n\n- a\n' > "$_rd/product/decisions.md"
_rd_adr() { # _rd_adr <number> <status> [a decision line]: that ADR with that status
  printf '# ADR-%s: One database per tenant\n\n- **Status:** %s\n\n## Decision\n\n%s\n' "$1" "$2" "${3:-One database per tenant.}" > "$_rd/adr/ADR-$1-data.md"
}
_rd_adr 1 accepted; _rd_adr 2 proposed
(cd "$_rd" && git add -A && git_q commit -qm "the records") >/dev/null 2>&1
rd() { cd "$_rd" && git add -A && bash tools/records.sh check 2>&1; }   # always called in $(...)
rd_back() { git -C "$_rd" reset -q --hard; git -C "$_rd" clean -qfd -e .satt; }
rd_refused() { # rd_refused <what> <extended regex>...: the check refuses the working tree, with a line for each
  local what="$1" re; shift
  out="$(rd)"; expect_status "refused: $what" 1 $? "$out"
  for re in "$@"; do expect_line "  naming $re" "$re" "$out"; done
}
rd_free() { out="$(rd)"; expect_status "free: $1" 0 $? "$out"; }
_rd_adr 2 proposed "One schema per tenant."; _rd_adr 3 proposed; rd_free "a changed draft and a new one, both proposed"
rm "$_rd/adr/ADR-2-data.md"; rd_free "a deleted draft"
rd_back
_rd_adr 1 accepted "One schema per tenant."
rd_refused "a changed decision in an accepted ADR" "^  adr/ADR-1-data\.md: \+ One schema per tenant\.$" "^  adr/ADR-1-data\.md: - One database per tenant\.$"
_rd_adr 1 proposed
rd_refused "an accepted ADR set back to proposed" "^  adr/ADR-1-data\.md: \+ - \*\*Status:\*\* proposed$" "^  adr/ADR-1-data\.md: - - \*\*Status:\*\* accepted$"
_rd_adr 1 "superseded by ADR-2"
rd_refused "an accepted ADR superseded" "^  adr/ADR-1-data\.md: \+ - \*\*Status:\*\* superseded by ADR-2$"
rd_back
rm "$_rd/adr/ADR-1-data.md"
rd_refused "a deleted accepted ADR" "^  adr/ADR-1-data\.md: - One database per tenant\.$"
rd_back
git -C "$_rd" mv adr/ADR-1-data.md adr/old-1-data.md
rd_refused "an accepted ADR renamed out of the ADRs" "^  adr/ADR-1-data\.md: - One database per tenant\.$"
rd_back
_rd_adr 2 accepted
rd_refused "a draft accepted: every line of it, since a draft's lines were never approved" "^  adr/ADR-2-data\.md: \+ - \*\*Status:\*\* accepted$" \
  "^  adr/ADR-2-data\.md: \+ One database per tenant\.$"
_rd_adr 2 rejected; rd_refused "a draft rejected" "^  adr/ADR-2-data\.md: \+ - \*\*Status:\*\* rejected$"
rd_back
_rd_adr 4 accepted; rd_refused "a new ADR that is already accepted" "^  adr/ADR-4-data\.md: \+ - \*\*Status:\*\* accepted$"
printf '# ADR-4: No status\n\nOne database.\n' > "$_rd/adr/ADR-4-data.md"; rd_refused "a new ADR with no status" "^  adr/ADR-4-data\.md: \+ One database\.$"
printf '# ADR-4: Two\n\n- **Status:** proposed\n- Status: accepted\n' > "$_rd/adr/ADR-4-data.md"
rd_refused "a new ADR with a proposed and an accepted status" "^  adr/ADR-4-data\.md: \+ - Status: accepted$"
rd_back
printf 'About the ADRs.\n' > "$_rd/adr/README.md"; rd_free "another file in adr/"
rd_back
# Accepted with the human's approval of its lines, and committed; and the working tree is read with its untracked files.
_rd_adr 2 accepted
printf '## adr/ADR-2-data.md\n' > "$_rd/.satt/state/summary.txt"
while IFS= read -r _rd_l; do [ -z "$_rd_l" ] || printf '+ %s\n' "$_rd_l"; done < "$_rd/adr/ADR-2-data.md" >> "$_rd/.satt/state/summary.txt"
out="$(cd "$_rd" && bash tools/records.sh summary .satt/state/summary.txt 2>&1)"; expect_status "a summary takes an ADR's lines" 0 $? "$out"
out="$(cd "$_rd" && bash tools/records.sh open adr/ADR-2-data.md 2>&1)"; expect_status "  which opens nothing before its approval" 1 $? "$out"
out="$(cd "$_rd" && bash tools/records.sh approve S1 --hook --word ok --by prompt 2>&1)"
out="$(cd "$_rd" && bash tools/records.sh open adr/ADR-2-data.md 2>&1)"; expect_status "  and opens the ADR once approved" 0 $? "$out"
out="$(rd)"; expect_status "an ADR accepted with the approval of its lines passes" 0 $? "$out"
rd_back
_rd_adr 5 accepted
out="$(cd "$_rd" && bash tools/records.sh check --worktree 2>&1)"; expect_status "check --worktree reports a new accepted ADR git doesn't track yet" 1 $? "$out"
rd_back
# Names in another case, a file below adr/, and CRLF line endings.
printf '# ADR-6: Lower\n\n- Status: accepted\n' > "$_rd/adr/adr-6-lower.MD"
rd_refused "a new accepted ADR named adr-6-lower.MD" "^  adr/adr-6-lower\.MD: \+ - Status: accepted$"
rd_back
mkdir -p "$_rd/adr/notes"; printf '# ADR-7: Below\n\n- Status: accepted\n' > "$_rd/adr/notes/ADR-7-below.md"
rd_free "a file in a folder below adr/, which holds no ADR"
rd_back
printf '# ADR-8: CRLF\r\n\r\n- **Status:** proposed\r\n\r\nA queue.\r\n' > "$_rd/adr/ADR-8-crlf.md"; rd_free "a proposed ADR with CRLF line endings"
printf '# ADR-8: CRLF\r\n\r\n- **Status:** accepted\r\n\r\nA queue.\r\n' > "$_rd/adr/ADR-8-crlf.md"
rd_refused "  an accepted one" "^  adr/ADR-8-crlf\.md: \+ - \*\*Status:\*\* accepted$" "^  adr/ADR-8-crlf\.md: \+ A queue\.$"
rd_back
while IFS= read -r _rd_l; do printf '%s\r\n' "$_rd_l"; done < "$_rd/adr/ADR-1-data.md" > "$work/records-crlf" && cp "$work/records-crlf" "$_rd/adr/ADR-1-data.md"
rd_free "an accepted ADR whose line endings alone changed"
# Its CRs once made the gate count the file short and read the next one as a part of it.
printf -- '- sneaked in\n' >> "$_rd/product/decisions.md"; printf '; x\r\n; y\r\n; z\r\n[project]\r\nstack = none\r\n' > "$_rd/tools/check.cfg"
rd_refused "  and a decision beside CRLF files" "^  product/decisions\.md: \+ - sneaked in$"
expect_no_line "  naming no line of another file" "^  (adr/|tools/)" "$out"
rd_back

# 24. Merges git completes by itself, which run commit-msg and no pre-commit hook. A branch from before ADR-2 was accepted
# edits it while it is proposed there, which is free; merged into the main that accepted it, the line needs an approval.
mkdir -p "$_rd/.githooks" && cp "$src/framework/.githooks/pre-commit" "$src/framework/.githooks/commit-msg" "$_rd/.githooks/"
for _rd_h in pre-commit commit-msg; do printf '#!/usr/bin/env bash\nexec bash .githooks/%s "$@"\n' "$_rd_h" > "$_rd/.git/hooks/$_rd_h"; chmod +x "$_rd/.git/hooks/$_rd_h"; done
rd_commit() { (cd "$_rd" && git add -A && git_q commit -q --no-verify -m "$1") >/dev/null 2>&1; }
rd_merge() { cd "$_rd" && git_q merge --no-edit "$@" 2>&1; }   # always called in $(...)
printf '# ADR-2: Data\n\n- **Status:** proposed\n\n## Context\n\na\n\nb\n\nc\n\n## Decision\n\nOne queue.\n' > "$_rd/adr/ADR-2-data.md"
printf '# Tasks\n\n### T1 · An idea · proposed · S · agent\n- Touches: a\n- Note: x\n- PRD: none\n- Source: y\n- Done when: it works (test)\n' > "$_rd/TASKS.md"
rd_commit "a draft and a proposed item"
_rd_main="$(git -C "$_rd" symbolic-ref --short HEAD)"
git -C "$_rd" branch exc; git -C "$_rd" branch item; git -C "$_rd" branch plain; git -C "$_rd" branch accepts
git -C "$_rd" checkout -q exc; printf -- '- Exception: layers src/**\n' >> "$_rd/adr/ADR-2-data.md"
out="$(cd "$_rd" && git add -A && git_q commit -q -m "an exception in the draft" 2>&1)"; expect_status "an exception added on a branch where the ADR is proposed is free" 0 $? "$out"
git -C "$_rd" checkout -q item; sed 's/it works/it works, whatever it takes/' "$_rd/TASKS.md" > "$work/records-t" && cp "$work/records-t" "$_rd/TASKS.md"; rd_commit "the idea's outcome"
git -C "$_rd" checkout -q plain; printf 'x\n' > "$_rd/README2.md"; rd_commit "a readme"
git -C "$_rd" checkout -q accepts; _rd_adr 9 accepted; rd_commit "ADR-9, approved on its branch"
git -C "$_rd" checkout -q "$_rd_main"
sed 's/proposed/accepted/' "$_rd/adr/ADR-2-data.md" > "$work/records-t" && cp "$work/records-t" "$_rd/adr/ADR-2-data.md"
sed 's/proposed/todo/' "$_rd/TASKS.md" > "$work/records-t" && cp "$work/records-t" "$_rd/TASKS.md"
rd_commit "ADR-2 accepted, T1 approved"
out="$(rd_merge exc)"; expect_status "a merge git completes that changes an ADR accepted here is refused" 1 $? "$out"
expect_line "  naming the line" "^  adr/ADR-2-data\.md: \+ - Exception: layers src/\*\*$" "$out"
expect_line "  and saying the merge is still open" "the merge is still open" "$out"
[ -e "$_rd/.git/MERGE_HEAD" ] && ok "  and it is, with nothing committed" || bad "  and it is, with nothing committed" "$(git -C "$_rd" log --oneline -2)"
printf '## adr/ADR-2-data.md\n+ - Exception: layers src/**\n' > "$_rd/.satt/state/summary.txt"
out="$(cd "$_rd" && bash tools/records.sh summary .satt/state/summary.txt 2>&1)"; _rd_s="${out#records: summary }"; _rd_s="${_rd_s%% *}"
out="$(cd "$_rd" && bash tools/records.sh approve "$_rd_s" --hook --word ok --by prompt 2>&1)"
out="$(cd "$_rd" && git_q commit -q -m "merge exc" -m "$(bash tools/records.sh trailer)" 2>&1)"; expect_status "  with the line approved, git commit finishes it" 0 $? "$out"
out="$(rd_merge item)"; expect_status "a merge that changes the outcome of an item approved here is refused" 1 $? "$out"
expect_line "  naming the outcome" "^  TASKS\.md: \+ - Done when: it works, whatever it takes \(test\)$" "$out"
git -C "$_rd" merge --abort
out="$(rd_merge plain)"; expect_status "a merge that touches no record is made" 0 $? "$out"
out="$(rd_merge accepts)"; expect_status "  and so is one that brings an ADR accepted on its branch" 0 $? "$out"

# --- approval hooks -------------------------------------------------------------------------------
echo "approval hooks"
# The Claude Code hooks that record the human's approval and guard the records (T372), driven
# with the JSON Claude Code sends, in a scratch app with records.sh, the git hooks and the .claude hooks. tools/records.sh
# there logs each run (to tell that a hook started none) and then runs the real one, tools/records-real.sh.
_ap_gl="$work/approvals-gl"; mkdir -p "$_ap_gl"
printf '#!/usr/bin/env bash\ncase "$1" in version) printf "v8.18.0\\n";; esac; exit 0\n' > "$_ap_gl/gitleaks"
chmod +x "$_ap_gl/gitleaks"
PATH="$_ap_gl:$PATH"
_ap="$work/approvals-app"; _ap_log="$work/approvals-calls"; : > "$_ap_log"
new_repo "$_ap"
mkdir -p "$_ap/tools" "$_ap/.githooks" "$_ap/product" "$_ap/.claude" "$_ap/src" "$_ap/.satt/state"
cp "$src/framework/tools/prototype.sh" "$src/framework/tools/cfg.sh" "$src/framework/tools/setup-clone.sh" "$_ap/tools/"
cp "$src/framework/tools/records.sh" "$_ap/tools/records-real.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s"\nexec bash "${0%%/*}/records-real.sh" "$@"\n' "$_ap_log" > "$_ap/tools/records.sh"
cp "$src/framework/.githooks/pre-commit" "$src/framework/.githooks/commit-msg" "$_ap/.githooks/"
cp -R "$src/framework/.claude/hooks" "$_ap/.claude/hooks"
cp "$src/project/tools/check.cfg" "$_ap/tools/check.cfg"
printf '.satt/state/\n' > "$_ap/.gitignore"
printf '# PRD\n\n## Capabilities\n\n### Paying\n\nMembers pay by card.\n' > "$_ap/product/prd.md"
printf "# Decisions\n\n- 2026-11-01 · members sign in by email · the director's call\n" > "$_ap/product/decisions.md"
printf '# Tasks\n\n**Next IDs:** T2 · B1 · R1\n\n## Queue\n\n### T1 · Members pay by card · done · S · agent\n- Done when: a card payment is saved (test)\n' > "$_ap/TASKS.md"
printf 'export const x = 1;\n' > "$_ap/src/app.ts"
(cd "$_ap" && git branch -M main && git add -A && git_q commit -qm "the records") >/dev/null 2>&1
out="$(cd "$_ap" && bash tools/setup-clone.sh 2>&1)"
_ap_rs="$_ap/.satt/state/records"
_ap_dec2="- 2026-11-11 · members can pay by invoice · the director's call"
_ap_dec3="- 2026-11-11 · invoices are due in 30 days · the director's call"

ap_hook() { # ap_hook <hook> <mode> <JSON>: runs the hook as Claude Code does; sets out (stdout and stderr), ap_out (stdout) and st
  local f="$work/approvals-err"
  ap_out="$(printf '%s' "$3" | OSTYPE="${AP_OSTYPE:-$OSTYPE}" CLAUDE_PROJECT_DIR="${AP_ROOT:-$_ap}" bash "$_ap/.claude/hooks/$1" $2 2>"$f")"; st=$?
  out="$ap_out$(cat "$f")"
}
ap_prompt() { # ap_prompt <session> <prompt as a JSON string body>
  ap_hook record-approval.sh prompt "{\"session_id\":\"$1\",\"transcript_path\":\"/t/$1.jsonl\",\"cwd\":\"/t\",\"prompt_id\":\"p1\",\"permission_mode\":\"default\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"$2\"}"
}
ap_dialog() { # ap_dialog <session> <answers, a JSON object> [extra fields]
  ap_hook record-approval.sh dialog "{\"session_id\":\"$1\",\"hook_event_name\":\"PostToolUse\",${3:-}\"tool_name\":\"AskUserQuestion\",\"tool_input\":{\"questions\":[],\"answers\":$2},\"tool_response\":{\"questions\":[],\"answers\":$2}}"
}
ap_out_tool() { # ap_out_tool <session> <tool> <tool_input JSON>
  ap_hook record-approval.sh outgoing "{\"session_id\":\"$1\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"$2\",\"tool_input\":$3}"
}
ap_stop() { # ap_stop <session> <session_crons JSON array>
  ap_hook record-approval.sh stop "{\"session_id\":\"$1\",\"transcript_path\":\"/t\",\"hook_event_name\":\"Stop\",\"stop_hook_active\":false,\"last_assistant_message\":\"Done. \\\"prompt\\\": \\\"ok\\\"\",\"session_crons\":$2}"
}
ap_watch() { # ap_watch <session> <tool> [agent id] [file_path] [command] [its stdout, JSON-escaped]: record-watch.sh after a tool call
  local ag="" ti="{\"command\":\"${5:-ls}\"}" tr="{\"stdout\":\"${6:-}\",\"stderr\":\"\",\"interrupted\":false}"
  [ -n "${3:-}" ] && ag="\"agent_id\":\"$3\",\"agent_type\":\"builder\","
  [ -n "${4:-}" ] && { ti="{\"file_path\":\"$4\",\"content\":\"x\"}"; tr="{}"; }
  ap_hook record-watch.sh "" "{\"session_id\":\"$1\",${ag}\"hook_event_name\":\"${AP_EVENT:-PostToolUse}\",\"tool_name\":\"$2\",\"tool_input\":$ti,\"tool_response\":$tr}"
}
ap_esc() { # ap_esc <text>: ESC, the text as a JSON string body (its lines joined with \n; the texts here hold no " or \)
  local l
  ESC=""
  while IFS= read -r l; do ESC="$ESC$l\\n"; done <<< "$1"
}
ap_summary() { # ap_summary <line>...: registers a summary with records.sh alone (no hook sees it); sets ap_sum, ap_id and ap_h
  printf '%s\n' "$@" > "$_ap/.satt/state/summary.txt"
  ap_sum="$(cd "$_ap" && bash tools/records-real.sh summary .satt/state/summary.txt 2>&1)"
  ap_id="${ap_sum#records: summary }"; ap_id="${ap_id%% *}"
  ap_h="${ap_sum#records: summary * · }"; ap_h="${ap_h%%"$nl"*}"
}
ap_register() { # ap_register <session> <agent id or -> <line>...: the summary run through bash, then the watch of that call, with its output; sets ap_id
  local s="$1" ag="$2"; shift 2
  ap_summary "$@"
  ap_esc "$ap_sum"
  [ "$ag" = - ] && ag=""
  ap_watch "$s" Bash "$ag" "" "bash tools/records.sh summary .satt/state/summary.txt" "$ESC"
}
ap_state() { # ap_state <id>: its state in records.sh status ("" when it lists none)
  local id h s r
  REPLY=""
  while read -r id h s r; do [ "$id" = "$1" ] && REPLY="$s"; done <<< "$(cd "$_ap" && bash tools/records-real.sh status 2>&1)"
}
ap_expect_state() { ap_state "$2"; [ "$REPLY" = "$3" ] && ok "$1" || bad "$1 ($2 is '$REPLY', expected '$3')"; }
ap_calls() { REPLY="$(cat "$_ap_log")"; : > "$_ap_log"; }
ap_fresh() { # no summary, no approval, the record files as committed
  rm -rf "$_ap_rs"; git -C "$_ap" reset -q --hard; git -C "$_ap" clean -qfd -e .satt >/dev/null; : > "$_ap_log"
}

# 1. Typed messages. With no summary at all, a message prints nothing and starts no records.sh, and so does a bare "yes".
_ap_bs='\'   # a JSON \u escape is built from it, so this file holds no \u sequence of its own
ap_prompt sA 'Why does the list jump when I add an item?'
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "with no summary waiting, a message prints nothing" || bad "with no summary waiting, a message prints nothing (exit $st)" "$out"
ap_calls; [ -z "$REPLY" ] && ok "  and starts no records.sh" || bad "  and starts no records.sh" "$REPLY"
ap_prompt sA 'yes'; ap_calls
{ [ "$st" -eq 0 ] && [ -z "$out" ] && [ -z "$REPLY" ]; } && ok "a bare yes with no summary of this session waiting is an ordinary message: nothing printed, no process" \
  || bad "a bare yes with nothing waiting prints nothing and starts no records.sh (exit $st)" "$out$REPLY"
ap_register sA - "## product/decisions.md" "+ $_ap_dec2"
[ "$ap_id" = S1 ] && [ "$(cat "$_ap_rs/claude/S1.stamp")" = sA ] && ok "the call that registered a summary stamps it with its session" \
  || bad "the call that registered a summary stamps it with its session ($ap_id)" "$(ls "$_ap_rs/claude" 2>&1)"
ap_prompt sA "<system-reminder>\\nThe session is linked to two others.\\n</system-reminder>\\n\\n<system-reminder>more</system-reminder>\\n\\nGodk${_ap_bs}u00e4nt"
expect_line "Godkänt after <system-reminder> blocks approves the summary registered since the previous message" "the human approved summary S1 \(\"Godkänt\"\)" "$out"
expect_line "  and gives the Approved: line to commit with" "^Approved: S1 [0-9-]+ \"Godkänt\" [0-9a-f]{12}$" "$out"
ap_expect_state "  and records.sh has it approved" S1 approved
grep -rqs "linked to two others" "$_ap/.satt/state" && bad "  and stores no message text" || ok "  and stores no message text"
ap_prompt sA "Wait, why is the colour wrong?"
expect_line "any other message with a summary approved withdraws it and says so" "summary S1 was waiting for the human's approval, and this answer is not an approval of it.*Its approval is withdrawn\. Nothing of it may be written\. Read the human's message as a scope change" "$out"
ap_expect_state "  and records.sh has it withdrawn" S1 withdrawn
ap_prompt sA 'OK.'
expect_no_line "OK. after another message approves nothing" "approved summary" "$out"
ap_expect_state "  and S1 stays withdrawn" S1 withdrawn
ap_prompt sA 'ok S1'
expect_line "ok with the id approves that summary" "the human approved summary S1 \(\"ok\"\)" "$out"
ap_register sA - "## product/decisions.md" "+ $_ap_dec3"
ap_prompt sA '<agent-message from=\"builder\">Done: T4 built.</agent-message>'
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "a subagent's report is ignored: nothing printed" || bad "a subagent's report is ignored (exit $st)" "$out"
ap_prompt sA '<cross-session-message from=\"x\" from-name=\"other\">ok</cross-session-message>'
[ -z "$out" ] && ok "a message from another session is ignored, even an approval word" || bad "a message from another session is ignored" "$out"
ap_out_tool sA ScheduleWakeup '{"delaySeconds":60,"reason":"wait for CI","prompt":"Check the CI run.","noop":false}'
expect_status "a scheduled prompt that isn't an approval word is let through" 0 "$st" "$out"
ap_prompt sA 'Check the CI run.'
[ -z "$out" ] && ok "a prompt this session scheduled is ignored when it arrives" || bad "a prompt this session scheduled is ignored when it arrives" "$out"
ap_expect_state "  and neither it nor the framed messages withdrew S1" S1 approved
ap_prompt sA 'Approve'
expect_line "Approve then approves S2: the framed and scheduled prompts didn't count as the previous message" "the human approved summary S2 \(\"Approve\"\)" "$out"
# A summary waiting, and none registered since the previous message: the bare word asks for the id.
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · a third one · the director's call"; _ap_s3="$ap_id"
ap_prompt sA 'Not yet: change the wording first.'
expect_line "a message that answers a waiting summary otherwise says it isn't an approval" "summary .*$_ap_s3.* was waiting for the human's approval" "$out"
ap_prompt sA 'ok'
expect_line "a bare word then, with the summary registered before the previous message, asks for the word and the id" \
  'no summary was registered in this session since their previous message.*answer with the word and its id \("ok S<n>"\)' "$out"
ap_expect_state "  and approves nothing" "$_ap_s3" registered

# Another session's summary, and a subagent's. Only the call that registered a summary stamps it.
ap_register sB - "## product/decisions.md" "+ - 2026-11-11 · from the other session · the director's call"; _ap_sb="$ap_id"
ap_prompt sA "ok $_ap_sb"
expect_line "an id of a summary another session registered approves nothing, and says why" "registered in another session, and an approval counts only in the session that registered its summary" "$out"
ap_expect_state "  and it stays registered" "$_ap_sb" registered
ap_register sA builder-1 "## product/decisions.md" "+ - 2026-11-11 · from a subagent · the director's call"; _ap_sub="$ap_id"
ap_esc "$ap_sum"
ap_watch sA Bash "" "" "bash tools/records.sh summary .satt/state/summary.txt" "$ESC"
[ "$(cat "$_ap_rs/claude/$_ap_sub.stamp")" = "sA agent" ] && ok "a summary a subagent's call registered is stamped as the subagent's, and a later main-session call doesn't restamp it" \
  || bad "a subagent's summary is stamped as one" "$(cat "$_ap_rs/claude/$_ap_sub.stamp")"
ap_prompt sA 'ok'
ap_expect_state "  a bare word then approves nothing: the subagent's summary" "$_ap_sub" registered
ap_expect_state "  nor the other session's" "$_ap_sb" registered
ap_prompt sA "Godk${_ap_bs}u00e4nt $_ap_sub"
expect_line "  and an approval of it by id is refused, saying why" "registered by a subagent, and a subagent never writes records" "$out"
ap_expect_state "  and it stays registered" "$_ap_sub" registered
# Two sessions, each registering one: each bare word approves only its own.
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · session A's · the director's call"; _ap_sa1="$ap_id"
ap_register sB - "## product/decisions.md" "+ - 2026-11-11 · session B's · the director's call"; _ap_sb1="$ap_id"
ap_prompt sA 'ok'
expect_line "two sessions: A's bare word approves A's summary" "the human approved summary $_ap_sa1 " "$out"
ap_expect_state "  and B's stays registered" "$_ap_sb1" registered
ap_prompt sB 'ok'
expect_line "  and B's bare word approves B's" "the human approved summary $_ap_sb1 " "$out"
# A long pasted message, full of quotes and backslashes, after a summary: it ends well inside the hook's time limit, is no
# approval, withdraws, and moves the mark, so a later bare word approves nothing.
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · approved before a long message · the director's call"; _ap_long1="$ap_id"
ap_prompt sA 'ok'
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · registered before a long message · the director's call"; _ap_long2="$ap_id"
_ap_long='a pasted log line with \"quotes\" and \\\\ backslashes and C:\\\\path\\\\x, '
while [ "${#_ap_long}" -lt 300000 ]; do _ap_long="$_ap_long$_ap_long"; done
_ap_t0=$SECONDS
ap_prompt sA "<system-reminder>linked</system-reminder>\\n\\n$_ap_long"
_ap_el=$((SECONDS - _ap_t0))
# The hook reads no more than 64 KB and decodes none of it; the bound is for the records.sh withdraw it starts, which takes
# seconds on Windows while the other parts of this selftest run beside it.
[ "$_ap_el" -lt 10 ] && ok "a ${#_ap_long}-byte message is read in ${_ap_el} s (under 10)" || bad "a ${#_ap_long}-byte message took ${_ap_el} s"
expect_line "  is no approval, and withdraws the approval it answers" " $_ap_long1, $_ap_long2 was waiting.*Its approval is withdrawn" "$out"
ap_expect_state "  so the approved one is withdrawn" "$_ap_long1" withdrawn
ap_prompt sA 'ok'
ap_expect_state "  and it moves the mark: a bare word after it approves nothing" "$_ap_long2" registered
# A summary turned down, another approved: a later bare yes to another question is an ordinary message. No hint about the
# one turned down (two messages passed it over: it is forgotten), and the approval not yet committed is withdrawn.
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · turned down · the director's call"; _ap_td="$ap_id"
ap_prompt sA 'Not yet.'
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · approved next · the director's call"; _ap_an="$ap_id"
ap_prompt sA 'ok'
expect_line "a summary turned down, then another approved with ok" "the human approved summary $_ap_an " "$out"
ap_prompt sA 'yes'
expect_no_line "  a later yes gets no hint about the one turned down" "answer with the word and its id" "$out"
ap_expect_state "  and withdraws the approval not yet committed" "$_ap_an" withdrawn
ap_expect_state "  and approves nothing" "$_ap_td" registered
# A summary, a question from the human about it, then ok: the hint, and nothing approved; a further ok: nothing at all.
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · asked about · the director's call"; _ap_aq="$ap_id"
ap_prompt sA 'What does this change for members who already paid?'
ap_prompt sA 'ok'
expect_line "a question about a summary, then ok: the hint, that it approves nothing" "nothing was approved.*answer with the word and its id" "$out"
ap_expect_state "  and nothing is approved" "$_ap_aq" registered
ap_prompt sA 'ok'
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "  a further ok prints nothing: the summary is forgotten" || bad "  a further ok prints nothing (exit $st)" "$out"
# A typed ok while a prompt "ok, continue the run" is scheduled is the human's.
ap_out_tool sA ScheduleWakeup '{"delaySeconds":60,"reason":"r","prompt":"ok, continue the run","noop":false}'
expect_status "a scheduled prompt ok, continue the run is let through" 0 "$st" "$out"
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · while a prompt is scheduled · the director's call"
ap_prompt sA 'ok'
expect_line "  and a typed ok is the human's: it approves the summary" "the human approved summary $ap_id " "$out"
# A long prompt whose session_id comes last can't be tied to a session: every open approval is withdrawn.
ap_hook record-approval.sh prompt "{\"transcript_path\":\"/t\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"$_ap_long\",\"session_id\":\"sA\"}"
ap_expect_state "a long prompt whose session_id is past the first 64 KB withdraws every open approval" "$ap_id" withdrawn

# Two summary runs at the same moment get different ids (records.sh claims an id with mkdir).
_ap_par=""
for _ap_i in 1 2 3; do
  (cd "$_ap" && bash tools/records-real.sh summary .satt/state/summary.txt > "$work/approvals-par1" 2>&1) &
  (cd "$_ap" && bash tools/records-real.sh summary .satt/state/summary.txt > "$work/approvals-par2" 2>&1)
  wait
  read -r _ap_a < "$work/approvals-par1"; read -r _ap_b < "$work/approvals-par2"
  _ap_a="${_ap_a#records: summary }"; _ap_a="${_ap_a%% *}"; _ap_b="${_ap_b#records: summary }"; _ap_b="${_ap_b%% *}"
  { [ -n "$_ap_a" ] && [ -n "$_ap_b" ] && [ "$_ap_a" != "$_ap_b" ]; } || _ap_par="$_ap_par $_ap_a=$_ap_b"
done
[ -z "$_ap_par" ] && ok "two summary runs started at once get different ids, three times" || bad "two summary runs at once shared an id or failed:$_ap_par"
ls -d "$_ap_rs"/S*.lock >/dev/null 2>&1 && bad "  and leave a lock behind" "$(ls -d "$_ap_rs"/S*.lock)" || ok "  and leave no lock behind"

# Stamping reads only the tool's response, with the hash; every summary line in it; and says so when the output didn't come back.
ap_summary "## product/decisions.md" "+ - 2026-11-11 · stamped by nobody yet · the director's call"; _ap_f="$ap_id"; _ap_fh="$ap_h"
ap_watch sA Bash "" "" "bash tools/records.sh summary x; echo records: summary $_ap_f · $_ap_fh > /dev/null" "+ a line\\n"
[ ! -e "$_ap_rs/claude/$_ap_f.stamp" ] && ok "a summary line in the command's own text stamps nothing" || bad "a summary line in the command's own text stamped $_ap_f"
AP_EVENT=PostToolUseFailure ap_watch sA Bash "" "" "bash tools/records.sh summary missing.txt" ""
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "a failed summary call gets no message about its output: the assistant has the error" || bad "a failed summary call gets no message (exit $st)" "$out"
ap_watch sA Bash "" "" "bash tools/records.sh summary bad.txt" "records: line 1 of the summary: not ## <path>\\n"
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "  nor one whose summary records.sh refused" || bad "  nor one whose summary records.sh refused (exit $st)" "$out"
ap_watch sA Bash "" "" "git commit -q -m 'docs: run records.sh summary before writing'" ""
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "  nor a commit message that names records.sh summary" || bad "  nor a commit message that names it (exit $st)" "$out"
ap_watch sA Bash "" "" "grep -rn 'records.sh summary' docs" ""
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "  nor a search for it" || bad "  nor a search for it (exit $st)" "$out"
ap_watch sA Bash "" "" "bash tools/records.sh summary .satt/state/summary.txt | tail -3" "+ a line\\nrecords: show the human these lines word for word, with the id S99. Nothing is written until they approve it.\\n"
expect_line "a summary whose line tail cut off is told, though other records: lines came back" "isn't tied to this session" "$out"
ap_watch sA Bash "" "" "bash tools/records.sh summary x; echo forged" "records: summary $_ap_f · 000000000000\\n"
[ ! -e "$_ap_rs/claude/$_ap_f.stamp" ] && ok "  nor does an output line with the wrong hash" || bad "  an output line with the wrong hash stamped $_ap_f"
ap_summary "## product/decisions.md" "+ - 2026-11-11 · first of two · the director's call"; _ap_t1="$ap_id"; ap_esc "$ap_sum"; _ap_e1="$ESC"
ap_summary "## product/decisions.md" "+ - 2026-11-11 · second of two · the director's call"; _ap_t2="$ap_id"; ap_esc "$ap_sum"
ap_watch sB Bash "" "" "bash tools/records.sh summary a.txt && bash tools/records.sh summary b.txt" "$_ap_e1$ESC"
{ [ "$(cat "$_ap_rs/claude/$_ap_t1.stamp" 2>&1)" = sB ] && [ "$(cat "$_ap_rs/claude/$_ap_t2.stamp" 2>&1)" = sB ]; } \
  && ok "two summaries in one command are both stamped" || bad "two summaries in one command are both stamped" "$(ls "$_ap_rs/claude")"
ap_summary "## product/decisions.md" "+ - 2026-11-11 · redirected · the director's call"; _ap_rd="$ap_id"
ap_watch sA Bash "" "" "bash tools/records.sh summary .satt/state/summary.txt > out.txt" ""
expect_status "a summary whose output was redirected stamps nothing, and the hook says so" 2 "$st" "$out"
expect_line "  and to run it again without redirecting" "isn't tied to this session.*again without redirecting or cutting its output" "$out"
[ ! -e "$_ap_rs/claude/$_ap_rd.stamp" ] && ok "  and no stamp is written" || bad "  a redirected summary was stamped"
# A stale lock left in the state folder: the next summary takes the next id.
read -r _ap_c < "$_ap_rs/counter"; _ap_n=$((_ap_c + 1))
mkdir "$_ap_rs/S$_ap_n.lock"
ap_summary "## product/decisions.md" "+ - 2026-11-11 · past a stale lock · the director's call"
[ "$ap_id" = "S$((_ap_n + 1))" ] && ok "a stale S$_ap_n.lock: the next summary takes S$((_ap_n + 1))" || bad "a stale lock: the next summary took $ap_id" "$ap_sum"
rmdir "$_ap_rs/S$_ap_n.lock"
# The mark never moves back: a counter read lower than it (another run mid-write) leaves it.
read -r _ap_m _ap_m0 < "$_ap_rs/claude/sA.mark"; read -r _ap_c < "$_ap_rs/counter"
printf '1\n' > "$_ap_rs/counter"
ap_prompt sA 'Something else entirely.'
read -r _ap_m2 _ap_m3 < "$_ap_rs/claude/sA.mark"
printf '%s\n' "$_ap_c" > "$_ap_rs/counter"
[ "$_ap_m2" -ge "$_ap_m" ] && ok "a counter read lower than the mark leaves the mark ($_ap_m2, was $_ap_m)" || bad "the mark moved back from $_ap_m to $_ap_m2"
# Two summaries registered in one session before a bare word: the newest is approved, the older stays unapproved.
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · the older of two · the director's call"; _ap_o="$ap_id"
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · the newer of two · the director's call"; _ap_nw="$ap_id"
ap_prompt sA 'ok'
expect_line "two summaries before a bare word: the newest is approved" "the human approved summary $_ap_nw " "$out"
ap_expect_state "  and the older stays unapproved" "$_ap_o" registered
# records.sh summary takes a Windows-form absolute path inside the repository (C:/... against a working folder /c/...).
if _ap_win="$(cd "$_ap" && pwd -W 2>/dev/null)" && [ -n "$_ap_win" ]; then
  out="$(cd "$_ap" && bash tools/records-real.sh summary "$_ap_win/.satt/state/summary.txt" 2>&1)"
  expect_line "records.sh summary takes $_ap_win/... inside the repository" "^records: summary S[0-9]+ · " "$out"
else
  ok "records.sh summary with a Windows-form path: skipped, no Windows paths here (pwd -W)"
fi

# Approval words the assistant schedules or sends are refused; one that arrives anyway, as a scheduled prompt, approves nothing.
ap_out_tool sA ScheduleWakeup '{"delaySeconds":60,"reason":"r","prompt":"ok","noop":false}'
expect_status "scheduling a prompt that is only an approval word is refused" 2 "$st" "$out"
expect_line "  saying an approval is the human's own message" "An approval is the human's own message, so it can't be scheduled or sent" "$out"
ap_out_tool sA CronCreate "{\"cron\":\"0 9 * * *\",\"prompt\":\"  Godk${_ap_bs}u00e4nt S3!  \"}"
expect_status "  and CronCreate with Godkänt S3!" 2 "$st" "$out"
ap_out_tool sA SendMessage '{"to":"main","message":"Approved."}'
expect_status "  and SendMessage with Approved." 2 "$st" "$out"
ap_out_tool sA mcp__sessions__send_message '{"session":"x","message":"Please run the tests."}'
expect_status "  and a message that isn't one is let through" 0 "$st" "$out"
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · a scheduled one · the director's call"
ap_stop sA '[{"id":"1f388766","schedule":"33 13 * * *","recurring":false,"prompt":"ja"}]'
expect_status "the Stop hook saves the session's scheduled prompts" 0 "$st" "$out"
ap_prompt sA 'ja'
[ -z "$out" ] && ok "a scheduled prompt that is an approval word approves nothing when it arrives" || bad "a scheduled ja approves nothing" "$out"
ap_expect_state "  and the summary stays registered" "$ap_id" registered
ap_stop sA '[]'
ap_prompt sA 'Ja!'
expect_line "once the Stop hook lists no scheduled prompt, the human's own Ja! approves it" "the human approved summary $ap_id \(\"Ja\"\)" "$out"

# 2. The question dialog.
ap_fresh
ap_register sA - "## product/decisions.md" "+ $_ap_dec2"
ap_dialog sA "{\"Write summary S1 (\\\"invoices\\\", ${_ap_bs}u00e5${_ap_bs}u00e4ö and a \\\\\\\\ backslash)?\":\"Approve\",\"Which colour?\":\"Blue\"}"
expect_status "the Approve option of a question that names the summary" 2 "$st" "$out"
expect_line "  approves it, the question text read with its quotes, escapes and non-ASCII" "the human approved summary S1 \(\"Approve\"\)" "$out"
ap_expect_state "  and records.sh has it approved, by dialog" S1 approved
grep -qs '^by=dialog$' "$_ap_rs/S1.approval" && ok "  recorded as given in a dialog" || bad "  recorded as given in a dialog" "$(cat "$_ap_rs/S1.approval")"
ap_dialog sA '{"Write S1 as it stands?":"Change the wording first"}'
expect_line "another option withdraws it" "summary S1 was waiting.*Its approval is withdrawn" "$out"
ap_expect_state "  and records.sh has it withdrawn" S1 withdrawn
ap_register sA - "## product/decisions.md" "+ $_ap_dec3"
ap_dialog sA '{"Approve S2?":"[User did not answer this question; they sent a message instead. Treat that message as their response]"}'
expect_line "the text of a dialog left unanswered approves nothing, and says so" "didn't answer the question about summary S2: that is no approval" "$out"
ap_expect_state "  and S2 stays registered" S2 registered
ap_dialog sA '{"Approve S2?":"Approve"}' '"agent_id":"a1","agent_type":"builder",'
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "a dialog inside a subagent is ignored" || bad "a dialog inside a subagent is ignored (exit $st)" "$out"
ap_dialog sA '{"Which colour should the button be?":"Blue"}'
expect_line "an answer to a dialog that names no summary is the human's message: S2, waiting, is passed over" "summary S2 was waiting for the human's approval" "$out"
ap_prompt sA 'ok'
expect_line "  and moves the mark: a bare word after it approves nothing, and asks for the id" "answer with the word and its id" "$out"
ap_expect_state "  and S2 stays registered" S2 registered
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · a dialog's · the director's call"
ap_dialog sA '{"Approve S2 and S3?":"Approve"}'
ap_expect_state "a question that names two summaries approves neither" S3 registered
ap_expect_state "  nor S2" S2 registered
ap_dialog sA '{"Approve XS3 or S3b?":"Approve"}'
ap_expect_state "a question naming XS3 or S3b names no summary, and approves nothing" S3 registered
ap_register sA - "## product/decisions.md" "+ - 2026-11-11 · approved in a dialog · the director's call"; _ap_dl="$ap_id"
ap_dialog sA "{\"Write $_ap_dl?\":\"Approve\"}"
ap_expect_state "a summary approved in a dialog" "$_ap_dl" approved
ap_prompt sA 'ok'
ap_expect_state "  then a bare word, with nothing registered since, withdraws it" "$_ap_dl" withdrawn
ap_fresh
ap_dialog sA '{"Which colour should the button be?":"Blue"}'; ap_calls
{ [ "$st" -eq 0 ] && [ -z "$out" ] && [ -z "$REPLY" ]; } && ok "with nothing registered, a dialog's answer prints nothing and starts no records.sh" \
  || bad "with nothing registered, a dialog's answer is silent (exit $st)" "$out$REPLY"

# 3. The file guard.
ap_fresh
ap_guard() { # ap_guard <expected exit> <what> <tool> <file_path> [agent id]
  local ag=""
  [ -n "${5:-}" ] && ag="\"agent_id\":\"$5\",\"agent_type\":\"builder\","
  ap_hook guard-authority.sh "" "{\"session_id\":\"sA\",${ag}\"tool_name\":\"$3\",\"tool_input\":{\"file_path\":\"$4\",\"old_string\":\"a\",\"new_string\":\"b\"}}"
  expect_status "$2" "$1" "$st" "$out"
}
ap_guard 2 "the file guard refuses the decisions without an open approval" Edit product/decisions.md
expect_line "  saying to register a summary and wait for the approval" "no approval of the human's covers a change to product/decisions.md.*bash tools/records.sh summary <file>" "$out"
ap_guard 2 "  and the PRD, by its absolute path" Write "$_ap/product/prd.md"
ap_guard 2 "  and the PRD through MultiEdit, as ./product/../product/prd.md" MultiEdit ./product/../product/prd.md
ap_register sA - "## product/decisions.md" "+ $_ap_dec2"
ap_prompt sA 'ok'
ap_guard 0 "with an open approval for the decisions, Edit may change them" Edit product/decisions.md
ap_guard 2 "  but not from a subagent" Edit product/decisions.md builder-1
expect_line "  which reports the text instead" "a subagent never writes product/decisions.md" "$out"
ap_guard 2 "  and the PRD still needs its own" Write product/prd.md
ap_guard 2 "the approvals' state is never written" Write .satt/state/records/S1.approval
ap_guard 2 "  nor through an absolute path" Edit "$_ap/.satt/state/records/claude/S1.stamp"
: > "$_ap_log"
ap_guard 0 "another file is let through" Write src/app.ts
ap_calls; [ -z "$REPLY" ] && ok "  and starts no records.sh" || bad "  and starts no records.sh" "$REPLY"
ap_hook guard-authority.sh "" '{"session_id":"sA","tool_name":"NotebookEdit","tool_input":{"notebook_path":"product/prd.md","new_source":"x"}}'
expect_status "NotebookEdit's notebook_path on the PRD is refused too" 2 "$st" "$out"
# Path forms, read as the watch reads them (record-paths.sh): case on Windows and macOS, a trailing dot, a \\?\ prefix.
AP_OSTYPE=darwin22 ap_guard 2 "Product/Prd.md is the PRD on macOS" Write Product/Prd.md
AP_OSTYPE=msys ap_guard 2 "  and on Windows" Write Product/Prd.md
AP_OSTYPE=linux-gnu ap_guard 0 "  but another file on Linux" Write Product/Prd.md
AP_OSTYPE=msys ap_guard 2 "product/prd.md. (a trailing dot) is the PRD on Windows" Write 'product/prd.md.'
AP_OSTYPE=msys AP_ROOT='C:\git\Proj' ap_guard 2 "the \\\\?\\ form of the PRD is the PRD (a subagent's write, refused before any records.sh)" Write '\\\\?\\C:\\git\\Proj\\product\\prd.md' builder-1
AP_OSTYPE=msys AP_ROOT='C:\git\Proj' ap_guard 0 "  and the \\\\?\\ form of another file isn't" Write '\\\\?\\C:\\git\\Proj\\src\\x.ts' builder-1
# The defaults are guarded always: tools/check.cfg changed where the watch didn't see it doesn't unguard them.
ap_fresh
sed -i.bak 's|^prd = product/prd.md$|prd = docs/prd.md|' "$_ap/tools/check.cfg" && rm -f "$_ap/tools/check.cfg.bak"
ap_guard 2 "with prd moved in tools/check.cfg behind the watch's back, product/prd.md (the default) is still refused" Edit product/prd.md
# A project whose committed PRD is docs/prd.md: tools/check.cfg moving it again keeps the last commit's path guarded
# (the gate reads it), after a file tool or a command.
mkdir -p "$_ap/docs" && printf '# PRD\n' > "$_ap/docs/prd.md"
(cd "$_ap" && git add -A && git_q commit -qm "PRD in docs" --no-verify) >/dev/null 2>&1
sed -i.bak 's|^prd = docs/prd.md$|prd = docs/other.md|' "$_ap/tools/check.cfg" && rm -f "$_ap/tools/check.cfg.bak"
ap_watch sA Edit "" tools/check.cfg
ap_guard 2 "after an Edit of tools/check.cfg moved prd, an Edit of the committed docs/prd.md is still refused" Edit docs/prd.md
ap_guard 2 "  and the new path too" Edit docs/other.md
git -C "$_ap" checkout -q -- tools/check.cfg; ap_watch sA Bash
[ ! -e "$_ap_rs/claude/head-check.cfg" ] && ok "  once tools/check.cfg matches the last commit again, the saved paths are gone" || bad "  the saved paths are gone once tools/check.cfg matches again"
(cd "$_ap" && sed -i.bak 's|^prd = docs/prd.md$|prd = docs/other.md|' tools/check.cfg && rm -f tools/check.cfg.bak)
ap_watch sA Bash
ap_guard 2 "after a shell command moved prd in tools/check.cfg, an Edit of docs/prd.md is still refused" Edit docs/prd.md
git -C "$_ap" reset -q --hard HEAD~1
ap_fresh
# On Windows a stream or an 8.3 short name is refused whatever it names; under WSL a Windows drive ignores case.
AP_OSTYPE=msys ap_guard 2 "a stream, product\\\\decisions.md::\$DATA, is refused on Windows" Write 'product\\decisions.md::$DATA'
expect_line "  saying to write the plain form" "write a path in its plain form" "$out"
AP_OSTYPE=msys ap_guard 2 "  and an 8.3 short name, PRODUC~1\\\\DECISI~1.MD" Write 'PRODUC~1\\DECISI~1.MD'
AP_OSTYPE=linux-gnu AP_ROOT=/mnt/c/git/Proj ap_guard 2 "under WSL, /mnt/c/.../Product/Prd.md is the PRD (a subagent's write)" Write /mnt/c/git/Proj/Product/Prd.md builder-1
AP_OSTYPE=linux-gnu AP_ROOT=/mnt/c/git/Proj ap_guard 2 "  and /mnt/C/... in upper case is compared without regard to case" Write /mnt/C/git/Proj/product/prd.md builder-1
AP_OSTYPE=msys AP_ROOT='C:\git\Proj' ap_guard 0 "a path outside the project in 8.3 form (a temp folder) passes on Windows" Write 'C:\\Users\\FIRSTN~1\\AppData\\Local\\Temp\\x.txt'
AP_OSTYPE=linux-gnu ap_guard 0 "a file name with ~1 passes on Linux" Write 'notes/a~1.md'
AP_OSTYPE=linux-gnu ap_guard 0 "  and one with a colon" Write 'notes/a:b.md'
AP_OSTYPE=darwin22 ap_guard 0 "  and both on macOS" Write 'notes/a~1:b.md'
# A large Write whose path comes after its content: read on to the path, refused in a few seconds.
_ap_t0=$SECONDS
ap_hook guard-authority.sh "" "{\"session_id\":\"sA\",\"tool_name\":\"Write\",\"tool_input\":{\"content\":\"$_ap_long\",\"file_path\":\"product/prd.md\"}}"
_ap_el=$((SECONDS - _ap_t0))
expect_status "a ${#_ap_long}-byte Write to the PRD, its path after the content, is refused" 2 "$st" "$out"
[ "$_ap_el" -lt 10 ] && ok "  in ${_ap_el} s (under 10)" || bad "  in ${_ap_el} s"

# 4. The watch: lines no approval covers, whatever wrote them, reported once each.
ap_fresh
ap_watch sA Bash; ap_calls
{ [ "$st" -eq 0 ] && [ -z "$out" ] && [ -z "$REPLY" ]; } && ok "with no record file changed, the watch prints nothing and runs no records.sh" || bad "with no record file changed, the watch is silent and runs no records.sh (exit $st)" "$out$REPLY"
ap_watch sA Edit "" src/app.ts; ap_calls
{ [ "$st" -eq 0 ] && [ -z "$REPLY" ]; } && ok "  nor after a file tool that wrote another file" || bad "  nor after a file tool that wrote another file" "$out$REPLY"
(cd "$_ap" && sed -i.bak 's/sign in by email/sign in by phone/' product/decisions.md && rm -f product/decisions.md.bak)
ap_watch sA Bash
expect_status "a decision line sed -i wrote is reported at once" 2 "$st" "$out"
expect_line "  naming the line" "^  product/decisions\.md: \+ - 2026-11-01 · members sign in by phone" "$out"
expect_line "  that a commit with it will be refused" "^A commit with them will be refused\.$" "$out"
expect_line "  and what to do if the assistant wrote them" "If you wrote these lines, take them out again, or register them as a summary with .bash tools/records\.sh summary <file>.* wait for their approval" "$out"
expect_line "  and if the human did" "If the human wrote them, leave them and tell the human: they commit an edit of their own after running .bash tools/records\.sh approve --staged. in their own terminal" "$out"
ap_watch sA Bash
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "  and not again on the next call" || bad "  and not again on the next call (exit $st)" "$out"
_ap_prd_line="Members pay by invoice too."
if command -v node >/dev/null 2>&1; then
  (cd "$_ap" && node -e "require('fs').appendFileSync('product/prd.md', '\n$_ap_prd_line\n')"); _ap_by="node -e"
elif command -v python3 >/dev/null 2>&1; then
  (cd "$_ap" && python3 -c "open('product/prd.md', 'a').write('\n$_ap_prd_line\n')"); _ap_by="python3 -c"
else
  printf '\n%s\n' "$_ap_prd_line" >> "$_ap/product/prd.md"; _ap_by="a shell redirect (no node or python3 here)"
fi
ap_watch sA PowerShell
expect_line "PRD text written by $_ap_by is reported" "^  product/prd\.md: \+ $_ap_prd_line$" "$out"
ap_watch sA Bash
[ -z "$out" ] && ok "  and not again" || bad "  and not again" "$out"
printf '\n### T2 · Invoices · todo · L · agent\n- Done when: an invoice is sent (test)\n' >> "$_ap/TASKS.md"
ap_watch sA Bash
expect_line "a todo item appended by a shell redirect is reported" "^  TASKS\.md: \+ ### T2 · Invoices · todo · L · agent$" "$out"
ap_watch sA Bash builder-1
expect_line "a subagent is told too, that it never writes records" "You are a subagent, and a subagent never writes records" "$out"
ap_watch sA Edit "" "$_ap/product/decisions.md"
[ -z "$out" ] && ok "the same lines after a file tool aren't reported again" || bad "the same lines after a file tool aren't reported again" "$out"
printf '%s\n' "$_ap_dec3" >> "$_ap/product/decisions.md"
ap_watch sA Edit "" ./product/../product/decisions.md
expect_line "the watch reads a file tool's path as the guard does: ./product/../product/decisions.md is the decisions" "^  product/decisions\.md: \+ - 2026-11-11 · invoices are due" "$out"
printf '%s\n' "- 2026-11-11 · a third line · the director's call" >> "$_ap/product/decisions.md"
AP_OSTYPE=msys ap_watch sA Edit "" 'Product/Decisions.md.'
expect_line "  and Product/Decisions.md. on Windows" "a third line" "$out"
printf '%s\n' "- 2026-11-11 · a fourth line · the director's call" >> "$_ap/product/decisions.md"
AP_OSTYPE=msys ap_watch sA Edit "" 'PRODUC~1/DECISI~1.MD'
expect_line "  and an 8.3 short name on Windows goes on to the git test, and is reported" "a fourth line" "$out"
ap_fresh
ap_register sA - "## product/decisions.md" "+ $_ap_dec2"
ap_prompt sA 'ok'
printf '%s\n' "$_ap_dec2" >> "$_ap/product/decisions.md"
ap_watch sA Edit "" product/decisions.md
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "a line an approval covers isn't reported" || bad "a line an approval covers isn't reported (exit $st)" "$out"
# An approved summary written only in part (B109): the approval is in place and lines are missing, which is not the same
# as having none. The commit is refused all the same.
ap_fresh
ap_register sA - "## product/decisions.md" "+ $_ap_dec2" "+ $_ap_dec3"
ap_prompt sA 'ok'
printf '%s\n' "$_ap_dec2" >> "$_ap/product/decisions.md"
ap_watch sA Edit "" product/decisions.md
expect_status "an approved summary written in part is reported" 2 "$st" "$out"
expect_line "  saying the approval is in place" "the human's approval of summary S1 is in place" "$out"
expect_line "  naming the line that is written" "^  product/decisions\.md: \+ - 2026-11-11 · members can pay by invoice" "${out%%still missing*}"
expect_line "  and the approved line still missing" "^  product/decisions\.md: \+ - 2026-11-11 · invoices are due" "${out#*still missing}"
expect_no_line "  and not that no approval covers it" "no approval of the human's covers|If you wrote these lines" "$out"
ap_watch sA Bash
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "  and not again on the next call" || bad "  and not again on the next call (exit $st)" "$out"
ap_watch sA Bash builder-1
expect_line "  a subagent is told not to write the missing lines" "You are a subagent, and a subagent never writes records: don't write the missing lines" "$out"
# A line no summary has, and a second copy of an approved one, are still reported as unapproved, beside the partial summary.
printf '%s\n' "- 2026-11-11 · an extra line · the director's call" "$_ap_dec2" >> "$_ap/product/decisions.md"
ap_watch sA Bash
_ap_un="${out%%is in place*}"
expect_line "with unapproved lines beside them, those are reported as before" "no approval of the human's covers them:" "$_ap_un"
expect_line "  the extra line" "an extra line" "$_ap_un"
expect_line "  and the second copy of an approved line" "members can pay by invoice" "$_ap_un"
expect_line "  and what to do about them" "^If you wrote these lines, take them out again" "$out"
expect_line "  and the partial summary too" "the human's approval of summary S1 is in place" "$out"
expect_line "  with its missing line" "invoices are due" "${out#*still missing}"
expect_no_line "  which isn't called unapproved" "invoices are due" "$_ap_un"
out="$(cd "$_ap" && git add -A && git_q commit -qm "part of S1" 2>&1)"; expect_status "  and the commit is refused" 1 $? "$out"
git -C "$_ap" reset -q
git -C "$_ap" checkout -q -- product/decisions.md
printf '%s\n' "$_ap_dec2" "$_ap_dec3" >> "$_ap/product/decisions.md"
ap_watch sA Bash
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "with the whole summary written, nothing is reported" || bad "with the whole summary written, nothing is reported (exit $st)" "$out"

# 5. The 2026-11-11 sequence, replayed: a summary registered, a dialog about it left unanswered, a complaint with a
# screenshot, then a decision line, PRD text and a todo item, and a commit. It ends with no approval and a refused commit.
ap_fresh
ap_register sA - "## product/decisions.md" "+ $_ap_dec2" "## product/prd.md" "+ $_ap_prd_line"
ap_dialog sA '{"Shall I record S1 as shown?":"[User did not answer this question; they sent a message instead. Treat that message as their response]"}'
expect_line "replay: the dialog about S1 left unanswered is no approval, and the hook says so" "didn't answer the question about summary S1: that is no approval" "$out"
ap_expect_state "replay:   and S1 stays registered" S1 registered
ap_prompt sA '<system-reminder>linked</system-reminder>\n\nThis is wrong, the button is cut off. [Image #1]'
expect_line "replay: the complaint is no approval of S1, and says nothing of it may be written" "summary S1 was waiting.*Nothing of it may be written" "$out"
ap_prompt sA 'ok'
ap_expect_state "replay:   so S1 is passed over: a later bare word approves nothing" S1 registered
ap_guard 2 "replay: an Edit of the decisions is refused" Edit product/decisions.md
printf '%s\n' "$_ap_dec2" >> "$_ap/product/decisions.md"
printf '\n%s\n' "$_ap_prd_line" >> "$_ap/product/prd.md"
printf '\n### T2 · Invoices · todo · L · agent\n- Done when: an invoice is sent (test)\n' >> "$_ap/TASKS.md"
ap_watch sA Bash
expect_line "replay: the watch names the decision line" "^  product/decisions\.md: \+ - 2026-11-11 · members can pay by invoice" "$out"
expect_line "replay: the PRD text" "^  product/prd\.md: \+ $_ap_prd_line$" "$out"
expect_line "replay: and the todo item" "^  TASKS\.md: \+ ### T2 · Invoices · todo · L · agent$" "$out"
out="$(cd "$_ap" && git add -A && git_q commit -qm "invoices" 2>&1)"; expect_status "replay: the commit is refused" 1 $? "$out"
{ ! ls "$_ap_rs"/S*.approval >/dev/null 2>&1; } && ok "replay: and no approval is recorded anywhere" || bad "replay: no approval is recorded" "$(ls "$_ap_rs")"

# 6. The ADRs, .git and what the file guard did before: its asks and its director/ block stand beside the records.
ap_fresh
mkdir -p "$_ap/adr"
printf '# ADR-1: One database\n\n- **Status:** accepted\n\nOne database per tenant.\n' > "$_ap/adr/ADR-1-data.md"
printf '# ADR-2: The queue\n\n- **Status:** proposed\n\nOne queue.\n' > "$_ap/adr/ADR-2-queue.md"
(cd "$_ap" && git add -A && git_q commit -qm "two ADRs" --no-verify) >/dev/null 2>&1
ap_guard 2 "an accepted ADR is refused without an open approval" Edit adr/ADR-1-data.md
expect_line "  naming it" "no approval of the human's covers a change to adr/ADR-1-data\.md" "$out"
AP_OSTYPE=msys ap_guard 2 "  and as ADR/adr-1-DATA.md on Windows" Edit ADR/adr-1-DATA.md
ap_guard 0 "a proposed ADR is a draft: an edit passes" Edit adr/ADR-2-queue.md
ap_guard 0 "  from a subagent too" Edit adr/ADR-2-queue.md builder-1
ap_guard 0 "  and so does a new ADR" Write adr/ADR-3-new.md
_ap_acc='"tool_name":"Edit","tool_input":{"file_path":"adr/ADR-2-queue.md","old_string":"proposed","new_string":"- **Status:** accepted"}}'
ap_hook guard-authority.sh "" "{\"session_id\":\"sA\",$_ap_acc"
{ [ "$st" -eq 0 ] && [[ $out == *'"permissionDecision":"ask"'* ]]; } && ok "accepting a proposed ADR still asks the human" || bad "accepting a proposed ADR still asks the human (exit $st)" "$out"
ap_hook guard-authority.sh "" "{\"session_id\":\"sA\",\"agent_id\":\"b1\",$_ap_acc"
expect_status "  and is refused from a subagent" 2 "$st" "$out"
# The one word an Edit replaces makes the status, and so do two edits together: what the edit leaves is read.
_ap_edit() { # _ap_edit <agent id or -> <tool_input's fields after the path>
  local ag=""; [ "$1" = - ] || ag="\"agent_id\":\"$1\","
  ap_hook guard-authority.sh "" "{\"session_id\":\"sA\",$ag\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"adr/ADR-2-queue.md\",$2}}"
}
for _ap_e in '"old_string":"proposed","new_string":"accepted"' '"old_string":"** proposed\n\nOne","new_string":"** accepted\n\n\"One\"","replace_all":true' \
    '"edits":[{"old_string":"propo","new_string":"accep"},{"old_string":"sed","new_string":"ted"}]'; do
  _ap_edit - "$_ap_e"
  { [ "$st" -eq 0 ] && [[ $out == *'"permissionDecision":"ask"'* ]]; } && ok "accepting a draft by $_ap_e asks the human" || bad "accepting a draft by $_ap_e asks the human (exit $st)" "$out"
  _ap_edit b1 "$_ap_e"; expect_status "  and is refused from a subagent" 2 "$st" "$out"
done
_ap_edit b1 '"old_string":"One queue","new_string":"One queue, accepted by all"'; expect_status "  the word accepted elsewhere in a draft passes" 0 "$st" "$out"
[ -z "$out" ] && ok "  with no question" || bad "  with no question" "$out"
printf '# ADR-4: A sample\n\n- **Status:** proposed\n\nstatus: 201\n' > "$_ap/adr/ADR-4-sample.md"
AP_OSTYPE=msys ap_guard 0 "a draft with a line status: 201 in a sample is still a draft on Windows" Edit adr/ADR-4-sample.md
rm -f "$_ap/adr/ADR-4-sample.md"
ap_register sA - "## adr/ADR-1-data.md" "- One database per tenant." "+ One schema per tenant."
ap_prompt sA 'ok'
ap_guard 0 "with an open approval for the accepted ADR, Edit may change it" Edit adr/ADR-1-data.md
ap_guard 2 "  but not from a subagent" Edit adr/ADR-1-data.md builder-1
ap_fresh
printf '# ADR-3: Accepted by a command\n\n- **Status:** accepted\n' > "$_ap/adr/ADR-3-new.md"
ap_watch sA Bash
expect_line "the watch reports a new accepted ADR a command wrote" "^  adr/ADR-3-new\.md: \+ - \*\*Status:\*\* accepted$" "$out"
ap_fresh
sed -i.bak 's/One queue/Two queues/' "$_ap/adr/ADR-2-queue.md" && rm -f "$_ap/adr/ADR-2-queue.md.bak"
ap_watch sA Bash
{ [ "$st" -eq 0 ] && [ -z "$out" ]; } && ok "  and says nothing about a changed draft" || bad "  and says nothing about a changed draft (exit $st)" "$out"
ap_fresh
for _ap_g in .git/hooks/pre-commit .git/config .GIT/config .git ../other/.git/hooks/commit-msg; do
  ap_guard 2 "the file guard refuses $_ap_g" Write "$_ap_g"
done
for _ap_g in ../other-worktree/.satt/state/records/S1.approval /tmp/x/.satt/state/records/S1.approval ../other/.SATT/State/records/x; do
  ap_guard 2 "the file guard refuses $_ap_g, another checkout's approvals" Write "$_ap_g"
done
ap_guard 0 "  but not another checkout's .satt/state/summary.txt" Write ../other-worktree/.satt/state/summary.txt
mv "$_ap/.claude/hooks/record-paths.sh" "$work/record-paths.off"
ap_guard 2 "without record-paths.sh the file guard refuses a write" Write .git/config
expect_line "  saying how to put it back" "git checkout HEAD -- .claude/hooks/record-paths.sh" "$out"
ap_guard 0 "  but one that puts it back only asks" Write .claude/hooks/record-paths.sh
expect_line "  with the question" '"permissionDecision":"ask"' "$out"
mv "$work/record-paths.off" "$_ap/.claude/hooks/record-paths.sh"
ap_guard 0 "  but not .git/info/exclude" Write .git/info/exclude
ap_guard 0 "  nor .gitignore" Write .gitignore
ap_guard 0 "  nor .githooks/x, which asks" Write .githooks/pre-commit
expect_line "  with the question" '"permissionDecision":"ask"' "$out"
ap_guard 2 "director/ is still refused" Write director/notes.md

# 7. The wiring, and forms bash 3.2 and BSD tools lack.
wiring="$(awk '/^    "[A-Za-z]+": \[/ { ev = $1; m = ""; gsub(/[":]/, "", ev) } /"matcher"/ { split($0, a, "\""); m = a[4] }
  /record-approval\.sh|record-watch\.sh|guard-authority\.sh/ { n = split($0, b, "/"); c = b[n]; gsub(/[",]/, "", c); gsub(/\\/, "", c); print ev ";" m ";" c }' "$src/framework/.claude/settings.json")"
grep -q 'record-paths\.sh' "$src/framework/.claude/settings.json" && bad "settings.json runs record-paths.sh, which is sourced, not a hook" || ok "record-paths.sh is sourced by the hooks, not wired as one"
_ap_want="UserPromptSubmit;;record-approval.sh prompt
PreToolUse;Edit|Write|MultiEdit|NotebookEdit;guard-authority.sh
PreToolUse;ScheduleWakeup|CronCreate|CronUpdate|SendMessage|RemoteTrigger|mcp__.*(send_message|scheduled_task).*;record-approval.sh outgoing
PostToolUse;Edit|Write|MultiEdit|NotebookEdit;record-watch.sh
PostToolUse;Bash|PowerShell;record-watch.sh
PostToolUse;AskUserQuestion;record-approval.sh dialog
PostToolUseFailure;Bash|PowerShell;record-watch.sh
Stop;;record-approval.sh stop"
[ "$wiring" = "$_ap_want" ] && ok "settings.json wires the approval hook, the watch and the file guard to their events" \
  || bad "settings.json wires the approval hook, the watch and the file guard to their events" "$wiring"
grep -qF '"Bash(bash tools/records.sh approve*)"' "$src/framework/.claude/settings.json" && grep -qF '"PowerShell(bash tools/records.sh approve*)"' "$src/framework/.claude/settings.json" \
  && ok "settings.json denies records.sh approve in Bash and PowerShell" || bad "settings.json denies records.sh approve in Bash and PowerShell"
bash4=$(grep -nE '^[^#]*(\$\{[A-Za-z_0-9]+(\[[^]]*\])?(,,|\^\^)\}|(declare|local|typeset) +-[a-zA-Z]*A|(^|[;&| ])(mapfile|readarray) +|(^|[;&| ])coproc +[A-Za-z]|[[:space:]]\|&[[:space:]]|\$\{[A-Za-z_0-9@*]+(\[[^]]*\])?: -[0-9]|stat +-c|date +-d|sed +-i|readlink +-f|-printf|-delete|EPOCHSECONDS|%\(|\bjq\b|python|node )' \
  "$src/framework/.claude/hooks/record-approval.sh" "$src/framework/.claude/hooks/record-watch.sh" "$src/framework/.claude/hooks/guard-authority.sh" \
  "$src/framework/.claude/hooks/record-paths.sh" || true)
[ -z "$bash4" ] && ok "the approval hook, the watch and the file guard use no bash 4 form, no GNU-only flag and no jq, Python or Node" \
  || bad "the approval hook, the watch and the file guard use no bash 4 form, no GNU-only flag and no jq, Python or Node" "$bash4"
PATH="$_rg_path"

# --- .NET, where the SDK is installed -----------------------------------------------------------
if [ "$dotnet_sdk" -eq 1 ]; then
  echo ".NET"
  dotnet_app="$work/order-desk-dotnet"
  cp -R "$src/examples/order-desk" "$dotnet_app"
  (cd "$dotnet_app" && git init -q && git config core.autocrlf false && git add -A && git_q commit -qm example \
    && bash "$src/install.sh" . >/dev/null 2>&1 && git add -A && git_q commit -qm install) >/dev/null 2>&1
  cd "$dotnet_app" || exit 1
  out="$(bash tools/setup-clone.sh --skip-hook 2>&1)"; expect_status "setup-clone restores the example" 0 $? "$out"
  out="$(bash tools/check.sh 2>&1)"; status=$?
  expect_status "the example builds and its tests pass" 0 "$status" "$out"
  expect_output "runs the example's tests" "dotnet test passed" "$out"
  # The fast tier tests the test projects a change reaches (needs the real SDK; the selection itself is proven above).
  _dn_apptests=tests/OrderDesk.Application.Tests/OrderDesk.Application.Tests.csproj
  _dn_domtests=tests/OrderDesk.Domain.Tests/OrderDesk.Domain.Tests.csproj
  printf '\n// a change\n' >> src/OrderDesk.Domain/Orders/Order.cs
  out="$(bash tools/check.sh --fast 2>&1)"; status=$?
  expect_status "the fast tier passes with a change in the Domain project" 0 "$status" "$out"
  expect_output "a change in Domain tests both test projects" "tested the test projects $_dn_apptests $_dn_domtests \(changed, or referencing a changed project\)" "$out"
  expect_output "and runs their tests" "dotnet test passed" "$out"
  git checkout -q -- src/OrderDesk.Domain/Orders/Order.cs
  printf '\n// a change\n' >> src/OrderDesk.Application/Orders/PlaceOrderHandler.cs
  out="$(bash tools/check.sh --fast 2>&1)"; status=$?
  expect_status "the fast tier passes with a change in the Application project" 0 "$status" "$out"
  expect_output "a change in Application tests only its test project" "tested the test projects $_dn_apptests \(.*left to the full tier: $_dn_domtests" "$(printf '%s' "$out" | tr '\n' ' ')"
  git checkout -q -- src/OrderDesk.Application/Orders/PlaceOrderHandler.cs
else
  echo ".NET: skipped (no .NET SDK on this machine)"
fi

finish
