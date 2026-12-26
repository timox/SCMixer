import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { defaultVstDirectories, VstCatalog } from '../src/runtime/vst-catalog.js';

const cid = '00112233445566778899AABBCCDDEEFF';
const effect = (name = 'Delay', tags = ['Fx', 'Delay']) => ({
  CID: cid,
  Name: name,
  Vendor: 'Éditeur',
  Category: 'Audio Module Class',
  'Sub Categories': tags,
});

async function setup(t, probe = assert.fail) {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-fx-'));
  t.after(() => fs.rm(temp, { recursive: true, force: true }));
  const root = path.join(temp, 'VST3');
  await fs.mkdir(root);
  const options = { dataDir: path.join(temp, 'data'), defaultDirectories: [root], probe };
  const catalog = new VstCatalog(options);
  return { temp, root, options, catalog };
}

async function makeBundle(
  root,
  filename,
  classes,
  arch = process.platform === 'linux' ? 'x86_64-linux' : 'x86_64-win',
) {
  const dir = path.join(root, filename + '.vst3');
  await fs.mkdir(path.join(dir, 'Contents', arch), { recursive: true });
  await fs.writeFile(
    path.join(dir, 'Contents', arch, arch === 'x86_64-linux' ? path.basename(filename) + '.so' : path.basename(dir)),
    'binaire de test',
  );
  if (classes) {
    await fs.mkdir(path.join(dir, 'Contents', 'Resources'));
    await fs.writeFile(
      path.join(dir, 'Contents', 'Resources', 'moduleinfo.json'),
      '{ // Steinberg autorise JSON5\n Classes:' + JSON.stringify(classes) + ',}',
    );
  }
  return dir;
}

test('Windows : emplacements utilisateur, machine et application', () => {
  const roots = defaultVstDirectories(
    {
      LOCALAPPDATA: 'C:/profil/AppData/Local',
      CommonProgramFiles: 'C:/machine/Common Files',
    },
    'win32',
  );
  assert.equal(roots[0], path.join('C:/profil/AppData/Local', 'Programs', 'Common', 'VST3'));
  assert.equal(roots[1], path.join('C:/machine/Common Files', 'VST3'));
  assert.equal(path.basename(path.dirname(roots[2])), 'desktop');
});

test('incidents : message réel, silence, délai et cause inconnue restent distincts après redémarrage', async (t) => {
  const command = 'Échec de la sonde VST3 : Command failed: host.exe probe file.vst3 _ output.ini\n';
  const errors = {
    Dll: new Error(command + 'Probe failed: Initialisation DLL échouée. [1114]'),
    Silence: new Error(command),
    Temps: new Error(command, { cause: Object.assign(new Error(), { killed: true, signal: 'SIGKILL' }) }),
    Autre: new Error('Erreur non classée'),
  };
  const { root, options, catalog } = await setup(t, (file) => {
    throw errors[path.basename(file, '.vst3')];
  });
  const folder = path.join(root, 'Éditeur');
  await fs.mkdir(folder);
  for (const name of Object.keys(errors))
    await fs.writeFile(path.join(name === 'Dll' ? folder : root, name + '.vst3'), '');
  const result = await catalog.scan();
  const byName = Object.fromEntries(result.issues.map((issue) => [issue.name, issue]));
  assert.equal(byName.Dll.folder, 'Éditeur');
  assert.equal(byName.Silence.folder, '');
  assert.equal(byName.Dll.cause.key, 'dll-init-failed');
  assert.equal(byName.Dll.cause.code, 'Windows 1114');
  assert.equal(byName.Dll.cause.detail, 'Initialisation DLL échouée. [1114]');
  assert.equal(byName.Dll.raw, errors.Dll.message);
  assert.equal(byName.Silence.cause.key, 'probe-no-output');
  assert.equal(byName.Temps.cause.key, 'timeout');
  assert.equal(byName.Autre.cause.key, 'other');
  assert.deepEqual(new VstCatalog(options).snapshot().issues, result.issues);
  const cache = JSON.parse(await fs.readFile(catalog.cacheFile, 'utf8'));
  cache.issues = result.issues.map(({ path, message }) => ({ path, message }));
  await fs.writeFile(catalog.cacheFile, JSON.stringify(cache));
  const legacy = new VstCatalog(options).snapshot().issues.find((issue) => issue.name === 'Dll');
  assert.equal(legacy.id, byName.Dll.id);
  assert.equal(legacy.cause.key, 'dll-init-failed');
  assert.equal(legacy.at, cache.scannedAt);
});

test('scan récursif : JSON5, dédoublonnage par CID et exclusion des VST2 / instruments / bundles ambigus', async (t) => {
  const { temp, root, catalog } = await setup(t);
  const main = await makeBundle(path.join(root, 'éditeur'), 'Echo', [
    effect(),
    { ...effect(), Category: 'Component Controller Class' },
  ]);
  await makeBundle(root, 'Synth', [effect('Synth', ['Instrument', 'Synth'])]);
  await makeBundle(root, 'Hybride', [effect('Hybride', 'Fx|Instrument')]);
  const mixed = await makeBundle(root, 'Mixte', [effect(), effect('Orgue', ['Instrument'])]);
  await makeBundle(root, 'ancien', [effect()], 'x86-win');
  await fs.writeFile(path.join(root, 'Delay.dll'), 'VST2');
  const extra = path.join(temp, 'ailleurs');
  await makeBundle(extra, 'Copie', [effect()]);
  catalog.configure({ directories: [extra, extra] });
  const result = await catalog.scan();
  assert.equal(result.scanning, false);
  assert.deepEqual(result.effects, [
    { cid, categories: ['delay'], name: 'Delay', vendor: 'Éditeur', path: await fs.realpath(main) },
  ]);
  assert.equal(result.issues.length, 2);
  assert.ok(result.issues.some((entry) => entry.path === mixed && entry.message.includes('Plusieurs classes')));
  assert.equal(await catalog.resolve(main), await fs.realpath(main));
  await assert.rejects(catalog.resolve(mixed), { code: 'VALIDATION' });
  await assert.rejects(catalog.resolve(path.join(main, 'Contents', 'x86_64-win', path.basename(main))), {
    code: 'VALIDATION',
  });
});

test('réanalyse concurrente : une nouvelle exclusion annule le résultat de la sonde en vol', async (t) => {
  let release, notify;
  const entered = new Promise((resolve) => {
    notify = resolve;
  });
  let retry = false;
  const { root, catalog } = await setup(t, () => {
    if (!retry) throw new Error('Échec initial.');
    notify();
    return new Promise((resolve) => {
      release = resolve;
    });
  });
  const file = path.join(root, 'Initial.vst3');
  await fs.writeFile(file, '');
  await catalog.scan();
  retry = true;
  const scanning = catalog.scan([file]);
  await entered;
  assert.throws(() => catalog.scan(), { code: 'ENGINE_BUSY' });
  assert.throws(() => catalog.scan([file]), { code: 'ENGINE_BUSY' });
  catalog.configure({ blacklist: [file] });
  release([effect()]);
  const result = await scanning;
  assert.deepEqual(result.effects, []);
  assert.deepEqual(result.issues, []);
  assert.deepEqual(result.blacklist, [file]);
});

test('liste noire persistante bloque les modules lors du scan et à l’ouverture', async (t) => {
  let calls = 0;
  const { temp, root, options, catalog } = await setup(t, async () => {
    calls++;
    return [effect()];
  });
  const blocked = path.join(root, 'Bloqué.vst3');
  const allowed = await makeBundle(root, 'SansManifeste');
  await fs.writeFile(blocked, '');
  const outside = path.join(temp, 'Autre.vst3');
  await fs.writeFile(outside, '');
  catalog.configure({ blacklist: [blocked] });
  const reopened = new VstCatalog(options);
  const result = await reopened.scan();
  assert.equal(calls, 1);
  assert.deepEqual(
    result.effects.map((f) => f.path),
    [await fs.realpath(allowed)],
  );
  await assert.rejects(reopened.resolve(blocked), /liste noire/);
  await assert.rejects(reopened.resolve(outside), { code: 'VALIDATION' });
  assert.equal(calls, 1);
  reopened.configure({ blacklist: [] });
  assert.equal(await reopened.resolve(blocked), await fs.realpath(blocked));
  assert.equal(calls, 2);
});

test('le scan est partagé, survit à un échec local, puis invalide une sonde en cours sur changement de politique', async (t) => {
  let entered, finish;
  const started = new Promise((resolve) => {
    entered = resolve;
  });
  let hang = false;
  const { root, catalog } = await setup(t, async (module, { signal }) => {
    if (path.basename(module) === 'A.vst3') throw new Error('Délai de sonde dépassé');
    if (hang) {
      entered(signal);
      await new Promise((resolve) => {
        finish = resolve;
      });
    }
    return [effect()];
  });
  const blocked = path.join(root, 'B.vst3');
  for (const name of ['A.vst3', 'B.vst3']) await fs.writeFile(path.join(root, name), '');
  const scan = catalog.scan();
  assert.equal(catalog.snapshot().scanning, true);
  assert.equal(scan, catalog.scan());
  const result = await scan;
  assert.equal(result.effects.length, 1);
  assert.equal(result.issues[0].message, 'Délai de sonde dépassé');
  hang = true;
  const pending = catalog.scan();
  const signal = await started;
  catalog.configure({ blacklist: [blocked] });
  assert.equal(signal.aborted, true);
  finish();
  assert.equal((await pending).effects.length, 0);
  assert.equal(catalog.snapshot().scanning, false);
});

test('jonctions : visite unique des dossiers autorisés, aucun chargement hors racine', async (t) => {
  const { root, temp, catalog } = await setup(t);
  const publisher = path.join(root, 'éditeur');
  const inside = await makeBundle(publisher, 'Echo', [effect()]);
  const exterior = path.join(temp, 'hors-racine');
  await makeBundle(exterior, 'Étranger', [{ ...effect(), CID: 'AA112233445566778899AABBCCDDEEFF' }]);
  await fs.symlink(root, path.join(publisher, 'boucle'), 'junction');
  await fs.symlink(exterior, path.join(root, 'lien-externe'), 'junction');
  assert.deepEqual(
    (await catalog.scan()).effects.map((f) => f.path),
    [await fs.realpath(inside)],
  );
  await assert.rejects(catalog.resolve(path.join(root, 'lien-externe', 'Étranger.vst3')), { code: 'VALIDATION' });
});

test('le dernier inventaire est restauré avec sa date, la liste noire et les changements de dossiers restent prioritaires', async (t) => {
  const { root, options, catalog } = await setup(t);
  const local = await makeBundle(root, 'Test', [effect()]);
  await makeBundle(root, 'Incompatible', [effect()], 'x86-win');
  const actual = await catalog.scan();
  const reopened = new VstCatalog(options);
  assert.deepEqual(reopened.snapshot(), actual);
  const policy = reopened.policySignal;
  reopened.configure({ blacklist: [local] });
  assert.equal(policy.aborted, true);
  assert.deepEqual(new VstCatalog(options).snapshot().effects, []);
  reopened.configure({ directories: [path.join(root, 'nouveau')] });
  assert.equal(new VstCatalog(options).snapshot().scannedAt, null);
});

test('cache illisible : récupération par scan ; politique illisible : chargement bloqué jusqu’à réparation', async (t) => {
  const { root, options, catalog } = await setup(t);
  const local = await makeBundle(root, 'Echo', [effect()]);
  catalog.configure({ blacklist: [local] });
  await fs.writeFile(catalog.cacheFile, 'invalide');
  const missingCache = new VstCatalog(options);
  assert.equal(missingCache.snapshot().effects.length, 0);
  assert.match(missingCache.snapshot().issues[0].message, /inventaire/i);
  assert.equal((await missingCache.scan()).effects.length, 0);
  await assert.rejects(missingCache.resolve(local), /liste noire/);
  await fs.writeFile(catalog.file, '{"directories":[]}');
  const broken = new VstCatalog(options);
  assert.match(broken.snapshot().issues[0].message, /préférences/i);
  assert.throws(() => broken.scan(), { code: 'VALIDATION' });
  await assert.rejects(broken.resolve(local), { code: 'VALIDATION' });
  assert.throws(() => broken.configure({ directories: [] }), { code: 'VALIDATION' });
  broken.configure({ directories: [], blacklist: [] });
  assert.equal(await broken.resolve(local), await fs.realpath(local));
});

test('une nouvelle analyse conserve les canaux appris uniquement pour la même classe au même emplacement', async (t) => {
  const { root, options, catalog } = await setup(t);
  const location = await makeBundle(root, 'Delay', [effect()]);
  await catalog.scan();
  const stereo = { inputs: [2], outputs: [2] };
  catalog.learnLayout(location, stereo);
  await catalog.scan();
  assert.deepEqual(catalog.layoutOf(location), stereo);
  assert.deepEqual(new VstCatalog(options).layoutOf(location), stereo);

  await fs.rm(location, { recursive: true });
  await makeBundle(root, 'Delay', [{ ...effect(), CID: 'F'.repeat(32) }]);
  await catalog.scan();
  assert.equal(catalog.layoutOf(location), null);
});

test('Linux : les dossiers de la suite Timox et des effets personnels sont analysés', () => {
  const roots = defaultVstDirectories({ HOME: '/home/musicien' }, 'linux');
  assert.deepEqual(roots.slice(0, 3), ['/home/musicien/.vst3', '/usr/local/lib/vst3', '/usr/lib/vst3']);
});

test(
  'suite SC : les identifiants du catalogue et de l’hôte isolé correspondent',
  {
    skip: !process.env.SCMIXER_SC_VST_TEST_DIR,
  },
  async (t) => {
    const { probeVst3 } = await import('../src/runtime/vst-probe.js');
    const { options } = await setup(t);
    const root = process.env.SCMIXER_SC_VST_TEST_DIR;
    const catalog = new VstCatalog({ ...options, defaultDirectories: [root] });
    const result = await catalog.scan();
    for (const name of ['Timox SC Probe', 'Timox SC Analyzer', 'Timox SC FX Direct']) {
      const item = result.effects.find((effect) => effect.name === name);
      assert.ok(item, JSON.stringify(result.issues));
      const [guest] = await probeVst3(item.path);
      assert.equal(guest.CID, item.cid);
      assert.equal(guest.Name, item.name);
    }
  },
);
