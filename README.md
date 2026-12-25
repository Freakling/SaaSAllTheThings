!["All the things" meme: an excited cartoon figure raises a fist against a yellow burst, captioned "SaaS ALL THE THINGS"](https://raw.githubusercontent.com/Freakling/SaaSAllTheThings/assets/saas-all-the-things.png)

# SaaSAllTheThings

**Build a B2B SaaS from scratch, or turn a working proof of concept or an existing app into a mature, modern SaaS, with an AI assistant doing the building.**

Two starting points, one destination: a multi-tenant product that business customers sign in to with their own identity provider, on plans you define, connected to the systems they already run, on an event-driven Azure backend that stays cheap while it's small and grows with use.

- **From scratch:** a short product interview, then the platform is built in small, proven steps, starting with tenancy and sign-in rather than bolting them on later.
- **From a proof of concept or an existing app:** an assessment first (readiness, the user stories the app serves today, roadmap, the workshops to hold), then the app is moved over area by area, behind tests, while it keeps working.

You own the product: what it does, for whom, and in what order. The framework owns the architecture and enforces it: an event-driven Azure Functions backend, separate Windows and mobile clients, OIDC sign-in with federated identity, pooled multi-tenancy that can move a customer to its own deployment later, and enterprise integrations starting with Navision (Dynamics NAV / Business Central). The AI builds within that architecture, tests and keeps the records. Designed to work with any AI coding assistant that reads `AGENTS.md`. Built and tested on Claude Code, and on OpenClaw on Windows; other assistants are untested. Everything lives in your app's own git repository, apart from the plugin and settings OpenClaw needs.

In your app it's `.satt/` for short (SaaS All The Things), and the setup command is `/saasallthethings:saas-all-the-things`.

## Part of Director-Driven Development

This is one of three frameworks built on [Director-Driven Development](https://saemundsson.se/2026/10/07/director-driven-development/), a way of working with AI coding agents: you direct the design, agents build in small, fresh contexts, and the build verifies every change. The same loop runs all three; only the rules the check enforces change.

- [Godot-Director](https://github.com/Freakling/Godot-Director): games in Godot 4
- [App-Director](https://github.com/Freakling/App-Director): web, mobile and desktop apps
- [SaaSAllTheThings](https://github.com/Freakling/SaaSAllTheThings): B2B SaaS on Azure (this one)

New here? Start with the step-by-step guide: [Build a B2B SaaS on Azure with Director-Driven Development](https://saemundsson.se/2026/10/09/build-a-b2b-saas-on-azure-with-director-driven-development/).

## Why

AI writes backend code fast. Without structure, that speed goes wrong in familiar ways:

- **The architecture erodes.** One handler reads the tenant from a header, another calls the database from a client, a third stores a connection string. With SaaSAllTheThings the reference architecture is framework-owned and machine-checked. The only way to deviate is an ADR that you accept, and the check accepts an exception only when an accepted ADR names it.
- **The product drifts.** The AI quietly decides a business rule you never agreed to. Product calls come to you as 2-4 options with a recommendation. Only your choice is written down, and anything undecided goes on an open-questions list instead of being guessed.
- **"Done" means "it compiled".** One check defines "works": the architecture rules hold, the build passes and the tests pass. It runs before every commit that touches code and before every push that changes more than documentation, and in Claude Code also before the AI ends its turn.
- **Single-tenant habits stay.** Tenant-specific `if`s, a tenant id taken from the request, a cloud bill that grows with every customer. The check fails on the first two, and cost defaults (serverless, consumption) cover the third.
- **Context gets lost between sessions.** A few plain files hold everything: the product document, a decision log, ADRs, integration contracts, the task queue and an architecture table. Each fact has one home, so any session picks up where the last one stopped.

## Three tenets
- **Low cost.** In tokens: a small always-loaded core, procedures and reference topics loaded only when used, builds in a fresh context. In Azure: Flex Consumption Functions, serverless Cosmos DB, one Service Bus namespace, log caps and budgets. Anything bigger needs an ADR.
- **Small iterations.** One item, one commit. Items are sized S, M or L, and L items are split. Vertical slices that work end to end beat layers built one at a time. Plans go at most one stage ahead.
- **Many files.** One type per file, one function per file, one handler per use case, one Bicep module per resource, one reference topic per file. The check fails source files over the size limits.

## How to use it

> You've read this far, so SaaSAllTheThings may be what you're looking for. It's free and open source, and if it helps you build your SaaS, a tip on Ko-fi or a sponsorship on GitHub helps me keep building it. I greatly appreciate your support.
>
> <a href='https://ko-fi.com/Q6J027VJG1' target='_blank'><img height='36' style='border:0px;height:36px;' src='https://storage.ko-fi.com/cdn/kofi5.png?v=6' border='0' alt='Support me on Ko-fi' /></a> <a href='https://github.com/sponsors/Freakling' target='_blank'><img height='36' style='border:0px;height:36px;' src='https://img.shields.io/badge/Sponsor_on_GitHub-ea4aaa?style=for-the-badge&logo=githubsponsors&logoColor=white' border='0' alt='Sponsor me on GitHub' /></a>

### Start here

Before you install, write your product brief in your own words. Copy the [template at this release](https://raw.githubusercontent.com/Freakling/SaaSAllTheThings/v0.19.0/project/product/director-brief.md) to `product/director-brief.md` in your app, and fill in what you know: onboarding reads it after the install and asks only what you left open. It also carries your enterprise architecture, requirements, security requirements and control frameworks, which the assessment and every build read too.

### Assess first (optional)

Not sure yet what it would take? The `saas-assessment` skill analyses an existing app without changing it, and writes a report: how ready the app is (scored, with evidence), the user stories it serves today (written from the code, for you to confirm), the development roadmap by stage with rough effort, the decisions to make, and the workshops to hold, each with participants, preparation, a timed agenda and methods. It asks your stack preference first. Install the skill as below (it comes with the plugin, or `npx skills add Freakling/SaaSAllTheThings`), then ask "what does it take to make this app a SaaS?". The workshops' notes, and the report, feed onboarding later, so nothing is asked twice.

### Design sessions, anywhere

Architecture and product decisions, integration contracts and workshops don't need a terminal. The `saas-design-session` skill runs them in Claude Code, Cowork or the Claude apps (web, desktop, mobile), with or without your app's repository. It carries the reference architecture and the workshop playbook with it, so it argues from the same rules as everything else: options with a recommendation, complying with the reference first, you deciding.

Ask it things like "which data store should we use?", "what should Navision own?", "prepare the integration workshop" or "scribe this workshop". It prepares agendas and pre-reads, keeps time and records decisions during a workshop, and ends each session with notes, including ADR drafts for architecture decisions. Outside your repository you download the notes. Put them in your app's `assessment/workshops/`, and "process the workshop notes" in Claude Code turns them into records (or onboarding does, if SaaSAllTheThings isn't installed yet). In an app with SaaSAllTheThings installed, the skill writes the records itself, through the app's own procedures.

### Install

Your app needs git (`git init` if it has none) and no uncommitted changes. You also need bash (on Windows it comes with Git for Windows), and the toolchain of your backend stack: the .NET SDK 8+ for the default.

**Option 1: the Claude Code plugin.** In Claude Code:

```
/plugin marketplace add Freakling/SaaSAllTheThings
/plugin install saasallthethings@saasallthethings
```

The plugin installs the latest release. Then open a new Claude Code session in your app's folder (or run `/reload-plugins`), and run `/saasallthethings:saas-all-the-things`.

**Option 2: manual install.** Put the latest release in your app's root folder as a folder named `SaaSAllTheThings`. The release's tag is `v` followed by its version number, and the [Releases page](https://github.com/Freakling/SaaSAllTheThings/releases) shows the latest one. Either run `git clone --branch <tag> --depth 1 https://github.com/Freakling/SaaSAllTheThings.git SaaSAllTheThings` there, replacing `<tag>` with it, or download that release's source zip from the Releases page and rename the extracted folder. Then ask your assistant:

> Read SaaSAllTheThings/ONBOARDING.md and follow it to install SaaSAllTheThings into this project.

**Option 3: the skills CLI** (installs the skill for the assistant you choose; in Claude Code it becomes a slash command):

```
npx skills add Freakling/SaaSAllTheThings
```

Then ask your assistant to "SaaS all the things" in your app's folder. The skill clones this repository's matching release into a temporary folder outside your app, and follows ONBOARDING.md from there.

Either way, onboarding works out whether this is a new app, an existing app or an upgrade. It then:
1. finds which AI assistants you have, Claude Code and OpenClaw, asks which of them will work on the app, and installs the files for those;
2. settles the backend stack with you: for an existing app it asks your preference, keeps your stack if it's compatible, and otherwise lists the compatible ones;
3. interviews you (new app) or reads the existing app, including its single-tenant habits and secrets, or reads the product brief you wrote yourself in `product/director-brief.md` (an alternative or an addition; it adds the architecture, requirements and control frameworks the customer must meet, and gives everything that follows its context);
4. writes the first stages of the roadmap to SaaS into `TASKS.md`;
5. ends with one commit for you to approve.

With OpenClaw it then sets up the project's agents there, shows you which programs they will use, lets you choose the models and tests whether they can follow the procedures. It ends when `node .openclaw/doctor.mjs`, a script that checks the setup, finds nothing to fix.

Afterwards, restart Claude Code so the new commands load. Each new clone of the app later needs one command: `bash tools/setup-clone.sh`.

**With an assistant other than these two:** tell onboarding, and it installs the tool-neutral core only (`--tools none`). Your assistant reads `AGENTS.md`, which points it to `.satt/rules.md` and the procedures. The core is tool-neutral: rules, procedures, the check and the git pre-commit hook work the same everywhere. Fresh-context builds, the reviewer and researcher, model sizing and the hooks that block risky commands depend on your assistant supporting subagents and hooks.

### Upgrade
- **Plugin:** run `/plugin marketplace update saasallthethings` and then `/plugin update saasallthethings@saasallthethings`. Start a new session in the app and run `/saasallthethings:saas-all-the-things` again.
- **Manual:** put the new SaaSAllTheThings folder in the app, and ask for ONBOARDING.md again.
- **Skills CLI:** run `npx skills add Freakling/SaaSAllTheThings` again, then ask for the upgrade.

Only the framework's own files are replaced, and your edits to them are kept. When a new version also changes a file you edited, the new version is written next to it as `<file>.satt-new` for you to merge.

### Day to day

| Say | What happens |
|---|---|
| "Do the next task" (`/next-task`) | Builds the next ready item (high-severity bugs first), proves it with the check, updates the records, and asks you to approve the commit. |
| "Do the next 3 tasks", "Work through the queue", "Grab tasks until you're blocked" | The same, item after item, committing each without pausing, until one needs you. |
| "Assess the app", "Which workshops do we need?" (`/assess`) | A read-only assessment report: readiness, the user stories the app serves today (written from the code, for you to confirm), the roadmap by stage with rough effort, and the workshops with their agendas. "Process the workshop notes" turns a session's decisions into records. |
| "Plan the next stage" (`/roadmap`) | Writes the next stage of the roadmap to SaaS as small items. |
| "Which open questions block development?" (`/design questions`) | Ranks the open product questions by what they unblock, with options and a recommendation for each. |
| "Let's work out {capability}" (`/design {topic}`) | A design session. Your decisions become PRD text, decision-log lines, user stories and task items, once you approve a summary of them. |
| "Validate the user stories" (`/design validate the stories`) | You confirm, correct or drop each user story the recently built items served, and each one still unconfirmed. `/next-task` proposes it every 10 built items (`tools/check.cfg` › `[stories] every`); you can decline. |
| "Prototype {idea}", "Let me try {change} quickly" (`/prototype {name}`, then `/prototype harvest {name}`) | Tries a change fast, before it's built against the product: a new git worktree beside your app on a `proto/{name}` branch, where you open a second session that is outside the loop (no items, records, reviews or check on its commits; the guard and the secrets scan stay on, it runs on your machine and deploys nowhere, dev included, and nothing is pushed or merged: a pre-push hook refuses a `proto/` branch). You keep notes on what you tried and how it felt in its `PROTOTYPE.md`, and with a web client, `/ui-design` captures before and after let you compare. The harvest, back in your main session, is a product session on the prototype's diff and your notes: you decide what becomes decisions, user stories and items, which are built from main with the check and reviews, and anything that went against the reference architecture goes through `/architect` and an ADR you accept; the prototype's code is never merged. Then it offers to remove the worktree; deleting the branch is yours to run (`git branch -D`). `/prototype list` shows the prototypes. |
| "Which UI tech for the Windows client?", "Can we use SQL instead?" (`/architect`) | An architecture session: options with "comply" first, then an ADR that you accept. |
| "Research which Azure service fits {need}", "What does our security framework require for {topic}?" (`/research {question}`) | A read-only researcher looks into one question in a fresh context and saves a dated note in `product/research/`: the conclusion, the options, the sources with a confidence, and a recommendation, with an ADR-ready summary for an architecture question. It informs; you decide. Product and architecture sessions ask it for facts they don't have, and you can queue a research item (`R1`, `R2`, ...) for later. |
| "Capture the screens", "Redesign the orders screen", "Process my drawing", "Verify the orders screen" (`/ui-design`) | Opens your web client on this machine in headless Chromium (Node and Playwright, installed once in `tools/ui/`; the check never needs them), signed in as test users of seeded test tenants, and captures each screen at each size, with a numbered map of its elements and a layout lint (squeezed text, off-screen or unreachable controls, a dialog without focus), and writes a starter drawing per screen. You draw over it in Excalidraw (free, no account) and save it in `director/ui/`; `process` reads exactly what you drew, asks about what it can't tell, and records the layout once in `product/ui/<screen>.md`; the build follows that spec, and `verify` captures the built screen, lists its deviations and writes a compare image of your drawing's screenshot beside the result. Data is seeded through the API, never a real tenant's, and capture opens only this machine, or the dev environment you name, never prod. Drawing is optional; capture and lint work without it. Native Windows and mobile clients get capture later. |
| "Add the Navision integration" (`/integrate navision`) | Works out the integration contract with you (direction, system of record, conflicts), then plans it in stages. |
| "Onboard tenant {customer}" (`/tenant`) | A readiness check and the human steps for a new customer: consent, plan, connections. |
| "Prepare an acceptance check", "Process it" (`/acceptance`) | A checklist of what's been built that needs a human eye in a running app; you tick Works or Broken. |
| "New feedback report", "Process this feedback" (`/feedback`) | Turns a customer or pilot session into bugs, score trends and product proposals. |
| "Release to dev" (`/release dev`) | Check, what-if, deploy and smoke test, each step with your approval; new code for dev can go without it if you say so (`[deploy] dev-apps` in `tools/check.cfg`). Production is yours to run. |
| "Run a security assessment" (`/security`) | Validates what is built against the OWASP Top 10 (2025) and API Security Top 10: the installed tools first (dependency audits, the check's secrets, tenant and network rules, Semgrep), then a read-only reviewer goes through the checklist in `.satt/reference/owasp.md` citing file and line. Findings become bug items, high first; what only people can do comes to you as a list; the report goes to `assessment/security/`, and the OWASP rows of `compliance/mapping.md` are updated. A release runs it first when something was built since the last report (or there is none), and an open high OWASP bug blocks the release unless an accepted ADR deviates from that item. `/next-task` proposes it every 10 items (`tools/check.cfg` › `[security] every`); you can decline, and a run of several items carries on and only names it. |
| "Check the docs are aligned" (`/align`) | A consistency pass. Drift fixes are written once you approve them; gaps and conflicts come to you. |
| "Reset the design" (`/drift-reset`), only when you start it | For when a principle has been built two ways and `/align` keeps finding it: describes the system as built, maps each interpretation, you rewrite the design where it splits, and the rebuild is planned as items. `/drift-reset postmortem` afterwards turns what drifted into checks. Align often, reset when you have to. |
| "Prune the task list" (`/prune`) | Moves done items to `TASKS-archive.md`. |

Running two sessions that build at once? Give each its own git worktree; the rule and its reason are in `framework/.satt/rules.md`, under "Two sessions that build at once".

```
you, a customer or a pilot has an idea
        │
        ▼
product session ── options + a recommendation ── you decide ──► PRD + decisions.md + user stories + TASKS.md items
        │                                       architecture call? ──► /architect ──► ADR you accept
        ▼
next task ── builds the next ready item ── tests ── bash tools/check.sh ──► commit (you approve)
        │
        ▼
acceptance check (does each built rule work?)  ·  feedback (does it help the customer?)
        │
        ▼
bugs and product proposals ── you decide ── repeat
```

---

## What this is

### Who does what
| | Responsible for |
|---|---|
| **You** | The product: capabilities, UX, plans and pricing, priorities, customers, which system owns which data; accepting ADRs; approving commits and deploys. |
| **The framework** | The architecture: `.satt/reference/`, enforced by the check. It changes upstream in SaaSAllTheThings, or for one project through an ADR you accept. |
| **The AI assistant** | Code, tests, infrastructure as code, contracts, the records; proposing options and ADRs. |

### What gets installed in your app
```
your-app/
│  yours: never overwritten
├── AGENTS.md                   for every assistant: project facts, layout, architecture table, project rules
├── CLAUDE.md                   "@AGENTS.md", for Claude Code
├── TASKS.md                    milestones (the SaaSAllTheThings stages) and the queue (tasks, bugs and research)
├── product/prd.md              the product's current requirements, and Open Questions
├── product/director-brief.md   a product brief template for you to fill in, in your own words (optional): the enterprise architecture, requirements, security requirements and control frameworks; onboarding and the assessment read it first and never edit it
├── product/decisions.md        why: one line per product decision
├── product/user-stories.md     the roles the product serves, and why each feature is built: their stories, confirmed by you; each feature item and capability names the ones it serves
├── product/research/           dated research notes, one per topic; the decision line or the ADR links to its note
├── adr/                        architecture decision records: choices and accepted deviations
├── integrations/<system>/      one contract per external system (written by /integrate)
├── assessment/                 assessment reports and workshop notes (written by /assess), security assessments in security/ (/security)
├── resets/                     design drift resets: as built, interpretations, postmortem (written by /drift-reset)
├── validation/TEMPLATE.md      the feedback template, one section per capability
├── tools/check.cfg             the stack, the layers' folders, size limits, the security assessment and stories validation cadence
├── tools/ui/screens.mjs        the screen catalog: each web client screen, its route, the test tenant it opens as, its states
├── tools/ui_capture.cfg        capture sizes and seed, the web client to open, the test tenants, lint thresholds, verify tolerance
├── product/ui/                 one spec per screen (and a gitignored captures/ folder); README.md says how to draw
├── director/ui/                your screen drawings (you create director/; the agent only reads it)
│
│  the framework's, tool-neutral: updated on upgrade
├── .satt/rules.md              the workflow rules, loaded through AGENTS.md
├── .satt/reference/            the reference architecture, one topic per file (the authority)
├── .satt/procedures/           next-task · build · assess · roadmap · design · prototype · architect · research · integrate ·
│                               ui-design · tenant · acceptance · feedback · release · align · drift-reset · prune · review
├── .satt/research-domain.md    what the researcher adds for SaaS on Azure: Azure guidance, the reference architecture,
│                               the customer's security framework, ADR-ready summaries
├── .satt/templates/            ADR, integration contract and assessment templates
├── .satt/workshops/            the workshop playbook: one file per workshop, agendas and methods
├── .satt/tasks.md              the TASKS.md item format
├── tools/check.sh, archcheck.awk, cfg.sh, stacks/   the check, and one profile per backend stack
├── tools/records.sh            the records gate: a summary's exact lines, the human's approval of them, and the commit check
├── tools/setup-clone.sh        per clone: toolchain, dependencies, the pre-commit, pre-push and commit-msg hooks
├── tools/stories.sh            whether the user stories are due for validation
├── tools/prototype.sh          a prototype's git steps: its worktree, branch and notes; list, harvest, remove
├── tools/ui_capture.sh, tools/ui/  screen capture, element map, layout lint, drawing reader, compare and verify (Node and Playwright)
├── .githooks/pre-commit        runs the records gate (not in a prototype) and scans for secrets on every commit (a scan that can't run blocks it), and runs the check before commits that touch what it counts: the fast tier, or the full tier when it's due (not in a prototype)
├── .githooks/pre-push          runs the check's full tier before a push, unless it changes only documentation, and refuses a push of commits from a prototype's checkout, and a prototype's proto/ branch or its commits under another name
├── .githooks/commit-msg        asks a commit that carries approved record lines to name the approval (Approved: ...)
├── validation/README.md        how acceptance checks and feedback reports work
│
│  the framework's, Claude Code adapter: updated on upgrade
├── .claude/skills/             /next-task and the rest: each points to its procedure
├── .claude/agents/             builder (builds each item in a fresh context) · reviewer and researcher (read-only)
├── .claude/hooks/              runs the check's fast tier before a turn ends, for a session that changed code; blocks risky
│                               git and Azure commands; asks you before a push to main, a merge, a tag, a release, a change of git's
│                               settings or an Azure command, and before framework files change or an ADR is accepted; records your approval of a summary and stops record writes no approval
│                               covers; keeps out of director/ and .git; says at session start when the project
│                               is behind the latest release and which processes outlived the shell that
│                               started them
├── .claude/settings.json       permissions, hooks, timeouts
│
│  the framework's, OpenClaw adapter: updated on upgrade
├── .openclaw/setup.mjs         sets up the project's agents in OpenClaw: yours, the builder, the reviewer, the researcher
├── .openclaw/programs.mjs      finds the programs the workflow and your app's stack need, such as Git, Node and the .NET SDK
├── .openclaw/doctor.mjs        checks the setup, and tests whether a model can follow the procedures
├── .openclaw/plugin/           gives sessions in the project the rules, runs the same guards and records your typed
│                               approval of a summary; setup.mjs installs it into OpenClaw
└── .agents/skills/             the same skills, copied from the Claude Code adapter by the installer
```
An app gets the adapters you choose: `install.sh --tools claude` (the default), `openclaw`, `claude,openclaw`, or `none` for the core only. OpenClaw is an AI assistant that runs on a machine and that you chat with; [ONBOARDING.md](ONBOARDING.md) › OpenClaw sets it up.

**Where files go in OpenClaw.** OpenClaw gives each of its agents (an assistant with a name of its own) a folder of its own, called its workspace. SaaSAllTheThings' agents work as they do in Claude Code: your git repository holds the app and all its records, and the workspace, outside the repository, holds only temporary files, such as a script the agent tries something with. Setup turns off OpenClaw's own instruction files and memory search (its way of keeping notes from earlier sessions) for these agents, so what is decided is written in your project and not remembered somewhere else. It also shows you which programs the agents will use. Your other OpenClaw agents stay as they are.

Machine-local and gitignored: `.satt/state/` (check logs, caches and the approvals of record summaries), `.claude/settings.local.json`, `product/ui/captures/`, `tools/ui/node_modules/` and `tools/ui/.auth/` (test users' saved sign-ins).

### The architecture, briefly
The full reference is in `.satt/reference/`, one topic per file; the assistant reads the topics an item touches.
- **Layers:** contracts, domain, application, infrastructure, integration, host, platform, client. Each may depend only on the ones `layers.md` lists. The domain is pure; hosts (the Azure Functions) are thin.
- **Event-driven:** commands on queues, events on topics (Service Bus), state and its events saved together through an outbox, idempotent consumers, versioned contracts.
- **Tenancy:** pooled. The tenant comes from the validated token, never from the request; every record and message carries it; tenants differ by registry data, never by code. A tenant can move to its own deployment later.
- **Identity:** OIDC with Entra ID (multi-tenant, so customers sign in with their own directory; External ID for those without one). Clients use auth code with PKCE. Managed identities and federated credentials everywhere: no secrets in code, config or apps.
- **Clients:** a Windows app and a mobile app, separate and thin. They depend on the contracts only; each one's UI tech is an ADR.
- **Integrations:** one anti-corruption layer and function app per external system, a contract you decide (direction, system of record, conflicts), no network calls in tests.
- **Cost:** serverless and consumption SKUs, log caps, a budget per environment.

### The rules, briefly
The full rules are in `.satt/rules.md`, and the assistant reads them every session.
- **You decide the product.** The assistant offers options and a recommendation, never answers an open question itself, and marks undecided values `PLACEHOLDER`.
- **Nothing is written until you approve a summary of it.** A session holds your answers in the conversation, then shows every file, line, item, story and ADR status it will write; a message that changes the scope re-opens the options. An ADR is accepted by your approval of the summary that lists it. The approval is tied to the lines shown, and the commit refuses record lines no approval covers.
- **What the assistant files by itself is `proposed`,** and nothing builds it until you approve it. The one exception is a bug that restores what the PRD or a confirmed story already states (`[records] bugs` in `tools/check.cfg`).
- **The framework decides the architecture.** A build that can't comply stops and asks; deviations are ADRs you accept.
- **Each fact lives in one place,** and is updated in the same change that makes it untrue.
- **Done means the check passes,** and the work is committed only with your approval.
- **Guarded commands:** in Claude Code, force-push, `reset --hard`, `--no-verify`, deleting Azure resources, reading Key Vault secrets and creating client secrets are blocked by a hook. So are `git cherry-pick`, `revert`, `rebase` and `am`, which commit past the records gate, writes into `.git`, and approving a record summary from the assistant's shell. Deploys and cloud changes ask you first (except new code for the function apps of your dev environment that you name in `tools/check.cfg` › `[deploy] dev-apps`, which is empty until you fill it in), and so do a push to main, master or the remote's default branch, a merge of a pull request, a tag, a GitHub release and a change of git's settings, each time. Shell commands that write, move or delete in `director/` are blocked, as edits there are.
- **Guarded records:** a commit that changes the PRD, the decisions, an ADR that isn't just proposed, a confirmed user story, or the items (one added, moved on from `proposed` or removed before it's done, or with changed outcomes) is refused unless you approved a summary with exactly those lines. In Claude Code you approve with a message that is only an approval word (`ok`, `approve`, `yes` or your own `[approval] words`) or the Approve option of a question; with another assistant, and for an edit of your own, with `bash tools/records.sh approve` in your own terminal.

### Context and token use

The orchestrator (main session) and the builder (builder subagent) are deliberately separate contexts. Each optimises differently.

**The main session (orchestrator)**
- **Small at the start.** A session starts with `AGENTS.md` and `.satt/rules.md` (~10 KB). Each procedure and each reference topic loads only when an item touches it.
- **Stays small across items.** The main session picks items, records decisions, updates TASKS.md, and approves commits. It never reads the files being changed. After it hands an item to the builder and the report comes back, its context holds only that ~20-line report: not the source files, test output or check logs.
- **Nothing to hand off between sessions.** TASKS.md, the commits, AGENTS.md, the PRD and the ADRs hold everything. Once an item is committed, a new session (or `/clear` in Claude Code) loses nothing. An item interrupted mid-build gets a one-line `Note:` in TASKS.md; the next session reads it and resumes.
- **Design sessions: clear after each commit.** Once a product or architecture session's commit lands, the conversation has no value left: every decision is in the PRD, `decisions.md` and ADRs. `/clear` before the next topic. The procedures remind you at the end of each session.

**The builder subagent (builder)**
- **Fresh context per item.** In Claude Code, each build runs as a separate `builder` subagent that starts with an empty context. It reads only what the item needs: the files in `Touches`, the relevant AGENTS.md rows, the PRD sections and user stories named in the item, and the reference architecture topics the work touches. It builds, runs the check, and returns a structured ~20-line report.
- **Isolation prevents accumulation.** Because the builder is isolated, the main session never carries the file contents, check logs or edit history. A session that works through ten items stays about as lean as one that worked through one.
- **The report is the only channel.** The builder's report fields (`Files`, `Systems`, `Contracts`, `Found`, `For the human`) give the main session exactly what it needs to update the records and decide what's next: no more.

**The reviewer subagent (read-only, also isolated)**
- For `L` or `XL` items, and `M` items touching contracts, tenant isolation, identity or a stored schema, a separate `reviewer` subagent checks the diff in its own fresh context before the commit. Findings go back to the main session as a ranked list; code findings are rebuilt, out-of-scope findings become new TASKS.md items.

**The researcher subagent (read-only, also isolated)**
- A question that needs facts nobody has checked goes to a `researcher` subagent, which reads the project's records and the web in its own fresh context and returns a note. The main session writes the note to `product/research/`, so a long search never fills its context, and later sessions reuse the note. It has `Read`, `Grep`, `Glob`, `WebSearch` and `WebFetch`: no edit, write or shell tool. Confidential project text never goes into a public search query.

**Parallel sessions (design + coding)**
- Two sessions can run at once, one designing and one building, and sessions that build at the same time each take a git worktree. A claim in TASKS.md protects only its own worktree, so only one session per project picks items; the others name the item they work on.

```mermaid
sequenceDiagram
    participant H as You
    participant M as Main session (orchestrator)
    participant B as Builder subagent (fresh context)
    participant Rev as Reviewer subagent (fresh context)
    participant R as Git records (TASKS.md, commits, PRD, ADRs)

    Note over M: starts with AGENTS.md + rules (~10 KB), loads procedures lazily

    H->>M: /next-task
    M->>R: grep candidates, read item
    M->>R: claim item as in-progress
    M->>+B: item ID and full text
    Note over B: reads Touches, Architecture rows, PRD sections, reference topics
    B->>B: build, then run check.sh
    B-->>-M: ~20-line report
    Note over M: keeps only the report: not source files, test output or check logs

    opt L/XL item, or M item touching contracts/isolation/identity/schema
        M->>R: git diff to review.diff
        M->>+Rev: item ID, report, check result
        Rev-->>-M: ranked findings
        M->>+B: rebuild with findings
        B-->>-M: updated report
    end

    M->>R: mark done, update TASKS.md and AGENTS.md
    M->>H: approve commit?
    H->>M: approved
    M->>R: commit

    Note over R: records are the handoff: /clear or a new session loses nothing
```

**Model sizing** (recommended on): each item size maps to its own build model in AGENTS.md › Project rules. Claude Code defaults: XS and S to Haiku, M to Sonnet, L and XL to Opus. A size without an entry uses the session model, and a failed build retries once on the next size's model. Onboarding writes the mapping; `/refresh-model-sizing` updates it, or tells you if your assistant can't choose a model per subagent.

### The check
`bash tools/check.sh` runs four steps:
1. the architecture rules (`tools/archcheck.awk`): layers, a pure domain, the tenant from the token only, no tenant-specific code, no secrets, versioned events and commands, file sizes, cost SKUs in Bicep;
2. the backend stack's build and tests (`tools/stacks/<stack>.sh`: dotnet, typescript, python, or none);
3. the Bicep files in `infra/`, when the Bicep CLI is installed;
4. `tools/check.local.sh`, if the app has one (client builds, emulator tests).

That is the full tier. `bash tools/check.sh --fast` runs step 1 over the whole project, then only the steps the change from the last commit touches; a build, a commit and the end of a turn run it, as the full tier where the change needs it (a dependency, a toolchain setting, a file under `tools/` or a `[tests] full-when` path), and the full tier runs when it's due (`bash tools/check.sh --due` says), before a push and for a release (`.satt/rules.md` › Running the check). `bash tools/check.sh --architecture` runs step 1 alone in seconds, with no toolchain. The check exits 0 on pass, 1 on fail, and 3 when it can't run. It never calls Azure, the network or an external system, and remembers the last passing state so hooks don't rerun it when nothing changed.

### Customising
- **Workflow rules** that differ for one app go in AGENTS.md › Project rules, where they win over the defaults.
- **Architecture** that differs for one app goes in an ADR (`/architect`). Its `Exception:` lines are the only thing that excuses a check failure.
- **The framework itself:** edit `framework/` (installed files) or `project/` (seeds for new apps), add the change to `CHANGELOG.md`, and run `bash selftest.sh`. Then upgrade your apps.

### This repository
| Path | |
|---|---|
| `ONBOARDING.md` | what the assistant follows to install or upgrade |
| `install.sh` | copies the files deterministically, keeps your edits, writes a manifest (`--tools claude,openclaw\|none`) |
| `framework/` | installed into each app: the tool-neutral core, plus `.claude/` for Claude Code and `.openclaw/` for OpenClaw |
| `project/` | seeds for the app's own files, copied only when missing |
| `.claude-plugin/`, `skills/` | the Claude Code plugin, and the same skills for the skills CLI (`npx skills add`): `saas-all-the-things` installs, `saas-assessment` assesses an app before installing, `saas-design-session` runs design sessions and workshops anywhere |
| `examples/order-desk/` | a small app that uses the workflow: a worked example, and the self-test's fixture |
| `examples/scenarios.md` | prompts to try after changing the framework, to check that behaviour still holds |
| `bundle.sh` | copies the reference, playbook and session procedures into `skills/saas-design-session/references/` (`bash bundle.sh`; the self-test fails if the copy drifts) |
| `selftest.sh` | tests the installer, the architecture check and the hooks (`bash selftest.sh`) |
| `CHANGELOG.md` | what changed, and the upgrade steps for apps |
| `.claude/CLAUDE.md` | instructions for an assistant working on SaaSAllTheThings itself |

Privacy: SaaSAllTheThings runs on your machine and sends nothing anywhere, apart from a release check at most once a day; see [PRIVACY.md](PRIVACY.md).

## License
MIT © 2026 Vikingur Saemundsson: see [LICENSE](LICENSE). Installed apps carry a copy in `.satt/LICENSE`.
