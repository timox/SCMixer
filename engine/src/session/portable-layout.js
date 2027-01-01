import { z } from 'zod';
import { ApiError, codes } from '../contract/errors.js';
import { graphConflict, graphWithValues, portableSettings, valueProblem } from './portable-values.js';
import { ParameterReference, referenceKey } from './circuit-interface.js';

const name = (max) =>
  z
    .string()
    .min(1)
    .max(max)
    .regex(/^[^\p{C}\u2028\u2029]+$/u);
const knobs = [
  'classic',
  'ticks',
  'cap',
  'drag',
  'arc',
  'dots',
  'needle',
  'blade',
  'machined',
  'halo',
  'slider',
  'column',
  'center',
];
const faders = [
  ...['classic', 'wide', 'bars', 'slim', 'led', 'console', 'fill', 'marker'],
  // Formes horizontales, avec bars.
  ...['hslim', 'hled', 'hconsole', 'hblade'],
];
const switches = ['slide', 'lamp', 'segments', 'key', 'rocker', 'power'];
// Nom affiché d'un réglage sans libellé : celui du moteur, ou son identifiant qui distingue les homonymes.
const names = ['name', 'id'];
// Tableau de cases : colonnes, cases imposées en ordre de lecture, hauteur des lignes et largeur des colonnes en pixels.
// Limites reprises par desktop/src/MaquetteDocument.h et experiments/qt-faust/portable/profile_data.py.
const line = z.string().regex(/^(0|[1-9]\d{0,2})$/);
// Élément ajouté à un tableau, posé sur une ou plusieurs cases : sa clé (#1, #2…) prend place dans « cells ».
// Étiquette (sans « kind »), vumètre ou surface à deux axes. Dans un onglet, « lane » désigne le couloir d'un vumètre ou
// d'une surface ; dans un panneau, ils suivent sa tranche et le vumètre mesure après le traitement.
const elementKey = z.string().regex(/^#[1-9]\d{0,2}$/);
const laneKey = z.string().regex(/^[so](0|[1-9]\d{0,2})$/);
const meterShapes = ['bars', 'leds', 'needle', 'numeric', 'peak', 'signal', 'clip'];
const pointKey = name(1024).regex(/^(end|(?:op|entry):.+)$/u);
const stackKey = name(1030).regex(/^(level|mix|step:.+|probe:(?:end|(?:op|entry):.+))$/u);
const elements = (width) => {
  const span = z.tuple([z.int().min(1).max(width), z.int().min(1).max(8)]).optional();
  const trimmed = (max) => name(max).refine((s) => s.trim() === s);
  return z.record(
    elementKey,
    z.union([
      z.strictObject({ text: trimmed(120), span, align: z.enum(['left', 'center', 'right']).optional() }),
      z.strictObject({ kind: z.literal('link-player'), lane: laneKey, span }),
      z.strictObject({
        kind: z.literal('spectrogram'),
        lane: laneKey.optional(),
        at: pointKey.optional(),
        span,
      }),
      z.strictObject({
        kind: z.literal('meter'),
        lane: laneKey.optional(),
        at: pointKey.optional(),
        shape: z.enum(meterShapes).optional(),
        span,
      }),
      z.strictObject({
        kind: z.literal('control'),
        lane: laneKey.optional(),
        op: name(512).optional(),
        control: familyKey,
        render: z.enum(['knob', 'fader', 'switch']),
        shape: z.enum([...new Set([...knobs, ...faders, ...switches])]).optional(),
        span,
      }),
      z.strictObject({
        kind: z.literal('control'),
        target: ParameterReference,
        render: z.enum(['knob', 'fader', 'switch']),
        shape: z.enum([...new Set([...knobs, ...faders, ...switches])]).optional(),
        label: trimmed(48).optional(),
        span,
      }),
      z.strictObject({
        kind: z.literal('pad'),
        xTarget: ParameterReference,
        yTarget: ParameterReference,
        text: trimmed(120).optional(),
        span,
      }),
      z.strictObject({
        kind: z.enum(['meter', 'spectrogram']),
        laneId: name(512),
        at: pointKey.optional(),
        shape: z.enum(meterShapes).optional(),
        span,
      }),
      z.strictObject({ kind: z.literal('link-player'), laneId: name(512), span }),
      z.strictObject({ kind: z.literal('file-player'), laneId: name(512), opId: name(512), span }),
      z.strictObject({
        kind: z.literal('group'),
        label: trimmed(64),
        color: z
          .string()
          .regex(/^#[0-9a-f]{6}$/)
          .optional(),
        instanceId: name(512).optional(),
        span,
        table: z.lazy(() => z.strictObject(table(elementKey, { columns: 24, cell: 1023, size: 1200 }))),
      }),
      z.strictObject({
        kind: z.literal('pad'),
        lane: laneKey.optional(),
        x: familyKey,
        y: familyKey,
        text: trimmed(120).optional(),
        span,
      }),
    ]),
  );
};
// Moteurs de contrôleurs du socle (MIDI, OSC) et écarts avec la carte générée (ControlMap.h). Un réglage est désigné par
// l'étape ou l'envoi qui le porte (controlNames) : une étape insérée avant lui ne le déplace pas.
const midiLink = z
  .strictObject({
    type: z.enum(['cc', 'note', 'bend']),
    channel: z.int().min(1).max(16),
    number: z.int().min(0).max(127),
    mode: z.enum(['absolute', 'toggle', 'momentary', 'relative']),
  })
  .refine((m) => (m.mode !== 'relative' || m.type === 'cc') && (m.type !== 'bend' || m.number === 0));
const oscAddress = z
  .string()
  .max(200)
  .regex(/^(\/[A-Za-z0-9_.-]+)*$/)
  .refine((path) => !path.startsWith('/mx/'));
const controlSchema = z.strictObject({
  engines: z
    .array(z.enum(['midi', 'osc']))
    .max(2)
    .refine((list) => new Set(list).size === list.length)
    .optional(),
  // Le portable se présente comme un périphérique MIDI (Windows MIDI Services, vérifié au lancement).
  device: z.boolean().optional(),
  port: z.int().min(1024).max(65535).optional(),
  reply: z
    .strictObject({
      host: z
        .string()
        .min(1)
        .max(120)
        .regex(/^[A-Za-z0-9.-]+$/),
      port: z.int().min(1).max(65535),
    })
    .optional(),
  map: z
    .record(name(300), z.strictObject({ midi: midiLink.nullable().optional(), osc: oscAddress.optional() }))
    .optional(),
});
const table = (key, { columns, cell, size }) => ({
  columns: z.int().min(1).max(columns).optional(),
  elements: elements(columns).optional(),
  cells: z.record(z.union([key, elementKey]), z.int().min(0).max(cell)).optional(),
  rowHeights: z.record(line, z.int().min(8).max(size)).optional(),
  columnWidths: z.record(line, z.int().min(8).max(size)).optional(),
});
// Bloc d'un onglet : s0 la première tranche, o1 le deuxième bus ou sortie, s0.b2 la troisième bande d'une tranche.
// Onglets ajoutés après Mixeur. Même limite dans MaquetteDocument.h et profile_data.py.
const MAX_TABS = 24;
const tab = z.int().min(0).max(MAX_TABS);
// Points de mesure d'un modèle, en plus des fins de couloir.
const MAX_PROBES = 32;
const blockKey = z.string().regex(/^[so](0|[1-9]\d{0,2})(\.b(0|[1-9]\d{0,2}))?$/);
// Échelle des commandes d'un traitement, taille d'une commande dans la grille, corps et place des libellés.
const scales = ['small', 'normal', 'medium', 'large'];
const sizes = ['small', 'wide', 'huge'];
const labelSize = z.int().min(9).max(24);
const labelPlaces = ['above', 'below'];
const color = z.string().regex(/^#[0-9a-f]{6}$/);
// Clé d'une famille de traitements du graphe portable (graphCatalog) ou d'un de ses réglages.
const familyKey = z
  .string()
  .regex(/^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z0-9_]+(?:-[A-Za-z0-9_]+)*){0,3}$/)
  // 82-character composition identity + separator + modDepth_ + 13-character parameter.
  .max(105);
const brickSchema = z.strictObject({
  presentationMode: z.literal('explicit').optional(),
  theme: z
    .strictObject({ name: name(48), font: name(96), accent: color, surface: color, text: color, track: color })
    .optional(),
  stacks: z.record(blockKey, z.array(stackKey).max(512)).optional(),
  probeModes: z.record(laneKey, z.record(pointKey, z.enum(['spectrogram', 'spectrum', 'meter']))).optional(),
  knob: z.enum(knobs).optional(),
  fader: z.enum(faders).optional(),
  switch: z.enum(switches).optional(),
  names: z.enum(names).optional(),
  scale: z.enum(scales).optional(),
  labelSize: labelSize.optional(),
  labelPlace: z.enum(labelPlaces).optional(),
  probe: z.enum(['spectrogram', 'spectrum']).optional(),
  tabs: z
    .array(name(24).refine((s) => s.trim() === s))
    .max(MAX_TABS)
    .optional(),
  dsp: z
    .record(
      familyKey,
      z.strictObject({
        tab: tab.optional(),
        knob: z.enum(knobs).optional(),
        fader: z.enum(faders).optional(),
        switch: z.enum(switches).optional(),
        names: z.enum(names).optional(),
        // Titre du panneau et couleur d'accent du traitement dans le portable. Les titres acceptent des variables :
        // {nom}, {n}, {total}, {tranche}, {bande}, {traitement}.
        label: name(64).optional(),
        color: color.optional(),
        // Ordre des réglages dans le panneau, par clé du catalogue. Les absents suivent dans l'ordre du catalogue.
        order: z.array(familyKey).max(512).optional(),
        scale: z.enum(scales).optional(),
        labelSize: labelSize.optional(),
        labelPlace: z.enum(labelPlaces).optional(),
        // Colonnes de la grille du panneau (4 par défaut) et case imposée à un réglage, en ordre de lecture.
        ...table(familyKey, { columns: 8, cell: 255, size: 400 }),
      }),
    )
    .optional(),
  constants: z.array(familyKey).max(512).optional(),
  // Valeur d'une constante quand elle n'est pas celle du modèle, dans l'unité du contrôle de la SynthDef.
  values: z.record(familyKey, z.number()).optional(),
  // Potentiomètres de grande taille (deux cases sur deux), par clé du catalogue.
  large: z.array(familyKey).max(512).optional(),
  // Autres tailles d'un potentiomètre : réduite, deux cases de large, trois cases sur trois.
  sizes: z.record(familyKey, z.enum(sizes)).optional(),
  // Libellés des réglages affichés, par clé du catalogue (famille.réglage).
  labels: z.record(familyKey, name(48)).optional(),
  // Forme d'un seul réglage, par clé du catalogue ; les autres suivent leur traitement (dsp) ou la maquette.
  shapes: z.record(familyKey, z.enum([...new Set([...knobs, ...faders, ...switches])])).optional(),
  // Moments mesurés : identifiant stable de l'étape ou de l'entrée, ou end pour la fin du couloir.
  // Une liste vide retire les spectres du couloir.
  probes: z.record(z.string().regex(/^[so](0|[1-9]\d{0,2})$/), z.array(pointKey).max(MAX_PROBES + 1)).optional(),
  control: controlSchema.optional(),
  // Titre et couleur d'une bande, d'un bus ou d'une sortie, couleur d'une tranche (son titre reste dans columnLabels).
  blocks: z
    .record(blockKey, z.strictObject({ label: name(64).optional(), color: color.optional(), tab: tab.optional() }))
    .optional(),
  // Tableau d'un onglet (0 : Mixeur) : cases des blocs, et nombre de cases d'un bloc en largeur et en hauteur.
  pages: z
    .record(
      z.string().regex(/^(\d|1\d|2[0-4])$/),
      z.strictObject({
        ...table(blockKey, { columns: 24, cell: 1023, size: 1200 }),
        spans: z.record(blockKey, z.tuple([z.int().min(1).max(4), z.int().min(1).max(4)])).optional(),
        // Une seule zone commutable par onglet. Le premier bloc porte sa position dans le tableau.
        selector: z.array(blockKey).min(2).optional(),
      }),
    )
    .optional(),
  // Boutons « Fiche » des panneaux ; masqués avec false (la fiche reste dans le menu Fiches DSP de SCMixer).
  sheets: z.boolean().optional(),
});
const layoutSchema = z.strictObject({
  interface: brickSchema.optional(),
  columnLabels: z.record(z.string().regex(/^(0|[1-9]\d{0,2})$/), name(64)).optional(),
  columnOrder: z.array(z.int().min(0).max(127)).max(128).optional(),
});
// Layouts saved before the brick interface keep their labels, order and column names.
export function currentLayout(layout = {}) {
  const kept = Object.fromEntries(Object.entries(layout).filter(([key]) => Object.hasOwn(layoutSchema.shape, key)));
  // Forme « − et + », retirée le 25 décembre 2026 : « À glisser » montre aussi le nom et la valeur dans un cadre.
  const shaped = (style) => (style?.knob === 'stepper' ? { ...style, knob: 'drag' } : style);
  if (kept.interface) {
    const { dsp, ...style } = shaped(kept.interface);
    const families = dsp && Object.fromEntries(Object.entries(dsp).map(([id, brick]) => [id, shaped(brick)]));
    kept.interface = { ...style, ...(families && { dsp: families }) };
  }
  return kept;
}
// Maquettes enregistrées avec l'ancien catalogue fixe (input, eq, vcf, multiband, mix, output) : chaque famille et
// chaque réglage sont retrouvés dans le catalogue du graphe (graphCatalog) par leur traitement et leur contrôle.
// Une entrée sans équivalent (compresseur multibande remplacé par les branches) est retirée.
const LEGACY = {
  input: { family: (f) => f.id === 'input', params: { gain: 'gain' } },
  eq: {
    family: (f) => / - DJ EQ 4$/.test(f.name),
    params: { enabled: 'active', air: 'airDb', presence: 'presenceDb', body: 'bodyDb', bass: 'bassDb' },
  },
  vcf: {
    family: (f) => / - DJ VCF$/.test(f.name),
    params: { enabled: 'active', frequency: 'centerHz', resonance: 'filterQ' },
  },
  mix: { family: (f) => f.id === 'mix', params: { level: 'volume', mute: 'mute', cue: 'cue' } },
  output: {
    family: (f) => f.id === 'output.mix',
    params: { level: 'mixVolume', mute: 'mute', eq: ['output.eq', 'eqBypass'] },
  },
};
// Réglages rangés dans la grille d'un panneau. Restent à leur place : Actif / Contourné dans l'en-tête, fader, Muet et
// Cue au pied de la tranche, niveau des branches et page de l'égaliseur des sorties. Même règle dans
// experiments/qt-faust/portable/profile_data.py (grid_params) et MixerSurface.h (stepPanel).
const FOOT = new Set(['mix.mute', 'mix.cue', 'output.mix.mute']);
export const gridParams = (family) =>
  family.id === 'band' || family.id === 'output.eq'
    ? []
    : family.params.filter((p) => p.brick !== 'fader' && p.key !== family.id + '.active' && !FOOT.has(p.key));
const largeParams = (bricks) => bricks.flatMap(gridParams).filter((p) => p.brick === 'knob');
export function migrateLayout(layout, bricks, graph) {
  const style = layout?.interface;
  if (!style || style.presentationMode === 'explicit') return layout;
  const families = new Map(bricks.map((f) => [f.id, f]));
  const legacy = (id) => {
    const entry = LEGACY[id];
    return entry ? { entry, family: bricks.find(entry.family) } : null;
  };
  const current = new Set(bricks.flatMap((f) => f.params.map((p) => p.key)));
  const param = (key) => {
    if (current.has(key)) return key;
    const [id, ...rest] = key.split('.');
    const found = legacy(id);
    const target = found?.entry.params[rest.join('.')];
    if (!target) return null;
    const [familyId, control] = Array.isArray(target) ? target : [found.family?.id, target];
    const family = families.get(familyId);
    return family?.params.find((p) => p.key === familyId + '.' + control || p.name === control)?.key ?? null;
  };
  const keys = (list) => [...new Set(list.map(param).filter(Boolean))];
  const entries = (record, kept) => Object.fromEntries(Object.entries(record).filter(([key]) => kept(key)));
  // Une surface dont un réglage a disparu du modèle est retirée, avec sa case.
  const kept = (table) => {
    const alive = Object.fromEntries(
      Object.entries(table.elements ?? {}).map(([key, element]) => [
        key,
        element.kind === 'pad'
          ? { ...element, x: param(element.x), y: param(element.y) }
          : element.kind === 'control'
            ? { ...element, control: param(element.control) }
            : element,
      ]),
    );
    for (const [key, element] of Object.entries(alive)) {
      if (element.kind === 'pad' && !(element.x && element.y)) delete alive[key];
      if (element.kind === 'control' && !element.control) delete alive[key];
    }
    return {
      ...table,
      ...(table.elements && { elements: alive }),
      ...(table.cells && { cells: entries(table.cells, (key) => !key.startsWith('#') || Object.hasOwn(alive, key)) }),
    };
  };
  const dsp = {};
  for (const [id, brick] of Object.entries(style.dsp ?? {})) {
    const target = families.has(id) ? id : legacy(id)?.family?.id;
    if (!target) continue;
    const placed = new Set(gridParams(families.get(target)).map((p) => p.key));
    dsp[target] = kept({
      ...brick,
      ...(brick.order && { order: keys(brick.order).filter((key) => placed.has(key)) }),
      ...(brick.cells && { cells: entries(brick.cells, (key) => placed.has(key) || key.startsWith('#')) }),
    });
  }
  const knobKeys = new Set(largeParams(bricks).map((p) => p.key));
  const constants = [...new Set((style.constants ?? []).map(param).filter(Boolean))];
  return {
    ...layout,
    interface: {
      ...style,
      ...(style.dsp && { dsp }),
      ...(style.pages && {
        pages: Object.fromEntries(Object.entries(style.pages).map(([page, table]) => [page, kept(table)])),
      }),
      ...(style.constants && { constants }),
      ...(style.large && { large: keys(style.large).filter((key) => knobKeys.has(key)) }),
      ...(style.sizes && { sizes: entries(style.sizes, (key) => knobKeys.has(key)) }),
      ...(style.shapes && { shapes: entries(style.shapes, (key) => current.has(key)) }),
      ...(style.control?.map &&
        graph && {
          control: { ...style.control, map: entries(style.control.map, (key) => controlNames(graph).has(key)) },
        }),
      ...(style.values && { values: entries(style.values, (key) => constants.includes(key)) }),
    },
  };
}
const rev = z.string().regex(/^[a-f0-9]{64}$/);
export const LayoutRevision = z.strictObject({ revision: rev, layoutRevision: z.union([z.literal(''), rev]) });
export const LayoutSave = LayoutRevision.extend({ layout: layoutSchema, icon: z.base64().max(54616) });
export const LayoutExport = LayoutRevision.extend({
  vst3Name: z.string().max(60).optional(),
  scmixerVersion: z
    .string()
    .regex(/^\d{1,5}(\.\d{1,5}){2,3}$/)
    .optional(),
});

export const LayoutBuild = LayoutExport.extend({
  verifyAudio: z.boolean().optional(),
  target: z.strictObject({ repository: z.string().max(140), ref: z.string().max(200) }).optional(),
});
export const ExecutableBuild = z.object({
  model: LayoutRevision.extend({ id: z.string().regex(/^preset-[1-9]\d*$/) }),
  version: z.string().regex(/^\d+\.\d+\.\d+-build\.\d+(-r\d+)?$/),
  executable: z
    .string()
    .max(200)
    .regex(/^[A-Za-z0-9][A-Za-z0-9 .-]*\.exe$/),
  run: z.string().regex(/^\d+$/),
});

const fail = (message) => {
  throw new ApiError('VALIDATION', codes.VALIDATION, message);
};

// Même numérotation que blockKey de experiments/qt-faust/portable/MixerSurface.h.
function blockKeys(graph) {
  const ranks = { s: 0, o: 0 };
  return new Set(
    graph.lanes.flatMap((lane) => {
      const kind = lane.kind === 'source' ? 's' : 'o';
      const key = kind + ranks[kind]++;
      return [key, ...(lane.bands ?? []).map((_, index) => key + '.b' + index)];
    }),
  );
}

/** `lanes` : couloirs du modèle par clé (s0, o1) dans un onglet, absent dans un panneau. */
function checkElements(elements, columns, bricks, lanes, panel, graph) {
  for (const {
    kind,
    span = [1, 1],
    lane,
    at,
    x,
    y,
    control,
    op,
    render,
    shape,
    target,
    xTarget,
    laneId,
  } of Object.values(elements)) {
    if (kind === 'group' || target || xTarget || laneId)
      fail('Cet élément exige une présentation explicite par instance.');
    if (span[0] > columns) fail('Un élément est plus large que son tableau.');
    if (!kind) continue;
    if (lanes ? !lanes.has(lane) : lane !== undefined || at !== undefined)
      fail(lanes ? 'Choisissez le couloir d’un vumètre ou d’une surface.' : 'Un élément de panneau suit sa tranche.');
    if (kind === 'link-player') {
      const source = lanes?.get(lane);
      if (!lanes || !source?.file?.link || source.width > 2 || graph.host)
        fail('La brique Lecteur Link Audio exige une source fichier Link mono ou stéréo existante.');
      continue;
    }
    if (kind === 'control') {
      const field = bricks.flatMap((family) => family.params).find((p) => p.key === control);
      const family = control.slice(0, control.lastIndexOf('.'));
      const argument = control.slice(control.lastIndexOf('.') + 1);
      const toggle = render === 'switch';
      const shapes = render === 'knob' ? knobs : toggle ? switches : faders;
      if (
        !field ||
        !(toggle ? field.brick === 'switch' : ['knob', 'fader'].includes(field.brick)) ||
        /^output\.eq\./.test(control)
      )
        fail('Commande liée : réglage incompatible ou absent du modèle : ' + control);
      if (shape && !shapes.includes(shape)) fail('Forme incompatible avec la commande liée.');
      if (control === 'band.level') {
        if (!op || !lanes || !lanes.get(lane).bands?.some((band) => band.id === op))
          fail('Commande liée : branche absente du couloir choisi.');
      } else if (lanes) {
        const target = lanes.get(lane).ops.find((step) => step.id === op);
        if (
          !target ||
          target.family !== family ||
          !(toggle && argument === 'active'
            ? target.inserted
            : Object.hasOwn(target.args ?? {}, argument) &&
              (!toggle || target.controls?.some((c) => c.control === argument && c.type === 'boolean')))
        )
          fail('Commande liée : étape ou argument absent du couloir choisi.');
      } else if (
        op !== undefined ||
        family !== panel ||
        (toggle &&
          (argument === 'active' ||
            !graph.lanes.some((lane) =>
              lane.ops.some(
                (step) =>
                  step.family === family &&
                  Object.hasOwn(step.args ?? {}, argument) &&
                  step.controls?.some((c) => c.control === argument && c.type === 'boolean'),
              ),
            )))
      )
        fail(
          'Une commande liée de panneau suit son traitement ; le contournement lié désigne une étape exacte dans un onglet.',
        );
    }
    for (const key of kind === 'pad' ? [x, y] : []) {
      const param = bricks.flatMap((family) => family.params).find((p) => p.key === key);
      if (!param || !['knob', 'fader'].includes(param.brick) || /^(output\.eq|band)\./.test(key))
        fail('Une surface règle deux potentiomètres ou faders du modèle : ' + key + '.');
      const family = key.slice(0, key.lastIndexOf('.'));
      if (lanes && !lanes.get(lane).ops.some((op) => op.family === family))
        fail(`« ${lanes.get(lane).name} » n’a pas le réglage ${param.name} choisi pour une surface.`);
    }
  }
}

function lanesByKey(graph) {
  const ranks = { s: 0, o: 0 };
  return new Map(
    graph.lanes.map((lane) => {
      const kind = lane.kind === 'source' ? 's' : 'o';
      return [kind + ranks[kind]++, lane];
    }),
  );
}

/** Noms des réglages d'une carte de contrôle : étape:contrôle, couloir:@mute ou couloir:destination:mute. Même règle dans
 * stableName (MixerSurface.h) et control_names (profile_data.py). */
export function controlNames(graph) {
  return new Set(
    graph.lanes.flatMap((lane) => [
      `${lane.id}:@mute`,
      ...(lane.destinations ?? []).filter((d) => d.lane).map((d) => `${lane.id}:${d.lane}:mute`),
      ...lane.ops.flatMap((op) => [
        `${op.id}:@bypass`,
        ...Object.keys(op.args ?? {}).map((control) => `${op.id}:${control}`),
      ]),
    ]),
  );
}

/** Opérations après lesquelles une sonde peut mesurer : entrée, traitements et sommes. Un séparateur a deux sorties. */
const measurable = (op) =>
  op.kind === 'input' ||
  op.kind === 'laneSum' ||
  (op.kind === 'laneTap' && !!op.sumId) ||
  (op.kind !== 'laneSplit' && Boolean(op.family));

// Identité d'une sonde, indépendante de l'ordre des opérations et de la numérotation des bus du compilateur.
const operationPoint = (op) => 'op:' + (op.sumId ?? op.id);
function pointIds(lane, host) {
  const points = new Map([['end', 0]]);
  if (lane.kind !== 'source' || host) points.set('entry:' + lane.id, 0);
  for (const band of lane.bands ?? []) points.set('entry:' + band.id, band.bus);
  for (const op of lane.ops.filter(measurable)) {
    const id = operationPoint(op);
    if (!(op.sumId ?? op.id) || points.has(id)) fail('Identifiant de mesure absent ou ambigu : ' + id);
    points.set(id, op.bus);
  }
  return points;
}

// A page and a group contain the same table. Traverse the actual presentation tree.
export function* presentationElements(table) {
  for (const [id, element] of Object.entries(table?.elements ?? {})) {
    yield [id, element];
    if (element.kind === 'group') yield* presentationElements(element.table);
  }
}

// The manifest addresses actual executor slots. A parameter type is read from
// the graph descriptor, not from a widget or another stored catalogue.
function explicitSlotTypes(graph, slots) {
  if (!Array.isArray(slots)) fail('Résolution des paramètres du circuit absente.');
  const known = new Map();
  for (const lane of graph.lanes) {
    for (const [index, op] of lane.ops.entries()) {
      if (!op.family) continue;
      for (const control of op.controls ?? [])
        known.set(lane.id + ':' + index + ':' + control.control, { instance: op.id, type: control.type });
      if (op.inserted) known.set(lane.id + ':' + index + ':@bypass', { instance: op.id, type: 'boolean' });
    }
    for (const band of lane.bands ?? [])
      known.set(lane.id + ':' + band.gain.op + ':' + band.gain.control, { instance: band.id, type: 'number' });
  }
  const names = new Map(),
    keys = new Set();
  for (const { key, identity } of slots) {
    const field = known.get(key);
    let ref;
    try {
      ref = JSON.parse(identity);
    } catch {
      fail('Identité de réglage compilé illisible : ' + identity);
    }
    if (
      !field ||
      !Array.isArray(ref) ||
      ref.length !== 2 ||
      ref[0] !== field.instance ||
      typeof ref[1] !== 'string' ||
      !ref[1] ||
      JSON.stringify(ref) !== identity ||
      names.has(identity) ||
      keys.has(key)
    )
      fail('Liaison de réglage compilé incohérente : ' + identity);
    names.set(identity, field.type);
    keys.add(key);
  }
  return names;
}

function checkExplicitPresentation(layout, graph, slots) {
  const ui = layout.interface;
  const excluded = [
    'dsp',
    'constants',
    'values',
    'labels',
    'shapes',
    'sizes',
    'large',
    'blocks',
    'stacks',
    'probes',
    'probeModes',
  ];
  if (excluded.some((key) => Object.hasOwn(ui, key)) || layout.columnLabels || layout.columnOrder)
    fail('La présentation explicite ne peut pas employer les placements ou constantes par famille.');
  const types = explicitSlotTypes(graph, slots);
  const lanes = new Map(graph.lanes.map((lane) => [lane.id, lane]));
  const fileIdentity = (lane, op) => JSON.stringify([lane, op]);
  const requiredPlayers = new Set(
    graph.lanes.flatMap((lane) =>
      lane.ops.filter((op) => op.kind === 'laneFile').map((op) => fileIdentity(lane.id, op.id)),
    ),
  );
  const ids = new Set(),
    players = new Set();
  const targetType = (target, id) => {
    const type = target && types.get(referenceKey(target));
    if (!type) fail('Réglage absent pour ' + id + ' : ' + JSON.stringify(target));
    return type;
  };
  const walk = (table, parent = '') => {
    const columns = table.columns ?? 4;
    const elements = table.elements ?? {};
    const cells = table.cells ?? {};
    const occupied = new Set();
    if (
      Object.keys(cells).length !== Object.keys(elements).length ||
      Object.keys(cells).some((key) => !Object.hasOwn(elements, key))
    )
      fail('Chaque élément doit avoir une case explicite : ' + parent);
    for (const [id, element] of Object.entries(elements)) {
      if (ids.has(id)) fail('Identifiant graphique répété : ' + id);
      ids.add(id);
      const cell = cells[id];
      const [width, height] = element.span ?? [1, 1];
      if (
        !Number.isInteger(cell) ||
        (cell % columns) + width > columns ||
        cell + (height - 1) * columns + width - 1 > 1023
      )
        fail('Placement hors grille : ' + id);
      for (let y = 0; y < height; y++)
        for (let x = 0; x < width; x++) {
          const at = cell + y * columns + x;
          if (occupied.has(at)) fail('Éléments graphiques superposés : ' + id);
          occupied.add(at);
        }
      if (!element.kind) continue;
      if (element.kind === 'control') {
        const type = targetType(element.target, id);
        const shapes = element.render === 'switch' ? switches : element.render === 'knob' ? knobs : faders;
        if (
          (type === 'boolean') !== (element.render === 'switch') ||
          (element.shape && !shapes.includes(element.shape))
        )
          fail('Commande incompatible avec le réglage : ' + id);
      } else if (element.kind === 'pad') {
        if (
          targetType(element.xTarget, id) !== 'number' ||
          targetType(element.yTarget, id) !== 'number' ||
          referenceKey(element.xTarget) === referenceKey(element.yTarget)
        )
          fail('Une surface exige deux réglages numériques distincts : ' + id);
      } else if (element.kind === 'group') {
        if (element.instanceId && ![...types.keys()].some((key) => JSON.parse(key)[0] === element.instanceId))
          fail('Instance de panneau absente : ' + id);
        walk(element.table, id);
      } else {
        const lane = lanes.get(element.laneId);
        if (!lane) fail('Couloir absent pour ' + id + ' : ' + element.laneId);
        if (element.kind === 'link-player' || element.kind === 'file-player') {
          const link = element.kind === 'link-player';
          const op = link ? lane.sourceId + '#file' : element.opId;
          const key = fileIdentity(lane.id, op);
          if (
            graph.host ||
            (link && (!lane.file?.link || lane.width > 2)) ||
            !requiredPlayers.has(key) ||
            players.has(key)
          )
            fail('Lecteur fichier non disponible ou répété : ' + id);
          players.add(key);
        }
      }
    }
  };
  for (const [page, table] of Object.entries(ui.pages ?? {})) {
    if (Number(page) > (ui.tabs ?? []).length || table.spans || table.selector)
      fail('Tableau explicite invalide : ' + page);
    walk(table, 'page:' + page);
  }
  for (const key of requiredPlayers) if (!players.has(key)) fail('Lecteur fichier sans placement explicite : ' + key);
}

/** Mesures en cours de couloir : spectres choisis (probes) et vumètres ajoutés, comptés une fois par moment. */
function checkProbes(graph, style) {
  let total = 0;
  const lanes = lanesByKey(graph);
  for (const key of Object.keys(style.probeModes ?? {}))
    if (!lanes.has(key)) fail('Affichage demandé sur un couloir absent du modèle : ' + key + '.');
  for (const [key, points] of Object.entries(style.probes ?? {})) {
    const lane = lanes.get(key);
    if (!lane) fail('Mesure demandée sur un couloir absent du modèle : ' + key + '.');
    if (new Set(points).size !== points.length) fail('Mesure répétée sur « ' + lane.name + ' ».');
  }
  const meters = (elements) =>
    Object.values(elements ?? {}).filter((element) => ['meter', 'spectrogram'].includes(element.kind));
  const measured = Object.entries(style.dsp ?? {}).filter(([, brick]) => meters(brick.elements).length);
  const placed =
    style.presentationMode === 'explicit'
      ? Object.values(style.pages ?? {}).flatMap((page) =>
          [...presentationElements(page)]
            .map(([, element]) => element)
            .filter((element) => ['meter', 'spectrogram'].includes(element.kind)),
        )
      : Object.values(style.pages ?? {}).flatMap((page) => meters(page.elements));
  for (const [key, lane] of lanes) {
    const available = pointIds(lane, graph.host);
    const points = new Set(style.probes?.[key] ?? []);
    for (const { lane: shown, laneId, at = 'end' } of placed) if (shown === key || laneId === lane.id) points.add(at);
    for (const [family] of measured)
      for (const op of lane.ops) if (op.family === family) points.add(operationPoint(op));
    for (const point of [...points, ...Object.keys(style.probeModes?.[key] ?? {})])
      if (!available.has(point)) fail(`« ${lane.name} » · point de mesure absent : ${point}.`);
    points.delete('end');
    total += points.size;
    for (const [block, bus] of [[key, 0], ...(lane.bands ?? []).map((b, i) => [key + '.b' + i, b.bus])]) {
      const steps = new Set(lane.ops.filter((op) => op.family && op.bus === bus).map((op) => 'step:' + op.id));
      for (const item of style.stacks?.[block] ?? []) {
        if (item === 'mix' || item === 'level' || steps.has(item)) continue;
        if (item.startsWith('probe:') && available.get(item.slice(6)) === bus) continue;
        fail('Élément de tranche absent : ' + item);
      }
    }
  }
  if (total > MAX_PROBES)
    fail(`Le portable accepte ${MAX_PROBES} mesures en cours de couloir au plus (${total} demandées).`);
}

/** Début d'un nom, dans l'unité de longueur du schéma (UTF-16), sans couper un caractère ni finir par un espace. */
function cut(text, room) {
  let kept = '';
  for (const letter of text) {
    if (kept.length + letter.length > room) break;
    kept += letter;
  }
  return kept.trim();
}

/**
 * Maquette d'un modèle qui n'en a pas encore : un onglet Entrée pour les réglages d'entrée, un onglet par couloir, un
 * onglet Sortie. Trop de couloirs pour les onglets : présentation sur une seule page.
 */
export function laneLayout(graph, bricks, saved = [], omitted = []) {
  const layout = tabLayout(graph, bricks);
  const probes = {},
    probeModes = {};
  let count = 0;
  const lanes = lanesByKey(graph);
  // Deux identifiants peuvent désigner le même signal (entrée et premier étage).
  // Garder l’historique dans ce cas et signaler le doublon au lieu de changer son affichage.
  const ordered = [...saved].sort((a, b) => Number(b.mode === 'history') - Number(a.mode === 'history'));
  for (const { point, mode, channels } of ordered) {
    const [owner, step] = point.split('@');
    let placed = false;
    for (const [key, lane] of lanes) {
      const band = lane.bands?.find((b) => b.id === owner);
      if (!band && owner !== lane.id) continue;
      const bus = band?.bus ?? 0;
      const op =
        step === 'entry'
          ? !band && lane.kind === 'source' && !graph.host
            ? lane.ops.find((op) => op.kind === 'input')
            : undefined
          : lane.ops.find((op) => op.bus === bus && (op.id === step || op.sumId === step) && measurable(op));
      const entry = step === 'entry' && (band || lane.kind !== 'source' || graph.host);
      if (
        (!entry && !op) ||
        (channels && channels !== 'all' && (channels.first !== 1 || channels.width !== Math.min(2, lane.width)))
      )
        break;
      const at = entry
        ? 'entry:' + owner
        : ['mix', 'output.mix'].includes(op.family) && op === lane.ops.at(-1)
          ? 'end'
          : operationPoint(op);
      if (probeModes[key]?.[at]) break;
      const list = (probes[key] ??= ['end']);
      if (!list.includes(at)) {
        if (count >= MAX_PROBES) break;
        list.push(at);
        count++;
      }
      (probeModes[key] ??= {})[at] = mode === 'history' ? 'spectrogram' : mode === 'meter' ? 'meter' : 'spectrum';
      placed = true;
      break;
    }
    if (!placed) omitted.push(point);
  }
  if (Object.keys(probeModes).length) Object.assign((layout.interface ??= {}), { probes, probeModes });
  return layout;
}

function tabLayout(graph, bricks) {
  const lanes = graph.lanes.filter((lane) => lane.kind !== 'output');
  if (lanes.length + 2 > MAX_TABS) return {};
  const tabs = [];
  const add = (wanted) => {
    const base = cut(wanted.trim(), 24) || 'Couloir';
    let label = base;
    for (let n = 2; tabs.includes(label); n++) label = cut(base, 23 - String(n).length) + ' ' + n;
    return tabs.push(label);
  };
  // L'onglet Entrée réunit les réglages d'entrée des couloirs, quand le modèle en a.
  const input = bricks.some((family) => family.id === 'input');
  const entry = input && add('Entrée');
  const ranks = { s: 0, o: 0 };
  const blocks = {};
  const outputs = [];
  for (const lane of graph.lanes) {
    const kind = lane.kind === 'source' ? 's' : 'o';
    const key = kind + ranks[kind]++;
    if (lane.kind === 'output') outputs.push(key);
    else blocks[key] = { tab: add(lane.name) };
  }
  if (!graph.host || outputs.length) {
    const exit = add('Sortie');
    for (const key of outputs) blocks[key] = { tab: exit };
  }
  return { interface: { tabs, blocks, ...(input && { dsp: { input: { tab: entry } } }) } };
}

export function validatePortableLayout(graph, bricks, { layout, icon }, slots) {
  const inputs = graph.lanes.filter((lane) => lane.kind === 'source').length;
  const order = layout.columnOrder;
  if (order && (order.length !== inputs || new Set(order).size !== inputs || order.some((i) => i >= inputs)))
    fail('La maquette doit contenir un ordre unique pour toutes les tranches.');
  if (Object.keys(layout.columnLabels ?? {}).some((key) => Number(key) >= inputs))
    fail('Un libellé de tranche ne correspond à aucune entrée.');
  const style = layout.interface ?? {};
  if (graph.host && style.control !== undefined)
    fail(
      'VST3 : les ports et les contrôles MIDI/OSC autonomes ne sont pas disponibles ; utilisez les paramètres de l’hôte.',
    );
  if (style.control?.device && !style.control.engines?.includes('midi'))
    fail('Le périphérique MIDI demande le moteur MIDI.');
  if (style.control?.map) {
    const names = controlNames(graph);
    for (const key of Object.keys(style.control.map))
      if (!names.has(key)) fail('Carte de contrôle d’un réglage absent du modèle : ' + key + '.');
  }
  const tabs = style.tabs ?? [];
  if (new Set(tabs).size !== tabs.length) fail('Deux onglets portent le même nom.');
  if (style.presentationMode === 'explicit') {
    checkExplicitPresentation(layout, graph, slots);
    checkProbes(graph, style);
    return checkIcon(icon);
  }
  const blocks = blockKeys(graph);
  for (const [key, order] of Object.entries(style.stacks ?? {}))
    if (!blocks.has(key) || new Set(order).size !== order.length) fail('Ordre de tranche invalide : ' + key);
  const lanes = lanesByKey(graph);
  const fileBricks = Object.values(style.pages ?? {})
    .flatMap((page) => Object.values(page.elements ?? {}))
    .filter((element) => element.kind === 'link-player');
  if (new Set(fileBricks.map((element) => element.lane)).size !== fileBricks.length)
    fail('Une source Link ne peut avoir qu’une brique lecteur.');
  for (const [key, block] of Object.entries(style.blocks ?? {})) {
    if (!blocks.has(key)) fail('Titre ou couleur d’une tranche ou d’une bande absente du modèle : ' + key + '.');
    if (block.tab > (style.tabs ?? []).length) fail('Onglet inexistant pour ' + key + '.');
    if (block.tab !== undefined && key.includes('.')) fail('Une bande suit l’onglet de sa tranche : ' + key + '.');
    if (block.label && /^s\d+$/.test(key)) fail('Le titre d’une tranche se donne dans columnLabels : ' + key + '.');
  }
  for (const [
    page,
    { cells = {}, spans = {}, elements = {}, columns = Math.min(24, blocks.size), selector = [] },
  ] of Object.entries(style.pages ?? {})) {
    if (
      new Set(selector).size !== selector.length ||
      selector.some((key) => !blocks.has(key) || (style.blocks?.[key.split('.')[0]]?.tab ?? 0) !== Number(page))
    )
      fail('Sélecteur de tranches : chaque bloc doit être unique et appartenir à cet onglet : ' + page + '.');
    if (Number(page) > (style.tabs ?? []).length) fail('Tableau d’un onglet inexistant : ' + page + '.');
    for (const key of [...Object.keys(cells), ...Object.keys(spans)])
      if (!blocks.has(key) && !Object.hasOwn(elements, key))
        fail('Une case d’onglet désigne une tranche ou une bande absente du modèle : ' + key + '.');
    if (Object.values(spans).some(([width]) => width > columns)) fail('Un bloc est plus large que son tableau.');
    checkElements(elements, columns, bricks, lanes, undefined, graph);
  }
  checkProbes(graph, style);
  const families = new Map(bricks.map((family) => [family.id, family]));
  for (const [dsp, brick] of Object.entries(style.dsp ?? {})) {
    const family = families.get(dsp);
    if (!family) fail('Traitement absent du modèle : ' + dsp + '.');
    if (brick.tab > tabs.length) fail('Onglet inexistant pour ' + family.name + '.');
    if (brick.tab && !family.movable) fail('Le traitement ' + family.name + ' suit l’onglet de son couloir.');
    // Les branches gardent le nom de leurs bandes et l'égaliseur de sortie sa courbe : pas de titre de panneau.
    if (brick.label && (dsp === 'band' || dsp === 'output.eq'))
      fail('Le traitement ' + family.name + ' n’a pas de titre de panneau.');
    const placed = new Set(gridParams(family).map((p) => p.key));
    if (brick.order?.some((key) => !placed.has(key)))
      fail('L’ordre de ' + family.name + ' contient un réglage absent de son panneau.');
    if (new Set(brick.order).size !== (brick.order ?? []).length)
      fail('Réglage répété dans l’ordre de ' + family.name + '.');
    checkElements(brick.elements ?? {}, brick.columns ?? 4, bricks, undefined, dsp, graph);
    if (Object.keys(brick.cells ?? {}).some((key) => !placed.has(key) && !Object.hasOwn(brick.elements ?? {}, key)))
      fail('Une case de ' + family.name + ' désigne un réglage absent de son panneau.');
    if ((brick.columns || brick.rowHeights || brick.columnWidths || brick.elements) && !placed.size)
      fail('Le traitement ' + family.name + ' n’a pas de grille.');
    if (dsp === 'output.eq' && (brick.scale || brick.labelSize || brick.labelPlace || brick.switch || brick.names))
      fail('L’égaliseur des sorties garde sa présentation.');
  }
  const shapes = { knob: knobs, fader: faders, switch: switches };
  const kinds = new Map(bricks.flatMap((family) => family.params.map((param) => [param.key, param.brick])));
  for (const [key, shape] of Object.entries(style.shapes ?? {}))
    if (key.startsWith('output.eq.') || !shapes[kinds.get(key)]?.includes(shape))
      fail('Cette forme ne s’applique pas à ce réglage : ' + key + '.');
  const params = new Set(bricks.flatMap((family) => family.params.map((param) => param.key)));
  for (const key of style.constants ?? [])
    if (!params.has(key)) fail('Constante d’un réglage absent du modèle : ' + key + '.');
  if (new Set(style.constants).size !== (style.constants ?? []).length) fail('Constante répétée.');
  const settings = portableSettings(graph);
  for (const [key, value] of Object.entries(style.values ?? {})) {
    if (!style.constants?.includes(key)) fail('Valeur donnée à un réglage qui n’est pas figé : ' + key + '.');
    const problem = valueProblem(settings.get(key), value);
    if (problem) fail(`Valeur figée hors plage pour ${key} : ${problem}.`);
  }
  if (Object.keys(style.values ?? {}).length) {
    const conflict = graphConflict(graphWithValues(graph, style.values));
    if (conflict) fail(`Valeurs figées incompatibles : ${conflict}.`);
  }
  const knobKeys = new Set(largeParams(bricks).map((p) => p.key));
  for (const key of style.large ?? [])
    if (!knobKeys.has(key)) fail('La grande taille ne s’applique pas à ce réglage : ' + key + '.');
  if (new Set(style.large).size !== (style.large ?? []).length) fail('Grande commande répétée.');
  for (const key of Object.keys(style.sizes ?? {}))
    if (!knobKeys.has(key) || style.large?.includes(key))
      fail('Cette taille ne s’applique pas à ce réglage : ' + key + '.');
  for (const key of Object.keys(style.labels ?? {}))
    if (!params.has(key)) fail('Libellé d’un réglage absent du modèle : ' + key + '.');
  checkIcon(icon);
}

function checkIcon(icon) {
  if (!icon) return;
  const bytes = Buffer.from(icon, 'base64');
  if (bytes.length < 6 || bytes.length > 40 * 1024 || bytes.readUInt16LE(0) || bytes.readUInt16LE(2) !== 1)
    fail('Icône ICO invalide (40 Kio maximum).');
  const count = bytes.readUInt16LE(4);
  const end = 6 + 16 * count;
  if (!count || end > bytes.length) fail('Table des images ICO invalide.');
  for (let i = 0; i < count; i++) {
    const size = bytes.readUInt32LE(6 + 16 * i + 8);
    const offset = bytes.readUInt32LE(6 + 16 * i + 12);
    if (!size || offset < end || offset + size > bytes.length) fail('Image ICO tronquée.');
  }
}
