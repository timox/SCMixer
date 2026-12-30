import fs from 'node:fs';
import path from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import {
  SourceIdentity,
  OutputChannels,
  OutputDestinations,
  PresetCreate,
  ModelProbes,
  Lanes,
} from '../contract/schemas.js';
import { ApiError, codes, parse } from '../contract/errors.js';
import { checkLaneOwners, migrateLegacyOutputFields, validateChannels } from './session-model.js';
import { writeJsonAtomic } from './atomic-file.js';
import { z } from 'zod';
import { spectrumPointProblem } from '../contract/lanes.js';
import { laneChanges, storedSession } from './session-lanes.js';
import { HostContent, hostModel } from './host-model.js';
import { CircuitContent, copyCircuit } from './circuit-model.js';

const fail = (code, message) => new ApiError(code, codes[code], message);
const ID = /^preset-[1-9]\d*$/;
const FILE = /^(preset-([1-9]\d*))\.json$/;

/**
 * Version 3 : contenu au modèle couloir, bandes en couloirs. Les presets des versions antérieures sont supprimés
 * à la lecture (décision du 9 déc. 2026).
 */
const PresetFile = z.strictObject({
  version: z.literal(3),
  probes: ModelProbes.optional(),
  id: z.string().regex(ID),
  name: z.string().min(1).max(60),
  createdAt: z.string().refine((s) => !Number.isNaN(Date.parse(s)), 'date ISO attendue'),
  content: z.union([
    z.strictObject({
      sources: z.array(SourceIdentity),
      outputChannels: OutputChannels.default({ master: 1, cue: 3 }),
      outputDestinations: OutputDestinations.optional(),
      lanes: Lanes,
    }),
    HostContent,
    CircuitContent,
  ]),
});

export class PresetStore {
  constructor(dataDir) {
    this.dir = path.join(dataDir, 'presets');
    this.seqFile = path.join(this.dir, 'sequence.json');
  }

  fileOf(id) {
    return path.join(this.dir, `${id}.json`);
  }

  read(id) {
    if (!ID.test(id) || !fs.existsSync(this.fileOf(id))) throw fail('NOT_FOUND', `Preset inconnu : ${id}.`);
    const file = this.fileOf(id);
    const invalid = (why) => fail('VALIDATION', `Preset invalide : ${file} (${why}).`);
    let json;
    try {
      json = JSON.parse(fs.readFileSync(file, 'utf8'));
    } catch (e) {
      throw invalid(e.message);
    }
    if (Number.isInteger(json?.version) && json.version < 3) {
      fs.rmSync(file, { force: true });
      throw fail('NOT_FOUND', `Preset ${id} d'une version antérieure au modèle couloir : supprimé.`);
    }
    const r = PresetFile.safeParse(migrateLegacyOutputFields(json));
    if (!r.success) {
      throw invalid(r.error.issues.map((i) => `${i.path.join('.') || '(racine)'} : ${i.message}`).join(' ; '));
    }
    if (r.data.id !== id) throw invalid(`identifiant ${r.data.id} différent du nom de fichier`);
    if (r.data.content.deliveryTarget) return r.data;
    const ids = new Set(r.data.content.sources.map((s) => s.id));
    if (ids.size !== r.data.content.sources.length) throw invalid('identifiants de source en double');
    try {
      validateChannels(r.data.content.sources);
      checkLaneOwners(r.data.content.sources, r.data.content.lanes);
    } catch (e) {
      throw invalid(e.message);
    }
    return r.data;
  }

  list() {
    if (!fs.existsSync(this.dir)) return [];
    const out = [];
    for (const f of fs.readdirSync(this.dir)) {
      const m = FILE.exec(f);
      if (!m) continue;
      try {
        const { id, name, createdAt, content } = this.read(m[1]);
        out.push({
          id,
          name,
          createdAt,
          ...(content.outputDestinations && { withOutputs: true, deliveryTarget: 'standalone' }),
          ...(content.deliveryTarget && { deliveryTarget: content.deliveryTarget }),
          ...(content.lanes.some((lane) => lane.kind === 'entry') && { circuit: true }),
          ...(content.deliveryTarget === 'vst3' &&
            content.lanes[0]?.kind === 'host' &&
            content.lanes[0].width === 2 && {
              circuitTemplate: true,
            }),
          ...(content.deliveryTarget === 'standalone' && { withOutputs: true }),
          ...(content.deliveryTarget === 'standalone' && content.lanes[0]?.kind === 'host' && { effectsOnly: true }),
        });
      } catch (e) {
        if (!(e instanceof ApiError)) throw e;
      }
    }
    return out.sort((a, b) => Number(a.id.slice(7)) - Number(b.id.slice(7)));
  }

  nextSeq() {
    if (!fs.existsSync(this.seqFile)) return 1;
    try {
      const n = JSON.parse(fs.readFileSync(this.seqFile, 'utf8')).nextPresetSeq;
      if (Number.isInteger(n) && n >= 1) return n;
    } catch {
      /* message ci-dessous */
    }
    throw new Error(`Compteur de presets illisible : ${this.seqFile}`);
  }

  maxOnDisk() {
    if (!fs.existsSync(this.dir)) return 0;
    let max = 0;
    for (const f of fs.readdirSync(this.dir)) {
      const m = FILE.exec(f);
      if (m) max = Math.max(max, Number(m[2]));
    }
    return max;
  }

  create(name, session, withOutputs = false, probes, generatedSources = []) {
    const fmt = (r) => r.error.issues.map((i) => `${i.path.join('.') || '(racine)'} : ${i.message}`).join(' ; ');
    const parsed = PresetCreate.safeParse({ name });
    if (!parsed.success) throw fail('VALIDATION', `Preset invalide (${fmt(parsed)})`);
    const stored = session ? storedSession(session) : {};
    const content = PresetFile.shape.content.safeParse({
      sources: stored.sources,
      outputChannels: stored.outputChannels,
      ...(withOutputs && { outputDestinations: stored.outputDestinations }),
      lanes: stored.lanes,
    });
    if (!content.success) throw fail('VALIDATION', `Contenu de preset invalide (${fmt(content)})`);
    if (new Set(content.data.sources.map((s) => s.id)).size !== content.data.sources.length) {
      throw fail('VALIDATION', 'Contenu de preset invalide (identifiants de source en double)');
    }
    validateChannels(content.data.sources);
    if (generatedSources.length && !probes) {
      // The DJ template adds unreferenced effects with fresh IDs on every build.
      const comparable = (data) => ({
        ...data,
        lanes: data.lanes.map((lane) =>
          generatedSources.includes(lane.sourceId)
            ? { ...lane, steps: lane.steps.map(({ id, ...step }) => (step.custom ? step : { id, ...step })) }
            : lane,
        ),
      });
      const expected = comparable(content.data);
      for (const candidate of this.list().reverse()) {
        if (candidate.name !== parsed.data.name || !candidate.withOutputs) continue;
        const saved = this.read(candidate.id);
        if (!saved.probes && isDeepStrictEqual(comparable(saved.content), expected)) return { ...saved, reused: true };
      }
    }
    const savedProbes =
      probes &&
      ModelProbes.parse(probes).filter(({ point, channels }) => {
        const key = channels && channels !== 'all' ? point + '#' + channels.first + ':' + channels.width : point;
        return !spectrumPointProblem(session.lanes, key, session.sources);
      });
    return this.insert(parsed.data.name, content.data, savedProbes);
  }

  createCircuit(name, content) {
    const request = parse(PresetCreate, { name }, 'Preset');
    return this.insert(request.name, parse(CircuitContent, content, 'Circuit'));
  }

  copyCircuit(name, id) {
    return this.createCircuit(name, copyCircuit(this.read(id).content));
  }

  circuit(id) {
    const preset = this.read(id);
    if (!preset.content.lanes.some((lane) => lane.kind === 'entry'))
      throw fail('VALIDATION', 'Ce modèle historique ne peut pas être modifié comme un circuit.');
    return preset;
  }

  mutateCircuit(id, edit, notify, notifyModel) {
    const preset = this.circuit(id);
    const previous = preset.content;
    const { session } = edit(previous);
    const content = parse(CircuitContent, session, 'Circuit');
    if (!isDeepStrictEqual(content, previous)) {
      const updated = { ...preset, content };
      writeJsonAtomic(this.fileOf(id), updated);
      for (const { lane: _lane, ...change } of laneChanges(previous, content)) notify({ ...change, modelId: id });
      notifyModel(updated);
    }
    return content;
  }

  createEffects(name, width, effects, target) {
    return this.insert(name, hostModel(width, effects, target));
  }

  insert(name, content, probes) {
    const seq = Math.max(this.nextSeq(), this.maxOnDisk() + 1);
    const preset = {
      ...(probes && { probes }),
      version: 3,
      id: `preset-${seq}`,
      name,
      createdAt: new Date().toISOString(),
      content,
    };
    if (fs.existsSync(this.fileOf(preset.id))) {
      throw new Error(`Preset déjà existant, écriture refusée : ${this.fileOf(preset.id)}`);
    }
    writeJsonAtomic(this.seqFile, { nextPresetSeq: seq + 1 });
    writeJsonAtomic(this.fileOf(preset.id), preset);
    return preset;
  }

  get(id) {
    return this.read(id);
  }

  mixerLayout(id) {
    if (!ID.test(id)) throw fail('NOT_FOUND', `Preset inconnu : ${id}.`);
    const file = path.join(this.dir, 'maquettes', id + '.json');
    return fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null;
  }

  saveMixerLayout(id, layout) {
    if (!ID.test(id)) throw fail('NOT_FOUND', `Preset inconnu : ${id}.`);
    writeJsonAtomic(path.join(this.dir, 'maquettes', id + '.json'), layout);
  }

  remove(id) {
    if (!ID.test(id) || !fs.existsSync(this.fileOf(id))) throw fail('NOT_FOUND', `Preset inconnu : ${id}.`);
    fs.rmSync(this.fileOf(id));
    fs.rmSync(path.join(this.dir, 'maquettes', id + '.json'), { force: true });
  }
}
