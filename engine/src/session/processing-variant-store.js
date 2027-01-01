import { randomUUID } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { z } from 'zod';
import { ApiError, codes } from '../contract/errors.js';
import { ProcessingVariantSnapshot, defaultOutput, defaultSourceProcessing } from '../contract/schemas.js';
import { laneEffect } from '../contract/sc-dsp.js';
import { SYNTHDEF_CATALOG } from '../contract/synthdef-catalog.js';
import { variantDefName } from '../contract/variant-identity.js';
import { nativeVariantFormula } from '../sc/variant-code.js';
import { composeFaust, isCompositionId } from '../contract/faust-composition.js';
import { writeJsonAtomic } from './atomic-file.js';

const VariantFile = z.strictObject({ version: z.literal(1), variants: z.array(ProcessingVariantSnapshot) });
const nameKey = (name) => name.normalize('NFKC').toLowerCase();
const fail = (code, message) => new ApiError(code, codes[code], message);

function nativeVariants() {
  const defaults = { source: defaultSourceProcessing(), output: defaultOutput() };
  return Object.entries(SYNTHDEF_CATALOG).flatMap(([scope, catalogs]) =>
    Object.entries(catalogs).flatMap(([stage, { models }]) =>
      models.map(({ id: model, def }) => {
        const formula = nativeVariantFormula(scope, stage, model);
        if (!formula) throw new Error(`Formule native manquante : ${scope}.${stage}.${model}.`);
        const settings = { ...defaults[scope][stage] };
        if (Object.hasOwn(settings, 'model')) settings.model = model;
        return {
          id: `native-${scope}-${stage}-${model}`,
          scope,
          stage,
          model,
          name: model,
          note: '',
          native: true,
          settings,
          formula,
          def,
        };
      }),
    ),
  );
}

export class ProcessingVariantStore {
  constructor(dataDir) {
    this.file = path.join(dataDir, 'processing-variants.json');
    this.compositionsDir = path.join(dataDir, 'faust-compositions');
    this.natives = nativeVariants();
  }

  compositionFile(id) {
    if (!isCompositionId(id)) throw fail('NOT_FOUND', 'Composition inconnue : ' + id);
    return path.join(this.compositionsDir, id + '.json');
  }

  composition(id) {
    const file = this.compositionFile(id);
    if (!fs.existsSync(file)) throw fail('NOT_FOUND', 'Composition inconnue : ' + id);
    const effect = composeFaust(JSON.parse(fs.readFileSync(file, 'utf8')));
    if (effect.id !== id) throw fail('VALIDATION', 'Identité de composition incohérente : ' + id);
    return effect;
  }

  compositions() {
    if (!fs.existsSync(this.compositionsDir)) return [];
    return fs
      .readdirSync(this.compositionsDir)
      .filter((file) => file.endsWith('.json') && isCompositionId(file.slice(0, -5)))
      .map((file) => this.composition(file.slice(0, -5)));
  }

  publishComposition(effect) {
    const file = this.compositionFile(effect.id);
    if (fs.existsSync(file)) {
      this.composition(effect.id);
      return false;
    }
    writeJsonAtomic(file, effect.composition);
    return true;
  }

  read() {
    if (!fs.existsSync(this.file)) return [];
    const data = VariantFile.parse(JSON.parse(fs.readFileSync(this.file, 'utf8'))).variants;
    if (new Set(data.map(({ id }) => id)).size !== data.length) {
      throw new Error('Identifiants de variantes en double dans la bibliothèque.');
    }
    return data;
  }

  save(data) {
    writeJsonAtomic(this.file, { version: 1, variants: data });
  }

  list(scope, stage) {
    return [...this.natives, ...this.read()].filter((entry) => entry.scope === scope && entry.stage === stage);
  }

  get(id) {
    const entry = this.natives.find((item) => item.id === id) ?? this.read().find((item) => item.id === id);
    if (!entry) throw fail('NOT_FOUND', `Variante inconnue : ${id}.`);
    return entry;
  }

  editable(id) {
    const entry = this.get(id);
    if (entry.native) throw fail('NATIVE_VARIANT', 'Une variante native est protégée. Dupliquez-la pour la modifier.');
    return entry;
  }

  prepare(template, { formula = template.formula, controls = template.controls, note = template.note } = {}) {
    const { scope, stage, model, settings } = template;
    const id = `variant-${randomUUID()}`;
    return {
      id,
      scope,
      stage,
      model,
      native: false,
      ...(template.originEffectId && { originEffectId: template.originEffectId }),
      settings,
      formula,
      note,
      ...(controls?.length && { controls }),
      def: variantDefName(id, scope, formula, controls),
    };
  }

  named(draft, data, requested) {
    const used = new Set(
      [...this.natives, ...data]
        .filter((entry) => entry.id !== draft.id && entry.scope === draft.scope && entry.stage === draft.stage)
        .map((entry) => nameKey(entry.name)),
    );
    if (requested !== undefined) {
      if (used.has(nameKey(requested)))
        throw fail('VARIANT_NAME_EXISTS', `Une variante porte déjà le nom « ${requested} ».`);
      return requested;
    }
    const prefix = `${laneEffect(draft.originEffectId)?.name ?? draft.model} · Variante `;
    let number = 1;
    while (used.has(nameKey(`${prefix}${number}`))) number += 1;
    return `${prefix}${number}`;
  }

  add(draft, name) {
    const data = this.read();
    const entry = ProcessingVariantSnapshot.parse({ ...draft, name: this.named(draft, data, name) });
    this.save([...data, entry]);
    return entry;
  }

  update(id, changes) {
    const previous = this.editable(id);
    const data = this.read();
    const formula = changes.formula ?? previous.formula;
    const next = ProcessingVariantSnapshot.parse({
      ...previous,
      ...changes,
      name: this.named(previous, data, changes.name ?? previous.name),
      def: variantDefName(id, previous.scope, formula, changes.controls ?? previous.controls),
    });
    this.save(data.map((entry) => (entry.id === id ? next : entry)));
    return next;
  }

  remove(id) {
    this.editable(id);
    this.save(this.read().filter((entry) => entry.id !== id));
  }
}
