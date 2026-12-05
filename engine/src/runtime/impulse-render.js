import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { excitation, warmupFrames, impulseFrames } from './impulse-spectrum.js';
import { computeServerOptions } from './server-options.js';

const execute = promisify(execFile);

// -N ouvre des fichiers, sans périphérique audio ni connexion au serveur de la session.
export async function renderImpulse({output, width, sampleRate, blockSize, prepare, executable, signal}) {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-response-'));
  try {
    const score = path.join(dir,'score.osc'), input = path.join(dir,'input.wav'), file = path.join(dir,'output.wav');
    await fs.writeFile(input, excitation(output,sampleRate));
    const frames = (warmupFrames + impulseFrames) * (output ? 2 : 1);
    if (await prepare(score, (frames + blockSize) / sampleRate) !== 'ok') throw Error('Partition non confirmée.');
    signal?.throwIfAborted();
    const sizing = computeServerOptions({maxSourceWidth:width,maxSources:1,sampleRate});
    const args = ['-i','2','-o','2','-z',String(blockSize),'-a',String(sizing.numAudioBusChannels),
      '-w',String(sizing.numWireBufs),'-m',String(sizing.memSize),'-D','0','-N',score,input,file,String(sampleRate),'WAV','float'];
    const plugins = path.join(path.dirname(executable),'plugins');
    const bundled = path.isAbsolute(executable) && await fs.stat(plugins).then(s => s.isDirectory(), () => false);
    const run = async extra => {
      const {stdout,stderr} = await execute(executable,[...extra,...args],{windowsHide:true,signal,timeout:30000});
      return stdout + stderr;
    };
    let messages;
    if (bundled) {
      // La découverte de toutes les extensions utilisateur domine le temps du rendu sous Windows.
      // Un UGen externe doit encore pouvoir charger son extension dans les chemins habituels.
      try { messages = await run(['-U',plugins]); }
      catch (error) {
        if (signal?.aborted || !/UGen .*not installed|not defined|unknown UGen/i.test(error.stdout + error.stderr)) throw error;
      }
    }
    const missing = /UGen .*not installed|UGen .*not defined|unknown UGen/i;
    if (messages === undefined || missing.test(messages)) messages = await run([]);
    if (/FAILURE IN SERVER|exception in GraphDef|UGen .*not installed|UGen .*not defined/i.test(messages))
      throw Error('Le rendu SuperCollider a refusé la chaîne : ' + messages.slice(-600));
    return await fs.readFile(file);
  } finally { await fs.rm(dir,{recursive:true,force:true}); }
}
