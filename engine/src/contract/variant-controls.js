import { z } from 'zod';
import { ApiError } from './errors.js';

// scsynth transporte les réglages au format Float32. Aucun écrêtage implicite.
const scalar = z.number().refine((n) => Number.isFinite(Math.fround(n)), 'Valeur hors plage Float32.');
// Le plafond est un domaine de commande choisi au design, pas une protection de niveau.
export const HostGainMax = scalar.refine((value) => value >= 1, 'Gain maximal au moins unitaire.');
const identifier = z
  .string()
  .regex(/^[a-z][A-Za-z0-9_]*$/)
  .refine((name) => !Object.hasOwn(Object.prototype, name), 'Nom réservé.');
const control = z
  .strictObject({ name: identifier, min: scalar, max: scalar, default: scalar })
  .refine(
    (c) => Math.fround(c.min) < Math.fround(c.max) && c.min <= c.default && c.default <= c.max,
    'Bornes non distinctes ou valeur par défaut hors plage.',
  );
export const VariantControls = z
  .array(control)
  .refine((list) => new Set(list.map((c) => c.name)).size === list.length, 'Variable déclarée plusieurs fois.');
export const VariantValues = z.record(identifier, scalar).refine((v) => Object.keys(v).length > 0, 'Aucune valeur.');
const valuesPatch = (value) =>
  z
    .record(
      z
        .string()
        .min(1)
        .refine((name) => !Object.hasOwn(Object.prototype, name)),
      value,
    )
    .refine((v) => Object.keys(v).length > 0, 'Aucune valeur.');
export const NativeValuesPatch = valuesPatch(scalar);
// The circuit object exposes native processing switches as booleans. Faust
// and variant controls retain their original scalar-only contract.
export const ComponentValuesPatch = valuesPatch(z.union([scalar, z.boolean()]));

export function setComponentValues(step, values) {
  if (step.type === 'faust') step.values = { ...step.values, ...values };
  else setVariantValues(step, values);
}

export function clashesWithStage(controls, shape) {
  return controls?.some(
    (c) => Object.hasOwn(shape, c.name) || ['bypass', 'enabled', 'inserted', 'model', 'reset'].includes(c.name),
  );
}

export function validValues(controls, values) {
  const declared = new Map((controls ?? []).map((c) => [c.name, c]));
  return Object.entries(values ?? {}).every(([key, v]) => {
    const c = declared.get(key);
    return c && c.min <= v && v <= c.max;
  });
}

export function setVariantValues(step, values) {
  const variant = step.variant;
  if (!variant || !validValues(variant.controls, values))
    throw new ApiError('VALIDATION', 400, 'Variable de variante inconnue ou valeur hors plage.');
  variant.values = { ...variant.values, ...values };
}

// Les identifiants saisis par l’utilisateur ne sont jamais interpolés dans du code.
export const controlKey = (index) => 'mxVar' + index;
export function variantArgs(variant) {
  return Object.fromEntries(
    (variant?.controls ?? []).map((c, index) => [controlKey(index), variant.values?.[c.name] ?? c.default]),
  );
}
