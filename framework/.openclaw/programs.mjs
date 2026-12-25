// SaaSAllTheThings for OpenClaw: the programs the workflow and the app's stack need, and where they are. setup.mjs saves
// their folders for the project's agents, and doctor.mjs tries each as an agent finds it. framework-owned: replaced on
// upgrade.
//
// The stack's programs are judged as tools/check.sh judges them: by the profile of the stack tools/check.cfg names, and
// that profile's own stack_toolchain. The rest are those tools/setup-clone.sh reports, and what the workflow runs.
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { ROOT, inside, slash } from "./openclaw.mjs";
import { findBash, runBash } from "./plugin/core.js";

const WINDOWS = process.platform === "win32";
const WINDIR = process.env.SystemRoot ?? "C:\\Windows";

const TOOLCHAIN = `. tools/cfg.sh || exit 3
profile="tools/stacks/$cfg_stack.sh"
if [ "$cfg_stack_invalid" -eq 1 ] || [ ! -f "$profile" ]; then echo "tools/check.cfg names the stack '$cfg_stack', which has no profile in tools/stacks/"; exit 4; fi
. "$profile" && stack_toolchain`;

const withPath = (folders) => ({ ...Object.fromEntries(Object.entries(process.env).filter(([k]) => k.toUpperCase() !== "PATH")), PATH: folders.join(path.delimiter) });

// The stack's toolchain with this PATH: whether it is there, and the line its profile says about it.
async function toolchain(search) {
  const r = await runBash(ROOT, ["-c", TOOLCHAIN], "", 60000, withPath(search));
  return { ok: r.code === 0, said: (r.out ?? "").trim().split("\n").pop().replace(/^check: /, "") || r.why || `exit ${r.code}` };
}

// The stack as tools/cfg.sh reads it, or "" when it can't be read.
function stackName() {
  try {
    return spawnSync(findBash(), ["-c", '. tools/cfg.sh && printf %s "$cfg_stack"'], { cwd: ROOT, encoding: "utf8", timeout: 60000, windowsHide: true }).stdout?.trim() ?? "";
  } catch {
    return "";
  }
}

// names: any of them will do. args: what it is run with to see that it works; none, and it only has to be there.
// get: how to install it. optional: the workflow does without it. stack: part of the stack's toolchain, which its profile
// judges; toolchain marks the one that is found by asking the profile.
export function programs() {
  const git = WINDOWS ? "winget install Git.Git" : "your package manager, or https://git-scm.com";
  const all = [
    { name: "git", args: ["--version"], get: git },
    { name: "bash", args: ["--version"], get: git },
    { name: "grep and the other Unix tools", names: ["grep"], args: ["--version"], get: git },
    { name: "node", args: ["--version"], get: "https://nodejs.org" },
  ];
  const stack = stackName(), judged = { stack: true, toolchain: true };
  if (stack === "dotnet") all.push({ name: ".NET SDK 8 or newer (dotnet)", names: ["dotnet"], get: "https://dotnet.microsoft.com/download", ...judged });
  if (stack === "typescript") {
    Object.assign(all.at(-1), { name: "node, 20 or newer", names: ["node"], ...judged });
    all.push({ name: "npm", args: ["--version"], get: "https://nodejs.org", stack: true });
  }
  if (stack === "python") all.push({ name: "python, 3.10 or newer", names: ["python3", "python"], get: "https://www.python.org", ...judged });
  else all.push({ name: "python", names: ["python", "python3"], args: ["-c", "print(1)"], get: "https://www.python.org, for scripts an agent writes", optional: true });
  // tools/setup-clone.sh names these four: Bicep compiles infra/ in the check, the others are for deploys and local runs.
  all.push(
    { name: "az", get: "https://learn.microsoft.com/cli/azure/install-azure-cli, the Azure CLI, for deploys", optional: true },
    { name: "bicep", get: "az bicep install, or https://learn.microsoft.com/azure/azure-resource-manager/bicep/install", optional: true },
    { name: "azd", get: "https://aka.ms/azd-install, the Azure Developer CLI, for deploys", optional: true },
    { name: "func", get: "https://learn.microsoft.com/azure/azure-functions/functions-run-local, the Functions Core Tools, for local runs", optional: true },
    { name: "gh", args: ["--version"], get: "https://cli.github.com, for work with GitHub", optional: true },
  );
  return all;
}

const same = (a, b) => { const [x, y] = [a, b].map((p) => path.resolve(p)); return WINDOWS ? x.toLowerCase() === y.toLowerCase() : x === y; };
const isSystem = (dir) => (WINDOWS ? !path.relative(WINDIR, dir).startsWith("..") && !path.isAbsolute(path.relative(WINDIR, dir)) : ["/usr/bin", "/bin", "/usr/sbin", "/sbin"].includes(path.resolve(dir)));

// The files these names stand for in these folders, in the order a shell finds them.
function files(names, folders) {
  const endings = WINDOWS ? [".com", ".exe", ".bat", ".cmd"] : [""];
  return names.flatMap((n) => folders.flatMap((dir) => endings.map((e) => path.join(dir, n + e)))).filter((f) => {
    // Windows can't follow the links in WindowsApps, where a real Python can be too, so there the link itself will do.
    try { fs.accessSync(f, fs.constants.X_OK); return !(WINDOWS ? fs.lstatSync(f) : fs.statSync(f)).isDirectory(); } catch { return false; }
  });
}

function works(file, args, folders) {
  // Windows' own bash is WSL's, which sees other paths and programs.
  if (WINDOWS && /[\\/]bash\.exe$/i.test(file) && (isSystem(path.dirname(file)) || /[\\/]WindowsApps[\\/]/i.test(file))) return false;
  if (!args) return true;
  const opts = { cwd: ROOT, stdio: "ignore", timeout: 60000, windowsHide: true, env: withPath(folders) };
  const r = /\.(bat|cmd)$/i.test(file) ? spawnSync(`"${file}" ${args.join(" ")}`, { ...opts, shell: true }) : spawnSync(file, args, opts);
  return r.status === 0 || r.error?.code === "ETIMEDOUT"; // one that is only slow to start is there
}

// Looks for the programs in this terminal's PATH, whose folders OpenClaw may not have in its own. keep: the folders these agents
// already have. Gives each program with its file (or none), and all folders to save: those kept, and each program's own
// outside the system's.
export async function findPrograms(keep = [], also = []) {
  let gits = []; // bash and the Unix tools, which Git for Windows leaves out of the PATH
  if (WINDOWS) try { const bin = path.dirname(findBash()); gits = [bin, path.join(bin, "..", "usr", "bin")]; } catch { /* listed as missing */ }
  // fnm gives each terminal a folder of its own, a link that is soon gone.
  const real = (dir) => { try { return /fnm_multishells/.test(dir) ? fs.realpathSync(dir) : dir; } catch { return dir; } };
  const search = [...keep, ...gits, ...(process.env.PATH ?? "").split(path.delimiter).filter((d) => path.isAbsolute(d)).map(real)];
  // A folder of the project is one the agents write to. Only a Python environment is taken from there, and searched last.
  const outside = search.filter((d) => !inside(d));
  const found = [];
  for (const p of [...programs(), ...also.map((name) => ({ name, get: "its own site" }))]) {
    const names = p.names ?? [p.name];
    let file;
    for (const f of files(names, names.includes("python") ? search : outside)) {
      if (p.toolchain ? (await toolchain([path.dirname(f), ...search])).ok : works(f, p.args, search)) { file = f; break; }
    }
    found.push({ ...p, file });
  }
  const own = [...gits, ...found.filter((p) => p.file).map((p) => path.dirname(p.file)).sort((a, b) => inside(a) - inside(b))];
  const folders = [...keep];
  for (const dir of own) if (!isSystem(dir) && !folders.some((f) => same(f, dir))) folders.push(slash(dir));
  return { found, folders };
}

// The PATH of a program the system starts by itself, which is the least OpenClaw has: the machine's PATH on Windows.
function systemPath() {
  if (!WINDOWS) return ["/usr/bin", "/bin", "/usr/sbin", "/sbin"];
  const key = "HKLM\\SYSTEM\\CurrentControlSet\\Control\\Session Manager\\Environment";
  const out = spawnSync(path.join(WINDIR, "System32", "reg.exe"), ["query", key, "/v", "Path"], { encoding: "utf8", windowsHide: true }).stdout ?? "";
  const value = /REG_(?:EXPAND_)?SZ\s+(.*)/.exec(out)?.[1].trim() ?? `${WINDIR}\\System32;${WINDIR}`;
  return value.replace(/%(\w+)%/g, (all, n) => process.env[n] ?? all).split(";").filter(Boolean);
}

// The stack's toolchain for an agent with these folders.
export const agentToolchain = (folders) => toolchain([...folders, ...systemPath()]);

// The programs that don't run for an agent with these folders, the stack's aside (agentToolchain judges those). An agent
// gets the first file of that name, so only that one counts.
export function missing(folders) {
  const all = [...folders, ...systemPath()];
  return programs().filter((p) => !p.stack && !(p.names ?? [p.name]).some((n) => { const [first] = files([n], all); return first && works(first, p.args, all); }));
}
