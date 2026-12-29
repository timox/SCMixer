import { processorFor } from './simple-processors.js';
import { controlKey, VariantControls, clashesWithStage } from '../contract/variant-controls.js';
import { dspCallArguments } from '../contract/dsp-calls.js';
import { modelDefinition } from '../contract/dsp-source.js';
import { ApiError } from '../contract/errors.js';
import { MAX_CHANNELS, MAX_VARIANT_FORMULA_LENGTH, variantSettingsSchema } from '../contract/schemas.js';
import { SYNTHDEF_CATALOG } from '../contract/synthdef-catalog.js';

const formulaRegion = /(^[ \t]*\/\/ formula:begin\r?\n)([\s\S]+?)(^[ \t]*\/\/ formula:end[ \t]*$)/m;
const tokenPattern =
  /\s+|[\\~][A-Za-z][A-Za-z0-9_]*|[A-Za-z][A-Za-z0-9_]*|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|[().,[\]+*/-]/gy;

// Classes de traitement de signal. Les classes de routage, d'écriture et de télémétrie
// restent dans la SynthDef hôte. Seul le nombre d'arguments obligatoires est précisé ici.
const ugens = Object.freeze({
  Amplitude: 1,
  BAllPass: 1,
  BBandStop: 1,
  BHiPass: 1,
  BHiPass4: 1,
  BHiShelf: 1,
  BLowPass: 1,
  BLowPass4: 1,
  BLowShelf: 1,
  BPeakEQ: 1,
  BPF: 1,
  Clip: 1,
  CombL: 4,
  Compander: 2,
  DelayC: 3,
  DelayN: 3,
  FreeVerb: 1,
  FreqShift: 2,
  HPF: 1,
  Limiter: 3,
  LPF: 1,
  LagUD: 3,
  LeakDC: 1,
  SinOsc: 1,
  MixetteFaustRMS: 7,
  MoogFF: 1,
  RHPF: 1,
  RLPF: 1,
  Resonz: 1,
  SOS: 1,
});
const methods = Object.freeze({
  lincurve: 5,
  linexp: 4,
  linlin: 4,
  softclip: 0,
  tanh: 0,
  ring1: 1,
  round: 1,
  pow: 1,
  abs: 0,
  reciprocal: 0,
  dbamp: 0,
  squared: 0,
  min: 1,
  max: 1,
  clip: 2,
  madd: 2,
  log: 0,
  sign: 0,
  series: 2,
  asArray: 0,
  size: 0,
  mean: 0,
});
const binary = new Set(['+', '-', '*', '/']);
const number = /^\d/;

function invalid(message) {
  return new ApiError('VALIDATION', 400, message);
}

function tokens(formula) {
  const result = [];
  for (let index = 0; index < formula.length;) {
    tokenPattern.lastIndex = index;
    const match = tokenPattern.exec(formula);
    if (!match) throw invalid(`Caractère inattendu à la position ${index + 1} dans la formule.`);
    const value = match[0];
    if (!/^\s/.test(value)) result.push(value);
    index = tokenPattern.lastIndex;
  }
  return result;
}

function variantTemplate(scope, stage, nativeModel) {
  if (scope !== 'source' && scope !== 'output') return null;
  const catalog = SYNTHDEF_CATALOG[scope]?.[stage];
  const model = catalog?.models?.find(({ id }) => id === nativeModel);
  if (!model) return null;
  const definition = modelDefinition(catalog, model);
  const region = formulaRegion.exec(definition);
  if (!region) return null;
  const formula = region[2]
    .trim()
    .replace(/\r\n/g, '\n')
    .replace(/\n[ \t]+/g, '\n  ');
  const nativeTokens = tokens(formula);
  const variables = new Set(
    nativeTokens.filter((token, index) => /^(?:[a-z]|~)/.test(token) && nativeTokens[index - 1] !== '.'),
  );
  const symbols = new Set(nativeTokens.filter((token) => token.startsWith('\\')));
  return { definition, formula, variables, symbols };
}

export function nativeVariantFormula(scope, stage, nativeModel) {
  return variantTemplate(scope, stage, nativeModel)?.formula ?? null;
}

/** Analyse une expression DSP, puis reconstruit uniquement les éléments reconnus par la grammaire. */
function validatedFormula(formula, template, controls, document) {
  const validated = VariantControls.safeParse(controls);
  if (!validated.success) throw invalid('Déclarations de variables invalides.');
  const custom = new Map();
  const used = new Set();
  for (const [index, c] of controls.entries()) {
    if (
      template.variables.has(c.name) ||
      template.symbols.has('\\' + c.name) ||
      ['bus', 'input', 'in', 'out', 'lg', 'true', 'false', 'nil', 'this', 'var', 'arg'].includes(c.name)
    )
      throw invalid('Nom de variable réservé : ' + c.name);
    custom.set(c.name, 'NamedControl.kr(\\' + controlKey(index) + ', ' + String(c.default) + ')');
  }

  if (typeof formula !== 'string' || !formula.trim() || formula.length > MAX_VARIANT_FORMULA_LENGTH) {
    throw invalid(`La formule DSP doit contenir entre 1 et ${MAX_VARIANT_FORMULA_LENGTH} caractères.`);
  }
  // Fonctions intégrées : seuls les deux corps locaux intacts sont admis, jamais du code de session.
  const processor = processorFor(formula);
  if (processor) {
    if (
      !template.variables.has('dry') ||
      controls.length !== processor.fields.length ||
      processor.fields.some(
        ({ name, min, max }, i) => controls[i].name !== name || controls[i].min < min || controls[i].max > max,
      )
    )
      throw invalid('Réglages incompatibles avec ce traitement intégré.');
    if (document) processor.describe(document);
    return '(' + processor.body + ').value(dry, ' + [...custom.values()].join(', ') + ')';
  }
  const list = tokens(formula);
  let depth = 0;
  for (const token of list) {
    if (token === '(' && ++depth > 64) throw invalid('La formule DSP contient trop d’appels imbriqués.');
    if (token === ')') depth -= 1;
  }
  let cursor = 0;
  const peek = () => list[cursor];
  function take(expected) {
    const value = list[cursor++];
    if (!value || (expected && value !== expected)) {
      throw invalid(
        `Formule DSP : ${expected || 'une expression'} attendu(e), ${value || 'fin de formule'} trouvé(e).`,
      );
    }
    return value;
  }
  function args(raw) {
    take('(');
    const values = [];
    if (peek() !== ')') {
      do {
        if (values.length) take(',');
        const start = cursor;
        values.push(expression());
        raw?.push(list.slice(start, cursor));
      } while (peek() === ',');
    }
    take(')');
    return values;
  }
  function call(name, target = name, rate = 'ar') {
    const raw = document ? [] : null;
    const values = args(raw);
    document?.(`${name}.${rate}`, raw);
    const signature = dspCallArguments(`${name}.${rate}`);
    if (values.length < ugens[name] || values.length > signature.length)
      throw invalid(`Nombre d’arguments incorrect pour ${name}.${rate}.`);
    if (name === 'DelayN' && values[1] !== '~mxCompanderDMaxDelay') {
      throw invalid('DelayN.ar doit conserver la taille de tampon définie par SCMixer pour CompanderD.');
    }
    if (name === 'Limiter' && values[2] !== 'dur') {
      throw invalid('Limiter.ar doit utiliser dur, la durée de tampon calculée pour son étage par SCMixer.');
    }
    return `${target}.${rate}(${values.join(', ')})`;
  }
  function primary() {
    const value = take();
    if (value === '(') {
      const body = expression();
      take(')');
      return `(${body})`;
    }
    if (number.test(value)) {
      if (!Number.isFinite(Number(value)) || !Number.isFinite(Math.fround(Number(value)))) {
        throw invalid(`Constante DSP hors plage : ${value}.`);
      }
      return value;
    }
    if (Object.hasOwn(ugens, value) && value !== 'MixetteFaustRMS') {
      take('.');
      // LagUD.kr lisse un réglage une fois par bloc : les filtres en aval gardent leurs coefficients de bloc.
      if (value === 'LagUD' && peek() === 'kr') {
        take('kr');
        return call(value, value, 'kr');
      }
      take('ar');
      return call(value);
    }
    if (value === '\\MixetteFaustRMS' && template.symbols.has(value)) {
      take('.');
      take('asClass');
      take('.');
      take('ar');
      return call('MixetteFaustRMS', `${value}.asClass`);
    }
    if (value === '\\reset' && template.symbols.has(value)) {
      take('.');
      take('tr');
      take('(');
      take('0');
      take(')');
      return `${value}.tr(0)`;
    }
    if (custom.has(value)) {
      used.add(value);
      return custom.get(value);
    }
    if (!template.variables.has(value)) throw invalid(`Fonction ou variable DSP inconnue : ${value}.`);
    if (value !== 'lg') return value;
    take('.');
    take('(');
    const control = take();
    if (!template.symbols.has(control) || control === '\\reset') throw invalid(`Contrôle DSP inconnu : ${control}.`);
    take(',');
    const fallback = expression();
    if (!/^-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?$/.test(fallback))
      throw invalid('La valeur de repli d’un contrôle doit être numérique.');
    take(')');
    return `lg.(${control}, ${fallback})`;
  }
  function term() {
    const negated = peek() === '-';
    if (negated) take('-');
    const start = cursor;
    let value = primary();
    while (peek() === '.' || peek() === '[') {
      if (take() === '[') {
        const index = take();
        if (!/^\d+$/.test(index)) throw invalid('L’index d’un canal doit être un entier positif ou nul.');
        take(']');
        value += `[${index}]`;
        continue;
      }
      const method = take();
      if (!Object.hasOwn(methods, method)) throw invalid(`Opération DSP inconnue : ${method}.`);
      const raw = document ? [list.slice(start, cursor - 2)] : null;
      const operands = peek() === '(' ? args(raw) : [];
      document?.(method, raw);
      if (operands.length !== methods[method]) throw invalid(`Nombre d’arguments incorrect pour ${method}.`);
      value += `.${method}${operands.length ? `(${operands.join(', ')})` : ''}`;
    }
    return negated ? (/^\d+(?:\.\d+)?(?:[eE][+-]?\d+)?$/.test(value) ? `-${value}` : `(${value}).neg`) : value;
  }
  function expression() {
    let value = term();
    while (binary.has(peek())) value += ` ${take()} ${term()}`;
    return value;
  }

  // La longueur du texte donne aussi une borne à la taille du graphe côté sclang.
  const result = expression();
  if (cursor !== list.length) throw invalid(`Élément inattendu après la formule : ${peek()}.`);
  for (const key of custom.keys()) if (!used.has(key)) throw invalid('Variable non utilisée : ' + key);
  return result;
}

export function visitFormula(entry, document) {
  const template = variantTemplate(entry.scope, entry.stage, entry.model);
  validatedFormula(entry.formula, template, entry.controls ?? [], document);
}

/** Produit une expression qui construit une SynthDef dans l'environnement du graphe SCMixer. */
export function variantSynthDefCode({ scope, stage, nativeModel, defName, width, formula, controls = [] }) {
  const template = variantTemplate(scope, stage, nativeModel);
  if (!template) throw invalid('Ce modèle DSP ne propose pas de formule modifiable.');
  if (typeof defName !== 'string' || !/^mx_[A-Za-z0-9_]{1,61}$/.test(defName))
    throw invalid('Nom de variante DSP invalide.');
  if (scope === 'output') width = 2;
  if (!Number.isInteger(width) || width < 1 || width > MAX_CHANNELS) throw invalid('Largeur de variante DSP invalide.');

  const edited = validatedFormula(formula, template, controls);
  if (clashesWithStage(controls, variantSettingsSchema(scope, stage).shape))
    throw invalid('Une variable porte le nom d’un réglage natif.');
  const wrapped = `{ var result = (${edited}); if(result.asArray.size != ${width}) { Error("Nombre de canaux incorrect dans la formule DSP").throw }; result }.value`;
  const definition = template.definition.replace(
    formulaRegion,
    (_match, begin, _native, end) => `${begin}${wrapped}\n${end}`,
  );
  const name = `\\${defName}`;
  if (scope === 'source') {
    const prefix = /^pass\.\(defName, w,/;
    if (!prefix.test(definition)) throw invalid('Constructeur de filtre source inconnu.');
    return definition.replace(prefix, `~mxPassDef.(${name}, ${width},`);
  }
  return definition
    .replace(/^~mxOutputLimiterDef = /, '')
    .replace(/^(SynthDef|~mxOutputCompressorDef\.)\(\\\w+,/, `$1(${name},`)
    .replace(/[;,]$/, '');
}
