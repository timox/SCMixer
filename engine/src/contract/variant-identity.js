import { createHash } from 'node:crypto';

export const VARIANT_ID = /^variant-[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$/;

export function variantDefName(id, scope, formula) {
  const copy = id.slice('variant-'.length).replaceAll('-', '');
  const revision = createHash('sha256').update(formula).digest('hex').slice(0, 12);
  return scope === 'source' ? `mx_variant_${copy}_${revision}_{width}` : `mx_output_variant_${copy}_${revision}`;
}
