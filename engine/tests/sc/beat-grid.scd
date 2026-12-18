// Pulsations synthétiques dans le temps audio, sans attendre dix minutes.
(
var check = { |ok,msg| if(ok.not) { Error(msg).throw } };
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var pulses = List.new, clockState;
(root +/+ "sc" +/+ "beat.scd").load;
try {
  [75, 96, 123.45, 160].do { |bpm|
    var rate = bpm / 60, period = 1 / rate, state = (), result;
    check.(~mxBeatAttack.(state, 8, rate).isNil, "verrouillage sur la première attaque");
    16.do { |i|
      // Contretemps une fois sur deux.
      if(i.even) {
        ~mxBeatAttack.(state, period * 0.5, rate);
        result = ~mxBeatAttack.(state, period * 0.5, rate);
      } {
        result = ~mxBeatAttack.(state, period, rate);
      };
    };
    check.((result - rate).abs < 0.0001, "tempo syncopé");
    check.((state[\confidence] >= 50) and: { state[\confidence] <= 90 }, "confiance trompeuse");
  };
  [-6,0,6].do { |slope|
    var state = (anchor:0, fixedRate:2);
    1201.do { |i|
      var mark = i * (500 + (slope / 120));
      ~mxBeatDrift.(state,mark);
      if(i<20) { check.(state[\drift].isNil,"dérive prématurée") };
      if(i<1200) { ~mxBeatDrift.(state,mark+250) };
    };
    check.((state[\drift] - slope).abs < 0.01,"dérive sur dix minutes");
    check.(state[\errors].size <= 121,"historique non borné");
  };
  clockState = (mode:\audio, sending:true, midiDelay: -0.015,
    midi:(midiClock:{ pulses.add(thisThread.beats) }));
  thisThread.seconds = Main.elapsedTime;
  ~mxBeat = clockState;
  ~mxBeatClock.(clockState, 2, Main.elapsedTime + 0.1);
  SystemClock.sched(1.3, {
    ~mxBeatStop.();
    try {
      check.(pulses.size >= 24,"impulsions absentes");
      pulses.do { |beat|
        var slot = (beat + 0.03) * 24;
        check.((slot - slot.round).abs < 0.0001,"phase MIDI compensée");
      };
      "MX-TEST-OK".postln; 0.exit;
    } { |err| err.reportError; 1.exit };
    nil
  });
} { |err| err.reportError; 1.exit };
)
