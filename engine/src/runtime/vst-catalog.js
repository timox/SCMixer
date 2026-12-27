import fs, { promises as files } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import JSON5 from 'json5';
import { z } from 'zod';
import { ApiError } from '../contract/errors.js';
import { writeJsonAtomic } from '../session/atomic-file.js';
import { probeVst3 } from './vst-probe.js';
import { vstIncident } from './vst-incident.js';

const invalid = (message) => new ApiError('VALIDATION', 400, message);
const key = (value) => (process.platform === 'win32' ? value.toLowerCase() : value);
const bundleName = (value) => path.extname(value).toLowerCase() === '.vst3';
const absent = (error) => ['ENOENT', 'ENOTDIR'].includes(error.code);

export function defaultVstDirectories(env = process.env, platform = process.platform) {
  if (platform === 'linux') {
    return [
      env.HOME && path.posix.join(env.HOME, '.vst3'),
      '/usr/local/lib/vst3',
      '/usr/lib/vst3',
      fileURLToPath(new URL('../../../desktop/VST3', import.meta.url)),
    ].filter(Boolean);
  }
  const common =
    env.CommonProgramW6432 || env.CommonProgramFiles || (platform === 'win32' && 'C:/Program Files/Common Files');
  return [
    env.LOCALAPPDATA && path.join(env.LOCALAPPDATA, 'Programs', 'Common', 'VST3'),
    common && path.join(common, 'VST3'),
    fileURLToPath(new URL('../../../desktop/VST3', import.meta.url)),
  ].filter(Boolean);
}

function localPath(value) {
  if (
    typeof value !== 'string' ||
    !path.isAbsolute(value) ||
    /^[/\\]{2}/.test(value) ||
    // Caractères de contrôle refusés volontairement dans un chemin.
    // eslint-disable-next-line no-control-regex
    /[\x00-\x1f]/.test(value) ||
    (process.platform === 'win32' && !/^[a-z]:[/\\]/i.test(value))
  ) {
    throw invalid('Un chemin absolu local est requis.');
  }
  return path.resolve(value);
}

function normalizeList(values, modules) {
  if (!Array.isArray(values)) throw invalid('Une liste de chemins est requise.');
  const result = new Map();
  for (const value of values) {
    const location = localPath(value);
    if (modules && !bundleName(location)) throw invalid('Seul un module .vst3 peut être bloqué.');
    if ((!modules && bundleName(location)) || path.dirname(location).split(path.sep).some(bundleName)) {
      throw invalid('Choisir le dossier de recherche ou le module .vst3 complet.');
    }
    let canonical = location;
    if (modules) {
      try {
        canonical = localPath(fs.realpathSync.native(location));
      } catch (error) {
        if (!absent(error)) throw error;
      }
    }
    result.set(key(canonical), canonical);
  }
  return [...result.values()];
}

function inside(root, file) {
  const relative = path.relative(root, file);
  return relative !== '' && relative !== '..' && !relative.startsWith('..' + path.sep) && !path.isAbsolute(relative);
}

async function nativeBundleManifest(modulePath) {
  const linux = process.platform === 'linux';
  const nativeFolder = path.join(modulePath, 'Contents', linux ? 'x86_64-linux' : 'x86_64-win');
  const nativeFiles = await files.readdir(nativeFolder, { withFileTypes: true }).catch((error) => {
    if (absent(error)) return [];
    throw error;
  });
  const binary = nativeFiles.find(
    (entry) =>
      entry.isFile() && (linux ? entry.name === path.basename(modulePath, '.vst3') + '.so' : bundleName(entry.name)),
  );
  if (!binary || !inside(modulePath, await files.realpath(path.join(nativeFolder, binary.name)))) {
    throw new Error(linux ? 'Binaire VST3 Linux x64 absent du bundle.' : 'Binaire VST3 Windows x64 absent du bundle.');
  }
  for (const folder of ['Contents/Resources', 'Contents']) {
    const manifest = path.join(modulePath, folder, 'moduleinfo.json');
    let body;
    try {
      const file = await files.realpath(manifest);
      if (!inside(modulePath, file)) throw new Error('Manifeste extérieur au module.');
      body = await files.readFile(file, 'utf8');
    } catch (error) {
      if (absent(error)) continue;
      throw error;
    }
    const data = JSON5.parse(body);
    if (Array.isArray(data.Classes)) {
      return data.Classes.map((c) => ({ ...c, Vendor: c.Vendor || data['Factory Info']?.Vendor || '' }));
    }
  }
  return null;
}

function classify(classes, modulePath) {
  const audio = classes.filter((c) => c?.Category === 'Audio Module Class');
  const fx = audio.filter((c) => {
    const tags = [c['Sub Categories'] || '']
      .flat()
      .flatMap((v) => String(v).toLowerCase().split('|'))
      .map((v) => v.trim());
    return tags.includes('fx') && !tags.includes('instrument');
  });
  if (!fx.length) return null;
  if (audio.length !== 1) throw new Error('Plusieurs classes dans ce module. L’hôte ouvre un module par chemin.');
  const c = fx[0];
  if (!/^[\da-f]{32}$/i.test(c.CID) || typeof c.Name !== 'string' || !c.Name.trim()) {
    throw new Error('Identifiant ou nom de classe VST3 invalide.');
  }
  const categories = [c['Sub Categories']]
    .flat()
    .flatMap((v) => String(v).split('|'))
    .map((v) => v.trim().toLowerCase())
    .filter((v) => v && v !== 'fx');
  return {
    ...(categories.length && { categories }),
    cid: c.CID.toUpperCase(),
    name: c.Name,
    vendor: String(c.Vendor || ''),
    path: modulePath,
  };
}

const cachedCatalog = z.object({
  roots: z.array(z.string()),
  blacklist: z.array(z.string()),
  scannedAt: z.iso.datetime().nullable(),
  effects: z.array(
    z.object({
      cid: z.string().regex(/^[A-F0-9]{32}$/),
      name: z.string().min(1),
      vendor: z.string(),
      categories: z.array(z.string()).optional(),
      path: z.string(),
      layout: z
        .object({ inputs: z.array(z.number().int().min(0)), outputs: z.array(z.number().int().min(0)) })
        .optional(),
    }),
  ),
  issues: z.array(
    z.object({
      path: z.string(),
      message: z.string(),
      raw: z.string().optional(),
      at: z.iso.datetime().nullable().optional(),
      cause: z
        .object({ key: z.string(), label: z.string(), code: z.string().nullable(), detail: z.string() })
        .optional(),
    }),
  ),
});

export class VstCatalog {
  constructor({ dataDir, defaultDirectories = defaultVstDirectories(), probe = probeVst3, onChange = () => {} } = {}) {
    // Pilotage par les événements : réglage, début et fin d'analyse s'annoncent (vstCatalog.changed).
    this.revision = 0;
    this.onChange = onChange;
    this.file = dataDir && path.join(dataDir, 'vst-catalog.json');
    this.cacheFile = dataDir && path.join(dataDir, 'vst-catalog-cache.json');
    this.defaultDirectories = normalizeList(defaultDirectories, false);
    this.probe = probe;
    this.directories = [];
    this.blacklist = [];
    this.effects = [];
    this.issues = [];
    this.scannedAt = null;
    this.controller = new AbortController();
    this.pending = null;
    this.policyError = '';
    if (!this.file) return;
    try {
      const stored = JSON.parse(fs.readFileSync(this.file, 'utf8'));
      const directories = normalizeList(stored.directories, false);
      this.blacklist = normalizeList(stored.blacklist, true);
      this.directories = directories;
    } catch (error) {
      if (!absent(error)) {
        this.policyError =
          'Préférences VST3 illisibles. Enregistrer les dossiers et la liste noire pour réactiver le chargement.';
        this.issues = [this.issue(this.file, new Error(this.policyError))];
        return;
      }
    }
    try {
      const cached = cachedCatalog.parse(JSON.parse(fs.readFileSync(this.cacheFile, 'utf8')));
      if (
        JSON.stringify(cached.roots) !== JSON.stringify(this.configuredRoots) ||
        JSON.stringify(cached.blacklist) !== JSON.stringify(this.blacklist)
      )
        return;
      this.effects = cached.effects.filter((effect) => !this.blocked(effect.path));
      this.issues = cached.issues.map((issue) => ({
        ...vstIncident(issue.path, new Error(issue.message), cached.roots, issue.at ?? cached.scannedAt, issue.cause),
        raw: issue.raw ?? issue.message,
      }));
      this.scannedAt = cached.scannedAt;
    } catch (error) {
      if (!absent(error))
        this.issues = [this.issue(this.cacheFile, new Error('Inventaire VST3 illisible. Relancer le scan.'))];
    }
  }

  get configuredRoots() {
    return [...this.defaultDirectories, ...this.directories];
  }

  issue(file, error, roots = this.configuredRoots) {
    return vstIncident(file, error, roots, new Date().toISOString());
  }

  get policySignal() {
    if (this.policyError) throw invalid(this.policyError);
    return this.controller.signal;
  }

  saveCache() {
    if (!this.cacheFile) return;
    try {
      writeJsonAtomic(this.cacheFile, {
        roots: this.configuredRoots,
        blacklist: this.blacklist,
        scannedAt: this.scannedAt,
        effects: this.effects,
        issues: this.issues,
      });
    } catch (error) {
      this.issues.push(this.issue(this.cacheFile, new Error('Inventaire non enregistré : ' + error.message)));
    }
  }

  /** Disposition d'entrées et sorties connue d'un effet ({ inputs, outputs }, canaux par bus), sinon null. */
  layoutOf(location) {
    return this.effects.find((effect) => key(effect.path) === key(location))?.layout ?? null;
  }

  /** Disposition apprise d'un refus de SuperCollider : publiée dans le catalogue et gardée dans l'inventaire. */
  learnLayout(location, layout, discovered) {
    if (this.blocked(location)) return;
    let entry = this.effects.find((candidate) => key(candidate.path) === key(location));
    if (!entry) {
      // Une insertion par chemin peut découvrir un module avant le premier inventaire.
      if (!discovered) return;
      entry = { ...discovered };
      this.effects.push(entry);
    }
    if (JSON.stringify(entry.layout) === JSON.stringify(layout)) return;
    entry.layout = layout;
    this.saveCache();
    this.changed();
  }

  snapshot() {
    return {
      directories: this.directories,
      defaultDirectories: this.defaultDirectories,
      blacklist: this.blacklist,
      effects: this.effects,
      issues: this.issues.map((issue) => ({ ...issue, canRescan: bundleName(issue.file) })),
      scannedAt: this.scannedAt,
      scanning: Boolean(this.pending),
    };
  }

  configure(update) {
    if (this.policyError && (!Object.hasOwn(update, 'directories') || !Object.hasOwn(update, 'blacklist'))) {
      throw invalid(this.policyError);
    }
    const { directories = this.directories, blacklist = this.blacklist } = update;
    const settings = { directories: normalizeList(directories, false), blacklist: normalizeList(blacklist, true) };
    if (this.file) writeJsonAtomic(this.file, settings);
    this.controller.abort();
    this.controller = new AbortController();
    this.pending = null;
    const rootsChanged =
      Boolean(this.policyError) || JSON.stringify(this.directories) !== JSON.stringify(settings.directories);
    Object.assign(this, settings);
    this.effects = rootsChanged ? [] : this.effects.filter((effect) => !this.blocked(effect.path));
    this.issues = rootsChanged ? [] : this.issues.filter((issue) => !this.blocked(issue.path));
    if (rootsChanged) this.scannedAt = null;
    this.policyError = '';
    this.saveCache();
    this.changed();
    return this.snapshot();
  }

  changed() {
    this.revision += 1;
    this.onChange({ id: 'catalog', revision: this.revision, scanning: Boolean(this.pending) });
  }

  blocked(location) {
    return this.blacklist.some((entry) => key(entry) === key(location));
  }

  async roots(issues) {
    const roots = new Set();
    for (const candidate of this.configuredRoots) {
      try {
        roots.add(localPath(await files.realpath(candidate)));
      } catch (error) {
        if (!absent(error) || this.directories.includes(candidate)) issues.push(this.issue(candidate, error));
      }
    }
    return [...roots];
  }

  async inspect(location, signal) {
    signal.throwIfAborted();
    if (this.blocked(location)) throw invalid('Ce module est sur la liste noire.');
    const stat = await files.stat(location);
    if (!stat.isFile() && !stat.isDirectory()) throw invalid('Module VST3 illisible.');
    const manifest = stat.isDirectory() ? await nativeBundleManifest(location) : null;
    signal.throwIfAborted();
    const classes = manifest ?? (await this.probe(location, { signal }));
    signal.throwIfAborted();
    return classify(classes, location);
  }

  scan(files) {
    if (this.pending) {
      if (files || this.targeted) throw new ApiError('ENGINE_BUSY', 409, 'Une analyse VST3 est déjà en cours.');
      return this.pending;
    }
    const signal = this.policySignal;
    let targets;
    if (files) {
      const known = new Map(
        this.issues.filter((issue) => bundleName(issue.file)).map((issue) => [key(issue.file), issue.file]),
      );
      targets = [...new Set(files.map((file) => known.get(key(localPath(file)))))];
      if (!targets.length || targets.includes(undefined))
        throw invalid('Choisir un fichier VST3 parmi les incidents actuels.');
    }
    this.targeted = Boolean(targets);
    this.pending = this.collect(signal, targets)
      .finally(() => {
        if (signal.aborted) return;
        this.pending = null;
        this.changed();
      })
      .then(() => this.snapshot());
    this.changed();
    return this.pending;
  }

  async collect(signal, targets) {
    const issues = targets ? this.issues.filter((issue) => !targets.includes(issue.file)) : [];
    const found = new Map(targets ? this.effects.map((effect) => [effect.cid, effect]) : []);
    const visited = new Set();
    const roots = await this.roots(targets ? [] : issues);
    const visit = async (candidate) => {
      if (signal.aborted) return;
      try {
        const location = localPath(await files.realpath(candidate));
        if (
          targets &&
          (!bundleName(location) ||
            !roots.some((root) => inside(root, location)) ||
            path.dirname(location).split(path.sep).some(bundleName) ||
            this.blocked(location))
        ) {
          throw invalid('Module extérieur aux dossiers autorisés ou exclu de l’analyse.');
        }
        if (visited.has(key(location)) || !roots.some((root) => key(root) === key(location) || inside(root, location)))
          return;
        visited.add(key(location));
        if (bundleName(location)) {
          if (this.blocked(location) || path.dirname(location).split(path.sep).some(bundleName)) return;
          const effect = await this.inspect(location, signal);
          if (effect && !found.has(effect.cid)) found.set(effect.cid, effect);
        } else {
          const entries = await files.readdir(location, { withFileTypes: true });
          for (const entry of entries) {
            if (signal.aborted) return;
            if (entry.isDirectory() || entry.isSymbolicLink() || bundleName(entry.name)) {
              await visit(path.join(location, entry.name));
            }
          }
        }
      } catch (error) {
        if (!signal.aborted) issues.push(this.issue(candidate, error, roots));
      }
    };
    for (const file of targets || roots) await visit(file);
    if (signal.aborted) return;
    // Fusionner après la collecte pour inclure les dispositions apprises pendant l’analyse.
    for (const previous of this.effects) {
      const current = found.get(previous.cid);
      if (previous.layout && current && key(current.path) === key(previous.path)) current.layout = previous.layout;
    }
    this.effects = [...found.values()].sort((a, b) => a.name.localeCompare(b.name) || a.cid.localeCompare(b.cid));
    if (!targets) this.scannedAt = new Date().toISOString();
    this.issues = issues;
    this.saveCache();
  }

  async resolve(pluginPath) {
    return (await this.describe(pluginPath)).path;
  }

  async describe(pluginPath) {
    const signal = this.policySignal;
    const candidate = localPath(pluginPath);
    if (!bundleName(candidate) || path.dirname(candidate).split(path.sep).some(bundleName))
      throw invalid('Choisir un module .vst3 complet.');
    let location;
    try {
      location = localPath(await files.realpath(candidate));
    } catch (error) {
      if (absent(error)) throw new ApiError('NOT_FOUND', 404, 'Module VST3 introuvable.');
      throw error;
    }
    if (
      !bundleName(location) ||
      path.dirname(location).split(path.sep).some(bundleName) ||
      !(await this.roots([])).some((root) => inside(root, location))
    ) {
      throw invalid('Module extérieur aux dossiers VST3 autorisés.');
    }
    try {
      const effect = await this.inspect(location, signal);
      if (effect) return effect;
      throw invalid('Ce module ne déclare aucun effet VST3 sans catégorie instrument.');
    } catch (error) {
      if (error instanceof ApiError) throw error;
      throw invalid(error.message);
    }
  }
}
