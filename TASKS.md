# Tasks

This is SaaSAllTheThings' own work queue, for developing the framework itself. It is fed by [Director-Driven Development](https://github.com/Freakling/Director-Driven-Development)'s orchestrator through pull requests. `project/TASKS.md` is a different file: the template shipped to adopters, which never receives these items.

Item format: `framework/.satt/tasks.md`. Queue order is priority; reorder by moving items.

**Next IDs:** T72 · B36 · R1

## Queue

### T71 · The setup check warns when a slow local model has too little time to summarise a long conversation · done · S · agent
- Depends on: -
- Touches: framework/.openclaw/openclaw.mjs, framework/.openclaw/doctor.mjs, framework/.openclaw/setup.mjs, tests/openclaw-scripts.mjs, ONBOARDING.md, CHANGELOG.md, TASKS.md
- Done when: when a model the project's agents use is served on the user's own computer or network and OpenClaw's time limit for summarising is at its default or lower, the doctor warns that a long conversation can stop without a message, and names the setting and a higher value (test) · onboarding offers to raise it, shows the change first and makes it only on the user's yes (test) · a model in the cloud, or a limit already raised, gives no warning (test) · the selftest passes (check)
- PRD: (none)
- Source: Director-Driven-Development T417

### B35 · An approval typed in OpenClaw's own chat page is never recorded · done · S · agent · high
- Touches: framework/.openclaw/plugin/core.js, tests/openclaw-plugin.mjs, CHANGELOG.md, TASKS.md
- Repro: in OpenClaw's own chat page, have the project's agent register a record summary and type `ok S<n>` → expected: the approval is recorded, as `design.md` says / actual: the summary stays registered and nobody is told why, because the plugin asks for a sender and OpenClaw names none for its own chat page, only the device it has checked
- PRD: (none)
- Source: Director-Driven-Development B126

### B34 · A builder in OpenClaw can be cut off by a time limit · done · XS · agent · med
- Touches: framework/.satt/procedures/next-task.md, framework/.openclaw/plugin/core.js, tests/openclaw-plugin.mjs, CHANGELOG.md, TASKS.md
- Repro: in OpenClaw, let the project's agent start a builder for an item whose commands wait for the human's answer → expected: the builder works until it reports / actual: neither the procedure nor the plugin names a time limit, so the agent picks one, the waiting counts, and the builder is stopped with half-written files and no report
- PRD: none
- Stories: none
- Source: Director-Driven-Development B125

### B33 · In OpenClaw on Windows, the agents are taught commands that OpenClaw refuses · done · S · agent · high
- Touches: framework/.openclaw/plugin/core.js, framework/.claude/hooks/guard-commands.sh, tests/openclaw-plugin.mjs, CHANGELOG.md, TASKS.md
- Repro: on Windows, let the project's agent in OpenClaw commit with `git commit -m 'fix: the change (T5)'`, or run `cd <the project>; ls tests; ls tools` → expected: the agent is told forms that OpenClaw accepts, and a refusal names a command that works / actual: the plugin teaches single quotes, which OpenClaw refuses around round brackets, its hint names both commands joined with `;`, and the guard suggests a heredoc. OpenClaw refuses all three, and the agent tries one form after another until its context is full
- PRD: none
- Stories: none
- Source: Director-Driven-Development B124

### B32 · The project's skills aren't in the menu OpenClaw opens at `/` · done · S · agent · med
- Touches: framework/.openclaw/setup.mjs, framework/.openclaw/doctor.mjs, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: after onboarding, open a chat with the project's agent in OpenClaw and type `/des` → expected: `/design` and the project's other skills are offered, for this agent only / actual: only OpenClaw's own are, because the menu lists the skills of the agent's workspace, and the project's are in `.agents/skills`
- PRD: none
- Stories: none
- Source: Director-Driven-Development B123

### B31 · The model test always fails when an OpenClaw agent starts it · done · S · agent · high
- Touches: framework/.openclaw/qualify.mjs, framework/.openclaw/doctor.mjs, ONBOARDING.md, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: on Windows, let an OpenClaw agent run `node .openclaw/doctor.mjs --models` → expected: each session that answered is judged, also when OpenClaw can't clean up after it, and when none can be judged the doctor says to run the test in a terminal / actual: "the test couldn't run: Agent exec cleanup failed: Agent runtime cleanup did not settle", though the model had answered
- PRD: none
- Stories: none
- Source: Director-Driven-Development B122

### B30 · Onboarding doesn't check git's name and email before the first commit · done · XS · agent · low
- Touches: ONBOARDING.md, CHANGELOG.md, TASKS.md
- Repro: run onboarding as a user without a git name and email, such as OpenClaw's own Windows account → expected: onboarding asks for them before it proposes the install commit / actual: the approved commit fails with "Author identity unknown", and the human is asked after they said yes
- PRD: none
- Stories: none
- Source: Director-Driven-Development B121

### B29 · The OpenClaw setup doesn't give the four agents the model the human chose · done · S · agent · med
- Touches: framework/.openclaw/setup.mjs, ONBOARDING.md, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: follow onboarding's OpenClaw section and choose a model that isn't OpenClaw's default → expected: setup sets it on the four agents / actual: only the Model sizing block in AGENTS.md is written, and the agents keep OpenClaw's default model
- PRD: none
- Stories: none
- Source: Director-Driven-Development B120

### B28 · Onboarding turns the human's general OpenClaw agent into the project's agent · done · XS · agent · med
- Touches: framework/.openclaw/setup.mjs, ONBOARDING.md, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: run onboarding from OpenClaw's `main` agent, which the human also uses for other things → expected: it proposes a new id, such as the project's name, and no other agent changes / actual: it proposes `main`, and setup would tie that agent to the project's folder and turn off its memory search
- PRD: none
- Stories: none
- Source: Director-Driven-Development B119

### B27 · The four OpenClaw agents have no display name, so OpenClaw shows them all as "Assistant" · done · S · agent · med
- Touches: framework/.openclaw/setup.mjs, framework/.openclaw/doctor.mjs, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: run `node .openclaw/setup.mjs --agent shop --apply` and open OpenClaw's agent menu → expected: the first has the project's name and the other three also their role, such as "Shop Builder", and a name the human gave stays / actual: four agents called "Assistant", because setup sets no `identity.name`
- PRD: none
- Stories: none
- Source: Director-Driven-Development B118

### B26 · The OpenClaw doctor doesn't see a `contextTokens` limit below the model's context window · done · S · agent · med
- Touches: framework/.openclaw/doctor.mjs, ONBOARDING.md, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: in OpenClaw, give a model `contextWindow` 102400 and `contextTokens` 49152, and run the doctor → expected: it says that OpenClaw stops at the lower number / actual: it compares only `contextWindow`, and the conversation is summarised far too early
- PRD: none
- Stories: none
- Source: Director-Driven-Development B117

### B25 · A few rare commands still get past the command guard · done · S · agent · low
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: give the guard `cd nowhere; rm -rf .` in the project's folder, `f() (rm notes.md); cd director; f`, or a force push as the text of an alias or piped into `xargs -0 bash -c` or `coproc bash` → expected: refused / actual: they pass; `gh api repos/a/b/merges` with a base and a head, and the GraphQL `mergeBranch` → expected: asked / actual: they pass
- PRD: none
- Stories: none
- Source: Director-Driven-Development B113

### B24 · The command guard refuses a plain push in a repository with many branches · done · S · agent · med
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: in a repository with 2000 branches, give the guard `git push origin topic a b c d` → expected: it passes, in well under a second / actual: after 6 to 8 seconds it's refused as too long to read in time
- PRD: none
- Stories: none
- Source: Director-Driven-Development B116

### B23 · Onboarding tells an OpenClaw agent to run a setup command its own guard refuses · done · XS · agent · low
- Touches: ONBOARDING.md, CHANGELOG.md, TASKS.md
- Repro: in a project whose OpenClaw plugin is installed, upgrade from an OpenClaw agent and follow ONBOARDING.md to the Apply step → expected: the agent asks the human to run `node .openclaw/setup.mjs --agent <id> --apply` / actual: the step told the agent to run it, and the plugin refuses it
- PRD: none
- Stories: none
- Source: Director-Driven-Development B114

### B22 · The doctor's model test crashes when Windows still holds its temporary folder · done · S · agent · med
- Touches: framework/.openclaw/openclaw.mjs, framework/.openclaw/qualify.mjs, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: on Windows, run `node .openclaw/doctor.mjs --model <model>` and let a session hang until the time limit → expected: it counts as a missed try and the test goes on / actual: the test stopped with `EPERM, Permission denied` and gave no result
- PRD: none
- Stories: none
- Source: Director-Driven-Development B115

### T70 · Merging a pull request asks first · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.satt/rules.md, README.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: `gh pr merge`, and the same through `gh api`, ask the human first, as a push to main does (test) · reading a pull request doesn't ask (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T382

### B21 · A push that names many branches can be refused as too long on a busy machine · done · S · agent · low
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: with the machine busy, give the guard a `git push` with nine words → expected: judged as quickly as a push with two / actual: it started git twice per word in each of three readings, which can pass the guard's 6 seconds
- PRD: none
- Stories: none
- Source: Director-Driven-Development B102

### B20 · A commit message that puts a reader's name before a secret file's is refused · done · S · agent · low
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: give the guard `git commit -m` with a message that says "more" and then names an env file → expected: it passes, since a message reads nothing / actual: refused as a read
- PRD: none
- Stories: none
- Source: Director-Driven-Development B105

### B19 · Rarer ways to run printed text or a moved folder get past the command guard · done · S · agent · low
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: give the guard `bash <(echo '...')`, `echo '...' > >(bash)`, `echo '...' | bash -c 'bash'` or `f() { echo '...'; }; f | bash` with a force push as the text, or `f() { rm notes.md; }; cd director; f` → expected: refused / actual: they passed
- PRD: none
- Stories: none
- Source: Director-Driven-Development B107

### B18 · After a cd to a folder that doesn't exist, the command guard loses track of the folder · done · S · agent · low
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: with no `director/art`, give the guard `cd director; cd art; rm a.md` → expected: refused, since the shell is still in `director/` / actual: it passed
- PRD: none
- Stories: none
- Source: Director-Driven-Development B110

### B17 · In OpenClaw on Windows, nothing tells the agent how to write the Approved line in PowerShell · done · S · agent · med
- Touches: framework/.openclaw/plugin/core.js, tests/openclaw-plugin.mjs, CHANGELOG.md, TASKS.md
- Repro: in OpenClaw on Windows, commit approved lines with the `Approved:` line quoted as in Bash → expected: the commit goes through / actual: PowerShell split the line at its inner quotes and git failed with a pathspec error
- PRD: none
- Stories: none
- Source: Director-Driven-Development B108

### B16 · In OpenClaw, agents get stuck on `cd <folder> && bash tools/check.sh` · done · S · agent · med
- Touches: framework/.openclaw/plugin/core.js, tests/openclaw-plugin.mjs, CHANGELOG.md, TASKS.md
- Repro: an OpenClaw agent in its project's folder runs `cd <that folder> && bash tools/check.sh` → expected: it is told that it is already in the folder and to run `bash tools/check.sh` alone / actual: OpenClaw answered "approval cannot safely bind this command", also when the human would have said yes
- PRD: none
- Stories: none
- Source: Director-Driven-Development B111

### B15 · In OpenClaw on Windows, running a script by its path looks like a pass · done · S · agent · med
- Touches: framework/.openclaw/plugin/core.js, tests/openclaw-plugin.mjs, CHANGELOG.md, TASKS.md
- Repro: on Windows, an OpenClaw agent runs `tools\check.sh` by its path, with no `bash` in front → expected: the call is refused, with `bash tools/check.sh` as the command to use / actual: it printed nothing and ended cleanly, which the model reported as a pass
- PRD: none
- Stories: none
- Source: Director-Driven-Development B112

### B14 · The prototype procedure doesn't say how to open a prototype's session in OpenClaw · done · S · agent · low
- Touches: framework/.satt/procedures/prototype.md, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: in OpenClaw, ask for `/prototype quick-add` and follow Start, step 4 → expected: the steps to talk to an agent in the new folder / actual: it named Claude Code only, and the plugin refuses a session started in another folder
- PRD: none
- Stories: none
- Source: Director-Driven-Development B95

### B13 · The doctor's model test runs without the programs setup saved · done · XS · agent · low
- Touches: framework/.openclaw/doctor.mjs, framework/.openclaw/qualify.mjs, tests/openclaw-scripts.mjs, CHANGELOG.md, TASKS.md
- Repro: in a terminal without Git's bash on its PATH, run `node .openclaw/doctor.mjs --models` → expected: the test agents find the programs setup saved for the project's agents / actual: they had only the terminal's PATH, so a model could fail for want of bash
- PRD: none
- Stories: none
- Source: Director-Driven-Development B106

### B12 · After an approval, the notice says no approval covers lines while they are being written · done · S · agent · low
- Touches: framework/.claude/hooks/record-watch.sh, framework/tools/records.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: approve a summary, then write only some of its lines → expected: the notice says the approval is in place and which approved lines are still missing / actual: it said that no approval of the human's covers them
- PRD: none
- Stories: none
- Source: Director-Driven-Development B109

### B11 · A command piped into a shell, and a cd in a function or a case, get past the command guard · done · M · agent · high
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, tests/openclaw-plugin.mjs, CHANGELOG.md, TASKS.md
- Repro: give the command guard `echo 'git push --force' | bash`, `f() { cd director; rm notes.md; }; f`, `case x in x) cd director; rm notes.md;; esac`, `sudo -u x git rebase main`, or the PowerShell command `(cd director); Remove-Item notes.md` → expected: refused / actual: they passed
- Found in: Director-Driven-Development B101
- PRD: none
- Stories: none
- Source: Director-Driven-Development B101

### T69 · One onboarding for Claude Code and OpenClaw, and dev deploys without a prompt when the director says so · done · M · agent
- Touches: ONBOARDING.md, README.md, install.sh, framework/.claude/hooks/guard-commands.sh, framework/tools/records.sh, framework/.githooks/pre-commit, framework/.satt/rules.md, framework/.satt/procedures/release.md, skills/saas-design-session/references/rules.md, project/tools/check.cfg, project/AGENTS.md, examples/order-desk/tools/check.cfg, tests/openclaw-plugin.mjs, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: onboarding detects the assistants, has the user confirm them, and ends when the doctor finds nothing to fix (check) · one item goes from onboarding to an approved commit in Claude Code and in OpenClaw on a throwaway project (check) · `[deploy] dev-apps` in `tools/check.cfg` lets code go to the dev function apps it names without a prompt, read from the last commit and kept by the records gate, off by default, and nothing else goes without one (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T377

### T68 · In OpenClaw: a workspace for temporary files, no memory, and programs the agents can find · done · L · agent · high
- Touches: framework/.openclaw/setup.mjs, doctor.mjs, openclaw.mjs, programs.mjs, plugin/core.js and plugin/index.js, ONBOARDING.md, README.md, PRIVACY.md, tests/openclaw-plugin.mjs, tests/openclaw-scripts.mjs, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: setup fills each project agent's workspace with short files of ours, keeps a file that is already there, and turns off OpenClaw's instruction files and memory search for these agents only (test) · the agents are told that temporary files go in their workspace and everything of the app in the project (test) · setup finds the programs the workflow and the app's stack need, such as .NET, Node and the Azure CLI, lists them with their folders, and saves the folders for these agents, keeping any already set (test) · the doctor names a program an agent can't run, the stack's toolchain as an agent finds it, a leftover first-run file and a setting that differs, each with its fix (test) · onboarding shows the user the programs and has them confirm (check) · in a real OpenClaw with default settings and only Windows' own PATH, an agent runs `bash tools/records.sh`, puts a temporary script in its workspace and leaves git status clean (check) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T387

### B10 · A long script outlasts the command guard and runs unjudged · done · M · agent · high
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: give the command guard a 17 KB `bash <<'E'` body with many `$(...)` that ends in `git push --force` → expected: refused within the hook's 10 seconds / actual: no answer after 18 s, and a hook that times out blocks nothing
- Found in: Director-Driven-Development B100
- PRD: none
- Stories: none
- Source: Director-Driven-Development B100

### B9 · A `<<E` in a commit message hides the commands after it from the command guard · done · S · agent · high
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: give the command guard `git commit -m 'see <<E'`, then the line `git push --force`, then the line `E` → expected: refused / actual: it passed as a heredoc's text
- Found in: Director-Driven-Development B99
- PRD: none
- Stories: none
- Source: Director-Driven-Development B99

### B4 · PowerShell could write an approval after a cd into the approvals' state · done · S · agent · high
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: in PowerShell, `cd .satt/state; Copy-Item x records\S1.approval` → expected: refused, as with `/` in the path / actual: it ran, since a path with a backslash was read only when the command also named `.satt\` or `state\`
- Found in: Director-Driven-Development B97
- PRD: none
- Stories: none
- Source: Director-Driven-Development B97

### B5 · The command guard misses a wrapper inside a heredoc a shell runs · done · S · agent · high
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: `bash <<'E'` with the line `bash -c 'git push --force'` → expected: refused, as the same line typed is / actual: it ran
- Found in: Director-Driven-Development B96
- PRD: none
- Stories: none
- Source: Director-Driven-Development B96

### B6 · The command guard keeps a cd made inside parentheses, and refuses a delete of `build/*/*/*` · done · S · agent · med
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: `(cd src && ls); rm director/notes.md` → expected: refused / actual: it ran, and `(cd director && ls); rm src/a` was refused. `rm build/*/*/*` → expected: it runs / actual: refused as if it named the approvals' state
- Found in: Director-Driven-Development B98
- PRD: none
- Stories: none
- Source: Director-Driven-Development B98

### B7 · The command guard misses a delete in `director/` or `.git` by a script in a wrapper after a cd, or in a heredoc · done · S · agent · low
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: `cd director && bash -c 'rm notes.md'`, and `bash <<'E'` with the line `rm director/notes.md` → expected: refused / actual: both ran, and the same for `.git`
- Found in: Director-Driven-Development B91
- PRD: none
- Stories: none
- Source: Director-Driven-Development B91

### B8 · An accepted ADR that isn't committed excuses a violation in a commit · done · S · agent · low
- Touches: framework/tools/check.sh, framework/tools/archcheck.awk, framework/.githooks/pre-commit, framework/.satt/reference/README.md, skills/saas-design-session/references/reference/README.md, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: write an accepted ADR with an `Exception:` line, leave it unstaged, and commit the code that breaks the rule → expected: the commit is refused / actual: it goes through, since the check read `adr/` from the working tree
- Found in: Director-Driven-Development B93
- PRD: none
- Stories: none
- Source: Director-Driven-Development B93

### T67 · The builder, the reviewer and the researcher are OpenClaw agents, and a doctor checks the setup and tests the model · done · M · agent
- Touches: framework/.openclaw/setup.mjs (new), framework/.openclaw/doctor.mjs (new), framework/.openclaw/qualify.mjs (new), framework/.openclaw/openclaw.mjs (new), framework/.openclaw/plugin/core.js, framework/.satt/procedures/next-task.md, framework/.satt/procedures/refresh-model-sizing.md, framework/.satt/procedures/design.md, framework/.satt/rules.md, skills/saas-design-session/references/, project/AGENTS.md, tests/openclaw-scripts.mjs (new), selftest.sh, CHANGELOG.md, TASKS.md
- Done when: setup makes the builder, the reviewer and the researcher as OpenClaw agents, and the last two can't write (test) · the doctor names each problem with its fix, the stack's toolchain included, and tests a model on this framework's own procedures; a model that fails can't change files unless the user overrides it (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T376

### T66 · The installer takes the assistants to install for, and OpenClaw gets a plugin for the rules, guards and approvals · done · L · agent
- Touches: install.sh, framework/.openclaw/plugin/ (new), framework/.claude/hooks/guard-authority.sh, framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, framework/tools/prototype.sh, tests/openclaw-plugin.mjs (new), selftest.sh, README.md, .claude/CLAUDE.md, CHANGELOG.md, TASKS.md
- Done when: `install.sh --tools` takes `claude`, `openclaw`, both or `none`, an upgrade keeps the choice, and the OpenClaw skills, guards and roles are copies of their one source (test) · in a SaaSAllTheThings project the plugin gives a session `AGENTS.md`, the rules and the skill triggers, runs the same guard scripts, a guard that can't run blocking the call and their asks becoming approval requests, and records a typed approval of the owner's only (test) · the prompts of `.claude/settings.json` for Azure commands, `git restore`, `git checkout --` and `git -c` come from the command guard, in both assistants (test) · a question to the human names every file a call changes, or the call is refused (test) · a text longer than OpenClaw passes on ends with the file and line to read on from (test) · it leaves other projects alone, those of App Director and Godot Director included (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T375

### T65 · Actions that publish ask first, and shell commands stay out of `director/` · done · M · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, framework/.satt/rules.md, skills/saas-design-session/references/rules.md, selftest.sh, README.md, CHANGELOG.md, TASKS.md
- Done when: a push to main, a tag, a GitHub release and a change of git's settings each ask the director first, and reading them or pushing another branch doesn't (test) · a shell command that writes, moves or deletes in `director/` is blocked, also for a project in Windows' temp folder, and reading there passes (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T374

### T64 · Items the assistant files are `proposed`, and the procedures write records through the approved summary · done · M · agent
- Touches: framework/.satt/rules.md, framework/.satt/tasks.md, framework/.satt/research-domain.md, framework/.satt/procedures/ (acceptance, align, architect, assess, build, design, drift-reset, feedback, integrate, next-task, prototype, prune, research, review, roadmap, security, tenant, ui-design).md, framework/.claude/agents/*.md, skills/saas-design-session/, ONBOARDING.md, README.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: an item the assistant files by itself is `proposed` and no procedure picks it, with the bugs rule and its setting (check) · every procedure that writes records from a conversation registers a summary, shows its lines and waits for the approval (check) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T373

### T63 · A commit gate for records and the director's approval · done · L · agent
- Touches: framework/tools/records.sh (new), framework/.githooks/pre-commit, framework/.githooks/commit-msg (new), framework/.claude/hooks/record-approval.sh (new), framework/.claude/hooks/record-watch.sh (new), framework/.claude/hooks/record-paths.sh (new), framework/.claude/hooks/guard-authority.sh, framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, framework/tools/setup-clone.sh, framework/.satt/rules.md, skills/saas-design-session/references/rules.md, project/tools/check.cfg, examples/order-desk/tools/check.cfg, selftest.sh, README.md, ONBOARDING.md, PRIVACY.md, CHANGELOG.md, TASKS.md
- Done when: a commit that changes the PRD, the decisions, an ADR, a confirmed user story, or an item's status or outcomes is refused unless the director approved a summary with exactly those lines (test) · only a message that is nothing but an approval word, or the question dialog's Approve option, records an approval, and any other message withdraws one that isn't committed yet (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T372

### T62 · A push of main from a prototype's worktree is refused, not left unchecked · done · S · agent
- Touches: framework/.githooks/pre-push, framework/tools/prototype.sh, framework/.satt/procedures/prototype.md, README.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: a push that sends commits from a prototype's checkout is refused with the reason and the way out, nothing reaches the remote and no check runs, for main and for a push of documentation only, while a push that only deletes a ref goes through and a checkout that isn't a prototype behaves as before (test) · the header of `prototype.sh`, the "Nothing is pushed or merged" rule of the prototype procedure and the pre-push row of the README say so (check) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B76

### T61 · The Stop hook stops waiting for a running check at the fast tier's limit · done · M · agent
- Touches: framework/tools/check.sh, framework/.claude/hooks/stop-check.sh, framework/.satt/rules.md, skills/saas-design-session/references/rules.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: a check that waits for another one stops waiting after the seconds in `CHECK_WAIT` (or the limit of the tier it names), prints a `check: busy:` line naming the run it waited for, and exits 3 without starting a second check (test) · the Stop hook asks with `CHECK_WAIT=fast` and lets the turn end on that line (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T347

### T60 · A push that changes only documentation runs no check · done · M · agent
- Touches: framework/.githooks/pre-push, framework/tools/setup-clone.sh, framework/.satt/rules.md, skills/saas-design-session/references/rules.md, README.md, ONBOARDING.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: the pre-push hook runs no check for a push whose commits change only paths the check doesn't count (Markdown outside `adr/` and outside `[tests] full-when`, asked of `bash tools/check.sh --unignored`), so a clone without the backend's toolchain can push documentation; every other push, and every push whose changes the hook can't read, runs the full tier as before (test) · `rules.md` › Running the check and the comment in `tools/setup-clone.sh` say so (check) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T346

### T59 · A file whose name git quotes is counted in the check's fingerprint · done · S · agent
- Touches: framework/tools/check.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: a counted file whose name holds a DEL character, a double quote or a backslash, or starts with a double quote, is in the fingerprint, so a change to it makes `--if-changed` run instead of reusing the last pass (test) · a project without such a name keeps its fingerprint's value (check) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B75

### T58 · A check that waited for the lock compares with the files it checks, not those from before the wait · done · S · agent
- Touches: framework/tools/check.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: a run that waited for another check takes the fingerprint again once it holds the lock, so its reuse and its end-of-run comparison speak of the files it checks: a run that waited after an edit doesn't reuse a pass recorded before it, and an edit during the wait records no "files changed while the check ran" (test) · a run that didn't wait takes no extra fingerprint, and `--architecture` is unchanged (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B74

### T57 · The self-test's `put` helper makes a file, not a folder, from a name without a slash · done · XS · agent
- Touches: selftest.sh, TASKS.md
- Done when: `put notes.txt x` in a scratch folder makes a file `notes.txt` holding `x`, and `put sub/a.txt y` still makes the folder `sub` first (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B73

### T56 · An interrupted side-by-side check stops its steps' commands too, without pkill · done · S · agent
- Touches: framework/tools/check.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: an interrupted side-by-side run stops each step's shell and the commands under it, their children through `timeout` where it runs, by walking the process tree with `ps` and not with `pkill`, so a command the step started, such as `sleep`, doesn't run on; the lock is still freed and the run still exits 130 (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B72

### T55 · The .NET build runs under the check's time limit · done · S · agent
- Touches: framework/tools/stacks/dotnet.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: the .NET stack runs `dotnet build` as a command under the tier's time limit, as it runs `dotnet test`, with a budget of its own, so a build that hangs is stopped at the limit and the check exits 3 without running a test, and a build within the limit passes as before (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B71

### T54 · The .NET fast tier tests the changed projects and the projects that reference them · done · M · agent
- Depends on: T53
- Touches: framework/tools/stacks/dotnet.sh, framework/tools/stacks/python.sh, framework/tools/stacks/typescript.sh, framework/.satt/reference/stacks.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: in the fast tier the .NET stack builds the whole target and runs `dotnet test` only for the test projects that changed or that reference a changed project, directly or through other projects, read from their `ProjectReference` entries; a changed file outside every project runs every test project, and the run names the test projects it ran and the ones it left to the full tier (test) · the Python stack runs whole in both tiers and the check says so (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T343

### T53 · The TypeScript fast tier tests the changed packages and the packages that depend on them · done · M · agent
- Depends on: T51
- Touches: framework/tools/stacks/typescript.sh, framework/tools/check.sh, framework/.satt/reference/stacks.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: in the fast tier of an app with npm workspaces, the TypeScript stack tests only the changed packages and the packages that depend on them, by the dependencies their `package.json` files declare: through each such package's own `test` script, or through a root `test:fast` script that gets their folders in `CHECK_PACKAGES`; with neither, the root `test` runs whole and the check says so (test) · typecheck, lint and build cover the whole project as before, a changed backend file outside every package runs the whole `test`, and the run names the packages it tested and the ones it left to the full tier (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T342

### T52 · The hooks and the procedures pick the check's tier · done · L · agent
- Depends on: T51
- Touches: framework/.githooks/pre-commit, framework/.githooks/pre-push, framework/.claude/hooks/stop-check.sh, framework/tools/check.sh, framework/tools/setup-clone.sh, framework/.satt/rules.md, framework/.satt/procedures/build.md, framework/.satt/procedures/next-task.md, framework/.satt/procedures/release.md, skills/saas-design-session/references/rules.md, README.md, ONBOARDING.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: the pre-commit hook runs the full tier when `--due` says so and the fast tier otherwise, says which and why, and reuses a builder's pass of the same files; the pre-push hook runs the full tier unless a full pass of the same files stands; the Stop hook runs the fast tier (as the full tier where the change needs it); after a commit that carried a full-tier path, the next commit gets the fast tier; the hooks ask `bash tools/check.sh --unignored` which changed paths count, so a Markdown `[tests] full-when` path runs the check (test) · `rules.md` › Done and Running the check say which tier runs where: the fast tier for a build, a commit and the turn end; the full tier when it's due, before a push, at the end of a run of several items, where a failure becomes a bug item, and for a release, which never takes a fast pass (check) · `build.md` verifies with the fast tier, `next-task.md` asks `--due` before a commit and runs a due full check in the background first, and the CHANGELOG has Upgrade steps for an app's `tools/check.cfg` and `tools/check.local.sh` (check) · a check without `tools/cfg.sh` says so and exits 3 (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T341

### T51 · A fast tier for the check, selected by area · done · L · agent
- Depends on: T50
- Touches: framework/tools/check.sh, framework/tools/cfg.sh, framework/tools/archcheck.awk, project/tools/check.cfg, framework/.satt/rules.md, examples/order-desk/tools/check.cfg, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: `bash tools/check.sh --fast` runs the architecture rules and the secrets scan over the whole project, then only the steps the change from HEAD touches: the Bicep compile for a change under `infra/`, the backend stack unless every changed path is under `infra/`, in the `client` layer or documentation, and `tools/check.local.sh` with `CHECK_TIER=fast` and the changed paths in `CHECK_CHANGED`; `bash tools/check.sh` with no argument still runs everything (test) · a change to a dependency or its lockfile, a toolchain setting, a file under `tools/` or a `[tests] full-when` path runs as the full tier and says so (test) · a recorded result names its tier, a fast pass never stands for a full one, `--if-changed` reuses a pass of the same files and tier, and `bash tools/check.sh --due` says whether the full tier is due and why: no full pass recorded, `[tests] full-every` commits since the last one, or such a path changed (test) · each tier has its own time limit, and exit codes 0, 1 and 3 and the secrets scan on every commit are unchanged (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T340

### T50 · The check runs its backend, Bicep and project steps side by side · done · M · agent
- Touches: framework/tools/check.sh, framework/tools/cfg.sh, project/tools/check.cfg, framework/.satt/rules.md, ONBOARDING.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: with the setting on, `bash tools/check.sh` runs the backend stack, the Bicep compile and `tools/check.local.sh` at the same time once the architecture step is done, each under its own time limit with its own log, prints each step's lines together in the order of a serial run, and exits 0, 1 or 3 as a serial run of the same files would (test) · the setting is a key in `tools/check.cfg`: the seed turns it on, an app without the key runs the steps in order as before, and the CHANGELOG's Upgrade steps say when to turn it on (test) · every run ends with each step's seconds and the total (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T339

### B3 · Staging a new file changes the check's fingerprint · done · S · agent · med
- Touches: framework/tools/check.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Repro: in an app with a committed `src/a.cs` and a new, untracked `src/b.cs`, run `bash tools/check.sh --fingerprint`, then `git add src/b.cs` and run it again → expected: the same hash, since no file's content changed / actual: a different hash, because `fingerprint()` hashes the paths in the order `git ls-files -c -o --exclude-standard` prints them, untracked files first, so `--if-changed` misses and the pre-commit hook runs the whole check again
- Found in: Director-Driven-Development B70 (the review of App-Director's fast check tier)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B70

### T49 · The check workflow template pins every action by commit · done · S · agent
- Touches: framework/.satt/templates/check-workflow.yml, framework/.satt/reference/owasp.md, skills/saas-design-session/references/reference/owasp.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: every `uses:` in the template is a full commit SHA with its version in a trailing comment, each SHA read from the action's own repository (check) · the A08 check in `owasp.md` says pinned by commit and the bundled copy matches it (check) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T317

### T48 · The guard reads a quoted or backslash path to git or a shell as it reads the bare name · done · M · agent
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: `"C:\Program Files\Git\bin\git.exe" -c core.pager=calc log` and `--upload-pack` with a quoted git path, and `"C:\Program Files\Git\bin\bash.exe" -c "git push --force"` and `C:\Git\bin\bash.exe -c ...`, are blocked as the bare names are, with their cases (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T294

### T47 · A heredoc's delimiter isn't read as a Python with nothing to run · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: a heredoc that ends in a line named `PY` or `python` passes, whether a script or another interpreter reads it, and a bare `python3` after a heredoc with another delimiter is still blocked (test) · the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B66

### T46 · The guard blocks a Python with nothing to run · done · M · agent
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: the guard blocks `python3 -`, `python`, `py -3` and the like with no script, no `-c`, no `-m` and nothing fed to it, bare, behind a path, a quote or a wrapper, in a chain, with a time limit or a redirect (test) · `python3 - < x.py`, a pipe into it, a script file, `--version` and `command -v python3` pass (test) · a command between two quoted strings (`echo "a"; sleep 999; echo "b"`) reaches the hang rules (test)
- PRD: none
- Stories: none
- Source: Director-Driven-Development B66

### T45 · A session reports processes that outlived the shell that started them · done · M · agent
- Touches: framework/.claude/hooks/orphan-report.sh (new), framework/.claude/settings.json, PRIVACY.md, README.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: a new SessionStart hook, `orphan-report.sh`, added to the `startup|resume` entry of `.claude/settings.json` that already runs the release check, with a 10 second timeout, reads the process list and prints one line of JSON with a `systemMessage` for the human and an `additionalContext` for Claude (`Processes that outlived the shell that started them (parent gone, over an hour old): pid 35660 python3.13 (14 h), pid 25748 node (2 d). They may be left over from an ended session. Stopping them is your call.`, with the instruction to tell the human once, in the first reply, and not to stop them unless the human asks) only when a process is listed (check) · the list is PowerShell's `Get-CimInstance Win32_Process` on Windows (`uname -s` is `MINGW*`, `MSYS*` or `CYGWIN*`), under `timeout 8` when `timeout` exists, and `ps -A -o pid=,ppid=,etime=,comm=` elsewhere, with `etime`'s `[[dd-]hh:]mm:ss` read into seconds and `comm` cut to its base name; an orphan is named `python`, `python3`, `python3.<n>`, `pythonw`, `py`, `node`, `bash`, `sh`, `godot*` or `chrome-headless-shell` (any case, `.exe` dropped), an hour old or more, with a parent that is gone (a ppid of 0 or 1, no row with that id, or a parent row younger than the process); the oldest ten are listed, oldest first, ages as `<n> h` up to 48 hours and `<n> d` after, and `, and <n> more` ends a longer list; whatever comes from the list is reduced to `[A-Za-z0-9._-]` (check) · the hook only reads: it never stops, signals or changes a process and writes no file, `SATT_ORPHAN_REPORT=0` exits at once, a failed, timed out or missing process tool prints nothing, every path ends in exit 0, a healthy session prints nothing, and the check, the git hooks and the Stop hook don't run it (check) · `PRIVACY.md` says the hook reads the names, ids and ages of the processes on the machine, stores nothing and sends nothing, and how to turn it off, with "Only your app's repository" no longer claimed, and the README's hooks list names it (check) · the selftest runs the hook against stub `uname`, `ps`, `powershell.exe` and `timeout`, with a case for an hour-old `python3.13.exe` with a dead parent, a live parent, 59 minutes, a younger parent row, names that are and aren't listed, eleven orphans printing ten and `and 1 more`, odd characters in a name, the three `etime` shapes, the off switch, a failed, timed out or missing tool, and a stub `kill`, `taskkill` and `pkill` that are never called, plus the wiring and the install, and passes (check) · the entry sits under the 0.16.0 heading, with upgrade steps
- PRD: none
- Stories: none
- Source: Director-Driven-Development T310

### T44 · A session says when the project is behind the latest release · done · M · agent
- Touches: framework/.claude/hooks/release-check.sh (new), framework/.claude/settings.json, PRIVACY.md, README.md, selftest.sh, CHANGELOG.md, TASKS.md
- Done when: a new SessionStart hook, `release-check.sh`, wired in `.claude/settings.json` with the matcher `startup|resume` and a 10 second timeout, compares the version on the first line of `.satt/manifest` (without any ` + unreleased ...` tail) with the highest `v<major>.<minor>.<patch>` tag of `https://github.com/Freakling/SaaSAllTheThings.git`, compared field by field as numbers, and prints one line of JSON with a `systemMessage` for the human and an `additionalContext` for Claude (`SaaSAllTheThings <installed> is installed, and the latest release is <latest>. Ask the agent to upgrade it when it suits you.`, with the instruction to tell the human once, in the first reply) only when the latest is above the installed version (check) · the tag list is read with `GIT_TERMINAL_PROMPT=0 git ls-remote --tags --refs`, under `timeout 5` when `timeout` exists, at most once a day: the version found last is kept in `.satt/state/latest-release`, looked up again only when the file is missing or a day old, and a failed lookup keeps the old value and touches the file (creating it empty), so an offline machine pays for one try a day; tags of any other shape are ignored (check) · `SATT_RELEASE_CHECK=0`, no `.satt/manifest` and no version line exit at once, every path ends in exit 0, a healthy session prints nothing, and the check, the git hooks and the Stop hook don't run it, so a warning never fails `tools/check.sh` (check) · `PRIVACY.md` says the framework sends nothing apart from the release check, with a Release check paragraph that says what is read, that no project data is sent and how to turn it off, and the README's privacy line agrees (check) · the selftest runs the hook against stub `git` and `timeout` with a case for behind, 1.9.0 against 1.14.0 and the reverse, equal and newer, an unreleased install, a fresh cache, a day-old cache, a failed or timed out git, no git, no timeout, other tags, the switch, a missing manifest, the wiring and the install, and passes (check) · the entry sits under the 0.16.0 heading, with upgrade steps
- PRD: none
- Stories: none
- Source: Director-Driven-Development T308

### T43 · The guard blocks any Python that reads its script from a heredoc · done · M · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.satt/rules.md, skills/saas-design-session/references/ (`bash bundle.sh`), selftest.sh, CHANGELOG.md, TASKS.md
- Done when: the guard blocks a Python interpreter (`python`, `python3`, `python3.13`, `pythonw`, `py`, with or without `.exe`, bare or behind a path with `/` or `\`, quoted or not) that reads its script from a heredoc or a here-string, whatever the body, in place of the empty-body check: with `-` or without it, with options before it (`-u`, `-X utf8`, `py -3`), in each heredoc form (`<<E`, `<<'E'`, `<<"E"`, `<<\E`, `<<-E`), behind a wrapper or in a chain (`timeout 60`, `env X=1`, `cd x &&`, `2>/dev/null || true`), piped in from a heredoc (`cat <<'E' | python -`) or, in PowerShell, from a here-string (`@'` ... `'@ | python -`), split by a continuation, inside a heredoc body a shell runs, and as the first half of the node fallback form (`python3 - <<'E' 2>/dev/null || node -e "` on a line, its string closed on the next, then `E`), in the Bash and the PowerShell tool, with a message that names python and says what to do (check) · a script file fed data from a heredoc (`python tool.py <<'E'`), `python -c`, `python -m`, `python3 --version` and a message that names the form (a commit's or tag's body, `gh pr create --body-file - <<'E'`, an `echo` or `grep` of the text, a `cat > notes.md <<'E'` body that isn't run) still pass (check) · `rules.md` › Commands that may run long says never to feed Python its script from a heredoc, to put it in a file, and to probe with `python3 --version`, in place of the empty heredoc probe, and the `saas-design-session` copy is rewritten by `bash bundle.sh` (check) · the guard's own comments describe no empty-heredoc rule, a 30 KB body is still judged in the guard's timed case, the selftest has a case for each blocked and each allowed form above in both tools, with the cases that expected a Python heredoc with a body to pass now expecting a block, and passes (check) · the entry sits under the 0.16.0 heading
- PRD: none
- Stories: none
- Source: Director-Driven-Development T309

### T42 · Subagents write no shell heredocs, and the background commands they leave are stopped · done · M · agent
- Touches: framework/.satt/rules.md, framework/.satt/procedures/build.md, research.md, review.md and next-task.md, framework/.claude/agents/builder.md, researcher.md and reviewer.md, skills/saas-design-session/references/ (`bash bundle.sh`), CHANGELOG.md, TASKS.md
- Done when: `rules.md` › Doing the work has a Shell commands bullet: files are written with the file tools, never with a shell heredoc or an `echo` or `printf` redirect of multi-line content; a multi-line script goes in a file first; every shell call is one short command, and the only long runs are the check, a build and a host start, each with an explicit long timeout; a command moved to the background is stopped before a report or the end of a turn (check) · `build.md` says it before step 1, has a step 7 before Report that stops a command moved to the background and never reports while one is alive, and a `Background:` line in the report (check) · `research.md` › Core procedure and `review.md` say it in one sentence each (check) · `next-task.md` › 3. Build stops what a subagent left in the background before it deletes `.satt/state/building` and moves on, tool-neutral, with its In Claude Code bullet naming TaskStop, and Review and Research items point to it (check) · `builder.md`, `researcher.md` and `reviewer.md` each carry one line with the rule, and their tools lists are unchanged (check) · the entry sits under the 0.16.0 heading, and the selftest passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T305

### T41 · The Stop hook runs the check only for the session that changed the code · done · M · agent
- Touches: framework/.claude/hooks/stop-check.sh, framework/.claude/hooks/session-touched.sh (new), framework/.claude/settings.json, framework/.satt/rules.md, README.md, selftest.sh, CHANGELOG.md
- Done when: the Stop hook runs the project check only when this session itself wrote or edited a source file (any file but `*.md`, with `adr/` counting as source, the hook's present rule) since its last passing check: a new PostToolUse hook, `session-touched.sh`, on Edit, Write, MultiEdit and NotebookEdit records the paths the tool touched in `.satt/state/sessions/<session_id>.touched` (the hook input's `session_id`), and for Bash and PowerShell a PreToolUse snapshot of `git status --porcelain --untracked-files=all` and the same hook after the command record the source files that are new in the list or modified since (one `find -newer` for all of them); a session that touched only docs (`*.md` outside `adr/`, product/, TASKS.md) never triggers the check; the builder marker, the fingerprint (the same failure isn't reported twice), `SATT_STOP_CHECK=0`, the prototype exit and the exit 0 when tools/check.sh is missing keep working; no or a malformed `session_id` behaves as before; the session's record is removed when the check passes, and records older than a day are ignored and deleted (check) · in a design session that edits only Markdown while another session has uncommitted a source file in the same folder, the Stop hook exits at once without running the check, tested with scripted hook input; a session that edits a source file still gets the check and is blocked once on failure; a Bash command that creates a source file is recorded; a passing check removes the record; a record older than a day is ignored; no session_id behaves as before; settings.json wires the hook; both hooks use no bash 4 form or GNU-only flag; the selftest passes (check) · the entry sits under the Unreleased heading, with upgrade steps
- PRD: none
- Stories: none
- Source: Director-Driven-Development T297

### T40 · The guard reads a command's name written as a path, so a quoted or backslash path can't hide git, az or a Remove-Az cmdlet · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md
- Done when: the guard blocks `"C:\Program Files\Git\bin\git.exe" push --force`, `& "C:\Program Files\Git\cmd\git.exe" push --force`, `& 'C:\Program Files\Az\Remove-AzResourceGroup' -Name rg`, `"C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin\az.cmd" group delete -n rg` and `C:\bin\az.cmd group delete -n rg` in the Bash and the PowerShell tool, as it blocks the bare names: a quoted command name with a space, and a backslash path, is read as its last part without .exe, .cmd or .bat, in any case, when it is the first word of a segment (after NAME=value or a wrapper) or the word after a PowerShell & or . call operator; `git commit -m "... C:\Program Files\Git\bin\git.exe push --force ..."`, `echo "C:\Program Files\Az"`, `& 'C:\Program Files\Git\bin\git.exe' status` and `"C:\Program Files\Git\bin\git.exe" log -1` still pass; the selftest covers each in both tools (check) and passes (check) · the entry sits under the Unreleased heading
- PRD: none
- Stories: none
- Source: Director-Driven-Development T290

### T39 · The guard reads a wait loop to its own done, a fractional pause, empty view flags, a 30 KB body in time, and a message's names as text · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md
- Done when: the hang check ends an until or while loop at the done that closes it as a command, with a nested loop's do and done counted (`until [ -f done ]; do sleep 5; done` and `while true; do for f in a b; do :; done; sleep 5; done` are blocked); a pause with a fraction is judged as its whole part is (`sleep 600.5`, `Start-Sleep -Seconds 600.5`); the view flags and the arrays they're read from start empty, so an exported vhang=1 skips no git rule; the checks over the command's text skip the bodies nothing runs (a cat or tee body, a commit's or gh message, a PowerShell here-string), so a 30 KB heredoc and here-string are judged in under 5 seconds, timed in each shell by the selftest; the credential-print rules read the text without a commit's or gh message, so `git commit -q -m "... gh auth token ..."` passes and `gh auth token` still blocks; the selftest covers each (check) and passes (check) · the entry sits under the Unreleased heading
- PRD: none
- Stories: none
- Source: Director-Driven-Development T288

### T38 · The Azure delete rule covers the Az PowerShell module's Remove-Az cmdlets · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, selftest.sh, CHANGELOG.md
- Done when: the guard blocks each `Remove-Az*` cmdlet (`Remove-AzResourceGroup`, `Remove-AzResource` and the rest) in any case, after a module or a path (`Az.Resources\Remove-AzResourceGroup`), through every reading the `az ... delete` rule takes (as written, joined after a continuation, after a comment, inside a substitution, a `powershell -Command` or `pwsh -c` script, `Invoke-Expression` in PowerShell, a heredoc body a shell runs), in the Bash and the PowerShell tool, and passes the `Get-Az` reads and a commit's or tag's `-m` value or a heredoc body that names one and runs nothing; `framework/.claude/settings.json` denies `PowerShell(Remove-Az*)` next to `PowerShell(az group delete *)`; the selftest covers each and checks the settings rule (check) and passes (check) · the entry sits under the Unreleased heading
- PRD: none
- Stories: none
- Source: Director-Driven-Development T286

### T37 · Nothing is written until the director approves a summary of it · done · L · agent
- Touches: framework/.satt/rules.md, framework/.satt/procedures/design.md, framework/.satt/procedures/research.md, framework/.satt/procedures/next-task.md, framework/.satt/procedures/drift-reset.md, framework/.satt/procedures/ui-design.md, framework/.satt/procedures/acceptance.md, framework/.satt/procedures/feedback.md, framework/.satt/procedures/architect.md, framework/.satt/procedures/integrate.md, framework/.satt/procedures/assess.md, framework/.satt/procedures/align.md, framework/.satt/procedures/roadmap.md, framework/.satt/workshops/README.md, framework/.claude/skills/design/SKILL.md, framework/validation/README.md, skills/saas-design-session/SKILL.md (and its references/, from bundle.sh), ONBOARDING.md, README.md, examples/scenarios.md, selftest.sh, CHANGELOG.md
- Done when: `rules.md` › Who decides has the bullet that nothing is written without the human's explicit approval, right after the product-call bullet, and its ADR bullet says an ADR is accepted only by the director's approval of the summary that lists it, keeping the hook's confirmation of `Status: accepted`; `design.md` holds an answer in the conversation instead of recording a part, has a Summary and approval section between For each question and Record each decision in one change (with each ADR and the status it will be written with), and its Finish writes and commits what the approved summary lists; the stories validation and the prototype harvest (with each ADR's status) summarise before they write; `research.md` holds the note and its `R<n>` item until the summary is approved, in a session and in a standalone `/research`; `next-task.md` › Report `blocked` records a product decision only after the summary is approved, and `blocked: architecture` points to `architect.md` › Summary and approval; `architect.md` writes the ADR, its exceptions, the TASKS.md items, the AGENTS.md lines and the compliance mapping rows only after that summary; `integrate.md` holds each round's answers and fills `contract.md` after its summary; `assess.md` › Process workshop notes, `acceptance.md` and `feedback.md` (whose bugs no longer become items "straight away") summarise before the first record; `drift-reset.md` shows one summary with the decisions, the design diff with `prd-before.md`, and the rebuild plan's items before anything but the analysis files is written, commits it as one change, and the postmortem's chosen checks and items likewise; `ui-design.md` process records once the director approves a summary of the spec, the decision lines, the open questions and the item; `align.md` lists its mechanical fixes in the summary, and they join a session's summary or, during onboarding, are approved at its step 10; `roadmap.md` writes the Milestones rows and the stage's items after a summary, which during onboarding joins onboarding's; a one-to-one design session writes its notes after the approved summary, and in a live group workshop the read-back is the summary the room approves (`workshops/README.md`, the `saas-design-session` skill); `ONBOARDING.md` writes the stack's records, ADR-1 accepted by the approval of their summary, and the content's records, the roadmap's included, after the summary at the end of its section; the design skill's description mentions the approval; `selftest.sh` checks the bullet, the ADR sentence, the section and each pointer, and the selftest passes (check) · the entry sits under the Unreleased heading
- PRD: none
- Stories: none
- Source: Director-Driven-Development T281

### T36 · The guard and the deny rules reach the PowerShell tool, and a continuation, a tab or a PowerShell read can't hide from it · done · M · agent
- Touches: framework/.claude/settings.json, framework/.claude/hooks/guard-commands.sh, selftest.sh, CHANGELOG.md
- Done when: the guard hook's matcher names `Bash|Monitor|PowerShell` and every Bash deny and ask rule in `framework/.claude/settings.json` has a `PowerShell(...)` twin, with no PowerShell allow rule; the guard closes the gaps Director-Driven-Development closed in its B25, B27 to B40, B42 to B52, B55 and B60 (a line continuation, a tab, PowerShell's readers and backtick, comments, command substitutions, variables, shell wrappers, wait loops, heredoc bodies, git configuration and program flags, a quoted or capitalised name, Invoke-Expression), including the readings of a continued command (as written, as joined, and joined from each line after a comment), and reads SaaSAllTheThings' own rules (deleting Azure resources, a complete-mode deployment, a Key Vault secret read, a client secret, a prototype that never deploys) the same way; every case is in the selftest, run in parallel batches; the hook uses no bash 4 form (case conversion, a negative substring offset, a quoted replacement string) and starts no other process; the selftest passes (check) · the entry sits under the Unreleased heading
- PRD: none
- Stories: none
- Source: Director-Driven-Development T277

### T35 · A quoted no-verify and a gate edit can't get a commit past the hooks · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/hooks/guard-authority.sh, framework/tools/prototype.sh, selftest.sh, CHANGELOG.md
- Done when: the guard blocks `git commit` with `-n` or `--no-verify` quoted or split; in a prototype, Edit and Write are refused on the hooks, the guard, `tools/prototype.sh`, `tools/setup-clone.sh` and the files that excuse a scan finding without the human, and `prototype.sh harvest` and `list` name any of those that differ from main's; the selftest covers each (check) · the entry sits under the 0.15.0 heading, and the release notes in #45 say so (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T272

### T34 · A prototype routine, apart from real building · done · M · agent
- Touches: framework/.satt/procedures/prototype.md (new), framework/.claude/skills/prototype/SKILL.md (new), framework/tools/prototype.sh (new), framework/.githooks/pre-push (new), framework/.satt/rules.md, framework/.satt/tasks.md, framework/.satt/procedures/design.md, framework/.satt/procedures/build.md, framework/.satt/procedures/release.md, framework/.githooks/pre-commit, framework/tools/setup-clone.sh, framework/.claude/hooks/stop-check.sh, framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, skills/saas-design-session/SKILL.md, skills/saas-design-session/references/ (bundle.sh), README.md, ONBOARDING.md, selftest.sh, CHANGELOG.md
- Done when: a tool-neutral `prototype.md` procedure and a `/prototype` skill: `/prototype <name>` creates a git worktree beside the project on a new `proto/<name>` branch from the local `main` (no upstream; when `origin/main`, as last fetched, is ahead, it creates nothing and offers `git pull --ff-only`, which the director approves, or starting from main as it is), runs `bash tools/setup-clone.sh` there, writes and commits its `PROTOTYPE.md` (what we're trying, how it felt, what to keep), and starts or tells the director how to open a session in that folder; it refuses an invalid name and one whose branch or folder exists (check) · a prototype is a linked worktree on a `proto/` branch with `PROTOTYPE.md` at its root (`bash tools/prototype.sh here`); its session reads In a prototype session first, the loop in `rules.md` is off there (no items, records, builder or reviews), commits need no approval, the pre-commit hook skips the project check but keeps the secrets scan (`bash tools/check.sh --secrets`, the check's own) on every commit, blocks a commit while the scan can't run or `adr/`, `tools/check.cfg`, `tools/check.sh`, `tools/archcheck.awk` or a `.gitattributes` differs from main's in the index, on disk or untracked (and the scan reads the index too, and exits 3 when `git grep` fails), the Stop hook skips the check, the guard stays on, a pre-push hook refuses a `proto/` branch or any commit only a `proto/` branch has, and nothing is merged; `start` refuses unless main has the hooks, the scan and the script committed and this clone has SaaSAllTheThings' hooks and a scan that runs, and setup-clone installs both hooks even when the toolchain is missing (check) · a prototype never deploys to any Azure environment, dev included: the procedure and `rules.md` say so, and in a prototype session the guard blocks `az`, `azd`, `func azure` and `gh workflow run`, which the ask rules and `release.md` keep with the director elsewhere (check) · `/prototype harvest <name>` in the main session reads the prototype's diff against main and its notes and runs the product session on them, proposing decisions, user stories and items that each name the prototype (`Prototype: proto/<name>`) and land in the PRD's capabilities as usual, built from main like any item with the builder reading the prototype's diff as a reference; what the prototype did against the reference architecture goes through `/architect` and an ADR, as in any design; it files nothing without the director, and a drafted story they don't answer stays out; it then offers to remove the worktree, never forced (the guard blocks `git worktree remove --force` in any form, brace expansion and `$IFS` included), and, since the guard keeps branch deletion and overwrites with the director (`-D`, `-d` with force, `-M`, `-C`, `worktree add -B`), the director runs `git branch -D` themselves; `/prototype list` shows the prototypes; `rules.md`, the item format, the README and ONBOARDING describe it; `selftest.sh` checks the procedure, the skill, the hooks (a staged secret and a scan that can't run are still blocked in a prototype, and every near miss runs the check), the guard and the script on throwaway repositories, one in a folder with a space, and passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T265

### T33 · User stories anchor every item · done · L · agent
- Touches: project/product/user-stories.md (new), framework/tools/stories.sh (new), framework/.satt/tasks.md, framework/.satt/rules.md, framework/.satt/procedures/design.md, framework/.satt/procedures/next-task.md, framework/.satt/procedures/acceptance.md, framework/.satt/procedures/align.md, framework/.satt/procedures/assess.md, framework/.satt/procedures/build.md, framework/.satt/procedures/ui-design.md, framework/.satt/procedures/drift-reset.md, framework/.satt/procedures/roadmap.md, framework/.satt/templates/assessment.md, framework/.satt/workshops/README.md, framework/.satt/workshops/capabilities.md, framework/.claude/skills/design/SKILL.md, framework/.claude/skills/align/SKILL.md, framework/.claude/skills/assess/SKILL.md, framework/.claude/settings.json, skills/saas-assessment/SKILL.md, skills/saas-design-session/SKILL.md, skills/saas-design-session/references/ (bundle.sh), project/product/prd.md, project/TASKS.md, project/tools/check.cfg, examples/order-desk/product/user-stories.md (new), examples/order-desk/product/prd.md, examples/order-desk/TASKS.md, examples/order-desk/tools/check.cfg, ONBOARDING.md, README.md, selftest.sh, CHANGELOG.md
- Done when: `project/product/user-stories.md` is a seed with a worked example: a header with the next story ID (`US-<n>`) and the date and commit the stories were last validated, the value in one paragraph per role, the roles (the personas in PRD › Personas and Roles, by the same names), and a table per area with the ID, the story ("As a <role> I <do something>, so <why>") and the date the director confirmed it, or `unconfirmed`; the PRD seed links it and each capability names the stories it serves (check) · the item format gains `Stories:` (the IDs an item serves, or `none` for foundation, tooling and infrastructure), the TASKS.md seed and the example show it, `rules.md` names the file in "Each fact lives in one place", the product session drafts the stories a design needs and puts them to the director, and a feature item with no story gets one drafted before it is built (check) · the director validates on a cadence: `bash tools/stories.sh --due` counts built items since the Last validated commit against `[stories] every` (10 by default) as next-task counts for the security assessment, next-task proposes the validation and names it in a run's final report, each acceptance check asks "still right?" of the stories behind its items, and align lists stories no item serves, feature items with no story and stories unconfirmed past the cadence; onboarding drafts a fresh app's stories from the interview and writes an existing app's from the code, unconfirmed; `/assess` writes the stories it finds in an existing app or proof of concept into its report, unconfirmed, and workshop notes name the stories a workshop adds or changes; `selftest.sh` checks the seed, the example, the field, the setting and the due count, and passes (check)
- PRD: none
- Stories: none
- Source: Director-Driven-Development T262

### T32 · The guard and the Read rules block reads of .env.local and the other .env.<suffix> files · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, selftest.sh, CHANGELOG.md
- Done when: the template's settings deny the Read tool `.env.local`, `.env.production`, `.env.development`, `.env.staging` and `.env.test` in their plain and `**/` forms, and `.env.*.local`, and the guard hook blocks shell reads of any `.env.<suffix>` file with `cat`, `head`, `tail`, `less`, `more` or `strings`, quoted paths and several files on one line included, and passes `.env.example`, `.env.sample`, `.env.template` and `.env.dist` (check) · `selftest.sh` runs each case through the guard, and fails when the settings template lacks any of the twelve Read rules (check)
- PRD: none
- Source: Director-Driven-Development T253

### T31 · The guard and the Read rules block reads of .env, .pem and .key files · done · S · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, selftest.sh, CHANGELOG.md
- Done when: the template's settings deny the Read tool `.env`, `*.pem` and `*.key` files (`.env`, `**/.env`, `*.pem`, `**/*.pem`, `*.key`, `**/*.key`), and the guard hook blocks shell reads of them with `cat`, `head`, `tail`, `less`, `more` or `strings`, quoted paths included, and passes `.env.example`, `README.md` and `docs/keys.md` (check) · `selftest.sh` runs each case through the guard, and fails when the settings template lacks any of the six Read rules (check)
- PRD: none
- Source: Director-Driven-Development T248

### T30 · The guard closes the git grep pager, the credential stores and the unscanned commits · done · M · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, framework/.githooks/pre-commit, framework/tools/check.sh, README.md, selftest.sh, CHANGELOG.md
- Done when: the guard hook blocks `git grep -O` and `--open-files-in-pager` in every short, combined and abbreviated spelling, and the shell reads of `~/.ssh`, git's credentials files and the gh CLI's `hosts.yml` in any spelling of the path, and `gh auth token`, `gh auth status -t` and `git credential fill|get`, and passes the plain forms the procedures use (check) · the settings template denies `Bash(git grep *--open*)`, `Bash(git grep *-O*)` and the Read tool the five credential stores, and `selftest.sh` fails when it allows `git grep *` without the two Bash rules or lacks any of the five Read rules (check) · the pre-commit hook runs the check's secrets rule (`bash tools/check.sh --secrets`) on every commit, so a Markdown-only commit holding a secret is blocked without running the whole check (check)
- PRD: none
- Source: Director-Driven-Development T242

### T29 · The guard blocks the git flags that write or read any file · done · M · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, selftest.sh, CHANGELOG.md
- Done when: the guard hook blocks the git flags that write a file (`--output`), read a file outside the repository (`--no-index`, `commit -F` and `--file`, a `git diff` of a path outside it) or run a configured command (`--ext-diff`), and passes the plain forms the procedures use (`git commit -F -`, `git commit -m "..."`) (check) · the settings template denies `Bash(git *--output*)`, `Bash(git *--no-index*)`, `Bash(git *--ext-diff*)` and `Bash(git commit *--file*)` (check) · `selftest.sh` feeds the hook each case, and fails when the template allows a wildcard git rule (`git diff *`, `git log *`, `git show *`, `git stash *`, `git commit *`) without all four deny rules (check)
- PRD: none
- Source: Director-Driven-Development T235

### T28 · The screen-capture tooling asks for Node 20, as Playwright does · done · XS · agent
- Touches: framework/tools/ui/package.json, framework/tools/ui/capture.mjs, framework/tools/ui_capture.sh, framework/.satt/procedures/ui-design.md, examples/order-desk/product/ui/README.md, project/product/ui/README.md, ONBOARDING.md, selftest.sh, CHANGELOG.md
- Done when: `engines.node` in `framework/tools/ui/package.json`, the Node check in `framework/tools/ui_capture.sh` and the message in `framework/tools/ui/capture.mjs` say Node 20 or newer, the lowest Node that `playwright` 1.64.1 declares (`npm view playwright@1.64.1 engines`) (check) · the docs, onboarding and selftest name Node 20 everywhere they named the old floor, and the selftest refuses a Node 19 with that wording (check)
- PRD: none
- Source: Director-Driven-Development T220

### T27 · The screen-capture tooling pins Playwright to one exact version · done · XS · agent
- Touches: framework/tools/ui/package.json, framework/tools/ui/.npmrc, tests/ui-web/package.json, selftest.sh, CHANGELOG.md
- Done when: `framework/tools/ui/package.json` and `tests/ui-web/package.json` pin `playwright` to `1.64.1` with no `^` or `~`, and `framework/tools/ui/.npmrc` keeps `package-lock=false` and says why (check) · the selftest fails when either pin is a range (check)
- PRD: none
- Source: Director-Driven-Development T219

### T26 · The OWASP baseline moves to the Top 10 (2025) · done · M · agent
- Touches: framework/.satt/rules.md, framework/.satt/reference/owasp.md, framework/.satt/procedures/security.md, framework/.satt/procedures/review.md, framework/.satt/procedures/align.md, project/compliance/mapping.md, ONBOARDING.md, README.md, selftest.sh, CHANGELOG.md
- Done when: the baseline, the checklist and the seed mapping rows use the OWASP Top 10:2025 categories and names, SSRF sits under A01, A03 covers supply chain checks, A10 Mishandling of Exceptional Conditions is added, and the CHANGELOG maps each 2021 row to its 2025 row (test)
- PRD: none
- Source: Director-Driven-Development T203

### T25 · A recurring security assessment validates what is built against the OWASP baseline · done · L · agent
- Touches: framework/.satt/procedures/security.md (new), framework/.satt/reference/owasp.md (new), framework/.claude/skills/security/SKILL.md (new), framework/.satt/reference/README.md, framework/.satt/procedures/release.md, framework/.satt/procedures/next-task.md, framework/.satt/rules.md, project/tools/check.cfg, examples/order-desk/tools/check.cfg, ONBOARDING.md, README.md, skills/saas-design-session/SKILL.md, skills/saas-design-session/references/ (bundle), tests/security/ (new), selftest.sh, CHANGELOG.md
- Done when: `/security` runs the tools first (each skipped with a note when not installed, never installed without asking), then a fresh-context reviewer through the OWASP Top 10 and API Security Top 10 checklist in `reference/owasp.md` citing file and line; findings become bug items with OWASP item, severity, evidence and a proposed fix, high first; people and process work goes to the director; the report is written to `assessment/security/YYYY-MM-DD.md` with a line per category (check) · it runs on request, in the release procedure before a release, and is proposed by `/next-task` every `[security] every` items, default 10 (check) · a tool passing never marks a category met, and the report says what a clean run doesn't prove (check) · the self-test proves the seeded vulnerable fixture is reported by the check's rules with their OWASP items and the clean twin isn't, with the dependency audits where installed (check) · the assessment updates the OWASP rows of `compliance/mapping.md` and flags the customer's rows a finding touches (check)
- PRD: none
- Source: Director-Driven-Development T201

### T24 · Onboarding and the assessment ask which compliance frameworks apply · done · M · agent
- Touches: ONBOARDING.md, framework/.satt/reference/compliance-questions.md (new), framework/.satt/reference/README.md, framework/.satt/procedures/assess.md, framework/.satt/workshops/vision.md, framework/.satt/workshops/tenancy-identity.md, skills/saas-design-session/references/ (bundle), selftest.sh, CHANGELOG.md
- Done when: when the brief's section 10 is blank or vague, onboarding and the assessment ask the one question set (security framework, markets and data, each regulation asked and never assumed, auditor and evidence, the customer's control list), the answers go to PRD › Data and Compliance and the section 10 table, controls reach `compliance/mapping.md` only from the human or a document, never from memory, an unknown answer stays an open question, the vision and tenancy-identity workshops use it, and nothing marks a control met because a framework is named (check)
- PRD: none
- Source: Director-Driven-Development T200

### T23 · OWASP is a non-negotiable baseline · done · M · agent
- Touches: framework/.satt/rules.md, framework/.satt/procedures/architect.md, framework/.satt/procedures/review.md, framework/.satt/procedures/align.md, project/compliance/mapping.md, ONBOARDING.md, skills/saas-design-session/references/ (bundle), selftest.sh, CHANGELOG.md
- Done when: `rules.md` states the OWASP Top 10 (and the API Security Top 10 for anything that serves an API) as a framework-owned baseline that no setting turns off, `architect.md` makes every option state its effect on it, `review.md` checks the listed kinds of change against it and reports the OWASP item, and a deviation is only an accepted ADR naming the item (check) · the seed `compliance/mapping.md` carries the ten OWASP Top 10 rows marked as the baseline, each with an honest label and none `direct`, and align reports a removed baseline row (check)
- PRD: none
- Source: Director-Driven-Development T198

### T22 · Dependency review and an SBOM in the shipped workflow · done · S · agent
- Touches: framework/.satt/templates/check-workflow.yml, framework/.satt/reference/infra.md, skills/saas-design-session/references/ (bundle), selftest.sh, CHANGELOG.md
- Done when: the shipped workflow reviews dependency changes on pull requests and exports an SPDX SBOM from GitHub's dependency graph as an artifact on each push to main, and the infra reference says what that covers and that vulnerability response stays the customer's process (check)
- PRD: none
- Source: Director-Driven-Development T172

### T21 · A compliance mapping table that review and align read · done · M · agent
- Touches: project/compliance/mapping.md (new), framework/.satt/procedures/architect.md, framework/.satt/procedures/review.md, framework/.satt/procedures/align.md, ONBOARDING.md, skills/saas-design-session/references/ (bundle), selftest.sh, CHANGELOG.md
- Done when: a seeded table with control id, requirement, met by (rule, ADR or test), label (direct, partial, interpretive or unverified) and evidence location; architecture sessions add or update rows as ADRs are accepted, review flags a change to a mapped rule, ADR or test that leaves its row stale, and align reports rows whose rule, ADR or test no longer exists; nothing marks a control met from a framework's name (check)
- PRD: none
- Source: Director-Driven-Development T171

### T20 · A shipped CI workflow keeps the check's output as evidence · done · M · agent
- Touches: framework/.satt/templates/check-workflow.yml (new), ONBOARDING.md, framework/.satt/procedures/release.md, selftest.sh, CHANGELOG.md
- Done when: a GitHub Actions workflow template runs `bash tools/check.sh` on every pull request and push to main and uploads its output and logs as an artifact, with how long it's kept left to the app's setting; onboarding offers to install it for new and existing apps; the selftest checks the template's steps (check)
- PRD: none
- Source: Director-Driven-Development T170

### T19 · The check fails public network access and local authentication in Bicep · done · M · agent
- Touches: framework/.satt/reference/network.md, framework/.satt/reference/README.md, framework/.satt/reference/cost.md, framework/tools/archcheck.awk, project/tools/check.cfg, ONBOARDING.md, skills/saas-design-session/references/, selftest.sh
- Done when: a new rule, named in reference/README.md › What the check enforces, archcheck.awk and selftest.sh, fails a Bicep resource that leaves public network access enabled or local authentication on, for the resource types the reference architecture uses where Azure offers the setting, and an accepted ADR with an exception for the rule and path excuses it (check) · the network topic gives the default posture, and cost.md says private-only needs Service Bus Premium, so an ADR with a `cost-sku` exception (check) · the rule is on for new apps and off on upgrade until the app turns it on in check.cfg, as the CHANGELOG's upgrade steps say (check)
- PRD: none
- Source: Director-Driven-Development T169

### T18 · The repository's own TASKS.md has one queue and unique IDs · done · XS · agent
- Touches: TASKS.md
- Done when: one `## Queue` heading; the second item numbered T9 renumbered T17; T10's Done when names its own rule rather than another repository's item (check)
- PRD: none
- Source: Director-Driven-Development T167

### T16 · The README says a claim protects only its own worktree · done · XS · agent
- Touches: README.md, CHANGELOG.md, TASKS.md
- Done when: the README's sentence that an `in-progress` claim stops two sessions touching the same item says what `rules.md` says instead: a claim protects only its own worktree, and sessions that build at the same time each take a git worktree (check)
- PRD: none
- Source: Director-Driven-Development T179

### T15 · The Bash guard blocks hangs, and the check limits its test runs · done · M · agent
- Touches: framework/.claude/hooks/guard-commands.sh, framework/.claude/settings.json, framework/.satt/rules.md, framework/tools/check.sh, framework/tools/cfg.sh, framework/tools/stacks/dotnet.sh, framework/tools/stacks/typescript.sh, framework/tools/stacks/python.sh, project/tools/check.cfg, selftest.sh, CHANGELOG.md
- Done when: the guard blocks an empty Python heredoc, a sleep loop without a `timeout` of 280 seconds or less, a loop reading a task's output without its end marker, and a lone sleep over 280 seconds, with messages that give the form that works, and passes the forms that work (test) · `rules.md` gives every long command a time limit, `run_in_background` and no empty-heredoc probes (check) · `tools/check.sh` runs test commands under GNU timeout (`[tests] timeout`, default 600) and exits 3 on a timeout (check)
- PRD: none
- Source: Director-Driven-Development T165

### T14 · A screen is re-arranged by dragging its grey boxes · done · M · agent
- Touches: framework/tools/ui/drawing.mjs, framework/.satt/procedures/ui-design.md, project/product/ui/README.md, examples/order-desk/product/ui/README.md, tests/ui-drawing, selftest.sh, CHANGELOG.md
- Done when: the starter's grey boxes are unlocked, a dragged or resized one is read as a blue keep box for that element at its new place, the reader agrees with Godot-Director's byte for byte on the shared fixtures, and the selftest passes (check)
- PRD: none
- Source: Director-Driven-Development T183

### T13 · The screen-design README is organised by feature · done · S · agent
- Touches: project/product/ui/README.md, examples/order-desk/product/ui/README.md, CHANGELOG.md
- Done when: `product/ui/README.md` follows Godot-Director's section order (workflow, setting up capture, what a capture gives you, boxes, colours, containment, patch or replace, re-arranging, states and sizes, processing, Excalidraw, files), keeps the grey boxes locked and re-arranging as a blue box, and the example's copy is identical (check)
- PRD: none
- Source: Director-Driven-Development T182

### T12 · The repository ignores OS metadata files · done · XS · agent
- Touches: .gitignore, CHANGELOG.md
- Done when: `.gitignore` lists `.DS_Store`, `Thumbs.db`, `desktop.ini` and `__MACOSX/` (check)
- PRD: none
- Source: Director-Driven-Development T100

### T11 · Every subagent launch passes its model explicitly · done · S · agent
- Touches: framework/.satt/procedures/next-task.md, framework/.satt/rules.md, selftest.sh, CHANGELOG.md, skills/saas-design-session/references (bundled rules.md)
- Done when: every subagent launch (the builder, the reviewer, the researcher and an escalated retry) sets its model explicitly from the sizing table for the item's size and never inherits the session's model, and a size with no entry, or model sizing off, passes the session model explicitly; rules.md states the rule and next-task.md applies it at each launch, and the selftest checks both (check)
- PRD: none
- Source: Director-Driven-Development T151

### T10 · Two sessions that build at once each get a worktree · done · XS · agent
- Touches: framework/.satt/rules.md, README.md, selftest.sh, CHANGELOG.md, skills/saas-design-session/references (bundled rules.md)
- Done when: `rules.md` and the README say that two sessions that build at the same time each take their own git worktree, checked by the selftest (check)
- PRD: none
- Source: Director-Driven-Development T161

### T9 · The README starts with writing your own product brief · done · S · agent
- Touches: README.md, project/product/director-brief.md, examples/order-desk/product/director-brief.md (the example copy must match the seed), selftest.sh, CHANGELOG.md
- Done when: the README's how-to-use section opens with a "Start here" step before the install, telling the reader to write the product brief in their own words first, with a link to the template at the `v<version>` release tag, to fill in what they know and leave the rest, and noting that the brief also carries the enterprise architecture, requirements, security requirements and control frameworks, which the assessment and the builds read (check) · the template's header comment carries the same link (check) · the selftest fails when either link doesn't name the `VERSION` tag (test)
- PRD: none
- Source: Director-Driven-Development T156

### T6 · The human-written SaaS brief · done · M · agent
- Touches: project/product/director-brief.md (new), examples/order-desk/product/director-brief.md (new), ONBOARDING.md, framework/.satt/procedures/assess.md, framework/.satt/templates/assessment.md, skills/saas-assessment/SKILL.md, skills/saas-design-session/references/procedures/assess.md (bundled), README.md, selftest.sh, CHANGELOG.md
- Done when: every project has a SaaS variant of the director's product brief template as a seed (`product/director-brief.md`), which also asks about the enterprise architecture, requirements, security requirements and the control frameworks the customer must meet, worded for the human to answer and anchored in the customer's security framework (check) · onboarding offers it before the interview, as an alternative or an addition to the chat interview, with a word on why it helps, and reads a filled one first for a new or an existing app, marking what it took `(from your document)` and what it inferred `(inferred, please confirm)` (check) · the assessment procedure and the `saas-assessment` skill read a filled one first and mark what came from the brief (check) · the README mentions it (check) · the selftest fails when the seed, the example copy or the wiring is missing, and checks a new app receives the seed (check)
- PRD: none
- Source: Director-Driven-Development T89

### T5 · align checks the PRD and ADRs against reality · done · S · agent
- Touches: framework/.satt/procedures/align.md, CHANGELOG.md
- Done when: align's item 6 is "Brief against reality", in place of the Decisions spot-check: it reads the whole PRD and the ADRs, checks every statement of state (including each ADR's status) against the built system, the done items and the latest releases, and checks every decision line since the last `docs: align` commit one by one (check)
- PRD: none
- Source: Director-Driven-Development T95

### T8 · An install from a non-release source marks itself unreleased · done · S · agent
- Touches: install.sh, selftest.sh
- Done when: an install from a source whose CHANGELOG.md has an Unreleased section with entries records `<version> + unreleased (<commit>)` in the manifest, and its closing lines say it's a development snapshot, not a release (test) · an install from a release records the plain version, with the source commit in a `# source` line (test) · an upgrade from a manifest carrying the unreleased suffix reads the old version without it (test)
- PRD: none
- Source: Director-Driven-Development T135

### T7 · The repository's own queue has a research counter · done · XS · agent
- Touches: TASKS.md
- Done when: `Next IDs` carries the `R` counter that `align.md` asks for, `· R1` (check)
- PRD: none
- Source: Director-Driven-Development T119

### T17 · /ui-design with Playwright capture (numbered T9 until a second T9 was found) · done · L · agent
- Touches: framework/.satt/procedures/ui-design.md (new), framework/.claude/skills/ui-design/SKILL.md (new), framework/tools/ui_capture.sh (new), framework/tools/ui/ (new: capture.mjs, lint.mjs, drawing.mjs, overlay.mjs, verify.mjs, common.mjs, package.json, .npmrc), project/tools/ui/screens.mjs (new), project/tools/ui_capture.cfg (new), project/product/ui/README.md (new), project/AGENTS.md, framework/.satt/rules.md, framework/.satt/tasks.md, framework/.satt/procedures/build.md, framework/.satt/procedures/review.md, framework/.satt/procedures/acceptance.md, framework/.satt/procedures/align.md, framework/.satt/procedures/design.md, framework/.satt/procedures/feedback.md, framework/.claude/settings.json, framework/.claude/hooks/guard-authority.sh, install.sh, ONBOARDING.md, README.md, skills/saas-design-session/ (SKILL.md and the bundle), examples/order-desk (the seeds, AGENTS.md, .gitignore), tests/ui-drawing/ (new), tests/ui-web/ (new), .gitignore (new), selftest.sh, CHANGELOG.md
- Done when: `/ui-design list` prints the catalog and `capture` writes a PNG, element map, map image and lint file per catalog screen, state and size of a web client on this machine, the same twice, opens the dev environment named in `dev_url` (`env: dev`) and refuses every other hosted address, Azure-hosted ones even when allowed (test) · a screen sent away to sign in, by a redirect or a script, or refused with 401 or 403 fails alone with the sign-in advice (test) · a tenant's screen opens as a test user of a seeded test tenant: a tenant that isn't seeded, or one without its test user's sign-in, fails the catalog entry, as does a state naming its tenant without its sign-in, and a sign-in that isn't saved exits 3 with what to set up and writes nothing (test) · the lint catches each of its seven rules on a fixture page built to break it and reports nothing on a clean one, and the reader gives the same `drawing.json` as Godot Director's for the shared fixtures (test) · `verify` reports no deviation on a page built as its spec says and exactly the element moved 10% (test) · the hook blocks writes to `director/`, and without Node, Playwright or a web client capture exits 3 with the reason while the check doesn't need them (test)
- PRD: none
- Source: Director-Driven-Development T85

### T4 · The manual install takes the latest release · done · XS · agent
- Touches: README.md, CHANGELOG.md, TASKS.md
- Done when: the manual install option in README.md clones the latest release tag instead of `main`, worded like App-Director's and Godot-Director's manual options (check)
- PRD: none
- Source: Director-Driven-Development T68

### T3 · The plugin installs the latest release · done · S · agent
- Touches: .claude-plugin/marketplace.json, .claude/CLAUDE.md, selftest.sh, README.md, CHANGELOG.md
- Done when: the marketplace's plugin entry pins `v<version>` and the selftest fails when its `ref` disagrees with `VERSION` (test) · `.claude/CLAUDE.md` › After any change lists the marketplace among the files that carry the version and says each release is tagged `v<version>` (check)
- PRD: none
- Source: Director-Driven-Development T39

### B1 · The upgrade-file check ignores nested clones · done · S · agent · med
- Touches: framework/.githooks/pre-commit, framework/.satt/procedures/align.md, ONBOARDING.md, selftest.sh
- Repro: clone a repository into an ignored folder (such as `work/`), with no upgrade file present, then commit → expected: the commit goes ahead / actual: "unmerged SaaSAllTheThings upgrade files (*.satt-new) exist", listing the clone's folder, because `git ls-files` lists a nested repository in an ignored folder as a directory
- Found in: Director-Driven-Development B2
- PRD: none

### B2 · The self-test's .NET part runs without an SDK · done · S · agent · med
- Touches: selftest.sh, CHANGELOG.md
- Repro: on a machine with the .NET runtime host but no SDK (`dotnet --list-sdks` prints nothing), run `bash selftest.sh` → expected: the .NET part is skipped ("no .NET SDK on this machine") / actual: "couldn't read the .NET SDK version ('')", and three .NET checks fail (setup-clone restores the example; the example builds and its tests pass; runs the example's tests)
- Found in: Director-Driven-Development T48
- PRD: none

### T1 · One commit model: a single task pauses for approval, a run commits without pausing · done · M · agent
- Touches: framework/.satt/procedures/next-task.md, framework/.satt/rules.md, framework/.claude/settings.json, framework/.claude/skills/next-task/SKILL.md, skills/saas-design-session/references/rules.md, README.md, examples/scenarios.md, CHANGELOG.md
- Done when: `next-task.md` step 7 pauses for approval unless the human asked for a run ("grab tasks until you're blocked", "work through the queue", "the next N tasks"), which commits each item without pausing and stops when an item is blocked on the human, a build fails, or the human declines a commit (check) · `git commit` is in `permissions.allow` and not in `permissions.ask` of `.claude/settings.json`, while `git push` and the `az` and `azd` commands still ask (check) · `rules.md`, the skill description, the README and the scenarios agree, and the bundled copy of `rules.md` matches (check)
- PRD: none
- Source: Director-Driven-Development T35 (the shared commit model)

### T2 · The research assistant · done · M · agent
- Touches: framework/.satt/procedures/research.md (new), framework/.satt/research-domain.md (new), framework/.claude/agents/researcher.md (new), framework/.claude/skills/research/SKILL.md (new), framework/.claude/settings.json, framework/.satt/tasks.md, framework/.satt/rules.md, framework/.satt/procedures/next-task.md, framework/.satt/procedures/design.md, framework/.satt/procedures/architect.md, framework/.satt/procedures/align.md, project/TASKS.md (+R counter), project/product/research/README.md (new), examples/order-desk/TASKS.md, examples/order-desk/product/research/README.md (new), examples/scenarios.md, skills/saas-design-session/SKILL.md, skills/saas-design-session/references (bundled copy), bundle.sh, README.md, ONBOARDING.md, selftest.sh, CHANGELOG.md
- Done when: `research.md`, `research-domain.md`, the `researcher` subagent and the `/research` skill exist, and `rules.md`, `next-task.md`, `design.md`, `architect.md`, `tasks.md`, `align.md`, the README and ONBOARDING.md name or use them (check) · the `researcher` has `Read, Grep, Glob, WebSearch, WebFetch` and no edit, write or shell tool, and only `permissions.allow` in `settings.json` lists web search and fetch (check) · `project/TASKS.md` carries an `R` counter on its `Next IDs` line, and the installer ships the procedure, the domain file, the note folder and the Claude adapter files, with `--tools none` too (check) · a commit with only a research note doesn't run the project check (check) · the bundled copy of `rules.md`, `tasks.md`, `design.md` and `architect.md` matches `framework/.satt/`, and `saas-design-session` leaves the research procedure out and says so (check)
- PRD: none
- Source: Director-Driven-Development T43 (product/anchors/research.md)

## Notes
