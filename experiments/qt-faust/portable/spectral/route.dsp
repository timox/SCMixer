// PV_BinScramble: wipe can change without generating a new permutation.
wipe = hslider("wipe",0.9,0.1,1,0.001);
process(i,target,source) = select2(i<int(511*wipe),target,source);
