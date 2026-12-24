import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { laneEffect, laneEffects } from '../src/contract/sc-dsp.js';
import { buildVariant } from '../src/sc/variant-code.js';
import { SYNTHDEF_CATALOG } from '../src/contract/synthdef-catalog.js';
import { nativeVariantFormula, variantSynthDefCode } from '../src/sc/variant-formula.js';

const root = fileURLToPath(new URL('../', import.meta.url));
const sclang = process.env.SCLANG_PATH || 'C:\\Program Files\\SuperCollider-3.14.1\\sclang.exe';
const spec = { scope: 'source', stage: 'hp', nativeModel: 'BHiPass', width: 2, defName: 'mx_test_formula' };

test('formule DSP : analyse syntaxique, appels et contrôles réservés', () => {
  assert.equal(nativeVariantFormula('source', 'eq', 'EQ'), null);
  assert.match(nativeVariantFormula('source', 'hp', 'BHiPass'), /^BHiPass\.ar\(dry, cutoff,/);
  const formula = 'BHiPass.ar(dry, cutoff * 2, lg.(\\q, 1).reciprocal)';
  assert.match(variantSynthDefCode({ ...spec, formula }), /BHiPass\.ar\(dry, cutoff \* 2/);
  // Seul LagUD accepte la cadence de contrôle : il lisse un réglage sans passer les filtres en aval à l’échantillon.
  assert.match(
    variantSynthDefCode({ ...spec, formula: 'BHiPass.ar(dry, LagUD.kr(cutoff, 0.08, 0.08))' }),
    /LagUD\.kr\(cutoff, 0\.08, 0\.08\)/,
  );
  for (const name of ['inserted', 'enabled', 'bypass', 'model', 'freq', 'q', 'dry', 'input', 'constructor']) {
    assert.throws(() =>
      variantSynthDefCode({ ...spec, formula: 'dry * ' + name, controls: [{ name, default: 1, min: 0, max: 1 }] }),
    );
  }
  for (const invalid of [
    '',
    'BHiPass.ar(dry, cutoff',
    'BHiPass.ar(dry cutoff)',
    'BHiPass.ar(dry,)',
    'BHiPass.ar(dry); SynthDef.removeAll',
    'BHiPass.ar(dry).perform',
    'Out.ar(0, dry)',
    'In.ar(0, 2)',
    'dry + ~mxServer',
    'lg.(\\bus, 0)',
    'dry / 1e999',
    'DelayN.ar(dry, 100, 1)',
    'BHiPass.ar(dry, SinOsc.kr(1))',
    'BHiPass.kr(dry, cutoff)',
    `${'('.repeat(70)}dry${')'.repeat(70)}`,
  ]) {
    assert.throws(
      () => variantSynthDefCode({ ...spec, formula: invalid }),
      { code: 'VALIDATION', status: 400 },
      invalid,
    );
  }
});

test('formules natives et variante modifiée : compilation sclang hors serveur à toutes les largeurs testées', () => {
  const definitions = [];
  for (const [scope, stages] of Object.entries(SYNTHDEF_CATALOG)) {
    for (const [stage, { models }] of Object.entries(stages)) {
      for (const { id: nativeModel } of models) {
        const formula = nativeVariantFormula(scope, stage, nativeModel);
        assert.ok(formula, nativeModel);
        for (const width of scope === 'source' ? [1, 2, 3] : [2]) {
          const defName = `mx_test_${nativeModel}_${width}`;
          const code = variantSynthDefCode({ scope, stage, nativeModel, defName, width, formula });
          definitions.push(`check.(${code}, \\${defName}, ${width});`);
          const variable = variantSynthDefCode({
            scope,
            stage,
            nativeModel,
            defName,
            width,
            formula: '(' + formula + ') * gain_perso * gain_perso',
            controls: [{ name: 'gain_perso', default: 0.75, min: 0, max: 1 }],
          });
          definitions.push('checkControl.(' + variable + ');');
        }
      }
    }
  }
  for (const { id } of laneEffects()) {
    const effect = laneEffect(id);
    for (const width of [1, 2, 3, 4]) {
      definitions.push(`check.(${buildVariant(effect, width)}, \\${effect.def.replace('{width}', width)}, ${width});`);
    }
  }
  const edited = variantSynthDefCode({ ...spec, formula: 'BHiPass.ar(dry, cutoff * 2, lg.(\\q, 1).reciprocal)' });
  definitions.push(`check.(${edited}, \\${spec.defName}, ${spec.width});`);
  const invalid = variantSynthDefCode({ ...spec, formula: 'dry[0]' });
  definitions.push(`try { ${invalid}; Error("la largeur aurait dû être refusée").throw } { |e|
    if(e.errorString.contains("Nombre de canaux incorrect").not) { e.throw }
  };`);
  const graph = JSON.stringify(path.join(root, 'sc', 'graph.scd').replaceAll('\\', '/'));
  const script = `(
var checkControl = { |def|
  var controls = def.asSynthDesc.controls.select { |c| c.name == \\mxVar0 };
  if(controls.size != 1 or: { controls[0].defaultValue != 0.75 } or: { controls[0].rate != \\control }) { Error("variable absente ou incorrecte").throw };
};
var check = { |def, name, width|
  var output = def.children.detect { |ugen| ugen.class == ReplaceOut };
  if(def.name != name or: { output.inputs.size != (width + 1) }) { Error("identité ou largeur incorrecte").throw };
};
try {
  ${graph}.load;
  ${definitions.join('\n  ')}
  "MX-FORMULAS-OK".postln;
  0.exit;
} { |e| e.reportError; 1.exit };
)
`;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-variant-test-'));
  const config = path.join(dir, 'sclang_conf.yaml');
  const file = path.join(dir, 'formulas.scd');
  try {
    fs.writeFileSync(
      config,
      `includePaths:\n  - '${path.join(root, 'sc', 'plugins')}'\nexcludePaths: []\npostInlineWarnings: false\n`,
    );
    fs.writeFileSync(file, script);
    const result = spawnSync(
      sclang,
      ['-a', '--include-path', path.join(path.dirname(sclang), 'SCClassLibrary'), '-u', '57154', '-l', config, file],
      { encoding: 'utf8', windowsHide: true, timeout: 30000 },
    );
    assert.ifError(result.error);
    assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`.slice(-7000));
    assert.match(result.stdout, /^MX-FORMULAS-OK$/m, result.stdout.slice(-7000));
  } finally {
    fs.rmSync(config, { force: true });
    fs.rmSync(file, { force: true });
    fs.rmdirSync(dir);
  }
});
