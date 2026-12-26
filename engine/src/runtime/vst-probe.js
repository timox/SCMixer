import { execFile } from 'node:child_process';
import { mkdtemp, open, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import { resolveVstExtension } from './vst-extension.js';

const run = promisify(execFile);
const descriptorPrefixBytes = 256 * 1024;
const classTimeoutMs = 12_000;

// VSTPlugin writes the Windows TUID bytes. moduleinfo.json uses the SDK's
// textual FUID, with the three leading GUID fields in network byte order.
function sdkCid(hex) {
  const b = Buffer.from(hex, 'hex');
  b.subarray(0, 4).reverse();
  b.subarray(4, 6).reverse();
  b.subarray(6, 8).reverse();
  return b.toString('hex').toUpperCase();
}

export function parseProbeDescriptor(text, platform = process.platform) {
  const lines = text.split(/\r?\n/);
  if (lines[0] === '[subplugins]') {
    const count = /^n=(\d+)$/.exec(lines[1]);
    if (!count || Number(count[1]) < 1 || Number(count[1]) > lines.length - 2)
      throw new Error('Liste de classes VST3 incomplète.');
    const indexes = lines.slice(2, 2 + Number(count[1])).map((line) => {
      const m = /,([\da-f]+)$/i.exec(line);
      if (!m || parseInt(m[1], 16) > 0x7fffffff) throw new Error('Index de classe VST3 invalide.');
      return parseInt(m[1], 16);
    });
    if (new Set(indexes).size !== indexes.length) throw new Error('Index de classe VST3 dupliqué.');
    return { indexes };
  }
  if (lines[0] !== '[plugin]') throw new Error('Description VST3 absente.');
  const fields = new Map();
  for (const line of lines.slice(1)) {
    if (line.startsWith('[')) break;
    const pos = line.indexOf('=');
    if (pos > 0) fields.set(line.slice(0, pos), line.slice(pos + 1));
  }
  if (!/^VST 3\b/i.test(fields.get('sdkversion')) || !/^[\da-f]{32}$/i.test(fields.get('id')) || !fields.get('name'))
    throw new Error('Classe VST3 non identifiable.');
  return {
    plugin: {
      CID: platform === 'win32' ? sdkCid(fields.get('id')) : fields.get('id').toUpperCase(),
      Name: fields.get('name'),
      Vendor: fields.get('vendor') || '',
      Category: 'Audio Module Class',
      'Sub Categories': (fields.get('category') || '')
        .split('|')
        .map((s) => s.trim())
        .filter(Boolean),
    },
  };
}

async function descriptorPrefix(filename) {
  const file = await open(filename, 'r');
  try {
    // Parameters/programs follow the metadata; some plugins list thousands.
    const buffer = Buffer.alloc(descriptorPrefixBytes);
    const { bytesRead } = await file.read(buffer);
    return buffer.toString('utf8', 0, bytesRead);
  } finally {
    await file.close();
  }
}

export async function probeVst3(pluginPath, { signal } = {}) {
  signal?.throwIfAborted();
  if (path.extname(pluginPath).toLowerCase() !== '.vst3') throw new Error('Chemin VST3 attendu.');
  const extension = resolveVstExtension();
  if (!['win32', 'linux'].includes(process.platform) || !extension)
    throw Object.assign(new Error('Sonde VST3 indisponible (extension VSTPlugin).'), { code: 'PROBE_UNAVAILABLE' });
  const helper = path.join(extension, 'plugins', process.platform === 'linux' ? 'host' : 'host.exe');
  const deadline = AbortSignal.timeout(90_000);
  const stop = signal ? AbortSignal.any([signal, deadline]) : deadline;
  const dir = await mkdtemp(path.join(tmpdir(), 'scmixer-vst3-'));
  async function inspect(index) {
    const filename = path.join(dir, index + '.ini');
    await run(helper, ['probe', path.resolve(pluginPath), index, filename], {
      signal: stop,
      timeout: classTimeoutMs,
      killSignal: 'SIGKILL',
      windowsHide: true,
      maxBuffer: 256 * 1024,
    });
    return parseProbeDescriptor(await descriptorPrefix(filename));
  }
  try {
    const first = await inspect('_');
    if (first.plugin) return [first.plugin];
    const result = [];
    for (const index of first.indexes) {
      const { plugin } = await inspect(String(index));
      if (!plugin) throw new Error('Classe VST3 attendue.');
      result.push(plugin);
    }
    return result;
  } catch (error) {
    signal?.throwIfAborted();
    throw Object.assign(new Error('Échec de la sonde VST3 : ' + error.message, { cause: error }), {
      code: 'PROBE_FAILED',
    });
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}
