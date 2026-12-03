// Analyseur tiers d'octave à la demande, lecture seule du bus matériel Master.
~mxAnaRunning = false;
~mxAnaStart = { |bands|
  if(~mxAnaRunning) { "refused|ANALYZER_ACTIVE" } {
    if(bands.size != 31) { "refused|INVALID_BANDS" } {
      if(~mxAnaGroup.isNil) { ~mxAnaGroup = Group.after(~mxOutputGroup) };
      SynthDef(\mx_analyzer, { |out = 0|
        var stereo = In.ar(out, 2);
        var signals = [stereo[0], stereo[1], (stereo[0] + stereo[1]) * 0.5, (stereo[0] - stereo[1]) * 0.5];
        var values = signals.collect { |signal|
          bands.collect { |hz|
            var filtered = BPF.ar(BPF.ar(signal, hz, 0.2316), hz, 0.2316);
            A2K.kr(LPF.ar(filtered.squared, 8).max(0).sqrt)
          }
        }.flatten;
        SendReply.kr(Impulse.kr(15), '/mx/spectrum', values);
      }).add;
      s.sync;
      ~mxAnaSynth = Synth(\mx_analyzer, [\out, 0], ~mxAnaGroup);
      ~mxAnaRunning = true;
      "running"
    }
  }
};
~mxAnaStop = {
  if(~mxAnaRunning.not) { "refused|NOT_ACTIVE" } {
    ~mxAnaSynth.free; ~mxAnaSynth = nil; ~mxAnaRunning = false; "stopped"
  }
};
