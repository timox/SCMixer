// One clock tick per 64 audio samples. The step size already includes the block length.
import("stdfaust.lib");
sc = library("sc.lib");
bpm = hslider("bpm",140,60,220,0.01);
sync = hslider("sync",1,0,1,0.01);
// Four physical macros, names and admissible ranges in reference/<effect>.json.
a = hslider("a",40,0,80,0.001);
b = hslider("b",2,0,28,0.001);
c = hslider("c",4,0,21,0.001);
d = hslider("d",1.5,0,10,0.001);
mode = int(nentry("mode",0,0,5,1));
hb = hslider("hostBpm",0,0,1000,0.01);
hp = hslider("hostPhase",0,0,1,0.00001);
pos = hslider("hostPositioned",0,0,1,1);
autoSync = (sync >= 0.5) & (hb>0);
tempo = min(300,max(40,select2(autoSync,bpm,hb)));
rate = sc.fmul(64.0/float(ma.SR),tempo)/240.0;
free = sc.phasor_a(0.0, rate, 0.0, 1.0, 0.0, 1);
phase = select2(autoSync & (pos>=1),free,hp);
rnd(x) = floor(x+0.5);
frac(x) = x-floor(x);
wave = sin(sc.fmul(phase,rnd(c)) * 6.2831854820251465);
// 23 Brume
radius = rnd(b + a * pow((wave+1.0)*0.5,d));
// 19 Banquise
hold = frac(phase*rnd(a)+d) > 1-b;
// 22 Peigne
motion = frac(phase*rnd(c));
// 21 Portail
ratio = min(3.0,max(0.35,a+wave*d));
// 24 Silhouette
shift = sc.select(4, frac(phase*rnd(b))*4, (0.0,c,2.0,c*0.5));
// 20 Eclats. Latch transitions until the FFT tick in the adapter.
step = floor(phase*rnd(a));
pulse = abs(sc.hpz1(step))>0;
pick(p,q,r,s,t,u) = sc.select(6,mode,(p,q,r,s,t,u));
process = pick(radius,rnd(c),rnd(d),0,rnd(d),rnd(d)),
          pick(0,hold,rnd(a),ratio,a,pulse),
          pick(0,0,motion,b,shift,b),
          pick(0,0,b,0,0,c);
