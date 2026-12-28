// PV_UGens.cpp:1162. Source of each permuted target, refreshed only on a trigger.
distance = hslider("distance",0.16,0.01,0.8,0.001);
width = int(511*distance);
process(target,random) = int(lo+random*(hi-lo))
with {
    lo = max(0,target-width);
    hi = min(510,target+width);
};
