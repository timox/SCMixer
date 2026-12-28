import("stdfaust.lib");
sc = library("sc.lib");
drive = hslider("drive",16,1,40,0.01);
level = hslider("niveau",0.42,0,0.8,0.001);
channel(x) = sc.ntanh(sc.leakdc(x * sc.kr2ar(drive),0.995)) * sc.kr2ar(sc.lag_kr(level,0.02));
process = channel,channel;
