# SaaSAllTheThings onboarding (for the AI assistant)

SaaSAllTheThings builds a B2B SaaS from scratch, or turns a working proof of concept or an existing app into a mature, multi-tenant SaaS. Follow these steps to install it into the app's repository, or to upgrade it. Work from a session opened in the app's repository root. You need to be able to run bash; on Windows, Git Bash.

The human makes every product, stack and ownership decision; you gather, propose and write. Ask choices as multiple-choice questions when your tool supports them, with your recommendation first. Use plain words with them, and explain a term the first time you use it.

It is one flow for every assistant: step 1 finds out which assistants will work on the app, step 2 installs for those, steps 3 to 10 are the same for all and end in one commit, and step 11 sets up OpenClaw where it is one of them. With OpenClaw, onboarding is done when the doctor, a script that checks the setup, finds nothing to fix.

`$SATT` below is the SaaSAllTheThings folder:
- With the Claude Code plugin, it's `${CLAUDE_PLUGIN_ROOT}`.
- With a manual install, it's the folder this file is in, usually `SaaSAllTheThings/` inside the app.
- With the skill installed by `npx skills add`, it's the temporary clone the skill made, outside the app.

## 1. Preconditions and mode
1. **Git.** The project must be a git repository. If it isn't, ask to run `git init`.
2. **Manual install inside the app:** if `$SATT` is inside the project, add its relative path (e.g. `/SaaSAllTheThings/`) to the file `git rev-parse --git-path info/exclude` names. Do it now, before any commit. That keeps it out of `git status`, the commits, the hooks and the check.
3. **Clean tree.** A new repository with files in it: commit them as they are first, so the install is one reviewable diff. Otherwise there must be no uncommitted changes (apart from the SaaSAllTheThings folder itself); ask the human to commit or stash them first.
4. **Mode.** Tell the human which mode you detected, and let them confirm:
   - **upgrade:** `.satt/manifest` exists.
   - **existing app:** source code without SaaSAllTheThings: a proof of concept, or an app in use. It becomes a mature SaaS area by area; an assessment (`.satt/procedures/assess.md`) often comes first.
   - **fresh start:** no source code yet (documents are fine). The SaaS is built from scratch.
5. **Assistants.** An assistant here is the AI program the human works with. SaaSAllTheThings has an adapter (the files that make its rules, skills and guards work there) for two: Claude Code, and OpenClaw, an assistant that runs on a machine of the human's and that they chat with. Any other assistant works from `AGENTS.md`, without guards.
   1. **Detect.** Run `bash "$SATT/install.sh" --detect .`. It installs nothing, and says for each of the two whether it finds it on this machine or in the project, and what it found. You count too, as the assistant you are. OpenClaw may run as another user of the machine, where the script can't see it, so ask.
   2. **Confirm.** Tell the human what was found, and let them choose who will work on the app: `claude`, `openclaw`, `claude,openclaw` for both, or `none` for only other assistants. Don't install for one just because it was found.
   3. **An upgrade** keeps the earlier choice (the `# tools` line of `.satt/manifest`). Offer an assistant that was found and isn't in it.

## 2. Install the files
Run `bash "$SATT/install.sh" --tools <claude|openclaw|claude,openclaw|none> .` for a first install, with the answer from step 1. For an upgrade, run `bash "$SATT/install.sh" .` without `--tools`, or with all the assistants named when the human adds one. Then read its report.
- **`CONFLICTS`** (`<file>.satt-new`) mean the project already had its own version of a framework file:
  - `.claude/settings.json`: merge it, keeping the project's permissions, hooks and env and adding the framework's.
  - Anything else: show the human the difference and ask.

  Delete each `.satt-new` file once it's merged.
- **"project files kept"** means the project already had that file. Bring each one into the shape of `$SATT/project/<same file>`:
  - `CLAUDE.md` must contain the line `@AGENTS.md`, at the top. Move instructions meant for every assistant into AGENTS.md.
  - `AGENTS.md` keeps its content, gains the missing sections, and gets the line that points to `.satt/rules.md`.
  - `TASKS.md` and a requirements document convert to the seeds' formats (`TASKS.md`, `product/prd.md`), keeping their content.
  - `product/user-stories.md` keeps its stories and gains what the seed has and it lacks: the Next ID and Last validated line, the value and Roles sections (its roles are matched to the personas in PRD › Personas and Roles, by the same names; a role that isn't one goes to the human, who makes it a new persona or renames the role), and a Confirmed column (`unconfirmed` until the human confirms each story). Columns of its own stay. Its IDs are renumbered to `US-<n>` only if the human agrees.
- **Upgrade mode:** Read the CHANGELOG entries newer than the old version (the install report names it). Summarise them for the human: what changed in the framework, and what the "Upgrade steps" will do to the project's own files (AGENTS.md, TASKS.md, etc.). Then ask which mode to use: recommend Fast for routine upgrades:
  - **Fast (recommended):** carry out the CHANGELOG "Upgrade steps" only; run step 4 if `bash tools/check.sh` exits 3; then go to step 10, and from there to step 11 with OpenClaw, since an upgrade changes its plugin too.
  - **Full:** carry out the CHANGELOG "Upgrade steps", then re-run steps 3-9 as if a fresh install, reading existing files rather than creating them, confirming inferred content with the human, and asking all the questions a fresh install asks. Use this after many accumulated versions, when onboarding a new contributor, or when the human wants a thorough review.

  Every CHANGELOG entry must include "Upgrade steps" that bring existing projects to the same capability level as a fresh install of that version. Fast mode carries them out; Full mode also re-verifies everything else.

  A change to the PRD, the decisions, an ADR that isn't just proposed, the items or the `[records]`, `[approval]` and `[deploy]` settings made during an upgrade is a record change like any other: it goes through an approved summary (`.satt/procedures/design.md` › Summary and approval), and the commit refuses it otherwise. In Claude Code the hook wiring is read when a session starts, so the approval hook works from the next session after the upgrade that installs it; until then the human approves with `bash tools/records.sh approve <id>` in their own terminal.

## 3. The backend stack
Read `.satt/reference/stacks.md`. The framework is biased to .NET, but the human decides.
- **Fresh start:** ask which stack, with .NET recommended, then TypeScript and Python, and say that other languages aren't compatible with Azure Functions. Mention it if the human's team clearly works in another compatible stack.
- **Existing app:**
  1. Find its languages and frameworks: count source files by extension, and read the project files (`*.sln`, `*.csproj`, `package.json`, `pyproject.toml`, `requirements.txt`, `pom.xml`, `build.gradle`, and anything for languages Functions can't run, such as `*.dpr`, `*.php`, `Gemfile`, `*.vbp`).
  2. Tell the human what you found, and ask whether they have a preference (a bias) for the backend stack.
  3. **The current stack is compatible:** offer to stay with it first (recommended when the team knows it), then .NET if it differs, then another compatible stack. Staying means reusing what fits, from `stacks.md` › Reusing what an existing app has.
  4. **It isn't compatible:** say why, then list the compatible stacks with a recommendation (.NET, unless the team points elsewhere), or ask for their preferred language. If that one isn't compatible either, say so and ask again. Never pick for the human. Converting means the roadmap's Extract stage rewrites each area in the new stack.
- **Record it,** after a summary: show what the three steps below will write, as it will read (the `tools/check.cfg` lines, the `.gitignore` lines and ADR-1 with `Status: accepted`), and wait. Write nothing until the human approves a summary of all of it (`.satt/procedures/design.md` › Summary and approval); a chat message or an "Other" answer before then re-opens the options. Once it is approved, write:
  1. `tools/check.cfg` › `[project] stack` (`dotnet`, `typescript`, `python`, or `none` for Java), and `[layers]` and `[imports]` from `stacks.md` › Profiles and their layouts, with the app's name in place of `{{APP}}`. For an existing app, point `[layers]` at where the layered code will live; the old code stays outside every layer until the Extract stage moves it. A first install keeps the seed's `[rules] network-public = on`, which fails Bicep that leaves public network access or local authentication on (`reference/network.md`); an upgraded app keeps its own file, where the rule is off until the app adds that line (the CHANGELOG's upgrade steps say when).
  2. The stack's build output in `.gitignore` (for .NET, `bin/` and `obj/`).
  3. `adr/ADR-1-backend-stack.md` from `.satt/templates/adr.md`: what was found, the options, the human's choice, with `Status: accepted`. An ADR is accepted only by the human's approval of the summary that lists it, so ADR-1 is accepted by the approval of this summary. In Claude Code the hook still asks the human to confirm an edit that sets `Status: accepted`.

## 4. Toolchain for this clone
Run `bash tools/setup-clone.sh --skip-hook`. It checks the stack's toolchain and restores dependencies. If it exits 3, tell the human what to install, and continue: `bash tools/check.sh --architecture` needs no toolchain.

Then run `bash tools/check.sh` once and keep the result. An existing app often fails at first; that's information, not a blocker. The pre-commit hook is installed at the very end (step 10), so the install commit isn't blocked.

## 5. Scan the project (read only)
If `assessment/` holds an assessment report (`.satt/procedures/assess.md`), start from it: check that its findings still hold, and scan only what it doesn't cover. Otherwise, for an existing app:
- **Shape:** projects and folders with file counts; entry points (UIs, APIs, services, scheduled jobs); what talks to what.
- **Data:** stores and how the code reaches them; whether anything identifies a customer (a tenant column, a database per customer, nothing).
- **Single-tenant habits:** customer names or ids in code or config, per-customer branches or builds, global state or singletons holding customer data, one connection string for everyone.
- **Identity:** how users sign in today, and where users and roles live.
- **Secrets:** run `bash tools/check.sh --architecture`; its `secrets` rule scans every file. Also note connection strings and keys in config files.
- **Integrations:** calls to Navision or Business Central (OData, SOAP web services, `/api/v2.0/`), other ERPs, file drops, email.
- **Clients:** desktop and mobile apps, and whether their screens hold business rules.
- **Tests, docs and TODOs:** existing test suites; README, requirements and design documents; `TODO`, `FIXME` and `HACK` comments, with file and line.

## 6. Content, by mode

The answers stay in the conversation, and the records below are drafts, until the human approves the summary at the end of this section (Summary and approval).

**Workshop notes first.** If `assessment/workshops/` holds notes (`.satt/workshops/README.md` › Notes), their decisions are the human's answers: record them as the interview below would, confirm your reading with the human instead of asking again, and ask only what they leave open. Their User stories go into `product/user-stories.md` as the stories below are written, confirmed where the notes say their owner confirmed them. ADR drafts in them become ADRs (`.satt/procedures/architect.md` › Record), each listed in the summary with the status it will be written with; a draft about the backend stack becomes ADR-1 in step 3. Each file's `**Processed:**` line, as `.satt/procedures/assess.md` › Process workshop notes says, joins the summary too.

### Your own product brief (before the interview or the PRD)
Every project has `product/director-brief.md`: the human's own product brief template, in their own words. It is the SaaS variant of a product brief, with sections the customer's architect or product owner fills in about the enterprise architecture the SaaS must fit into (identity provider, data residency, hosting constraints, integrations), the requirements (functional and non-functional), the security requirements, and the control frameworks the customer must meet. It is the human's file: you read it and never edit it. The PRD stays the record of current requirements that you maintain, so each fact lives in one place; the human's brief is input that stays as they wrote it.
1. **Is it filled?** It is still the template while its title reads `[App Name]` and its sections hold only the prompts. If the human points to another document (a requirements document, a customer's architecture or security questionnaire, or a file in `assessment/`), read that too.
2. **If it is blank, offer it** before the interview, as an alternative to the chat interview or an addition to it:
   - what it is: the template for describing the product, the architecture it fits into, its requirements, its security requirements and the control frameworks the customer must meet, in their own words;
   - where it is: `product/director-brief.md`;
   - why it helps: a written brief gives you their intent and the context behind it, adds value that a chat interview alone doesn't, and sets the stage for later development, since every design session, assessment and build starts from it, anchored in the customer's security framework;
   - when: it can be filled before onboarding, now (you wait), or later, by them or by the customer's architect or product owner, for a new SaaS or an existing app; and the interview works without it.

   Ask which they prefer: fill it now, interview only, or both (interview first, brief later). Never fill it in for them. If they fill it later, the next session reads it as below.
3. **If it is filled, read it first.**
   - Fresh start: take the interview's answers from it (step 1 of Fresh start below). Show each answer taken, marked `(from your document)`, and ask only what it leaves open. An answer you worked out from the brief without it saying so is `(inferred, please confirm)`.
   - Existing app: read it with the existing documents, the code and any assessment report, and use it to build the initial assessment: PRD sections, Architecture rows and first items. Mark each statement it supplied `(from your document)` and each you inferred `(inferred, please confirm)`.
   - Both: where the brief and the code, the assessment or the workshop notes disagree, say so and let the human decide.
4. **Draft the records.** The PRD sections you draft from it: Customers and Tenants, Capabilities, Clients, Integrations, Data and Compliance (the control frameworks named, the security requirements and the data residency), Service Levels (the non-functional requirements) and the rest as they fit. A `product/decisions.md` line for each decision (`why: from your document` when that is the reason). The enterprise architecture constraints (identity provider, hosting, residency) go into AGENTS.md › Project facts and into the ADRs they bind, each listed in the summary with its status, for the human to accept by approving it. Anything the brief leaves undecided becomes a `Q<n>`. Don't copy the brief wholesale into the PRD; write the current requirements in the PRD's own sections. They are written after the summary below is approved.
5. **The security framework.** If section 10 of the brief is blank or vague, ask the questions in `.satt/reference/compliance-questions.md` instead of moving on; if it is filled, confirm it in one line. Where the brief or the answers name the security framework and the control frameworks, record them under PRD › Data and Compliance and tell the human to put the frameworks' requirements (or the customer's own control list) in `compliance/`, which architecture sessions and research read. Each framework's controls go into `compliance/mapping.md` only from the human or a document they provide, never from your memory (until then the PRD lists it with `controls: to add`). Never claim a requirement is met, or a control framework satisfied, because the brief names it; the work is anchored in them, and each requirement is traced to a control as `.satt/procedures/architect.md` and `research.md` describe. The seed `compliance/mapping.md` maps each control to the rule, ADR or test that meets it; it starts with the ten OWASP Top 10 (2025) rows, the security baseline every app meets (framework-owned; no setting turns it off, and only an accepted ADR naming the OWASP item deviates), and one example row to delete, architecture sessions fill it as ADRs are accepted, and review and align read it. On an upgrade, offer to add it when `compliance/mapping.md` is absent (copy it from the source's `project/compliance/mapping.md`; never overwrite an existing file); nothing else changes. An existing `compliance/mapping.md` is kept: bring its ten `OWASP A01` to `OWASP A10` baseline rows to the 2025 edition: rename each row to its 2025 name from the source's seed, move its Met by, Label and Evidence to the 2025 category the CHANGELOG's upgrade table maps it to, and add the new A10 row from the seed. Leave the rest of the file as it is.
6. **Upgrade.** On an upgrade the installer adds `product/director-brief.md` when it is missing; offer it as above. Later, when the human says the brief changed, read it again and bring the PRD in line, marking what you inferred; show the changes as a summary and write them after the human approves it.

### Fresh start
1. **A short product interview,** in short rounds, after reading the human's brief if they filled one (above): ask only what it leaves open, and confirm what you took from it. For each question, give options with a recommendation and let the human pick, and hold the answers in the conversation:
   1. pitch, the customers (tenants), the first customer, and how they'd pay (plans);
   2. 3-5 Product Pillars;
   3. the first capabilities, in priority order;
   4. the clients: who uses the Windows app and who the mobile app, for what, and whether either must work offline;
   5. the integrations: which systems (Navision first?), their purpose and direction;
   6. data and compliance: residency, retention, personal data.
2. **Draft the records.** Draft the answers as PRD text, the current requirements, and a line for `product/decisions.md` for each. Anything undecided becomes a `Q<n>`. PRD › Personas and Roles names who uses each client, with the app role that authorizes them.
3. **Draft the first user stories** for `product/user-stories.md`, which replace its worked example and its `{{PROJECT_NAME}}`: a role for each persona in PRD › Personas and Roles, by the same name, the value for each role in one paragraph, and a story for each thing they do in the first capabilities, in the form `.satt/procedures/design.md` › User stories gives. Each capability in the PRD names the stories it serves (`Stories: US-1, US-2`). Put them to the human with the PRD, as drafts for them to confirm, correct or drop. Each one they confirm gets today's date; the rest stay `unconfirmed`. When they've gone through them, set Last validated to today and `git rev-parse --short HEAD` (the date alone while the repository has no commit yet); if they'd rather do it later, leave it `never`, and `/next-task` proposes it.

### Existing app
Draft each of these in the conversation; what they produce joins the summary below.
1. **PRD:** fill each section from the human's brief (above), the existing documents and the code. Mark anything inferred `(inferred, please confirm)`, and turn anything unknown into a `Q<n>`. Delete a section the product doesn't need only after the human agrees.
2. **AGENTS.md › Architecture:** one row per existing area (a screen group, a service, a job, a store), marked `(outside the layers: Extract)`, plus the layered systems as they appear. Take "Owns" from the code, not from guesses.
3. **product/user-stories.md:** write the stories from the code, as the PRD is filled, replacing the worked example and its `{{PROJECT_NAME}}`: the roles the app serves (the personas in PRD › Personas and Roles, by the same names), the value for each role in one paragraph, and a story for each thing a role can do today, one table per area, in the form `.satt/procedures/design.md` › User stories gives. An assessment report's User stories are the starting point: check them against the code as it is now. A story describes what works now, not a plan, and each capability in the PRD names the stories it serves. Every story is `unconfirmed`, unless workshop notes say its owner confirmed it, and Last validated stays `never`. Under the first paragraph, add `US-1 to US-<n> were written from the code on <date>, before the app kept user stories.`, so align leaves that range out of the stories no item serves. Offer to go through them with the human now (`design.md` › Validate the stories); otherwise `/next-task` proposes it.
4. **TASKS.md:** known bugs and the human's priorities become items, with bugs as `B` items, each with its `Stories:`. Secrets found in step 5 are `high` bugs: rotate first, then remove. A feature item whose story isn't in the file gets one drafted, `unconfirmed` (`design.md` › User stories), with an ID after the range written from the code; `none` is only for foundation, tooling and infrastructure.
5. **Existing tests** run from the stack's test command if they fit, or from `tools/check.local.sh`.

### Both
Run `.satt/procedures/roadmap.md`. It drafts the stages for TASKS.md › Milestones and the items for the current stage and the next one, each with its `Stories:`, and they join the summary below. For an existing app that's Extract and Foundation.

### Summary and approval
At the end of the interview (fresh start), or when the records are drafted from the code, the human's documents and the workshop notes (existing app), and once the roadmap is drafted (Both), show one summary of everything this section will write, and wait. Nothing is written before the human approves it.
1. **List it.** For each file, what it gets, as it will read: the PRD text; each line for `product/decisions.md`, word for word; the open questions; the user stories with their IDs and their Confirmed dates, or `unconfirmed`, and the Last validated line; the TASKS.md items in full, as `todo`, the roadmap's among them, and the TASKS.md › Milestones rows; each ADR with the status it will be written with; the AGENTS.md › Project facts lines the brief gives; the workshop notes' Processed lines; and for an existing app the AGENTS.md › Architecture rows. Mark what came from the human's brief `(from your document)` and what you inferred `(inferred, please confirm)`.
2. **Ask:** "Approve this summary, or tell me what to change?"
3. Write nothing until the human approves a summary of all of it (`.satt/procedures/design.md` › Summary and approval); a chat message or an "Other" answer before then re-opens the options. Then write all of it; it goes into the install commit (section 10).

A first install needs no registered summary, here or in step 3: the git hooks go in after the install commit (section 10). Register it as `.satt/procedures/design.md` › Summary and approval says where the records gate is already on: an upgrade, or a session started after the installer added Claude Code's hooks, which block a write to the PRD and the decisions until an approval is recorded.

Tell the human once how approving works from then on: they are shown the lines of a summary with an id, and they answer with an approval word (`approve`, `yes`, `ok` and the others in `tools/check.cfg` › `[approval] words`; the seed lists them). Ask whether they want other words as well, in their own language say, and write the answer to `[approval] words`.

## 7. Project facts and settings
- **AGENTS.md:** name, pitch, the stack (ADR-1), the clients (their UI tech is a `Decide:` item until an ADR settles it), the Azure region (a `Q<n>` if unknown), the integrations. Fill in the Layout table from `tools/check.cfg` › `[layers]` and the real folders, deleting rows that don't apply.
- **`tools/check.cfg`:** as step 3 set it; adjust `[scan] skip` for generated code the project has. It also holds `[rules] network-public` (`on` or `off`; absent means off), and `[security] every`: the number of items done between security assessments, after which `/next-task` proposes one (default 10); the human can decline, and a run of several items carries on and only names it. `[stories] every` works the same way for validating the user stories (`.satt/procedures/design.md` › Validate the stories; default 10): leave it unless the human wants them validated more or less often.
- **`[records] bugs`** (`tools/check.cfg`): ask once which bugs you may file as `todo` without the human's approval (`.satt/rules.md` › Doing the work, the bugs rule). `cited` (recommended): a bug that names the PRD heading or the confirmed story whose behaviour it restores; any other bug is `proposed`. `all`: every bug you file. `none`: no bug, so every one is `proposed`. Write the answer there, as `bugs = cited`.
- **`tools/ui_capture.cfg`** › `[web]`, when a client is a web app (Flutter web and Blazor included): `base_url`, the address of the web client running on this machine (such as `http://localhost:5173`), `api_url` for the local Functions host, `start_command` if capture should start them, `tenants`, the seeded test tenants, and `dev_url` if the dev environment's web client should be captured too (never prod). Leave `base_url` empty when every client is native (Windows or mobile): capture isn't available for those yet. The catalog (`tools/ui/screens.mjs`) starts with the root route. Capture needs Node 20 or newer and, once per clone, `cd tools/ui && npm install && npx playwright install chromium`. Offer that install; the check never needs it. A screen behind the sign-in needs a test user's saved sign-in, which the human saves once (`.satt/procedures/ui-design.md` › The catalog); never ask for a password or a token.

## 8. Ownership and project rules
Walk the human through the defaults, and record only the workflow differences in AGENTS.md › Project rules. Say clearly that the architecture isn't a project rule: it changes only through an ADR.
- The director owns the product, priorities, customers and integrations' business rules, and accepts ADRs.
- The agent owns code, tests, infrastructure as code and the records.
- Commits: the agent proposes and the human approves. Pushes happen when the human asks, or never if there's no remote.
- Deploys (putting a version of the app in one of its environments in Azure, such as dev, for trying things, or prod, which the customers use): the assistant asks before every one, and production is the human's to run (`release.md`).
  - **Ask once:** "May new code go to your own dev environment without asking you each time?" The default is no.
  - **No,** or the function apps have no names yet: leave `tools/check.cfg` › `[deploy] dev-apps` empty. They can ask for it later.
  - **Yes:** ask for the exact names of the dev environment's function apps, and write them there, with commas between them. A name counts only when it has `dev` as a word of its own, such as `func-orders-dev`, and names no other environment.
  - **Say what it covers:** new code for those apps, and nothing else. Changes to the infrastructure (the Azure resources themselves), `azd` commands, and anything for test, staging or production still ask.
  - It works from the commit that holds it, since the guard (the script that judges each command before it runs) reads the setting from the last commit. A later change to it needs the human's approval, as the `[records]` settings do.
- **Model sizing** (recommended on) builds small items with a cheaper model and large ones with a stronger one. OpenClaw's models have a block of their own, chosen in step 11; this one is for Claude Code or another assistant, so skip it when OpenClaw is the only one. First check that this tool can both spawn a builder subagent and specify its model per call (in Claude Code: yes; if the tool cannot: skip this step and write `Model sizing: off` in AGENTS.md › Project rules). If supported, read the defaults from `.satt/procedures/refresh-model-sizing.md` › Propose defaults. Present them to the human, ask to confirm or adjust, then write the confirmed block to AGENTS.md › Project rules:
  ```
  Model sizing: on
  - XS: claude-haiku-4-5-20251001
  - S:  claude-haiku-4-5-20251001
  - M:  claude-sonnet-5-5
  - L:  claude-opus-5-5
  - XL: claude-opus-5-5
  ```
  To update models later, run `/refresh-model-sizing`.
- Reviews: by default after `L` items, and after `M` items that change contracts, tenant isolation, identity or a stored schema.

### Designing screens by drawing
Ask once whether the director wants to design screens by drawing over screenshots of the running product (`/ui-design`; free Excalidraw, no account).
- **Yes:** add `UI / screen layout: director designs (director/ui/), agent builds` to AGENTS.md › Project rules. Offer `director/` (below) with `director/ui/`, and tell them the loop: `/ui-design capture` writes a starter drawing per screen of a web client, they draw and save it as `director/ui/<screen>.excalidraw`, and `/ui-design process <screen>` turns it into the screen's spec.
- **No:** nothing changes; the agent lays out screens. Capture, the layout lint and the catalog still work. No open question and no item is added: drawing is optional, never a prerequisite.

### Protected workspace
If the director wants a space the agent will never touch (screen drawings, mockups, brand assets, notes, third-party API specs), offer to create `director/`. The agent reads files there for context but never creates, modifies or deletes anything inside it (`.satt/rules.md` › Protected space; in Claude Code and OpenClaw a guard blocks it). If they want it:
1. Run `bash "$SATT/install.sh" --director .`, or `bash "$SATT/install.sh" --director-ui .` if they design screens by drawing, which adds `director/ui/`. It makes the folder and a `README.md` that says what it is and that the agent won't touch it, only where they're missing. Don't make them with your own tools: the guards refuse an assistant's writes in `director/`.
2. Ask whether to gitignore it (for large binary assets) or commit it (for drawings and notes). Update `.gitignore` accordingly.

## 9. Feedback template
Replace the `{{CAPABILITY…}}` parts of `validation/TEMPLATE.md` with one section per capability in PRD › Capabilities, usually 3-6. Each gets one fixed scored statement and 1-2 open questions. Update the "Capabilities covered" line to match.

If the capabilities aren't decided yet, leave the placeholders, and add an agent item "Fill the feedback template's capability sections" that depends on that question: `todo` when the human approves it, `proposed` otherwise.

## 10. Verify, commit, hand off
1. Run `bash tools/check.sh` and report the result. For an existing app, also report how many source files are outside every layer.
2. Search for `{{` with `git grep -n "{{" -- '*.md' tools/check.cfg`. Only postponed template sections may remain, and only if an item exists for them. `git ls-files -o -i --exclude-standard -- '*.satt-new' | grep '\.satt-new$'` must print nothing (the grep drops nested clones, which `ls-files` lists as directories).
3. Walk through the checks in `.satt/procedures/align.md`. List the mechanical fixes it finds, and write them after the human approves them; they go into the install commit.
4. **Offer the check workflow** (a GitHub Actions run of `bash tools/check.sh`, with its output kept as an artifact).
   - Ask once, in a first install and in an upgrade (Fast included): "Add a GitHub Actions workflow that runs the check on every pull request and push to main and keeps its output as an artifact? Today a passing check leaves no record off your machine; the artifact is evidence a reviewer can find. How long it's kept is your repository's or organisation's Actions setting." In an upgrade, offer it only if `.github/workflows/check.yml` doesn't exist yet.
   - Only if the human says yes, copy `.satt/templates/check-workflow.yml` to `.github/workflows/check.yml`, then adjust the toolchain steps to the stack from step 3 (delete the others, set the versions the app targets). If the app builds on self-hosted runners, say what to change in the file's comments.
   - Never overwrite an existing `.github/workflows/check.yml`: say it exists and leave it. If the human says no, copy nothing; they can ask for it later.
5. List every file created, changed or deleted (`git status`). Then run `git config user.name` and `git config user.email`. If one prints nothing, ask the human which to use, say that both are saved in every commit, and set them for this project only once they answer (`git config user.name "<name>"`, without `--global`). Don't guess them.
6. **Commit it all in one commit, after the human approves.**
   - Stage everything: `git add -A -- <those files>`.
   - Mark the scripts executable, listing only files that exist (`.claude/hooks` is there with the Claude adapter only): `git add --chmod=+x -- tools/*.sh tools/stacks/*.sh .githooks/pre-commit .githooks/pre-push .githooks/commit-msg`, plus `.claude/hooks/*.sh`.
   - Use the message `chore: install SaaSAllTheThings <version>` (or `upgrade to`). The body names the mode, the stack, and anything you inferred.
7. **The pre-commit, pre-push and commit-msg hooks.**
   - If the check passes, run `bash tools/setup-clone.sh`, which installs them. From then on a commit runs the check's fast tier, or the full tier when it's due, and a push the full tier, unless it changes only documentation (`.satt/rules.md` › Running the check).
   - If the check fails or can't run, leave the hooks off and add an item: "Install the pre-commit, pre-push and commit-msg hooks once the check passes (`bash tools/setup-clone.sh`)", `todo` when the human approves it with the install commit, `proposed` otherwise.
   - If setup-clone exits 4, tell the human what it printed (an existing hook or `core.hooksPath` needs a manual line).
8. **A temporary clone from the skill:** delete it. **Manual install:** offer to delete the SaaSAllTheThings folder from the app. Deleting it is recommended, since upgrades come from a fresh download or the plugin. If the human keeps it, leave it in `.git/info/exclude`.
9. **Offer a "Development" section for the app's README:** clone, then `bash tools/setup-clone.sh`, then the commands.
10. **Tell the human:**
   - what needs their confirmation (inferred PRD text, unconfirmed user stories, open questions, `Decide:` items, human items);
   - how to use it: "do the next task", "plan the next stage", "let's work out <capability>", "validate the user stories", "let me try … in a prototype", "add the Navision integration", "which UI tech for the Windows client?", "research which Azure service fits…", "prepare an acceptance check", "process this feedback", "release to dev", "run a security assessment", "check the docs are aligned", "capture the screens" (the same words work in every assistant; in Claude Code also `/next-task`, `/roadmap`, `/design`, `/prototype`, `/integrate`, `/architect`, `/research`, `/ui-design`, `/acceptance`, `/feedback`, `/release`, `/security`, `/align`, `/tenant`, `/prune`, and `/drift-reset`, which only the human starts, when `/align` keeps finding the same conflict);
   - with the Claude adapter: to restart Claude Code, because skills, hooks and permissions load when a session starts;
   - that every new clone needs `bash tools/setup-clone.sh`.
11. With `openclaw` among the assistants (the `# tools` line of `.satt/manifest`), go on to step 11. Onboarding isn't done before the doctor finds nothing to fix. Otherwise it is done here.

## 11. OpenClaw (only when it is one of the assistants)

Step 2 put the files in the project. OpenClaw also needs a plugin (an add-on that gives it the rules and runs the guards, the scripts that stop risky commands) and four agents (assistants of its own, each with a name) in its config, outside the project: the agent the human talks to and the builder, reviewer and researcher it starts. That config belongs to the human. Everything here runs as the user OpenClaw runs as; when that is another user than yours, the human runs the commands there and tells you what they printed.

1. **Name the agent and choose its model.** Propose a short id, such as the app's name, and let the human choose. Never propose yourself or another agent the human has for other things, such as OpenClaw's `main`: the setup ties the agent to this project and turns off its memory search. An agent whose `cwd` is already this project keeps its id. Ask also which model these agents use: `openclaw models list` names those OpenClaw has. When it isn't OpenClaw's default, add `--model <provider/model>` to the commands in the next two steps, and it is set for all four.
2. **Programs.** Run `node .openclaw/setup.mjs --agent <id>`. It changes nothing in OpenClaw. It lists the programs the workflow and the app's stack need, such as Git, bash, Node and the .NET SDK, each with the folder it is in on this machine, and the optional ones such as the Azure CLI. OpenClaw often runs with a shorter list of program folders than a terminal has, so these folders are saved for these agents. Show the human the list and have them confirm it:
   - **Is each the right one,** where a machine has several? To use another, they put its folder first in the agent's `tools.exec.pathPrepend` (OpenClaw's setting for the folders it looks in first); setup keeps what is there.
   - **Is one missing?** They install it, and you run the command again. One marked optional can be left out.
   - **Does the app use another program?** Add `--also <name,name>` to this command and to the one in the next step.
3. **Print or apply.** The same command printed the config change and the commands. Show both, say what they do, and ask the human which they want. They install the SaaSAllTheThings plugin, let it read the messages to these agents so that it sees a typed approval, and add or update these four agents only. Each agent gets a workspace, which is a folder outside the project for its temporary files. OpenClaw's own instruction files and memory search are turned off for these four, since the project holds the instructions and the records.
   - **Print:** they run the commands themselves.
   - **Apply:** you run `node .openclaw/setup.mjs --agent <id> --apply`. Only after their answer. If you are an OpenClaw agent and the plugin is already installed, it refuses that command, since these are the human's settings: give them the command to run in their terminal, and wait for what it printed.
   - **A model on their own machine or network?** The command then says that OpenClaw may give up on summarising a long conversation, which leaves the agent silent. Offer to raise that time limit: with `--summary-seconds 900` added, the command shows the change. Say that the setting holds for all their agents, not only these four, and add the option to the applied command only on their yes.
4. **Restart.** The human runs `openclaw gateway restart` (the gateway is OpenClaw's background program): it stops what their other agents are doing, so never run it for them.
5. **Choose the models.** A model is the AI itself, and OpenClaw can use several, each named `provider/model`. `openclaw models list` prints them. Ask which ones may build here: one for every item size is fine, or a cheaper one for small items and a stronger one for large ones. Each needs a context window (the text it can hold at once) of 64K tokens or more, set in the model's server and in OpenClaw's `contextWindow` and `contextTokens` for it, the same number in both, since OpenClaw stops at the lower one: with less, the rules and procedures alone fill it.
6. **Test them.** For each chosen model, and for the one these agents have by default, run `node .openclaw/doctor.mjs --model <provider/model>`. It takes the model through five short scenarios, which takes a while with a local model and costs tokens with a paid one: say so first. If you are an OpenClaw agent and it says that the test couldn't run, ask the human to run the same command in a terminal, in the project's folder and as the user OpenClaw runs as. A model that doesn't pass can read and answer, not build. The human can choose another, or let it build anyway with `node .openclaw/doctor.mjs --build-anyway <provider/model>`, which they run themselves; say what the test found it misses.
7. **Write the sizes down.** Follow `.satt/procedures/refresh-model-sizing.md` for OpenClaw: it proposes a model for each item size and, once the human confirms, writes the `Model sizing for OpenClaw` block in AGENTS.md › Project rules. Commit it with the human's approval.
8. **First session.** Ask the human to send the agent a message, such as "What's next?", and run `node .openclaw/doctor.mjs` again. It now also sees that the guards were active in that session, that the git identity is unchanged and that the session left nothing behind.
9. **Tell the human about OpenClaw's own question.** Beside the guards, OpenClaw asks about a program it hasn't been allowed to run before. An answer that allows it for good is theirs to give, and the guards still judge every command after it. That goes for a deploy `[deploy] dev-apps` lets through too.
10. **Done** when the doctor ends with "All good". Fix what it names until it does, and tell the human about each `WARN`.
