import { buildParameterCatalog } from '../contract/descriptors.js';

// Output equalizer of SCMixer (~mxEqChain with group nil), as compiled into the portable by FaustCollision.
// The low shelf of Master and Cue starts at 200 Hz, like graph.scd.
export const PORTABLE_EQ_LOW_FREQ = 200;

export function portableEqFields() {
  return buildParameterCatalog().output.eq.fields;
}

export function portableEqContract() {
  const controls = {};
  const names = [];
  const labels = {};
  for (const field of portableEqFields()) {
    labels[field.key] = {
      label: field.label,
      ...(field.unit && { unit: field.unit }),
      ...(field.display?.kind === 'bipolar' && { bipolar: field.display.rangeField }),
    };
    if (field.type === 'string') {
      names.push(field.key);
      continue;
    }
    const boolean = field.type === 'boolean';
    controls[field.key] = {
      min: boolean ? 0 : field.min,
      max: boolean ? 1 : field.max,
      default: Number(field.default ?? (field.key === 'lowFreq' ? PORTABLE_EQ_LOW_FREQ : 0)),
      warp: field.scale === 'log' ? 'exp' : 'lin',
      ...(boolean && { boolean: true }),
    };
  }
  return { lowFreq: PORTABLE_EQ_LOW_FREQ, controls, names, labels };
}
