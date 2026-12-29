// PV_UGens.cpp:850. Stream DC, the interior bins and Nyquist in that order.
import("stdfaust.lib");
teeth = hslider("teeth",38,3,80,1);
motion = hslider("motion",0,0,1,0.001);
opening = hslider("opening",0.46,0.15,0.9,0.001);
advance(x) = x-floor(x);
pos = (\(p).(select2(ba.time==0,advance(p+teeth/512.0),motion))) ~ _;
process(x) = select2(pos>opening,x,0.0);
