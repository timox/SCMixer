// PV_UGens.cpp:368, interpolation off. Accumulate positions in float.
// Positive stretch makes all collisions contiguous. Emit the running sum
// for each destination. The final store to that address wins.
import("stdfaust.lib");
stretch = hslider("stretch",1,0.35,3,0.001);
offset = hslider("offset",0,0,28,0.001);
position = (\(p).(select2(ba.time==0,p+stretch,offset))) ~ _;
dest = int(position+0.5);
acc(x) = (\(prev).(x+select2(dest==dest',0.0,prev))) ~ _;
process(re,im) = dest,acc(re),acc(im);
