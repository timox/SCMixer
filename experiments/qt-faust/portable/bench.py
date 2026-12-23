"""Offline Windows benchmark for the four stereo DJ lanes, EQ and VCF on, Cue sends muted."""
import json, os, struct, subprocess, time, wave
from pathlib import Path
import numpy as np


def string(s):
    b = s.encode() + b'\0'
    return b + bytes(-len(b) % 4)


def packet(b):
    return struct.pack('>i', len(b)) + b


def osc(address, *args):
    types, payload = ',', b''
    for a in args:
        if isinstance(a, str):
            types += 's'
            payload += string(a)
        elif isinstance(a, int):
            types += 'i'
            payload += struct.pack('>i', a)
        else:
            types += 'f'
            payload += struct.pack('>f', a)
    return packet(string(address) + string(types) + payload)


def benchmark(exe, tools, graph, out, env):
    lang = Path(tools['sclang']).resolve()
    work = Path('win-bench/portable').resolve()
    defs = work / 'reference'
    defs.mkdir()
    script = (work/'portable.scd').read_text(encoding='utf8')
    script = script.replace('mxPortable: true, mxOfflineResponse: true', 'mxPortable: false, mxOfflineResponse: true')
    script = script.replace((work/'build/synthdefs').as_posix(), defs.as_posix())
    assert defs.as_posix() in script and 'mxPortable: false' in script
    sc = work/'reference.scd'
    sc.write_text(script, encoding='utf8')
    subprocess.run([lang, '-D', sc], cwd=lang.parent, check=True, timeout=90)
    nodes = b''
    ident = 100
    for i, lane in enumerate(graph['lanes']):
        bus = 4+2*i if i < 4 else 2*(i-4)
        for op in lane['ops']:
            if 'def' not in op or op.get('bypass'):
                continue
            args = dict(op['args'])
            if i < 4:
                args.update(bus=bus)
                if op['def'] == 3:
                    args.update(out=0, cueOut=2, keyOut=16, cue=0)
            else:
                args.update(out=bus, **{'in':bus})
            ident += 1
            nodes += osc('/s_new', 'd'+str(op['def']), ident, 1, 0,
                         *[a for k,v in args.items() for a in (k,float(v))])
    assert ident == 126 and len(list(defs.glob('*.scsyndef'))) == 9
    results = []
    for seconds in (2, 60):
        pcm = np.random.default_rng(42).integers(-1800,1800,(48000*seconds,8),dtype='<i2')
        with wave.open('input.wav','wb') as f:
            f.setparams((8,2,48000,0,'NONE','NONE'))
            f.writeframes(pcm.tobytes())
        Path('score.osc').write_bytes(packet(b'#bundle\0'+bytes(8)+nodes)+
            packet(b'#bundle\0'+struct.pack('>II',seconds,0)+osc('/c_set',0,0)))
        commands = {'scsynth':[lang.with_name('scsynth.exe'),'-i','8','-o','4','-z','64','-Z','256','-U',lang.parent/'plugins','-w','2048','-m','131072','-N',
                     'score.osc','input.wav','out.wav','48000','WAV','float'],
                    'exe':[exe.resolve(),'--test']}
        for n in range(6):
            row = dict(seconds=seconds, trial=n)
            for name in (['exe','scsynth'] if n%2 else ['scsynth','exe']):
                settings = dict(os.environ,SC_SYNTHDEF_PATH=str(defs)) if name=='scsynth' else dict(env,MIX_BENCH='1')
                start = time.perf_counter()
                import ctypes as ct
                with subprocess.Popen(commands[name],env=settings) as proc:
                    if proc.wait(timeout=100):
                        raise RuntimeError(f'{name} failed {proc.returncode}')
                    times = [ct.c_ulonglong() for _ in range(4)]
                    if not ct.windll.kernel32.GetProcessTimes(ct.c_void_p(int(proc._handle)), *map(ct.byref,times)):
                        raise RuntimeError("GetProcessTimes")
                    row[name+'_cpu'] = (times[2].value+times[3].value)/1e7
                row[name] = time.perf_counter()-start
            print(row,flush=True)
            results.append(row)
        wav = Path('out.wav').read_bytes()
        offset = wav.index(b'data')+8
        a = np.frombuffer(wav,'<f4',count=seconds*48000*4,offset=offset).reshape(-1,4)[48000:]
        b = np.fromfile('portable.raw','<f4').reshape(-1,4)[48000:]
        row.update(peakSC=np.abs(a).max(axis=0).tolist(),peakEXE=np.abs(b).max(axis=0).tolist(),
                   delta=float(np.max(np.abs(a-b))),rms=float(np.sqrt(np.mean((a-b)**2))))
        print(row,flush=True)
        (out/'benchmark.json').write_text(json.dumps(results,indent=2))
