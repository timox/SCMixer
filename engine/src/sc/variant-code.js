import { variantArgs } from '../contract/variant-controls.js';
import { ApiError } from '../contract/errors.js';
import { sourceControls, outputControls } from '../contract/controls.js';
import { SYNTHDEF_CATALOG } from '../contract/synthdef-catalog.js';
import { toScEvent } from './commands.js';
import { variantSynthDefCode } from './variant-formula.js';

export { nativeVariantFormula } from './variant-formula.js';

export function variantSlot(scope, stage) {
  if (!Object.hasOwn(SYNTHDEF_CATALOG[scope] ?? {}, stage)) {
    throw new ApiError('VALIDATION', 400, 'Cet étage ne possède pas de SynthDef insérable indépendante.');
  }
  return stage;
}

export function buildVariant(variant, width) {
  const { scope, stage, model, def, formula } = variant;
  variantSlot(scope, stage);
  const defName = def.replace('{width}', width);
  if (
    !/^mx_(?:output_)?variant_[a-z0-9_]{1,90}$/.test(defName) ||
    !Number.isInteger(width) ||
    width < 1 ||
    width > 256
  ) {
    throw new ApiError('VALIDATION', 400, 'Nom de SynthDef ou largeur de variante invalide.');
  }
  return variantSynthDefCode({ scope, stage, nativeModel: model, defName, width, formula, controls: variant.controls });
}

function reconcile(target, scope, id, width, before, lane) {
  const statements = [];
  for (const stage of new Set([...Object.keys(before ?? {}), ...Object.keys(target.variants ?? {})])) {
    variantSlot(scope, stage);
    const settings = scope === 'source' ? target.processing[stage] : target[stage];
    if (!settings.inserted) continue;
    const model = settings.model ?? 'Limiter';
    const native = SYNTHDEF_CATALOG[scope][stage].models.find((item) => item.id === model);
    const copy = target.variants?.[stage];
    if (!native || (copy && (copy.scope !== scope || copy.stage !== stage || copy.model !== model))) {
      throw new ApiError('VALIDATION', 400, 'La variante et le modèle de cet étage sont incompatibles.');
    }
    const nativeName = native.def.replace('{width}', width);
    const factory = copy ? buildVariant(copy, width) : null;
    const desired = factory ? copy.def.replace('{width}', width) : nativeName;
    const state = scope === 'output' ? `~mxOutputs[\\${id}]` : `~mxSource.("${id}")`;
    const values = scope === 'output' ? outputControls(stage, settings) : sourceControls(stage, settings);
    const channels = lane?.steps.find((s) => !s.custom && s.stage === stage)?.channels;
    if (channels) Object.assign(values, { mxFirst: channels.first - 1, mxCount: channels.width });
    const extra = copy?.controls?.length ? ', ' + toScEvent(variantArgs(copy)) : '';
    statements.push(
      `~mxApplyVariant.(${state}, \\${stage}, \\${nativeName}, \\${desired}, ${toScEvent(values)}, ${factory ? `{ ${factory} }` : 'nil'}${extra})`,
    );
  }
  return statements;
}

export function variantSessionCode(session, previous) {
  const statements = [];
  for (const target of session.sources) {
    if (!/^src-\d+$/.test(target.id)) throw new Error('Identifiant de source invalide.');
    statements.push(
      ...reconcile(
        target,
        'source',
        target.id,
        target.width,
        previous?.sources.find((source) => source.id === target.id)?.variants,
        session.lanes?.find((l) => l.sourceId === target.id),
      ),
    );
  }
  for (const id of ['master', 'cue']) {
    statements.push(...reconcile(session.outputs[id], 'output', id, 2, previous?.outputs[id].variants));
  }
  return statements.join('; ');
}
