import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { sclang, sclangArgs, scsynth } from './helpers/supercollider.js';
import { processorById } from '../src/sc/simple-processors.js';

test('Rendu hors ligne à 48 kHz : vingt réponses et plafond stéréo commun', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-response-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const file = (name) => path.join(dir, name);
  const sc = (name) => JSON.stringify(file(name).replaceAll('\\', '/'));
  const options = { timeout: 30000, windowsHide: true, encoding: 'utf8' };
  // Retarder l’impulsion pour mesurer le régime établi, après initialisation des sections.
  fs.writeFileSync(
    file('test.scd'),
    `(
var filter=${processorById('scmixer.digitalFilter').body};
var limiter=${processorById('scmixer.maximizer').body};
var def=SynthDef(\\check,{
  var impulse=DelayN.ar(Impulse.ar(0),0.1,0.1), signal=DC.ar(2);
  var bank=Array.fill(20,{|i|
    filter.value(impulse,\\hz.kr(3010),\\quality.kr(1),\\rip.kr(0.01),\\lag.kr(0),
      NamedControl.kr(("shape"++i).asSymbol,i%4),NamedControl.kr(("design"++i).asSymbol,i.div(4)))
  });
  Out.ar(0, bank ++ limiter.value([signal,signal*0.25],3,-0.02,1,80,-3))
});
def.writeDefFile(${sc('.')});
Score([[0,[\\d_load,${sc('check.scsyndef')}]],[0.01,[\\s_new,\\check,1000,0,0]],[1,[\\n_free,1000]]]).write(${sc('score.osc')});
0.exit
)`,
  );
  execFileSync(sclang, sclangArgs(file('config.yaml'), '57887', file('test.scd')), options);
  execFileSync(
    scsynth,
    [
      '-z',
      '64',
      '-o',
      '22',
      '-i',
      '0',
      '-w',
      '2048',
      '-N',
      file('score.osc'),
      '_',
      file('audio.wav'),
      '48000',
      'WAV',
      'float',
    ],
    options,
  );
  const wav = fs.readFileSync(file('audio.wav'));
  let p = 12;
  while (wav.toString('ascii', p, p + 4) !== 'data') {
    const size = wav.readUInt32LE(p + 4);
    p += 8 + size + (size % 2);
  }
  const bytes = wav.readUInt32LE(p + 4);
  const samples = new Float32Array(wav.buffer, wav.byteOffset + p + 8, bytes / 4);
  const response = (ch, hz) => {
    let re = 0,
      im = 0;
    for (let i = ch, n = 0; i < samples.length; i += 22, n++) {
      const angle = (2 * Math.PI * hz * n) / 48000;
      re += samples[i] * Math.cos(angle);
      im += samples[i] * Math.sin(angle);
    }
    return 20 * Math.log10(Math.hypot(re, im));
  };
  for (let ch = 0; ch < 20; ch++) {
    const shape = ch % 4,
      model = Math.floor(ch / 4);
    const center = response(ch, 3010);
    const expected = model >= 3 ? -0.01 : model === 0 || shape === 1 ? 0 : -3.0103;
    assert.ok(shape === 2 ? center < -70 : Math.abs(center - expected) < 0.004, `canal ${ch} : ${center} dB`);
    for (const hz of [250, 12000]) {
      const pass = shape === 2 || shape === (hz === 250 ? 0 : 3);
      const db = response(ch, hz);
      assert.ok(pass ? Math.abs(db) < 0.3 : db < -7, `canal ${ch} à ${hz} Hz : ${db} dB`);
    }
  }
  let peak = 0;
  for (let i = 20; i < samples.length; i += 22) {
    peak = Math.max(peak, Math.abs(samples[i]));
    assert.ok(Math.abs(samples[i] - 4 * samples[i + 1]) < 1e-6);
  }
  assert.ok(Math.abs(20 * Math.log10(peak) + 3) < 0.0001);
});
