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


def controls(nodes, mode, seconds):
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
    if mode != 'active':
        change(7600,22,'eqBand1Enabled',0)
    if mode == 'active':
        # Keep all 16 bands engaged after the first block. Stagger changes
        # and alternate 12/24 dB cuts on the outer bands of each output.
        for bus,op in enumerate([22,27]):
            for j in range(8):
                prefix = 'eqBand'+str(j+1)
                change(1,op,prefix+'Enabled',1)
                change(1,op,prefix+'Bandwidth',.25+.06*j+.03*bus)
                change(1,op,prefix+'Gain',(-1)**(j+bus)*(1+j*.25))
                change(1,op,prefix+'Freq',(80+10*bus)*2**j)
                for n,t in enumerate(range(750+j*11+bus*7,seconds*750-100,157+3*j+bus)):
                    change(t,op,prefix+'Gain',((n+3*j+5*bus)%13-6)*.5)
                    change(t,op,prefix+'Freq',(80+10*bus)*2**j*(.9+.025*((n+2*j+bus)%9)))
                if j in (0,7):
                    shape='HighPass' if j==0 else 'LowPass'
                    for start in range(1900+80*j+31*bus,seconds*750-1600,3700):
                        change(start,op,prefix+shape,1)
                        change(start+350,op,prefix+'Steep',1)
                        change(start+1120,op,prefix+'Steep',0)
                        change(start+1480,op,prefix+shape,0)
    if mode == "mix":
        for i in range(4):
            op = 4+5*i
            for j in range(100):
                change(1550+45*j,op,'balance',((j+7*i)%21)/20)
            change(2000,op,'useSplay',1)
            change(2500,op,'spread',.5)
            change(3100,op,'center',.25)
            change(4000,op,'useSplay',0)
            change(6300,op,'balance',.5)
    if mode=="cue":
        # Drive all bands on both buses, staggering, bypassing and reopening them.
        for op in [22,27]:
            for j in range(8):
                prefix = 'eqBand'+str(j+1)
                start=900+110*j+(op-22)*11
                change(start,op,prefix+'Enabled',1)
                change(start,op,prefix+'Gain',3 if (op+j)%2 else -3)
                change(start,op,prefix+'Freq',100*2**j)
                change(start+3300,op,prefix+'Enabled',0)
                change(start+3900,op,prefix+'Freq',1000)
                change(start+3900,op,prefix+'Gain',0)
                change(start+4600,op,prefix+'Enabled',1)
                change(start+4750,op,prefix+'Gain',-4)
                change(start+5500,op,prefix+'Enabled',0)
            change(3000,op,'eqBypass',1)
            change(3550,op,'eqBypass',0)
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
    for mode in ('full','motion','mix','cue','active'):
        run_case(lang, graph, defs, mode, out, duration)


def run_case(lang, graph, defs, mode, out, duration):
    print("CASE",mode,flush=True)
    stages = ['baseline','optimized'] + (['avxold','avx2'] if duration==12 else [])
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
                    args.update(out=0, cueOut=2, keyOut=16, cue=int(mode in ('cue','active')))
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
        Path('score.osc').write_bytes(packet(b'#bundle\0'+bytes(8)+nodes)+(controls(ids,mode,seconds) if mode!="full" else b"")+
            packet(b'#bundle\0'+struct.pack('>II',seconds,0)+osc('/c_set',0,0)))
        commands = {'scsynth':[lang.with_name('scsynth.exe'),'-i','8','-o','4','-z','64','-Z','256','-U',lang.parent/'plugins','-w','2048','-m','131072','-N',
                     'score.osc','input.wav','out.raw','48000','RAW','float'],
                    **{v:[Path(v+'.exe').resolve(),mode] for v in stages}}
        for n in range(1 if mode=="mix" else 6):
            row = dict(mode=mode,seconds=seconds, trial=n)
            order = list(commands)
            for name in order[n%len(order):]+order[:n%len(order)]:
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
                if name!="scsynth":
                    Path(name+".raw").write_bytes(Path("portable.raw").read_bytes())
            print(row,flush=True)
            results.append(row)
            a = np.fromfile('out.raw','<f4').reshape(-1,4)
            assert seconds*48000 <= len(a) <= seconds*48000+256
            a = a[48000:48000*seconds]
            assert np.isfinite(a).all() and np.abs(a[:,:2]).max(axis=0).min()>0.01
            if mode in ("cue","active"):
                assert np.abs(a[:,2:]).max(axis=0).min()>.01
            for name in stages:
                b=np.fromfile(name+'.raw','<f4').reshape(-1,4)[48000:]
                assert a.shape==b.shape and np.isfinite(b).all()
                if mode in ("cue","active"):
                    assert np.abs(b[:,2:]).max(axis=0).min()>.01
                    row[name+'_cue_peak']=float(np.max(np.abs(a[:,2:]-b[:,2:])))
                    row[name+'_cue_rms']=float(np.sqrt(np.mean((a[:,2:]-b[:,2:])**2)))
                row[name+'_peak']=float(np.max(np.abs(a-b)))
                row[name+'_rms']=float(np.sqrt(np.mean((a[:,:2]-b[:,:2])**2)))
                row[name+'_identical']=Path('baseline.raw').read_bytes()==Path(name+'.raw').read_bytes()
                if mode=='motion':
                    row[name+'_segments']=[float(np.max(np.abs(a[int((l-1)*48000):int((h-1)*48000),:2]-b[int((l-1)*48000):int((h-1)*48000),:2]))) for l,h in [(1,2),(2,5),(5,7),(7,8.5),(8.5,10.5),(10.5,12)]]
            for name in stages:
                reference=np.fromfile('baseline.raw','<f4')
                actual=np.fromfile(name+'.raw','<f4')
                diff=np.abs(reference-actual)
                assert np.isfinite(diff).all()
                row[name+'_delta']=float(diff.max())
                row[name+'_count']=int(np.count_nonzero(diff))
                if n==0 and not row[name+'_identical']:
                    index=int(diff.argmax())
                    print("DELTA",name,mode,index,reference[index],actual[index],row[name+'_delta'],row[name+'_count'],flush=True)
            print('MATRIX',json.dumps(row),flush=True)
        (out/(mode+'.json')).write_text(json.dumps(results,indent=2))

        if mode != 'mix':
            for stage in stages:
                for repeat in range(3):
                    data=subprocess.check_output([Path(stage+'_profile.exe').resolve(),mode],text=True)
                    info=data.splitlines()
                    total=float(info[0].split()[4])
                    costs=[0.0]*9
                    for line in info[1:]:
                        _,idx,k,calls,elapsed=line.split()
                        if int(k)>=0:
                            assert int(calls)==seconds*750
                            costs[int(k)]+=float(elapsed)
                    print('COST',json.dumps(dict(mode=mode,stage=stage,trial=repeat,total=total,costs=costs)),flush=True)

        assert all(row[k+'_identical'] for k in stages for row in results)
