// SuperCollider 3.14 class method arguments. Function groups refer to these methods by identifier.
const FILTER_ARGS = 'in freq rq mul add';
const PASS_ARGS = 'in freq mul add';
const SHELF_ARGS = 'in freq rs db mul add';
const SIGNATURES = {
  'TempoClock.new': 'tempo beats seconds queueSize',
  'Decay2.kr': 'in attackTime decayTime mul add',
  'FFT.new': 'buffer in hop wintype active winsize',
  'LocalBuf.new': 'numFrames numChannels',
  'BeatTrack.kr': 'chain lock',
  'Onsets.kr': 'chain threshold odftype relaxtime floor mingap medianspan whtype rawodf',
  'Timer.kr': 'trig',
  // Méthodes d’instance : le receveur figure dans la fiche, hors des arguments de la signature.
  'AbstractFunction.dbamp': '',
  'AbstractFunction.softclip': '',
  'AbstractFunction.tanh': '',
  'AbstractFunction.abs': '',
  'AbstractFunction.reciprocal': '',
  'AbstractFunction.sqrt': '',
  'AbstractFunction.sinh': '',
  'AbstractFunction.cosh': '',
  'AbstractFunction.tan': '',
  'AbstractFunction.sin': '',
  'AbstractFunction.cos': '',
  'AbstractFunction.neg': '',
  'AbstractFunction.squared': '',
  'AbstractFunction.log': '',
  'AbstractFunction.*': 'function adverb',
  'AbstractFunction.sign': '',
  'SimpleNumber.series': 'second last',
  'Object.asArray': '',
  'Collection.size': '',
  'Collection.mean': '',
  'AbstractFunction.min': 'function adverb',
  'AbstractFunction.max': 'function adverb',
  'AbstractFunction.pow': 'function adverb',
  'UGen.clip': 'lo hi',
  'UGen.madd': 'mul add',
  'AbstractFunction.ring1': 'function adverb',
  'AbstractFunction.round': 'function adverb',
  'SimpleNumber.pow': 'aNumber adverb',
  'UGen.linlin': 'inMin inMax outMin outMax clip',
  'UGen.linexp': 'inMin inMax outMin outMax clip',
  'UGen.lincurve': 'inMin inMax outMin outMax curve clip',
  'NamedControl.kr': 'name values lags fixedLag spec',
  'DC.ar': 'in',
  'Impulse.kr': 'freq phase mul add',
  'A2K.kr': 'in',
  'RunningSum.kr': 'in numsamp',
  'PulseCount.kr': 'trig reset',
  'Delay1.ar': 'in mul add',
  'RunningSum.ar': 'in numsamp',
  'Peak.kr': 'in trig',
  'Sanitize.ar': 'in replace',
  'LeakDC.ar': 'in coef mul add',
  'SampleDur.ir': '',
  'SampleRate.ir': '',
  'Balance2.ar': 'left right pos level',
  'Amplitude.ar': 'in attackTime releaseTime mul add',
  'BAllPass.ar': FILTER_ARGS,
  'BBandStop.ar': 'in freq bw mul add',
  'BHiPass.ar': FILTER_ARGS,
  'BHiPass4.ar': FILTER_ARGS,
  'BHiShelf.ar': SHELF_ARGS,
  'BLowPass.ar': FILTER_ARGS,
  'BLowPass4.ar': FILTER_ARGS,
  'BLowShelf.ar': SHELF_ARGS,
  'BPeakEQ.ar': 'in freq rq db mul add',
  'BPF.ar': FILTER_ARGS,
  'BufRateScale.kr': 'bufnum',
  'BufWr.ar': 'inputArray bufnum phase loop',
  'Clip.ar': 'in lo hi',
  'CheckBadValues.ar': 'in id post',
  'Clip.kr': 'in lo hi',
  'Compander.ar': 'in control thresh slopeBelow slopeAbove clampTime relaxTime mul add',
  'Delay2.ar': 'in mul add x1 x2',
  'CombL.ar': 'in maxdelaytime delaytime decaytime mul add',
  'DelayC.ar': 'in maxdelaytime delaytime mul add',
  'DelayN.ar': 'in maxdelaytime delaytime mul add',
  'FreeVerb.ar': 'in mix room damp mul add',
  'FreqShift.ar': 'in freq phase mul add',
  'LagUD.ar': 'in lagTimeU lagTimeD mul add',
  'LagUD.kr': 'in lagTimeU lagTimeD mul add',
  'Resonz.ar': 'in freq bwr mul add',
  'DiskOut.ar': 'bufnum channelsArray',
  'HPF.ar': PASS_ARGS,
  'InFeedback.ar': 'bus numChannels',
  'In.ar': 'bus numChannels',
  'Lag.kr': 'in lagTime mul add',
  'Limiter.ar': 'in level dur',
  'LPF.ar': PASS_ARGS,
  'Mix.new': 'array',
  'MixetteFaustRMS.ar': 'left right thresholdDb slopeBelow slopeAbove attackMs releaseMs',
  'MoogFF.ar': 'in freq gain reset mul add',
  'Out.ar': 'bus channelsArray',
  'Pan2.ar': 'in pos level',
  'Phasor.ar': 'trig rate start end resetPos',
  'PinkNoise.ar': 'mul add',
  'PitchShift.ar': 'in windowSize pitchRatio pitchDispersion timeDispersion mul add',
  'ReplaceOut.ar': 'bus channelsArray',
  'ReplaceOut.kr': 'bus channelsArray',
  'RHPF.ar': FILTER_ARGS,
  'RLPF.ar': FILTER_ARGS,
  'Select.ar': 'which array',
  'Select.kr': 'which array',
  'SendPeakRMS.kr': 'sig replyRate peakLag cmdName replyID',
  'SendReply.kr': 'trig cmdName values replyID',
  'SinOsc.ar': 'freq phase mul add',
  'SOS.ar': 'in a0 a1 a2 b1 b2 mul add',
  'SoundIn.ar': 'bus mul add',
  'Splay.ar': 'inArray spread level center levelComp',
  'VarLag.kr': 'in time curvature warp start mul add',
  'VDiskIn.ar': 'numChannels bufnum rate loop sendID',
  'VSTPlugin.ar': 'input numOut bypass params id info blockSize',
  'XFade2.ar': 'inA inB pan level',
};

export function dspCallArguments(callee) {
  return Object.hasOwn(SIGNATURES, callee) ? SIGNATURES[callee].split(' ').filter(Boolean) : null;
}

export function catalogCalls(functions) {
  const calls = new Map();
  for (const { name, callNames, width } of functions) {
    const declared =
      callNames ||
      (Object.hasOwn(SIGNATURES, name) || /^[A-Za-z][A-Za-z0-9_]*\.(?:ar|kr|ir|new)$/.test(name) ? [name] : []);
    for (const callee of declared) {
      const signature = dspCallArguments(callee);
      if (!signature) throw new Error(`Signature DSP inconnue : ${callee}`);
      const doc = callee === 'MixetteFaustRMS.ar' ? null : callee.split('.')[0];
      calls.set(`${callee}/${width || ''}`, {
        name: callee,
        arguments: signature,
        doc,
        ...(width ? { width } : {}),
      });
    }
  }
  return [...calls.values()];
}
