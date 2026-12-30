"""Run the real temporary file host without an audio device: python test_audition.py tools.json"""
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import wave

from audition import build, HERE, ROOT


def main(config):
    tools = json.loads(Path(config).read_bytes())
    with tempfile.TemporaryDirectory() as directory:
        out = Path(directory)
        content = subprocess.check_output(['node', '--input-type=module', '-e', """
import {newCircuit} from './engine/src/session/circuit-model.js';
import {insertHostEffect} from './engine/src/session/host-model.js';
const c = newCircuit('vst3');
const entry = c.lanes[0];
const lane = {kind:'bus',id:'transit',revision:1,width:2,name:'Effet',
              steps:[],destinations:structuredClone(entry.destinations)};
entry.destinations[0].laneId=lane.id;
c.lanes.push(lane);
const effect=insertHostEffect(c,lane,{id:'faust.lowend',modulation:[
    {source:'envelope',parameter:'mix',depth:80,attackMs:5,releaseMs:45}]},2);
Object.assign(effect.values,{mix:0,punch:9,sustain:-9});
console.log(JSON.stringify(c));
"""], cwd=ROOT)
        build(content, tools, out, True)
        # Right-only key, distinct file rates and lengths. Several loop boundaries per test.
        for name, rate, count in [('host',48000,3101),('aux',44100,1907),('silence',48000,119)]:
            with wave.open(str(out / (name + '.wav')), 'wb') as file:
                file.setparams((2,2,rate,count,'NONE',''))
                file.writeframes(b''.join(struct.pack('<hh',
                    (6000 if i % 600 < 150 else -2000) if name == 'host' else 0,
                    16000 if name == 'aux' else 0) for i in range(count)))
        exe = out / 'check.exe'
        subprocess.run([tools['cxx'], '-std=c++20', '-pthread', '-O2', '-DNOMINMAX', '-I', out, '-I', HERE,
                        '-I', tools['include'], *(f'-I{path}' for path in tools['includes']),
                        HERE / 'test_audition.cpp', *tools['libraries'], '-o', exe], check=True)
        subprocess.run([exe], cwd=out, check=True)


if __name__ == '__main__':
    main(sys.argv[1])
