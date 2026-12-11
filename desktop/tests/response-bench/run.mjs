import {execFile} from 'node:child_process';
import dgram from 'node:dgram';
import {once} from 'node:events';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import {promisify} from 'node:util';
import {startHarness} from '../../../engine/tests/helpers/api-harness.js';
import {defaultLangFactory} from '../../../engine/src/runtime/engine-process.js';
import {decodeOsc} from '../../../engine/src/runtime/osc-listener.js';
import {createImpulseRenderer} from '../../../engine/src/runtime/impulse-render.js';

const qmlTest = process.argv[2];
if (!qmlTest) throw Error('Indiquer le chemin de tst_qml.exe');
const here = path.dirname(fileURLToPath(import.meta.url));
const sc = path.resolve(here,'../../../engine/sc').replaceAll('\\','/');
const udp = dgram.createSocket('udp4');
const reserve = dgram.createSocket('udp4');
async function bind(socket) {
    socket.bind(0,'127.0.0.1');
    await once(socket,'listening');
    return socket.address().port;
}
const resultPort = await bind(udp), langPort = await bind(reserve);
reserve.close();
let lang, h;
try {
    h = await startHarness({engineOptions:{impulseRenderer:createImpulseRenderer()}});
    const source = await h.call('POST','/api/sources',{name:'Mesure Qt',firstChannel:1,width:1});
    if (source.status >= 300) throw Error(JSON.stringify(source.body));
    const id = source.body.id;
    lang = await defaultLangFactory({includePaths:[sc+'/plugins'],langPort});
    // Seule la réponse OSC de la topologie est simulée. La construction du Score,
    // les SynthDefs et le scsynth hors temps réel sont ceux du moteur.
    await lang.interpret(String.raw`(
        var addr = NetAddr.localAddr, output, input, mix;
        "${sc}/graph.scd".load;
        ~mxServer = Server(\previewBench, addr);
        ~mxOutputGroup = Group.basicNew(~mxServer, 10);
        output = Synth.basicNew(\mx_output_base, ~mxServer, 11);
        input = Synth.basicNew(\mx_in_1, ~mxServer, 21);
        mix = Synth.basicNew(\mx_mix_1, ~mxServer, 22);
        ~mxOutputs = (master:(nodes:(base:output)));
        ~mxSources = Dictionary.new;
        ~mxSources[${JSON.stringify(id)}] = (group:Group.basicNew(~mxServer,20),width:1,order:[\input,\mix],nodes:(input:input,mix:mix));
        (~mxBuildSourceDefs.(1).select { |d| [\mx_in_1,\mx_mix_1].includes(d.name) }
            ++ [~mxOutputDef.(\mx_output_base)]).do { |d| SynthDescLib.global.add(d.asSynthDesc) };
        OSCFunc({ |msg,time,sender|
            if(msg[1] == 10) {
                sender.sendMsg('/g_queryTree.reply',1,10,1,11,-1,'mx_output_base',0)
            } {
                sender.sendMsg('/g_queryTree.reply',1,20,2,21,-1,'mx_in_1',0,22,-1,'mx_mix_1',0)
            }
        }, '/g_queryTree',addr);
        1
    )`);
    const diagnostic = h.engine.diagnostic.bind(h.engine);
    h.engine.diagnostic = async code => {
        if (!code.includes('/response-score.scd')) return diagnostic(code);
        const reply = once(udp,'message',{signal:AbortSignal.timeout(7000)});
        const task = lang.interpret(`Routine({try {NetAddr("127.0.0.1",${resultPort}).sendMsg('/result',${code})} {|e| NetAddr("127.0.0.1",${resultPort}).sendMsg('/error',e.asString)}}).play(SystemClock); 1`);
        const [[packet]] = await Promise.all([reply,task]);
        const {address,args} = decodeOsc(packet);
        if (address !== '/result') throw Error(String(args[0]));
        return args[0];
    };
    const previews = [];
    const handle = h.api.app.handle.bind(h.api.app);
    h.api.app.handle = (req,res,next) => {
        const url = req.url;
        if (url.endsWith('/response/preview')) {
            const begin = performance.now();
            res.once('finish',() => {
                previews.push(url);
                console.log('HTTP',url,res.statusCode,(performance.now()-begin).toFixed(1),'ms');
            });
        }
        return handle(req,res,next);
    };
    const env = {...process.env,SCMIXER_RESPONSE_BENCH_URL:h.base,SCMIXER_RESPONSE_BENCH_SOURCE:id,
        QT_QPA_PLATFORM:'offscreen',QT_QUICK_BACKEND:'software',QT_QUICK_CONTROLS_STYLE:'Basic'};
    if (process.platform === 'win32') env.QT_QPA_FONTDIR ??= path.join(process.env.SystemRoot,'Fonts');
    const report = path.join(os.tmpdir(),`scmixer-response-qt-${process.pid}.txt`);
    try {
        await promisify(execFile)(qmlTest,['-input',here,'-o',report+',txt'],{env,windowsHide:true,timeout:60000});
        assert.equal(previews.filter(url => url.includes('/outputs/master/')).length,5);
        assert.equal(previews.filter(url => url.includes('/sources/')).length,5);
    } finally {
        const log = await fs.readFile(report,'utf8');
        process.stdout.write(log);
        await fs.unlink(report);
    }
} catch (error) {
    if (error.stdout) process.stderr.write(error.stdout);
    throw error;
} finally {
    if (lang) await lang.quit();
    if (h) await h.close();
    udp.close();
}
