import { sclang, sclangArgs } from './helpers/supercollider.js';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { portableSynthDefScript } from '../src/session/portable-graph.js';

test('bibliothèque de SynthDefs : construction unique, identité stable, erreur sans nouvelle tentative', () => {
  const graph = JSON.stringify(fileURLToPath(new URL('../sc/graph.scd', import.meta.url)).replaceAll('\\', '/'));
  const script = String.raw`(
var n = 0, syncs = 0, rejected = false, first, again, desc;
var make = { |name| n = n + 1; SynthDef(name, { Out.ar(0, DC.ar(0)) }) };
var verify = { |ok, why| if(ok.not) { Error(why).throw } };
try {
  ${graph}.load;
  // Aucun serveur audio : on teste la vraie construction et la vraie SynthDescLib.
  ~mxServer = Server(\mxLibraryTest, NetAddr("127.0.0.1", 57999));
  ~mxSync = { syncs = syncs + 1 };
  first = ~mxLoadDefs.([[\mx_test_shared, { make.(\mx_test_shared) }]]);
  desc = SynthDescLib.global.at(\mx_test_shared);
  again = ~mxLoadDefs.([[\mx_test_shared, { Error("recompilation").throw }]]);
  verify.(first == [\mx_test_shared], "premier ajout");
  verify.(again.isEmpty, "ajout répété");
  verify.(desc.notNil and: { desc === SynthDescLib.global.at(\mx_test_shared) }, "identité");
  verify.((n == 1) and: { syncs == 1 }, "travail répété");
  try {
    ~mxLoadDefs.([[\mx_test_shared, { Error("recompilation").throw }],
      [\mx_test_new, { make.(\mx_test_new) }],
      [\mx_test_invalid, { n = n + 1; Error("refus").throw }]]);
  } { |e| rejected = e.errorString.contains("refus") };
  verify.(rejected and: { n == 3 }, "erreur ou nouvelle tentative");
  verify.(syncs == 1, "attente après erreur de construction");
  verify.(SynthDescLib.global.at(\mx_test_new).isNil, "transaction incomplète");
  verify.(SynthDescLib.global.at(\mx_test_shared) === desc, "définition partagée perdue");
  rejected = false;
  ~mxSync = { syncs = syncs + 1; Error("sync refusée").throw };
  try { ~mxLoadDefs.([[\mx_test_new, { make.(\mx_test_new) }]]) }
  { |e| rejected = e.errorString.contains("sync refusée") };
  verify.(rejected and: { (syncs == 2) and: { n == 4 } }, "nouvelle tentative après erreur");
  verify.(SynthDescLib.global.at(\mx_test_new).isNil, "entrée non confirmée");
  verify.(SynthDescLib.global.at(\mx_test_shared) === desc, "définition confirmée perdue");
  // Échec avant création des candidats : aucune interrogation/reconstruction de l'ancien couloir.
  ~mxLaneBuses = Dictionary.new;
  ~mxLaneBuses["test"] = (width: 2);
  ~mxQueryStageGroup = { Error("interrogation superflue").throw };
  rejected = false;
  try {
    ~mxLaneInstall.("bus","test",(busCount:0,blocks:[(ops:[(kind:"lpLPF",definition:"mx_test_bad_2")])]),
      [[\mx_test_bad_2, { Error("refus du DSP").throw }]]);
  } { |e| rejected = e.errorString.contains("refus du DSP") };
  verify.(rejected, "erreur initiale masquée par un rétablissement inutile");
  "MX-LIBRARY-OK".postln;
  0.exit;
} { |e| e.reportError; 1.exit };
)
`;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-library-test-'));
  const config = path.join(dir, 'sclang_conf.yaml');
  const file = path.join(dir, 'library.scd');
  try {
    fs.writeFileSync(file, script);
    const result = spawnSync(sclang, sclangArgs(config, '57156', file), {
      encoding: 'utf8',
      windowsHide: true,
      timeout: 30000,
    });
    assert.ifError(result.error);
    assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`.slice(-7000));
    assert.match(result.stdout, /^MX-LIBRARY-OK$/m);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('export portable : définitions nécessaires et erreur fatale explicite sans attente de secours', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-library-export-'));
  const config = path.join(dir, 'sclang_conf.yaml');
  const file = path.join(dir, 'export.scd');
  const out = path.join(dir, 'defs');
  const played = path.join(dir, 'played');
  fs.mkdirSync(out);
  fs.mkdirSync(played);
  const run = (defs) => {
    fs.writeFileSync(file, portableSynthDefScript(defs, out, played, [2]));
    const result = spawnSync(sclang, sclangArgs(config, '57156', file), {
      encoding: 'utf8',
      windowsHide: true,
      timeout: 30000,
    });
    assert.ifError(result.error);
    return result;
  };
  try {
    assert.throws(() => portableSynthDefScript([{ name: 'mx_laneSplit_1', width: 2 }], out), /Largeur incohérente/);
    const success = run([
      { name: 'mx_laneSplit_2', width: 2 },
      { name: 'mx_laneTap_2', width: 2 },
      { name: 'mx_laneClip2x_2', width: 2 },
    ]);
    assert.equal(success.status, 0, success.stdout.slice(-7000));
    assert.deepEqual(fs.readdirSync(out).sort(), [
      'd0.controls',
      'd0.scsyndef',
      'd1.controls',
      'd1.scsyndef',
      'd2.controls',
      'd2.scsyndef',
    ]);
    assert.ok(fs.existsSync(path.join(played, 'mx_laneTap_2.scsyndef')));
    assert.ok(!fs.existsSync(path.join(played, 'mx_lanePhase_2.scsyndef')));
    const failure = run([{ name: 'mx_laneUnknown_2', width: 2 }]);
    assert.equal(failure.status, 1, failure.stdout.slice(-7000));
    assert.match(failure.stdout, /SynthDef inconnue : mx_laneUnknown_2/);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
