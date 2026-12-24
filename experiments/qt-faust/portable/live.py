"""Ephemeral Windows runner only. Compare one portable graph and its scsynth SynthDefs."""
import ctypes as ct
import hashlib
import json
import os
from pathlib import Path
import socket
import sys
import struct
import subprocess as sp
import time
import urllib.request
from websockets.sync.client import connect
from bench import osc, controls

src = Path(__file__).parent
endpoint = 'ws://127.0.0.1:52525/api/v1/ws'
protocol = ['vasio.api.v1']


def state():
    with urllib.request.urlopen('http://127.0.0.1:52525/api/v1/state', timeout=5) as r:
        return json.load(r)


def command(name, **args):
    with connect(endpoint, subprotocols=protocol, proxy=None) as ws:
        req = dict(id='test', command=name)
        if args:
            req['payload'] = args
        ws.send(json.dumps(req))
        for _ in range(500):
            msg = json.loads(ws.recv(timeout=6))
            if msg.get('id') == 'test':
                if not msg.get('success'):
                    raise RuntimeError(msg)
                return
        raise RuntimeError(name)


def configure(n, pid=None, channels=0):
    routes = [dict(id='feed'+str(k), sourceEndpointId='test-signal:source',
                   destinationEndpointId=f'virtual:TimoxVasio:{pid}:input:{k+1}', gainDb=-12-0.5*k, mute=False)
              for k in range(channels)]
    # Timox exposes meters and the recording tap only on routed ports.
    # A muted return makes each Master output observable with zero feedback.
    for ch in (1,2) if pid else ():
        routes.append(dict(id='observe'+str(ch),sourceEndpointId=f'virtual:TimoxVasio:{pid}:output:{ch}',
                           destinationEndpointId=f'virtual:TimoxVasio:{pid}:input:{ch}',gainDb=-60,mute=True))
    command('configuration.apply', physicalDriverId=None, clockSource={'kind':'software'},
            sampleRate=48000, bufferFrames=n, defaultClientChannels=dict(inputs=16, outputs=16), routes=routes)
    if state()['engine']['state'] != 'running':
        command('engine.start')
    if pid:
        command('audio.testSignal.start')


def client(pid, frames):
    s = state()
    a = next(c['activity'] for d in s['virtualDrivers'] for c in d['clients'] if c['pid']==pid)
    assert a['requestedBufferFrames']==frames and s['engine']['bufferFrames']==frames, (a,s['engine'])
    assert a['requestedSampleRate']==48000 and a['stable'] and a['state']=='running', a
    return a, s


def analyse(path, frames):
    import numpy as np
    raw=path.read_bytes()
    start=raw.index(b'data',32,128)+8
    audio=np.frombuffer(raw[start:],'<f4').reshape(-1,2)
    assert np.isfinite(audio).all() and len(audio)>48000*8 and np.abs(audio).max()>.0001
    silent=np.all(audio==0,axis=1)
    edges=np.diff(np.r_[0,silent,0].astype(int))
    starts=np.where(edges==1)[0]
    lengths=np.where(edges==-1)[0]-starts
    gaps=[(int(i),int(n)) for i,n in zip(starts,lengths) if n>=frames]
    return dict(samples=len(audio),peak=float(np.abs(audio).max()),gaps=len(gaps),
                zeroFrames=sum(n for i,n in gaps),longest=max([n for i,n in gaps] or [0]),
                firstGaps=gaps[:12],captureOverruns=state()['recording']['overrunCount'])


def cpu(proc):
    v=[ct.c_ulonglong() for _ in range(4)]
    if not ct.windll.kernel32.GetProcessTimes(ct.c_void_p(int(proc._handle)), *map(ct.byref,v)):
        raise OSError('GetProcessTimes')
    return (v[2].value+v[3].value)/1e7


def build(graph, tools, out):
    work = Path('win-bench/portable').resolve()
    lang = Path(tools['sclang']).resolve()
    defs = work/'reference'
    defs.mkdir()
    script = (work/'portable.scd').read_text(encoding='utf8')
    script = script.replace('mxPortable: true, mxOfflineResponse: true','mxPortable: false, mxOfflineResponse: true')
    script = script.replace((work/'build/synthdefs').as_posix(),defs.as_posix())
    assert defs.as_posix() in script and 'mxPortable: false' in script
    sc = work/'reference.scd'
    sc.write_text(script, encoding='utf8')
    sp.run([lang,'-D',sc], cwd=lang.parent,check=True,timeout=90)
    header = (src/'Driver.h').read_text(encoding='utf8')
    (out/'LiveAsio.h').write_text(header[header.index('struct Asio :'):header.index('struct Driver')])
    sp.run(['g++','-std=c++17','-O3','-ffp-contract=off','-mfma','-D_USE_MATH_DEFINES','-I',out,
            '-I',src,'-I',tools['include'],src/'Live.cpp','-lole32','-o','Live.exe'],check=True)
    return lang.with_name('scsynth.exe'), defs


# The reference score uses the exact bus layout, gains, channel pairs and
# node order of these three exports. Reject any other wiring before playback.
FIXTURES = {
    "b37612dc5d760785811ee508d8b2551c133a2b0629526da83a217f180fab53f0": "DJ",
    "259c9c94ed64b7888463517018e69a0c91c691369b04c37b9939d785e3436a98": "filters",
    "389a7da50c31e7dd560cc9a6beeee55e5b2a8306df4ea68eb20f71bca899e498": "Mix3",
}


def score(graph):
    digest = hashlib.sha256(json.dumps(graph,sort_keys=True).encode()).hexdigest()
    if digest not in FIXTURES:
        raise ValueError("ASIO benchmark requires the original DJ, filters or Mix3 fixture")

    lanes = graph['lanes']
    ns = len(lanes)-2
    nodes, changes, ids = [], {}, {}
    idx = -1
    assert [l['kind'] for l in lanes]==['source']*ns+['output']*2
    for i,lane in enumerate(lanes):
        bus=4+2*i if i<ns else 2*(i-ns)
        for op in lane['ops']:
            idx+=1
            if 'def' not in op or op.get('bypass'):
                continue
            args = dict(op['args'])
            if i<ns:
                args.update(bus=bus)
                if op['kind']=='mix':
                    args.update(out=0,cueOut=2,keyOut=4+2*ns+2,cue=0)
            else:
                args.update(out=bus,**{'in':bus})
            ids[idx]=1000+idx
            nodes.append(osc('/s_new','d'+str(op['def']),ids[idx],1,0,
                             *[x for k,v in args.items() for x in (k,float(v))]))
            for c in op.get('controls',[]):
                key=c['control']
                if key.startswith('mxVar') and 'min' in c and 'max' in c:
                    for tick in range(20+idx*3,8800,79):
                        t=((tick*13+idx*7)%89)/89
                        value=c['min']+(.15+.7*t)*(c['max']-c['min'])
                        changes.setdefault(tick,[]).append((idx,key,float(value)))
    if ns==4:
        changes={}
        controls(ids)
        for line in Path('changes.txt').read_text().splitlines():
            tick,op,key,value=line.split()
            changes.setdefault(int(tick),[]).append((int(op),key,float(value)))
    assert changes
    return ns*2,nodes,ids,changes


def send(sock, *items):
    sock.send(b'#bundle\0'+struct.pack('>Q',1)+b''.join(items))


def sync(sock, check):
    send(sock,osc('/sync',check))
    for _ in range(15):
        msg=sock.recv(65535)
        if msg.startswith(b'/fail'):
            raise RuntimeError(msg[:160])
        if msg.startswith(b'/synced') and msg.endswith(struct.pack('>i',check)):
            return
    raise RuntimeError('No synced response')


def trial(exe,defs,plan,frames,sc,rep):
    inputs,nodes,ids,changes=plan
    proc=None
    sock=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
    sock.settimeout(4)
    sock.connect(('127.0.0.1',57119))
    print('START',frames,sc,rep,flush=True)
    try:
        if sc:
            proc=sp.Popen([exe,'-u','57119','-B','127.0.0.1','-H','ASIO : TimoxVasio','-i',str(inputs),
                '-o','4','-z','64','-Z',str(frames),'-S','48000','-U',exe.parent/'plugins','-w','2048','-m','131072'],
                env=dict(os.environ,SC_SYNTHDEF_PATH=str(defs)))
            time.sleep(2)
            sync(sock,1)
            for msg in nodes:
                send(sock,msg)
            sync(sock,2)
        else:
            proc=sp.Popen([Path('Live.exe').resolve(),str(frames)],stdin=sp.PIPE,stdout=sp.PIPE)
            assert proc.stdout.readline().strip()==b'READY',proc.wait()
        time.sleep(0.7)
        a,s=client(proc.pid,frames)
        print("OPEN",s["engine"]["version"],s["engine"]["clockSource"],s["engine"]["bufferFrames"],a["requestedBufferFrames"],flush=True)
        configure(frames,proc.pid,inputs)
        time.sleep(1.5)
        for mode in ('fixed','motion'):
            command('performance.measurements.set',enabled=False)
            command('performance.measurements.set',enabled=True)
            a,s=client(proc.pid,frames)
            path=Path(f"record-{proc.pid}-{frames}-{rep}-{mode}.wav").resolve()
            prefix=f'virtual:TimoxVasio:{proc.pid}:output:'
            command('audio.recording.start',leftEndpointId=prefix+'1',rightEndpointId=prefix+'2',filePath=str(path))
            t0=time.perf_counter()
            c0=cpu(proc)
            count=0
            if mode=='motion':
                for tick,items in sorted(changes.items()):
                    time.sleep(max(0,t0+tick/750-time.perf_counter()))
                    if sc:
                        send(sock,*(osc('/n_set',ids[i],k,v) for i,k,v in items))
                    else:
                        proc.stdin.write(''.join(f'{i} {k} {v}\n' for i,k,v in items).encode())
                        proc.stdin.flush()
                    count+=len(items)
            time.sleep(max(0,t0+12-time.perf_counter()))
            elapsed=time.perf_counter()-t0
            spent=cpu(proc)-c0
            command('audio.recording.stop')
            b,s=client(proc.pid,frames)
            if sc:
                sync(sock,3)
            window=s['performanceMeasurements']['window'] or {}
            perf=next((x for x in window.get('clients',[]) if x['processId']==proc.pid),{})
            row=dict(frames=frames,rep=rep,engine='scsynth' if sc else 'SIMD',mode=mode,seconds=elapsed,
                     capture=analyse(path,frames),cpu=spent,commands=count,perf=perf,before=a["syncTurns"],after=b["syncTurns"],health=s['bufferHealth'],
                     **{k:b[k]-a[k] for k in ['callbackCount','successfulExchangeCount','exchangedFrames']})
            print('LIVE',json.dumps(row),flush=True)
            assert row['callbackCount'],row
    finally:
        failed = sys.exc_info()[0] is not None
        try:
            if proc:
                shutdown(proc,sock,sc)
        except Exception as error:
            if not failed:
                raise
            print('Cleanup after failed trial:',repr(error),flush=True)
        finally:
            sock.close()
            time.sleep(.8)


def shutdown(proc,sock,sc):
    if proc.poll() is None:
        try:
            if sc:
                # Free nodes while the driver still delivers callbacks, then
                # issue /quit as an immediate standalone message.
                sock.send(osc('/g_freeAll',0)[4:])
                sync(sock,4)
                time.sleep(.25)
                sock.send(osc('/quit')[4:])
            else:
                proc.stdin.close()
        finally:
            try:
                proc.wait(timeout=4)
            except sp.TimeoutExpired:
                proc.kill()
                proc.wait()
    print('EXIT',proc.returncode,flush=True)
    if proc.returncode:
        raise RuntimeError(f'ASIO trial invalidated (exit {proc.returncode})')


def idle(exe,defs,inputs):
    # Control run without any active DSP, same ASIO device.
    for opts in (['-D','0'],['-U',exe.parent/'plugins']):
        proc=sp.Popen([exe,'-u','57119','-B','127.0.0.1','-H','ASIO : TimoxVasio','-i',str(inputs),
                       '-o','4','-z','64','-Z','64','-S','48000',*opts],env=dict(os.environ,SC_SYNTHDEF_PATH=str(defs)))
        try:
            time.sleep(2)
            with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
                sock.settimeout(4)
                sock.connect(('127.0.0.1',57119))
                sync(sock,1)
                sock.send(osc('/quit')[4:])
                print('IDLE',opts,proc.wait(timeout=6),flush=True)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
        time.sleep(1)


def run(graph,tools,out):
    plan=score(graph)
    exe,defs=build(graph,tools,out)
    print('PLAN',plan[0],len(plan[1]),sum(map(len,plan[3].values())),flush=True)
    configure(64)
    idle(exe,defs,plan[0])
    for n in [64,32,128]:
        configure(n)
        for rep in range(2):
            for sc in ([False,True] if rep==0 else [True,False]):
                trial(exe,defs,plan,n,sc,rep)
                configure(n)
