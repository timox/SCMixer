// PV_UGens.cpp:333 (SC 3.13). One FAUST sample per interior bin.
// Brume permits radii up to 70 + 12. The adapter supplies the zero margins.
width = int(hslider("radius", 1, 0, 82, 1));
// Prefix differences in double precision. Reset the accumulator before each frame.
// Zero-padding keeps the original fixed divisor at both boundaries.
process(x) = ((acc@(82-width)) - (acc@(83+width))) / (2*width+1)
with { acc = x : + ~ _; };
