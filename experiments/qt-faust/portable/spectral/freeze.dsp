// PV_UGens.cpp:1104. Keep signed endpoints and 511 magnitudes per channel.
// The first complete frame is always acquired, even when hold is already on.
hold = checkbox("hold");
process(x) = (\(previous).(select2(hold,x,previous))) ~ @(512);
