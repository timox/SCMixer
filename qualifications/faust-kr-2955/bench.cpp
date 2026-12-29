#include <cstdio>
#include <cstdlib>
#include <string>
#include <faust/dsp/dsp.h>
#include <faust/gui/MapUI.h>
#include <faust/gui/meta.h>
#include <faust/dsp/dsp-bench.h>
#include HEADER
int main(int argc,char **argv){
 if(argc<3)return 2;
 auto *d=new CLASS;
 bool random=std::atoi(argv[1]);
 measure_dsp_real<float> m(d,64,50000,false,random);
 MapUI ui;d->buildUserInterface(&ui);
 for(int i=2;i<argc;i++){
  std::string kv(argv[i]);auto at=kv.find('=');if(at==std::string::npos)return 3;
  auto *_=ui.getParamZone(kv.substr(0,at));if(!_)return 4;*_=std::stof(kv.substr(at+1));
 }
 m.openMeasure();m.computeAll();m.closeMeasure();
 m.openMeasure();m.computeAll();m.closeMeasure();
 auto stats=m.getStats();
 std::printf("%.9g %.9g %zu\n",stats.first,stats.second,sizeof(CLASS));
}
