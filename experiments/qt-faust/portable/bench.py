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


def controls(nodes):
    # Identical messages for scsynth and portable, block aligned.
    changes = {}
    def change(block, op, key, value):
        changes.setdefault(block, []).append((op,key,float(value)))
    for i in range(4):
        eq,vcf = 1+5*i,2+5*i
        for j in range(151):
            change(1500+j*10, vcf, 'mxVar0', 1000*2**((j/150)*(2+i*.25)))
            change(1500+j*10, vcf, 'mxVar1', .707+(j/150)*2.5)
        change(3150,vcf,'mxVar0',400)
        change(3350,vcf,'mxVar0',1000)
        change(3350,vcf,'mxVar1',.707)
        for k in range(4):
            change(3750+330*k,eq,'mxVar'+str(k), -30 if k==0 else (6 if k==1 else -8))
            change(3950+330*k,eq,'mxVar'+str(k),0)
    for k in range(3):
        key=['eqLow','eqMid','eqHigh'][k]
        change(5250+k*350,22,key,.8)
        change(5480+k*350,22,key,.5)
    change(6450,22,'eqBand1Enabled',1)
    change(6450,22,'eqBand1Gain',5)
    for j in range(101):
        change(6500+j*10,22,'eqBand1Freq',1000+j*20)
    change(7600,22,'eqBand1Enabled',0)
    score = b''
    with open('changes.txt','w') as f:
        for tick, items in sorted(changes.items()):
            msgs=b''
            for op,key,value in items:
                print(tick,op,key,value,file=f)
                msgs+=osc('/n_set',nodes[op],key,value)
            score+=packet(b'#bundle\0'+struct.pack('>Q',round((tick+.125)/750*2**32))+msgs)
    return score


def benchmark(exe, tools, graph, out, env, duration):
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
    for dsp in (work/'build/faust').glob('d*.dsp'):
        (out/'sources'/dsp.name).write_bytes(dsp.read_bytes())
    for mode in ('full', 'noeq', 'motion'):
        run_case(lang, graph, defs, mode, out, duration)


def run_case(lang, graph, defs, mode, out, duration):
    print("CASE",mode,flush=True)
    nodes = b''
    ident = 100
    ids = {}
    for i, lane in enumerate(graph['lanes']):
        bus = 4+2*i if i < 4 else 2*(i-4)
        for k,op in enumerate(lane['ops']):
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
            ids[5*i+k]=ident
            nodes += osc('/s_new', 'd'+str(op['def']), ident, 1, 0,
                         *[a for k,v in args.items() for a in (k,float(v))])
    assert ident == (124 if mode=="noeq" else 126) and len(list(defs.glob('*.scsyndef'))) == 9
    results = []
    for seconds in (duration,):
        pcm = np.random.default_rng(42).integers(-1800,1800,(48000*seconds,8),dtype='<i2')
        with wave.open('input.wav','wb') as f:
            f.setparams((8,2,48000,0,'NONE','NONE'))
            f.writeframes(pcm.tobytes())
        Path('score.osc').write_bytes(packet(b'#bundle\0'+bytes(8)+nodes)+(controls(ids) if mode=="motion" else b"")+
            packet(b'#bundle\0'+struct.pack('>II',seconds,0)+osc('/c_set',0,0)))
        commands = {'scsynth':[lang.with_name('scsynth.exe'),'-i','8','-o','4','-z','64','-Z','256','-U',lang.parent/'plugins','-w','2048','-m','131072','-N',
                     'score.osc','input.wav','out.raw','48000','RAW','float'],
                    'exe':[Path('headless.exe').resolve(),mode]}
        for n in range(2 if mode=="motion" else 6):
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
            if mode=='motion':
                errors=[]
                for l,h in [(1,2),(2,5),(5,7),(7,8.5),(8.5,10.5),(10.5,12)]:
                    sl=slice(int((l-1)*48000),int((h-1)*48000))
                    y=a[sl,:2]
                    diff=y-b[sl,:2]
                    errors.append([l,h,float(np.max(abs(diff))),float(np.sqrt(np.mean(diff**2))),float(np.max(abs(y))),float(np.max(abs(b[sl,:2])))])
                row['windows']=errors
                print('MOTION',json.dumps(errors))
                np.save(out/'motion-reference.npy',a[:11*48000,:2])
            print('PAIR',json.dumps(row),flush=True)
        if mode=='full':
            np.save('full.npy',b)
            with wave.open('input.wav','wb') as f:
                f.setparams((8,2,48000,0,'NONE','NONE'))
                f.writeframes(pcm[:48000*4].tobytes())
            subprocess.run([Path('profile.exe').resolve()],check=True,timeout=100)
        elif mode=="noeq":
            print("EQDELTA",float(np.max(np.abs(b-np.load('full.npy')))),flush=True)
        (out/(mode+'.json')).write_text(json.dumps(results,indent=2))
