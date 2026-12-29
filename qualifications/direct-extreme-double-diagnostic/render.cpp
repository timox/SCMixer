#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <string>
#include <fstream>
#include <algorithm>
#include <memory>
#include <faust/dsp/dsp.h>
#include <faust/gui/MapUI.h>
#include <faust/gui/meta.h>
#include HEADER
struct Event { long at; std::string label; double val; };
int main(int argc, char **argv){
 if(argc!=8) return 2;
 const int rate=std::atoi(argv[1]); const long n=std::atol(argv[2]);
 std::unique_ptr<CLASS> d(new CLASS); d->init(rate);
 MapUI ui; d->buildUserInterface(&ui);
 const int ni=d->getNumInputs(), no=d->getNumOutputs();
 std::vector<double> in(ni*n), out(no*n);
 if(ni){std::ifstream f(argv[3],std::ios::binary);if(!f.read((char*)in.data(),ni*n*sizeof(double))) return 3;}
 std::ifstream ev(argv[4]); std::vector<Event> events; Event e;
 while(ev>>e.at>>e.label>>e.val){if(e.at<0||e.at>=n||(events.size()&&e.at<events.back().at))return 4;events.push_back(e);}
 if(!ev.eof())return 5;
 const bool split=std::atoi(argv[6]); const std::string level=argv[7];
 long i=0; size_t k=0;
 std::vector<double*> ip(ni),op(no);
 while(i<n){
  while(k<events.size()&&events[k].at==i){
   const auto& x=events[k++]; auto *z=ui.getParamZone(x.label);
   if(!z){if(level=="strict") {std::fprintf(stderr,"unknown %s\n",x.label.c_str());return 6;}}
   else *z=x.val;
  }
  long end=i-i%64+64;
  if(split){for(int q:{17,18,47,64}){long p=i-i%64+q;if(p>i){end=p;break;}}}
  if(k<events.size()) end=std::min(end,events[k].at);
  end=std::min(end,n);
  if(end<=i)return 7;
  for(int c=0;c<ni;c++)ip[c]=in.data()+c*n+i;
  for(int c=0;c<no;c++)op[c]=out.data()+c*n+i;
  d->compute(int(end-i),ip.data(),op.data());i=end;
 }
 std::ofstream f(argv[5],std::ios::binary); f.write((char*)out.data(),out.size()*sizeof(double)); return f?0:8;
}
