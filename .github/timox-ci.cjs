// Runner Windows éphémère. Le script CMD du pilote attend la DLL dans le dossier versionné.
const fs = require("node:fs");
const { join, dirname } = require("node:path");
const { execFileSync, spawn } = require("node:child_process");
const { createHash } = require("node:crypto");
const env = process.env;
const dir = join(env.RUNNER_TEMP, "timoxvasio");
fs.mkdirSync(dir, { recursive: true });
process.chdir(dir);
const run = (exe, ...args) => execFileSync(exe, args, { stdio: "inherit" });
const repo = "timox/TimoxVasio";
const tag = execFileSync(
  "gh",
  ["release", "view", "-R", repo, "--json", "tagName", "-q", ".tagName"],
  { encoding: "utf8" },
).trim();
console.log("TimoxVasio", tag);
run(
  "gh",
  "release",
  "download",
  tag,
  "-R",
  repo,
  "-p",
  "*Driver*.zip",
  "-p",
  "*Setup.exe",
  "-p",
  "SHA256SUMS.txt",
);
const sums = fs.readFileSync("SHA256SUMS.txt", "utf8").trim().split(/\r?\n/);
function archive(pattern) {
  const file = fs.readdirSync(".").find((f) => pattern.test(f));
  if (!file) throw Error("Archive absente " + pattern);
  const hash = createHash("sha256").update(fs.readFileSync(file)).digest("hex");
  if (
    !sums.some((line) => {
      const [sha, name] = line.trim().split(/\s+\*?/, 2);
      return name === file && sha.toLowerCase() === hash;
    })
  )
    throw Error("Empreinte invalide " + file);
  return file;
}
run("7z", "x", archive(/Driver.*\.zip$/i), "-odriver", "-y");
run("7z", "x", archive(/Setup\.exe$/i), "-osetup", "-y");
const find = (base, re) =>
  join(
    base,
    fs.readdirSync(base, { recursive: true }).find((f) => re.test(f)) ??
      (() => {
        throw Error("Absent " + re);
      })(),
  );
run("7z", "x", find("setup", /app[^\\]*\.7z$/i), "-oapp", "-y");
const version = JSON.parse(
  fs.readFileSync("driver/MANIFEST.json", "utf8").replace(/^\uFEFF/, ""),
).version;
if (!/^\d+\.\d+\.\d+$/.test(version)) throw Error("Version de pilote invalide");
const dest = join(env.ProgramFiles, "Steinberg", "VirtualASIO", version);
fs.mkdirSync(dest, { recursive: true });
fs.copyFileSync("driver/TimoxVasio.dll", join(dest, "TimoxVasio.dll"));
run("cmd.exe", "/d", "/c", "driver\\register_drivers.cmd", "install");
const config = join(env.LOCALAPPDATA, "TimoxVasio");
fs.mkdirSync(config, { recursive: true });
fs.writeFileSync(
  join(config, "configuration.json"),
  JSON.stringify({
    version: 1,
    clockSource: { kind: "software" },
    physicalDriverId: null,
    sampleRate: 48000,
    bufferFrames: 256,
    routes: [],
  }),
);
const engine = find(join(dir, "app"), /TimoxVirtualAsioEngine\.exe$/i);
const child = spawn(engine, [], {
  cwd: dirname(engine),
  detached: true,
  windowsHide: true,
  stdio: "ignore",
});
child.unref();
fs.appendFileSync(
  env.GITHUB_ENV,
  "SCMIXER_TEST_AUDIO_DEVICE=ASIO : TimoxVasio\n",
);
setTimeout(() => {
  const ws = new WebSocket("ws://127.0.0.1:52525/api/v1/ws", "vasio.api.v1");
  const fail = (m) => {
    console.error(m);
    process.exit(1);
  };
  setTimeout(() => fail("TimoxVasio : engine.start sans réponse."), 10000);
  ws.onerror = (e) =>
    fail("TimoxVasio : WebSocket en erreur " + (e.message || ""));
  ws.onopen = () =>
    ws.send(JSON.stringify({ id: "ci-start", command: "engine.start" }));
  ws.onmessage = (m) => {
    const msg = JSON.parse(m.data);
    if (msg.id !== "ci-start") return;
    console.log("TimoxVasio engine.start : " + JSON.stringify(msg));
    process.exit(msg.ok === false || msg.error ? 1 : 0);
  };
}, 3000);
