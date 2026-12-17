import test from 'node:test';
import assert from 'node:assert/strict';
import { modelSnippet, readDspRegions } from '../src/contract/dsp-source.js';
import { SYNTHDEF_CATALOG } from '../src/contract/synthdef-catalog.js';

test('extraits DSP : délimiteurs indépendants de l’indentation et de la fin de ligne', () => {
  for (const newline of ['\n', '\r\n']) {
    const text = [
      '\t// dsp:begin mx_filter_{width}',
      '  ',
      '  a {',
      '};',
      '  afterNestedBlock();',
      '',
      '\t\t// dsp:end mx_filter_{width}',
    ].join(newline);
    const locations = new Map();
    assert.equal(
      readDspRegions(text, 'filters.scd', locations).get('mx_filter_{width}'),
      ['a {', '};', '  afterNestedBlock();'].join(newline),
    );
    assert.deepEqual(locations.get('mx_filter_{width}'), { file: 'filters.scd', from: 3, to: 5 });
  }
});

test('extraits DSP : les marqueurs erronés signalent le fichier et la ligne', () => {
  const invalid = [
    ['// dsp:end example', /sample\.scd:1.*inattendue/],
    ['\n// dsp:begin example', /sample\.scd:2.*sans fin/],
    ['// dsp:begin example\n// dsp:end example', /sample\.scd:1.*vide/],
    ['// dsp:begin example\n// dsp:end other', /sample\.scd:2.*inattendue/],
    ['// dsp:begin example\n// dsp:begin other', /sample\.scd:2.*encore ouvert/],
    ['// dsp:begin example\ncode\n// dsp:end example\n// dsp:begin example', /sample\.scd:4.*dupliqué/],
    ['// dsp:begin invalid-name', /sample\.scd:1.*invalide/],
  ];
  for (const [input, error] of invalid) assert.throws(() => readDspRegions(input, 'sample.scd'), error);
});

test('chaque modèle publie le code de sa région et des fonctions qui construisent sa SynthDef', () => {
  for (const family of Object.values(SYNTHDEF_CATALOG)) {
    for (const catalog of Object.values(family)) {
      for (const model of catalog.models) {
        const { code, source } = modelSnippet(catalog, model);
        assert.equal(source, catalog.snippet.file);
        for (const helper of catalog.snippet.shared) assert.ok(code.includes(`~${helper} =`), helper);
        for (const fn of model.implementation || [model.ugen]) {
          assert.ok(code.includes(`${fn}.ar`) || code.includes(`\\${fn}.asClass.ar`), `${model.def} : ${fn}`);
        }
        assert.doesNotMatch(code, /\/\/ dsp:/);
      }
    }
  }
  assert.throws(
    () => modelSnippet(SYNTHDEF_CATALOG.source.hp, { def: 'mx_missing_{width}' }),
    /sc\/source-defs\.scd.*mx_missing_\{width\}/,
  );
});
