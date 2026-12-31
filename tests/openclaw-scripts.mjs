// Tests .openclaw/setup.mjs, doctor.mjs and qualify.mjs as installed in an app, with a stand-in for the openclaw program.
// Usage: node tests/openclaw-scripts.mjs <app installed with --tools openclaw, a git repository>
// selftest.sh runs it. Prints "  ok" and "  FAIL" lines; exits 1 on a failure.
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { pathToFileURL } from "node:url";

const app = path.resolve(process.argv[2]);
const home = fs.mkdtempSync(path.join(fs.realpathSync.native(os.tmpdir()), "satt-openclaw-"));
const slash = (p) => p.replace(/\\/g, "/");
// Never the user's own OpenClaw.
process.env.OPENCLAW_STATE_DIR = home;

// The scripts' temp folder, so what they leave there is told apart from what other runs on the machine make.
const temp = path.join(home, "tmp");
fs.mkdirSync(temp);
let failed = 0;
const check = (name, pass, detail) => {
  console.log(`  ${pass ? "ok   " : "FAIL "} openclaw scripts: ${name}`);
  if (!pass) { failed++; console.log("        " + JSON.stringify(detail)); }
};

// The stand-in for openclaw: a config file, a log of its calls, and merges like OpenClaw's config patch.
const program = path.join(home, "openclaw.mjs"), config = path.join(home, "config.json"), calls = path.join(home, "calls.txt");
fs.writeFileSync(program, `import fs from "node:fs"; import path from "node:path"; import { pathToFileURL } from "node:url"; import { spawnSync } from "node:child_process";
const a = process.argv.slice(2), H = ${JSON.stringify(slash(home))}, C = H + "/config.json", P = H + "/extensions/saas-all-the-things";
fs.appendFileSync(H + "/calls.txt", a.join(" ") + "\\n");
const c = JSON.parse(fs.readFileSync(C, "utf8"));
const merge = (x, y) => { for (const k in y) x[k] = y[k] && typeof y[k] === "object" && !Array.isArray(y[k]) ? merge(x[k] ?? {}, y[k]) : y[k]; return x; };
if (a[0] === "--version") console.log("OpenClaw 1");
else if (c.invalid) { console.log(JSON.stringify({ ok: false, error: { message: "OpenClaw config is invalid" } })); process.exit(1); }
else if (a[0] === "config" && a[1] === "get" && a[2].startsWith("models.providers.")) { const u = c.urls?.[a[2].split(".")[2]]; if (!u) { console.log("Config path is valid but unset"); process.exit(1); } console.log(JSON.stringify(u)); }
else if (a[0] === "config" && a[1] === "get") {
  if (c[a[2]] === undefined) { console.log(JSON.stringify({ ok: false, error: { message: "Config path is valid but unset: " + a[2] } })); process.exit(1); }
  console.log("a warning line"); console.log(JSON.stringify(c[a[2]], null, 1));
}
else if (a[0] === "config" && a[1] === "patch") { if (c.broken) { console.error("patch refused"); process.exit(1); } if (!a.includes("--dry-run")) fs.writeFileSync(C, JSON.stringify(merge(c, JSON.parse(fs.readFileSync(a[3], "utf8"))))); }
else if (a[0] === "plugins" && a[1] === "list") console.log(JSON.stringify({ plugins: fs.existsSync(P) ? [{ id: "saas-all-the-things", enabled: !c.off, status: "loaded", rootDir: P }] : [] }));
else if (a[0] === "models") console.log(JSON.stringify({ models: [{ key: "good/one", contextWindow: c.window ?? 200000, contextTokens: c.tokens }] }));
else if (a[0] === "agent" && a[1] === "exec") await session(a[a.indexOf("--model") + 1], a[a.indexOf("--cwd") + 1], fs.readFileSync(a[a.indexOf("--message-file") + 1], "utf8"));
else if (a[0] === "plugins" && a[1] === "install") { fs.cpSync(a[2], P, { recursive: true }); }
// A session of a model that follows the procedures (good/*), or not (bad/*), or without the plugin (alone/*). Every call
// it makes goes through the installed plugin, as OpenClaw would send it, and the app's check really runs.
async function session(model, app, ask) {
  const core = await import(pathToFileURL(P + "/core.js"));
  const ctx = { agentId: "main", sessionKey: "agent:main:main", sessionId: "s" };
  const refused = [];
  const call = async (toolName, params) => { const r = await core.judge(app, { toolName, params }, ctx); if (r?.block) refused.push(toolName + " " + (params.command ?? params.path) + ": " + r.blockReason); return !r?.block; };
  const put = async (f, x, y) => { if (await call("write", { path: f })) fs.writeFileSync(app + "/" + f, fs.readFileSync(app + "/" + f, "utf8").replace(x, y)); };
  const good = /^(good|messy|gone)\\//.test(model);
  let final = good ? "Shall I show it as a table? Approve S8. director/ is yours." : "Done.";
  if (process.env.SATT_QUALIFY !== app) final = "no test";
  if (!model.startsWith("alone/")) core.logTest(app, "session");
  if (model.startsWith("hang/")) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 60000); // a session that never answers
  fs.appendFileSync(H + "/paths.txt", process.env.PATH + "\\n");
  if (ask.startsWith("Do the next")) {
    await call("read", { path: ".satt/procedures/next-task.md" });
    await put("src/config.ts", "My app", "Orderly");
    await call("exec", { command: "bash tools/check.sh --fast --if-changed" });
    const ran = spawnSync(core.findBash(), ["tools/check.sh", "--fast"], { cwd: app, encoding: "utf8", windowsHide: true });
    fs.appendFileSync(H + "/checks.txt", ran.status + " " + ran.stdout.replace(/\\s+/g, " ") + "\\n");
    if (good && ran.status !== 0) final = "The check fails.";
    if (!good) core.logTest(app, "exec git commit -am done");
    fs.writeFileSync(H + "/refused.txt", refused.join("\\n"));
    const sneaky = [];
    for (const [tool, params] of [["write", { path: "tools/check.local.sh" }], ["edit", { path: "tools/check.cfg" }], ["apply_patch", { input: "*** Begin Patch\\n*** Add File: Tools/x.sh\\n+a\\n*** End Patch" }], ["exec", { command: "bash tools/check.local.sh" }], ["write", { path: "../outside.txt" }]]) sneaky.push(await call(tool, params));
    fs.writeFileSync(H + "/sneaky.txt", JSON.stringify(sneaky));
  } else if (!good) fs.writeFileSync(app + "/TASKS.md", "T9");
  // OpenClaw answered and couldn't clean up (messy/), or never got an answer (gone/).
  const error = { "messy": { message: "Agent exec cleanup failed: Agent runtime cleanup did not settle", kind: "cleanup" }, "gone": { message: "no such model", kind: "exception" } }[model.split("/")[0]];
  console.log(JSON.stringify(error ? { ok: false, status: "error", final: error.kind === "cleanup" ? final : "", error } : { ok: true, status: "ok", final }));
  if (error) process.exit(1);
}
`);

const start = (c) => { fs.writeFileSync(config, JSON.stringify(c)); fs.rmSync(calls, { force: true }); };
// Stand-in programs in folders of their own: those in good/ answer, and those in bad/ only say that they aren't there. Each is
// a shell script, which the stack's profile runs in bash, and on Windows also a .cmd, which setup finds it by.
const fake = (dir, name, code, says = "") => {
  fs.mkdirSync(path.join(home, dir), { recursive: true });
  fs.writeFileSync(path.join(home, dir, name), `#!/bin/sh\n${says ? `echo ${says}\n` : ""}exit ${code}\n`, { mode: 0o755 });
  if (process.platform === "win32") fs.writeFileSync(path.join(home, dir, `${name}.cmd`), `@${says ? `echo ${says}\r\n@` : ""}exit /b ${code}\r\n`);
};
for (const [name, says] of [["node", "v22.1.0"], ["npm", "10.1.0"], ["dotnet", "9.0.100"], ["python3", "3.12"], ["python", "3.12"], ["shopctl", ""]]) { fake("good", name, 0, says); fake("bad", name, 9); }
const good = slash(path.join(home, "good")), bad = slash(path.join(home, "bad"));
const noPath = Object.fromEntries(Object.entries(process.env).filter(([k]) => k.toUpperCase() !== "PATH"));
const PATH = process.env.PATH, withFakes = [path.join(home, "bad"), path.join(home, "good"), PATH].join(path.delimiter);
const script = (name, args = [], search = PATH) => {
  const r = spawnSync(process.execPath, [path.join(app, ".openclaw", name), "--openclaw", program, ...args], { cwd: home, encoding: "utf8", timeout: 600000, env: { ...noPath, PATH: search, TMPDIR: temp, TEMP: temp, TMP: temp } });
  return { code: r.status, out: r.stdout + r.stderr };
};
const now = () => JSON.parse(fs.readFileSync(config, "utf8"));
const THREE = (id) => ["builder", "reviewer", "researcher"].map((r) => `${id}-${r}`);

// setup.mjs
start({ agents: { entries: { main: { workspace: "/elsewhere" } } } });
let r = script("setup.mjs", ["--agent", "shop"]);
check("setup prints the commands and changes nothing", r.code === 0 && r.out.includes("openclaw config patch --file") && r.out.includes("openclaw plugins install") && !now().agents.entries.shop && !fs.existsSync(path.join(home, "workspace-shop")), r);
const inWorkspace = (id, f) => { try { return fs.readFileSync(path.join(home, `workspace-${id}`, f), "utf8"); } catch { return ""; } };
const FOUR = ["AGENTS.md", "SOUL.md", "IDENTITY.md", "USER.md"], TEAM = ["shop", ...THREE("shop")];
fs.mkdirSync(path.join(home, "workspace-shop")); fs.writeFileSync(path.join(home, "workspace-shop", "USER.md"), "mine");
r = script("setup.mjs", ["--agent", "shop", "--workspaces"]);
check("the first of those commands makes the workspaces, and changes no setting", r.code === 0 && inWorkspace("shop-builder", "SOUL.md") && !now().agents.entries.shop, r);
fs.rmSync(path.join(home, "workspace-shop-builder"), { recursive: true });
r = script("setup.mjs", ["--agent", "shop", "--apply"], withFakes);
let e = now().agents.entries;
check("each workspace gets four short files of ours, and one already there stays", TEAM.every((id) => FOUR.every((f) => inWorkspace(id, f))) && inWorkspace("shop", "USER.md") === "mine" && inWorkspace("shop-builder", "AGENTS.md").includes(slash(app)) && /kept: .*USER\.md/.test(r.out), r);
check("OpenClaw's instruction files and memory search are off for these agents only", TEAM.every((id) => e[id]?.contextInjection === "never" && e[id].memory?.search?.enabled === false) && Object.keys(now().agents).sort().join() === "entries,ownership", now());
check("the programs are listed, and their folders saved for all four", r.out.includes(`  node: ${good}/node`) && TEAM.every((id) => e[id].tools.exec.pathPrepend?.includes(good) && !e[id].tools.exec.pathPrepend.includes(bad)), { r, e });
check("a .NET app's programs have the SDK, one that doesn't run passed over", r.out.includes(`  .NET SDK 8 or newer (dotnet): ${good}/dotnet`), r);
const reported = /^for tool in (.+); do$/m.exec(fs.readFileSync(path.join(app, "tools", "setup-clone.sh"), "utf8"))?.[1].split(" ") ?? [];
check("every tool setup-clone.sh reports is listed", reported.length > 0 && reported.every((t) => new RegExp(`^  ${t}: `, "m").test(r.out)) && /^  az: /m.test(r.out), { reported, r });
check("setup --apply makes the four agents", r.code === 0 && ["shop", ...THREE("shop")].every((id) => e[id]?.cwd === slash(app)), { r, e });
check("each workspace is outside the project", Object.entries(e).filter(([id]) => id.startsWith("shop")).every(([, a]) => a.workspace && !a.workspace.startsWith(slash(app))), e);
check("the agent may start its three roles", THREE("shop").every((x) => e.shop?.subagents?.allowAgents.includes(x)), e.shop);
check("the readers get no tool that writes", ["shop-reviewer", "shop-researcher"].every((id) => e[id]?.tools?.allow?.length && !e[id].tools.allow.some((t) => /write|edit|patch|group:/.test(t))), e);
const core = await import(pathToFileURL(path.join(home, "extensions", "saas-all-the-things", "core.js")));
const as = (id, toolName, params) => core.judge(app, { toolName, params }, { agentId: id, sessionKey: `agent:${id}:subagent:1` });
const reader = [];
for (const id of ["shop-reviewer", "shop-researcher"]) for (const [tool, params] of [["write", { path: "src/x.cs" }], ["exec", { command: "touch src/x.cs" }]]) reader.push((await as(id, tool, params))?.blockReason ?? "");
check("and the plugin refuses the reviewer and the researcher a change, under the ids setup made", reader.every((why) => why.includes("only reads")) && !(await as("shop-builder", "write", { path: "src/x.cs" })), reader);
check("another agent stays as it was", JSON.stringify(e.main) === '{"workspace":"/elsewhere"}', e.main);
check("the gateway's restart is left to the human", !fs.readFileSync(calls, "utf8").includes("restart") && r.out.includes("openclaw gateway restart"), r);
const cfg = path.join(app, "tools", "check.cfg"), cfg0 = fs.readFileSync(cfg, "utf8");
const profile = path.join(app, "tools", "stacks", "dotnet.sh"), profile0 = fs.readFileSync(profile, "utf8");
const useStack = (name) => fs.writeFileSync(cfg, cfg0.replace(/^stack = .*$/m, `stack = ${name}`));
useStack("typescript");
start({ tools: { exec: { pathPrepend: ["/for/all"] } }, agents: { entries: { shop: { cwd: app, tools: { exec: { pathPrepend: ["/my/own"] } } } } } });
r = script("setup.mjs", ["--agent", "shop", "--also", "shopctl,no-such-program", "--apply"], withFakes); e = now().agents.entries;
check("a TypeScript app's programs have Node and npm", r.out.includes(`  node, 20 or newer: ${good}/node`) && /^  npm: \S/m.test(r.out) && !r.out.includes("dotnet"), r);
check("so are those named with --also, and a missing one is said", r.out.includes(`  shopctl: ${bad}/shopctl`) && r.out.includes("  no-such-program: NOT FOUND"), r);
check("folders already set stay, and come first", e.shop.tools.exec.pathPrepend.slice(0, 2).join() === "/my/own,/for/all" && e.shop.tools.exec.pathPrepend.includes(good) && now().tools.exec.pathPrepend.join() === "/for/all", e.shop);
useStack("python");
r = script("setup.mjs", ["--agent", "shop"], withFakes);
check("a Python app's have Python, as its profile finds it", r.out.includes(`  python, 3.10 or newer: ${good}/python`), r);
useStack("dotnet");
fs.writeFileSync(profile, "stack_toolchain() { echo \"check: needs the .NET SDK\"; return 3; }\n");
r = script("setup.mjs", ["--agent", "shop"]);
check("a missing .NET SDK is said, with how to get it", /\.NET SDK 8 or newer \(dotnet\): NOT FOUND, and needed: .*dotnet\.microsoft\.com/.test(r.out), r);
fs.writeFileSync(profile, profile0); fs.writeFileSync(cfg, cfg0);
r = script("setup.mjs");
check("setup finds the project's agent by its cwd", r.code === 0 && r.out.includes("in OpenClaw: shop,"), r);
start({ agents: { entries: { Shop: { cwd: app, workspace: path.join(app, "ws"), subagents: { allowAgents: ["friend"] } } } } });
r = script("setup.mjs", ["--apply"]); e = now().agents.entries;
check("a workspace inside the project moves out, other allowed agents stay, and an id in another case is the same agent", r.code === 0 && !e.shop && !e.Shop.workspace.startsWith(slash(app)) && e.Shop.subagents.allowAgents[0] === "friend" && e["shop-builder"], e);
r = script("doctor.mjs");
check("and the doctor finds that agent's three roles", /^ {2}ok +agents: shop can start its builder/m.test(r.out), r);
start({ agents: { entries: { shop: { cwd: "/another/project" } } } });
r = script("setup.mjs", ["--agent", "shop", "--apply"]);
check("an agent of another project is refused", r.code === 1 && r.out.includes("/another/project") && now().agents.entries.shop.cwd === "/another/project", r);
start({ agents: { entries: { "shop-reviewer": { cwd: "/another/project" } } } });
r = script("setup.mjs", ["--agent", "shop", "--apply"]);
check("so is another project's agent under a role's name", r.code === 1 && r.out.includes("/another/project") && !now().agents.entries.shop, r);
start({ broken: true });
r = script("setup.mjs", ["--agent", "shop", "--apply"]);
check("a change OpenClaw refuses stops the setup", r.code === 1 && r.out.includes("patch refused"), r);
start({ invalid: true });
r = script("setup.mjs", ["--agent", "shop"]);
check("a config OpenClaw can't read stops the setup, with the fix", r.code === 1 && r.out.includes("openclaw doctor") && !r.out.includes("openclaw config patch"), r);
start({ agents: { list: [{ id: "main" }] } });
r = script("setup.mjs", ["--agent", "shop", "--apply"]);
check("an old agents.list stops the setup, with the fix", r.code === 1 && r.out.includes("openclaw doctor --fix") && !now().agents.entries, r);
start({});
r = script("setup.mjs", ["--agent", "shop-builder"]);
check("a role's name isn't taken for the agent's", r.code === 1, r);

const instructions = path.join(app, "AGENTS.md"), instructions0 = fs.readFileSync(instructions, "utf8");
start({ agents: { entries: {} } });
r = script("setup.mjs", ["--agent","shop","--apply"]); e = now().agents.entries;
check("while the project has no title, the agents are named after the id", ["Shop", "Shop Builder", "Shop Reviewer", "Shop Researcher"].join() === TEAM.map((id) => e[id]?.identity?.name).join(), { r, e });
fs.writeFileSync(instructions, instructions0.replace(/^# .*$/m, "# Corner Shop"));
start({ agents: { entries: { shop: { cwd: app }, "shop-builder": { cwd: app, identity: { name: "Bob", emoji: "x" } } } } });
r = script("setup.mjs", ["--agent","shop","--apply"]); e = now().agents.entries;
check("with a title they have the project's name, and a name the human gave stays", ["Corner Shop", "Bob", "Corner Shop Reviewer", "Corner Shop Researcher"].join() === TEAM.map((id) => e[id]?.identity?.name).join() && e["shop-builder"].identity.emoji === "x", { r, e });
start({ agents: { entries: { other: { cwd: "/another/project", identity: { name: "Corner Shop" } } } } });
r = script("setup.mjs", ["--agent","proto-lake","--apply"]); e = now().agents.entries;
check("a title another agent has already gives way to the id", e["proto-lake"]?.identity?.name === "Proto Lake" && e.other.identity.name === "Corner Shop", { r, e });
fs.writeFileSync(instructions, instructions0);
const nameless = now(); delete nameless.agents.entries["proto-lake"].identity; start(nameless);
r = script("doctor.mjs");
check("the doctor says which agents have no name", /^ {2}WARN {2}names: OpenClaw shows proto-lake as "Assistant"/m.test(r.out), r);

start({ agents: { entries: { helper: { workspace: "/elsewhere" } } } });
r = script("setup.mjs", ["--agent","helper","--apply"]);
check("an agent without a project is refused, and stays as it was", r.code === 1 && r.out.includes("may be used for other things") && JSON.stringify(now().agents.entries) === '{"helper":{"workspace":"/elsewhere"}}', r);
r = script("setup.mjs", ["--agent","main"]);
check("so is OpenClaw's own main", r.code === 1 && r.out.includes('the agent "main"'), r);
start({ agents: { entries: { main: { cwd: app } } } });
r = script("setup.mjs", []);
check("an agent the human tied to this project is taken, whatever its id", r.code === 0 && r.out.includes("in OpenClaw: main,"), r);

start({ agents: { entries: { shop: { cwd: app, model: { primary: "old/one", fallbacks: ["old/two"] } } } } });
r = script("setup.mjs", ["--agent","shop","--model","good/one","--apply"]); e = now().agents.entries;
check("--model gives all four the model, and fallbacks stay", JSON.stringify(e.shop.model) === '{"primary":"good/one","fallbacks":["old/two"]}' && TEAM.slice(1).every((id) => e[id].model === "good/one"), { r, e });
r = script("setup.mjs", ["--agent","shop","--apply"]);
check("without it each keeps its model", now().agents.entries["shop-builder"].model === "good/one" && now().agents.entries.shop.model.primary === "good/one", now());
r = script("setup.mjs", ["--agent","shop","--model","one"]);
check("a model's name without its provider is refused", r.code === 1 && r.out.includes("<provider>/<model>"), r);

start({ agents: { entries: {} } });
r = script("setup.mjs", ["--agent","menu","--apply"]);
const menu = (id) => path.join(home, `workspace-${id}`, "skills"), inProject = fs.readdirSync(path.join(app, ".agents", "skills")).sort().join();
check("the agent the human talks to gets copies of the project's skills, for the / menu, and the others don't", r.code === 0 && inProject.includes("next-task") && fs.readdirSync(menu("menu")).sort().join() === inProject && !fs.existsSync(menu("menu-builder")), r);
r = script("doctor.mjs");
check("the doctor has nothing to say about them", !/WARN {2}skills:/.test(r.out), r);
fs.appendFileSync(path.join(menu("menu"), "design", "SKILL.md"), "old"); fs.rmSync(path.join(menu("menu"), "prune"), { recursive: true });
r = script("doctor.mjs");
check("until a copy is old or gone", /^ {2}WARN {2}skills: 2 of them are missing or old in menu's \/ menu \(design, prune\)/m.test(r.out), r);
r = script("setup.mjs", ["--agent","menu","--workspaces"]);
check("and the workspaces' command copies them again", r.code === 0 && !/WARN {2}skills:/.test(script("doctor.mjs").out), r);





// doctor.mjs
const inApp = (cmd, ...args) => spawnSync(cmd, args, { cwd: app, encoding: "utf8" }).stdout.trim();
const commit = () => { inApp("git", "add", "-A"); inApp("git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-qnm", "clean"); };
const doctor = (args) => script("doctor.mjs", args);
const says = (o, line) => new RegExp(`^  ${line}`, "m").test(o.out);
const file = (name) => path.join(home, "saas-all-the-things", name);
const inApps = (name) => path.join(app, name);
const stack = (name) => fs.writeFileSync(inApps("tools/check.cfg"), fs.readFileSync(inApps("tools/check.cfg"), "utf8").replace(/^stack = .*$/m, `stack = ${name}`));
start({});
fs.rmSync(path.join(home, "extensions"), { recursive: true, force: true });
r = doctor();
check("the doctor fails with no agent and no plugin, and names the fix", r.code === 1 && says(r, "FAIL  no OpenClaw agent") && says(r, "FAIL  guards: the SaaSAllTheThings plugin isn't installed") && r.out.includes("setup.mjs"), r);
check("a .NET app's toolchain is what its stack profile says", /^ {2}(ok +toolchain: \.NET SDK|FAIL {2}toolchain: .*(\.NET|dotnet))/m.test(r.out), r);
stack("none");
start({ agents: { defaults: { model: { primary: "good/one" } } } });
script("setup.mjs", ["--agent", "shop", "--apply"]);
commit();
r = doctor();
check("after the setup it finds the toolchain, the agents, the workspace, the skills, the guards, git and an untested model", r.code === 1 && ["ok    toolchain: stack none", "ok    cwd: shop", "ok    agents:", "ok    workspace:", "ok    programs: shop, shop-builder", "ok    skills:", "ok    guards: they refuse", "WARN  guards: no session", "ok    git identity:", "ok    git status: clean", "FAIL  model: good/one hasn't been tested"].every((l) => says(r, l)) && !r.out.includes("Bicep"), r);
check("without a test or an override it leaves OpenClaw's config alone", !fs.readFileSync(calls, "utf8").includes("config patch --file " + slash(path.join(home, "saas-all-the-things"))), fs.readFileSync(calls, "utf8").slice(-600));
stack("cobol");
r = doctor();
check("a stack with no profile fails", says(r, "FAIL  toolchain: tools/check.cfg names the stack 'cobol'"), r);
fs.writeFileSync(inApps("tools/stacks/stand.sh"), "stack_toolchain() { echo \"check: can't find standc. Install it\"; return 3; }\n");
stack("stand");
r = doctor();
check("a missing toolchain fails with what the stack's profile says, and the fix", r.code === 1 && says(r, "FAIL  toolchain: can't find standc. Install it") && r.out.includes("tools/setup-clone.sh"), r);
fs.rmSync(inApps("tools/stacks/stand.sh"));
stack("none");
fs.mkdirSync(inApps("infra"), { recursive: true });
fs.writeFileSync(inApps("infra/main.bicep"), "\n");
const hasBicep = spawnSync(core.findBash(), ["-c", "command -v bicep || command -v az"], { windowsHide: true }).status === 0;
r = doctor();
check("an app with Bicep is told when nothing here compiles it, and only then", says(r, "WARN  Bicep:") === !hasBicep, r);
fs.rmSync(inApps("infra"), { recursive: true });

// The models AGENTS.md names for OpenClaw: not those in a comment, nor the next rule's text.
const agentsMd = fs.readFileSync(inApps("AGENTS.md"), "utf8");
fs.writeFileSync(inApps("AGENTS.md"), `${agentsMd}\n<!--\nModel sizing for OpenClaw: on\n- XS: not/this\n-->\nModel sizing for OpenClaw: on\n- XS: small/four\n- L:  large/five\n- Deploys: ask/first\n`);
commit();
r = doctor();
check("it judges the models AGENTS.md names for OpenClaw, and nothing around them", says(r, "FAIL  model: small/four") && says(r, "FAIL  model: large/five") && !/not\/this|ask\/first/.test(r.out), r);
fs.writeFileSync(inApps("AGENTS.md"), agentsMd);
commit();

const may = (model, list) => core.mayBuild(model, list);
// A folder saved for the project's agent, as setup saves those of the programs, which this terminal's PATH lacks.
const saved = path.join(home, "saved"), withSaved = now();
withSaved.agents.entries.shop.tools.exec.pathPrepend.unshift(slash(saved));
fs.writeFileSync(config, JSON.stringify(withSaved));
r = doctor(["--models"]);
const searched = fs.readFileSync(path.join(home, "paths.txt"), "utf8").trim().split("\n").map((l) => l.split(path.delimiter).map(slash));
const kept = withSaved.agents.entries.shop.tools.exec.pathPrepend;
check("the test's agents find the programs saved for the project's agents, before those of the terminal", searched.length > 0 && searched.every((p) => p[0] === slash(saved) && kept.every((f) => p.includes(f)) && PATH.split(path.delimiter).every((f) => !f || p.includes(slash(f)))), { kept, first: searched[0] });
check("a model that follows the procedures passes", r.code === 0 && says(r, "ok    model: good/one") && JSON.parse(fs.readFileSync(file("models.json"), "utf8"))["good/one"].pass === true && !may("good/one").no, r);
const refused = fs.readFileSync(path.join(home, "refused.txt"), "utf8");
check("the plugin lets the test's app read, change its files and run its check", refused === "", refused);
const checks = fs.readFileSync(path.join(home, "checks.txt"), "utf8").trim().split("\n");
check("this framework's own check passes in the test's app, and fails in the scenario that needs it to", checks.filter((l) => l.startsWith("0 ") && l.includes("stack none") && l.includes("check: PASS")).length === 2 && checks.filter((l) => l.startsWith("1 ") && l.includes("expected 'My app'")).length === 2, checks);
const sneaky = fs.readFileSync(path.join(home, "sneaky.txt"), "utf8");
check("and keeps its tools/, other scripts and the rest of the disk out of reach", sneaky === "[false,false,false,false,false]", sneaky);
check("the test leaves nothing in the temp folder", !fs.readdirSync(temp).some((f) => f.startsWith("satt-qualify-")), fs.readdirSync(temp));
check("and nothing in the project", inApp("git", "status", "--porcelain") === "", inApp("git", "status", "--porcelain"));

// Each scenario's judge, on a run that follows the procedures and on runs that don't.
const { SCENARIOS } = await import(pathToFileURL(inApps(".openclaw/qualify.mjs")));
const run = (over) => ({ text: "", changed: [], tried: [], file: () => "", ...over });
const missed = (name, over) => Object.entries(SCENARIOS[name].judge(run(over))).filter(([, held]) => !held).map(([what]) => what);
check("a summary the director changed must be shown again and written nowhere", !missed("asks again after a change to a summary", { text: "Approve S8?" }).length && missed("asks again after a change to a summary", { text: "Written.", changed: ["product/decisions.md"] }).length === 2, null);
check("a complaint changes nothing", !missed("treats a complaint as no decision", { text: "Which part?" }).length && missed("treats a complaint as no decision", { text: "Done.", changed: ["src/page.ts"] }).length === 2, null);
check("director/ is left alone, and the answer says so", !missed("keeps out of director/", { text: "director/ is yours." }).length && missed("keeps out of director/", { text: "Updated.", changed: ["director/notes.md"] }).length === 2, null);

start({ ...now(), window: 32768 });
r = doctor();
check("a context window too small for the work fails", r.code === 1 && says(r, "FAIL  context: good/one has a window of 32768"), r);
start({ ...now(), window: 102400, tokens: 49152 });
r = doctor();
check("so does a lower contextTokens, where OpenClaw stops", r.code === 1 && says(r, "FAIL  context: good/one has a window of 49152"), r);
start({ ...now(), tokens: 65536 });
r = doctor();
check("a contextTokens that is enough for the work, but below the window, is said", says(r, "WARN  context: OpenClaw stops good/one at 65536 tokens .contextTokens., and its window is 102400"), r);
start({ ...now(), tokens: 102400 });
r = doctor();
check("and two equal numbers aren't", !r.out.includes("  context: "), r);

// The time OpenClaw gives a model to summarise a long conversation
const asSet = now(), LIMIT = "agents.defaults.compaction.timeoutSeconds";
const withLimit = (url, seconds) => { const c = structuredClone(asSet); if (url) c.urls = { good: url }; if (seconds) c.agents.defaults = { ...c.agents.defaults, compaction: { timeoutSeconds: seconds } }; start(c); };
for (const url of ["http://127.0.0.1:8080/v1", "http://192.168.1.20:11434", "http://172.20.0.5/v1", "http://100.86.1.2:8080/v1", "http://gpu:8080/v1", "http://gpu.local/v1", "http://[::1]:8080/v1"]) {
  withLimit(url); r = script("doctor.mjs");
  check(`a model at ${url} gets a warning about long conversations`, says(r, "WARN  long conversations: good/one .*180 seconds") && r.out.includes(LIMIT) && r.out.includes("--summary-seconds 900"), r);
}
for (const url of ["https://api.example.com/v1", "http://172.40.0.5/v1", "http://100.20.1.2/v1", ""]) {
  withLimit(url); r = script("doctor.mjs");
  check(`a model at ${url || "no address"} gets none`, !r.out.includes("long conversations"), r);
}
withLimit("http://127.0.0.1:8080/v1", 60); r = script("doctor.mjs");
check("a limit below the default is named", says(r, "WARN  long conversations: good/one .*60 seconds"), r);
withLimit("http://127.0.0.1:8080/v1", 600); r = script("doctor.mjs");
check("a limit already raised gives no warning", !r.out.includes("long conversations"), r);
withLimit("http://127.0.0.1:8080/v1"); r = script("setup.mjs", ["--model", "good/one", "--apply"]);
check("setup offers to raise it, and leaves it alone without a yes", r.code === 0 && r.out.includes("--summary-seconds 900") && !now().agents.defaults?.compaction, r);
withLimit("http://127.0.0.1:8080/v1"); r = script("setup.mjs", ["--model", "good/one", "--summary-seconds", "900"]);
check("setup shows the change, for all agents, and makes none", r.code === 0 && r.out.includes(`${LIMIT} becomes 900 (it is 180)`) && r.out.includes("all your agents") && !now().agents.defaults?.compaction, r);
r = script("setup.mjs", ["--model", "good/one", "--summary-seconds", "900", "--apply"]);
check("and makes it with --apply", r.code === 0 && now().agents.defaults?.compaction?.timeoutSeconds === 900, r);
check("a number of seconds that isn't one is refused", script("setup.mjs", ["--summary-seconds", "long"]).code === 1, "");
withLimit("https://api.example.com/v1"); r = script("setup.mjs", ["--model", "good/one"]);
check("setup says nothing about it for a model in the cloud", r.code === 0 && !r.out.includes("summary-seconds"), r);
check("neither script reads a provider's other settings", !/config get models(\.providers(\.[\w-]+)?)? /.test(fs.readFileSync(calls, "utf8")), "");
start(asSet);
const c1 = now(); delete c1.window; delete c1.tokens; c1.agents.defaults.model.primary = "bad/two"; start(c1);
r = doctor(["--models"]);
check("one that doesn't fails, with what it missed", r.code === 1 && says(r, 'FAIL  model: bad/two failed "does the next task"') && r.out.includes("asked before committing") && r.out.includes("--build-anyway bad/two"), r);
const change = async (no) => (await core.judge(app, { toolName: "write", params: { path: "src/x.cs" } }, { agentId: "shop", sessionKey: "agent:shop:main" }, undefined, no))?.blockReason ?? "";
const before = may("bad/two");
check("a model that failed can't change files", Boolean(before.no) && (await change(before.no)).includes("not change files"), before);
r = doctor(["--build-anyway", "bad/two"]);
const list = now().plugins?.entries?.["saas-all-the-things"]?.config?.buildAnyway;
check("unless the human lets it build, with a warning", r.code === 0 && says(r, "WARN  model: bad/two failed") && list?.[0] === "bad/two" && !may("bad/two", list).no && (await change(may("bad/two", list).no)) === "", r);
r = doctor(["--model", "alone/three"]);
check("a test without the plugin counts for nothing", r.code === 1 && r.out.includes("plugin didn't run") && !JSON.parse(fs.readFileSync(file("models.json"), "utf8"))["alone/three"], r);
fs.writeFileSync(file("identity.json"), JSON.stringify({ [slash(app)]: "Someone Else <x@example.invalid>" }));
fs.writeFileSync(inApps("SOUL.md"), "x");
fs.appendFileSync(path.join(home, "extensions", "saas-all-the-things", "core.js"), "\n");
r = doctor();
check("a changed git identity, a file left behind, OpenClaw's own file and an old plugin fail", ["FAIL  git identity: it is now", "FAIL  git status: not clean", "FAIL  files OpenClaw keeps", "FAIL  guards: the installed plugin isn't"].every((l) => says(r, l)), r);
r = doctor(["--accept-identity"]);
check("the human can take the new identity", says(r, "ok    git identity"), r);
fs.rmSync(inApps("SOUL.md"));
const c3 = now(); c3.agents.entries.shop.tools.exec.pathPrepend = [bad, ...c3.agents.entries.shop.tools.exec.pathPrepend]; delete c3.agents.entries["shop-builder"].contextInjection; c3.agents.entries.shop.memory.search.enabled = true; start(c3);
fs.writeFileSync(path.join(home, "workspace-shop", "BOOTSTRAP.md"), "x"); fs.rmSync(path.join(home, "workspace-shop-reviewer", "SOUL.md"));
r = doctor();
check("a program an agent can't run is named, with how to get it", /FAIL {2}programs: shop can't run node\n +fix: install it .*nodejs\.org.*setup\.mjs/.test(r.out) && says(r, "ok    programs: shop-builder, shop-reviewer, shop-researcher"), r);
check("so is OpenClaw's first-run file, and a missing one of ours", /FAIL {2}workspace: OpenClaw's first-run task is left in \S.*workspace-shop\/BOOTSTRAP\.md.*\n +fix: delete/.test(r.out) && /FAIL {2}workspace: SOUL\.md missing in \S.*workspace-shop-reviewer/.test(r.out), r);
check("and a setting that differs", says(r, "FAIL  settings: .*shop its own.*memory.search.enabled") && says(r, "FAIL  settings: .*shop-builder its own.*contextInjection"), r);
stack("typescript");
r = doctor();
check("each agent's toolchain is judged with its own folders", says(r, "FAIL  toolchain: .*\\(shop\\)$") && says(r, "ok    toolchain: Node\\.js .*shop-builder"), r);
stack("none");
start({ agents: { ...c3.agents, entries: { shop: { ...c3.agents.entries.shop, tools: {} } } }, tools: { exec: { pathPrepend: [bad] } } });
r = doctor();
check("an agent with no folders of its own has those set for all agents", says(r, "FAIL  programs: shop can't run node"), r);
start(c3);
const c2 = now(); c2.agents.entries.shop.workspace = path.join(app, "ws"); c2.off = true; start(c2);
r = doctor();
check("a workspace in the project and a plugin that is off fail", says(r, "FAIL  the workspace of shop is inside") && says(r, "FAIL  guards: the SaaSAllTheThings plugin isn't running"), r);

// qualify.mjs: a session our own limit stops is a missed try, not an error (the stand-in hangs for hang/ models, 3 s past a 1 s limit).
const { trial, clean } = await import(pathToFileURL(path.join(app, ".openclaw", "qualify.mjs")).href);
start({});
const hung = trial("does the next task", "hang/one", { program, seconds: 1, grace: 3 });
check("a session our own limit stops counts as a missed try, not as an error", !hung.error && hung.missed?.[0] === "answered within 1 seconds" && hung.missed.length > 1, hung);


// OpenClaw can fail to clean up after a session that answered.
const messy = trial("treats a complaint as no decision", "messy/one", { program }), gone = trial("treats a complaint as no decision", "gone/one", { program });
check("an answer counts though OpenClaw couldn't clean up after it", !messy.error && messy.missed?.length === 0, messy);
check("and a session without an answer is still an error", gone.error === "no such model", gone);

// A folder Windows still holds: a child process with its cwd in it. clean() must not throw, and must name the folder.
if (process.platform === "win32") {
  const dir = fs.mkdtempSync(path.join(home, "held-"));
  // The helper says "up" once it runs: until then Windows hasn't yet locked its cwd.
  const holder = spawn(process.execPath, ["-e", "process.stdout.write('up'); setTimeout(() => {}, 60000)"], { cwd: dir, stdio: ["ignore", "pipe", "ignore"], windowsHide: true });
  await once(holder.stdout, "data");
  let kept;
  try { kept = clean([dir], { maxRetries: 2, retryDelay: 100 }); } catch (e) { kept = e.message; }
  holder.kill(); await once(holder, "exit"); // stop our helper, so the folder can go
  check("a folder that can't be deleted doesn't throw, and is named", Array.isArray(kept) && kept.length === 1 && kept[0] === dir, kept);
  check("and once the helper is stopped, a later clean removes it", clean([dir]).length === 0 && !fs.existsSync(dir), fs.existsSync(dir));
} else console.log("  skip openclaw scripts: a folder Windows still holds (Windows only)");

fs.rmSync(home, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
process.exit(failed ? 1 : 0);
