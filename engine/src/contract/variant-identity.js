import { createHash } from 'node:crypto';

export const VARIANT_ID = /^variant-[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$/;

export function variantDefName(id, scope, formula, controls) {
  const copy = id.slice('variant-'.length).replaceAll('-', '');
  // Préserver les identifiants antérieurs pour les formules sans déclaration.
  const source = controls?.length
    ? JSON.stringify([formula, controls.map((c) => [c.name, c.min, c.max, c.default])])
    : formula;
  const revision = createHash('sha256').update(source).digest('hex').slice(0, 12);
  return scope === 'source' ? `mx_variant_${copy}_${revision}_{width}` : `mx_output_variant_${copy}_${revision}`;
}
