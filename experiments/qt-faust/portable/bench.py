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
    for mode in ('full', 'noeq'):
        run_case(lang, graph, defs, mode, out)


def run_case(lang, graph, defs, mode, out):
    print("CASE",mode,flush=True)
    nodes = b''
    ident = 100
    for i, lane in enumerate(graph['lanes']):
        bus = 4+2*i if i < 4 else 2*(i-4)
        for op in lane['ops']:
            if 'def' not in op or op.get('bypass') or (mode=='noeq' and op['def']==6):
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
    assert ident == (126 if mode=="full" else 124) and len(list(defs.glob('*.scsyndef'))) == 9
    results = []
    for seconds in (20,):
        pcm = np.random.default_rng(42).integers(-1800,1800,(48000*seconds,8),dtype='<i2')
        with wave.open('input.wav','wb') as f:
            f.setparams((8,2,48000,0,'NONE','NONE'))
            f.writeframes(pcm.tobytes())
        Path('score.osc').write_bytes(packet(b'#bundle\0'+bytes(8)+nodes)+
            packet(b'#bundle\0'+struct.pack('>II',seconds,0)+osc('/c_set',0,0)))
        commands = {'scsynth':[lang.with_name('scsynth.exe'),'-i','8','-o','4','-z','64','-Z','256','-U',lang.parent/'plugins','-w','2048','-m','131072','-N',
                     'score.osc','input.wav','out.raw','48000','RAW','float'],
                    'exe':[Path('headless.exe').resolve(),mode]}
        for n in range(6):
            row = dict(mode=mode,seconds=seconds, trial=n)
            for name in (['exe','scsynth'] if n%2 else ['scsynth','exe']):
                settings = dict(os.environ,SC_SYNTHDEF_PATH=str(defs)) if name=='scsynth' else os.environ.copy()
                start = time.perf_counter()
                import ctypes as ct
                with subprocess.Popen(commands[name],env=settings) as proc:
                    try:
                        proc.wait(timeout=120)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        raise
                    if proc.returncode:
                        raise RuntimeError(f'{name} failed {proc.returncode}')
                    times = [ct.c_ulonglong() for _ in range(4)]
                    if not ct.windll.kernel32.GetProcessTimes(ct.c_void_p(int(proc._handle)), *map(ct.byref,times)):
                        raise RuntimeError("GetProcessTimes")
                    row[name+'_cpu'] = (times[2].value+times[3].value)/1e7
                row[name] = time.perf_counter()-start
            print(row,flush=True)
            results.append(row)
            a = np.fromfile('out.raw','<f4').reshape(-1,4)
            assert seconds*48000 <= len(a) <= seconds*48000+256
            a = a[48000:48000*seconds]
            b = np.fromfile('portable.raw','<f4').reshape(-1,4)[48000:]
            assert a.shape==b.shape and np.isfinite(a).all() and np.isfinite(b).all()
            assert np.abs(a[:,:2]).max(axis=0).min()>0.01 and not np.any(a[:,2:])
            row.update(delta=float(np.max(np.abs(a-b))), rms=float(np.sqrt(np.mean((a[:,:2]-b[:,:2])**2))))
            print('PAIR',json.dumps(row),flush=True)
        if mode=='full':
            np.save('full.npy',b)
            with wave.open('input.wav','wb') as f:
                f.setparams((8,2,48000,0,'NONE','NONE'))
                f.writeframes(pcm[:48000*4].tobytes())
            subprocess.run([Path('profile.exe').resolve()],check=True,timeout=100)
        else:
            print("EQDELTA",float(np.max(np.abs(b-np.load('full.npy')))),flush=True)
        (out/(mode+'.json')).write_text(json.dumps(results,indent=2))
