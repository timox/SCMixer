import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn, execFile } from 'node:child_process';
import dgram from 'node:dgram';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { setTimeout as sleep } from 'node:timers/promises';
import { VstHostSupervisor } from '../src/runtime/vst-host-supervisor.js';

const exec = promisify(execFile);
const ext = process.env.SCMIXER_HOST_TEST_EXTENSION;
const effect = process.env.SCMIXER_HOST_TEST_EFFECT;

test('superviseur : ignore une notification de génération retirée et refuse une identification ambiguë', async () => {
  const handles = [],
    updates = [];
  const sup = new VstHostSupervisor({
    observer: (_, failed) => {
      const watcher = { ready: Promise.resolve(), failed, release: async () => {}, command: async () => 101 };
      handles.push(watcher);
      return watcher;
    },
  });
  sup.on('state', (state) => updates.push(state));
  const open = () => sup.open({ instanceId: 'fx', open: async () => {} });
  await open();
  await sup.close('fx');
  await open();
  handles[0].failed('ancienne génération');
  assert.equal(updates.at(-1).status, 'active');
  handles[1].command = async () => {
    throw new Error('identité ambiguë');
  };
  await assert.rejects(sup.eject('fx'), /ambiguë/);
  assert.equal(updates.at(-1).status, 'active');
  await sup.dispose();
});

async function ports() {
  const sockets = [dgram.createSocket('udp4'), dgram.createSocket('udp4')];
  try {
    await Promise.all(
      sockets.map(
        (socket) =>
          new Promise((resolve, reject) => {
            socket.once('error', reject);
            socket.bind(0, '127.0.0.1', resolve);
          }),
      ),
    );
    return sockets.map((s) => s.address().port);
  } finally {
    sockets.forEach((s) => s.close());
  }
}

test(
  'Windows : deux vrais VST3, éjection au gel, crash isolé, reprise audio',
  {
    skip:
      !(process.platform === 'win32' && ext && effect) &&
      'définir SCMIXER_HOST_TEST_EXTENSION et SCMIXER_HOST_TEST_EFFECT',
    timeout: 150000,
  },
  async (t) => {
    const [langPort, serverPort] = await ports();
    const sc = process.env.SCLANG_PATH || 'C:\\Program Files\\SuperCollider-3.14.1\\sclang.exe';
    const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-host-test-'));
    const conf = path.join(dir, 'config.yaml'),
      library = path.join(path.dirname(sc), 'SCClassLibrary');
    const extension = path.resolve(ext),
      hostExecutable = path.join(extension, 'plugins', 'host.exe');
    await fs.writeFile(
      conf,
      `includePaths:\n  - '${extension.replaceAll("'", "''")}'\nexcludePaths: []\npostInlineWarnings: false\n`,
    );
    const fixture = fileURLToPath(new URL('./sc/vst-host-supervisor.scd', import.meta.url));
    const lang = spawn(sc, ['-a', '--include-path', library, '-u', String(langPort), '-l', conf, fixture], {
      windowsHide: true,
      env: {
        ...process.env,
        SCMIXER_HOST_TEST_DIR: dir,
        SCMIXER_HOST_TEST_PORT: String(serverPort),
        SCMIXER_HOST_TEST_EXTENSION: extension,
        SCMIXER_HOST_TEST_EFFECT: path.resolve(effect).replaceAll('\\', '/'),
      },
    });
    let consoleText = '';
    for (const stream of [lang.stdout, lang.stderr])
      stream.on('data', (data) => {
        consoleText = (consoleText + data).slice(-6000);
      });
    const supervisor = new VstHostSupervisor();
    t.after(async () => {
      await supervisor.dispose();
      if (lang.exitCode === null)
        await exec('taskkill.exe', ['/PID', String(lang.pid), '/T', '/F'], { windowsHide: true }).catch(() => {});
      await fs.rm(dir, { recursive: true, force: true });
    });
    async function wait(fn) {
      const deadline = Date.now() + 40000;
      while (Date.now() < deadline && lang.exitCode === null) {
        const result = await fn();
        if (result) return result;
        await sleep(50);
      }
      throw new Error('Délai du banc : ' + consoleText);
    }
    let serial = 0;
    async function reply(number) {
      return wait(async () => {
        try {
          return await fs.readFile(path.join(dir, 'reply-' + number), 'utf8');
        } catch (err) {
          if (err.code !== 'ENOENT') throw err;
        }
      });
    }
    async function command(op, id) {
      const n = ++serial,
        file = path.join(dir, 'request-' + n);
      await fs.writeFile(file + '.tmp', op + '|' + id);
      await fs.rename(file + '.tmp', file);
      const result = await reply(n);
      assert.doesNotMatch(result, /^error/, consoleText);
      return result;
    }
    assert.equal(await reply(0), 'ready');
    const ps = async (script) =>
      (
        await exec('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script], { windowsHide: true })
      ).stdout.trim();
    const scsynthPid = Number(
      await ps(
        `$p=@(Get-CimInstance Win32_Process -Filter "Name='scsynth.exe'" | Where-Object { $_.CommandLine -match '(?:^|\\s)-u\\s+${serverPort}(?:\\s|$)' }); if ($p.Count -ne 1) {throw 'scsynth inconnu'}; $p[0].ProcessId`,
      ),
    );
    const open = (id) =>
      supervisor.open({
        instanceId: id,
        scsynthPid,
        hostExecutable,
        open: async () => {
          assert.equal(await command('open', id), 'active');
        },
      });
    assert.equal(await command('remove', 'not-allocated'), 'direct');
    assert.equal(await command('forget', 'not-allocated'), 'forgotten');
    const first = await open('fx-1'),
      second = await open('fx-2');
    assert.notEqual(first.pid, second.pid);
    const controls = async (args) => {
      assert.equal(await command('controls', args), 'ok');
      return JSON.parse(await fs.readFile(path.join(dir, 'parameters.json'), 'utf8'));
    };
    const [hasEditor, parameters] = await controls('fx-1');
    assert.equal(typeof hasEditor, 'boolean');
    assert.ok(parameters.length > 0);
    const index = parameters.findIndex(([name]) => /gain/i.test(Buffer.from(name).toString('utf8')));
    if (index >= 0) {
      const target = parameters[index][2] > 0.5 ? 0.25 : 0.75;
      await controls('fx-1|' + index + '|' + target);
      const [, readBack] = await controls('fx-1');
      assert.ok(Math.abs(readBack[index][2] - target) < 0.001);
    }
    if (hasEditor) {
      const windowVisible = async () => (await ps(`(Get-Process -Id ${first.pid}).MainWindowHandle.ToInt64()`)) !== '0';
      assert.equal(await command('editor', 'fx-1|true'), 'ok');
      await wait(windowVisible);
      assert.equal(await command('editor', 'fx-1|false'), 'ok');
      await wait(async () => !(await windowVisible()));
    }
    const initial = (await command('status', '')).split(',').map(Number);
    assert.equal(initial[0], 2);
    async function inject(pid, action) {
      const hostPath = hostExecutable.replaceAll("'", "''");
      // Ouvre et garde le handle avant de comparer exécutable et parent avec l'instance du banc.
      await ps(`$ErrorActionPreference='Stop'; $p=Get-Process -Id ${pid}; $h=$p.Handle;
      $w=Get-CimInstance Win32_Process -Filter "ProcessId=${pid}"; if ($w.ParentProcessId -ne ${scsynthPid} -or $p.Path -ne '${hostPath}') {throw 'Identité modifiée'};
      Add-Type -Namespace Lab -Name Fault -MemberDefinition '[System.Runtime.InteropServices.DllImport("ntdll.dll")] public static extern int NtSuspendProcess(System.IntPtr h); [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool TerminateProcess(System.IntPtr h, uint code);';
      ${action === 'suspend' ? "if ([Lab.Fault]::NtSuspendProcess($h) -ne 0) {throw 'suspend'}" : "if (-not [Lab.Fault]::TerminateProcess($h,7)) {throw 'terminate'}"}`);
    }
    await inject(first.pid, 'suspend');
    assert.equal((await supervisor.eject('fx-1')).pid, first.pid);
    assert.equal(await command('remove', 'fx-1'), 'direct');
    assert.equal(await command('forget', 'fx-1'), 'forgotten');
    assert.equal(await command('remove', 'fx-1'), 'direct');
    const after = (await command('status', '')).split(',').map(Number);
    assert.equal(after[0], 1);
    assert.ok(after[1] > initial[1]);
    const crashed = Promise.withResolvers();
    supervisor.on('state', (event) => {
      if (event.instanceId === 'fx-2' && event.status === 'failed') crashed.resolve(true);
    });
    await inject(second.pid, 'crash');
    await wait(async () => Promise.race([crashed.promise, sleep(10, false)]));
    assert.equal(await command('remove', 'fx-2'), 'direct');
    assert.equal(await command('forget', 'fx-2'), 'forgotten');
    const final = (await command('status', '')).split(',').map(Number);
    assert.equal(final[0], 0);
    assert.ok(final[1] > after[1]);
    assert.equal(await command('quit', ''), 'done');
  },
);
