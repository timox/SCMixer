// PV_UGens.cpp:295. SC compares to the already filtered bin at the left,
// except at DC and Nyquist where the original neighbour is used.
import("stdfaust.lib");
threshold = hslider("threshold",0.16,0.01,1.0,0.001);
process(x,right) = (\(prev).(choose(prev))) ~ _
with {
    left(prev) = select2((ba.time==1)|(ba.time==512),abs(prev),abs(x'));
    choose(prev) = select2((abs(x)>=threshold)&(abs(x)>=left(prev))&(abs(x)>=abs(right)),0.0,x);
};
