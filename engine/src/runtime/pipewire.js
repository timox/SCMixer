import { execFile } from 'node:child_process';
import fs from 'node:fs/promises';
import { readFileSync } from 'node:fs';
import { promisify } from 'node:util';
import { ProcessRegistry } from './process-registry.js';

const run = promisify(execFile);

export function pipeWireClock(metadata) {
  const values = new Map(
    [...metadata.matchAll(/key:'clock\.([\w-]+)' value:'(\d+)'/g)].map(([, name, n]) => [name, Number(n)]),
  );
  const sampleRate = values.get('force-rate') || values.get('rate');
  const bufferFrames = values.get('force-quantum') || values.get('quantum');
  if (!sampleRate || !bufferFrames) throw new Error('Horloge PipeWire introuvable.');
  return { sampleRate, bufferFrames };
}

async function inspect(pid, expectedName = 'scsynth') {
  const dir = '/proc/' + pid;
  try {
    const status = await fs.readFile(dir + '/status', 'utf8');
    const name = status.match(/^Name:\s+(\S+)/m)?.[1];
    if (name !== expectedName) return null;
    const cmd = await fs.readFile(dir + '/cmdline', 'utf8');
    if (!cmd) return null;
    const args = cmd.split('\0').slice(0, -1);
    return {
      pid: Number(pid),
      parent: Number(status.match(/^PPid:\s+(\d+)/m)?.[1]),
      name,
      args,
      command: args.join(' '),
    };
  } catch (e) {
    if (['ENOENT', 'EACCES', 'EPERM', 'ESRCH'].includes(e.code)) return null;
    throw e;
  }
}
async function listProcesses(executable = 'scsynth') {
  const expectedName = executable === 'sclang.exe' ? 'sclang' : 'scsynth';
  const result = [];
  for (const pid of await fs.readdir('/proc')) {
    if (!/^\d+$/.test(pid)) continue;
    const p = await inspect(pid, expectedName);
    if (p) result.push(p);
  }
  return result;
}

export async function resolvePipeWireServer({ launcherPid, sclangPid, serverPort, device }) {
  const server = await inspect(launcherPid);
  if (
    !server ||
    server.parent !== sclangPid ||
    server.name !== 'scsynth' ||
    !server.args.some((v, i) => v === '-u' && server.args[i + 1] === String(serverPort)) ||
    !server.args.some((v, i) => v === '-H' && server.args[i + 1] === device)
  )
    throw new Error('PID, parent, port ou périphérique JACK de scsynth inattendu.');
  return { server: { processId: launcherPid, commandLine: server.command } };
}

export function pipeWireOptions(dataDir) {
  return {
    isAlive(pid) {
      try {
        return !/^State:\s+Z/m.test(readFileSync('/proc/' + pid + '/status', 'utf8'));
      } catch (e) {
        return e.code !== 'ENOENT' && e.code !== 'ESRCH';
      }
    },
    registry: new ProcessRegistry({ dataDir, listProcesses }),
    resolveScsynth: resolvePipeWireServer,
    audioDevice: 'SCMixer',
    timoxVasio: {
      backend: 'pipewire',
      apiUrl: '',
      async prepare() {
        const { stdout } = await run('pw-metadata', ['-n', 'settings'], { timeout: 5000 });
        return {
          audioClock: pipeWireClock(stdout),
          info: {
            apiUrl: '',
            apiVersion: null,
            hostPid: null,
            launchedByEngine: false,
            physicalDriverId: null,
            state: null,
          },
        };
      },
    },
  };
}
