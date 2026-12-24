// SPDX-License-Identifier: GPL-3.0-or-later
#define NOMINMAX
#include <windows.h>
#include <cstdio>
#include <xmmintrin.h>
#include "Graph.h"
#include "LiveAsio.h" // x64 ABI declarations taken from Driver.h at build time
using namespace graph;
Values settings;
Executor executor(settings);
Buffer pages[inputCount + outputCount]{};
int frames, phase;
std::atomic<int> issue{};
static void process(long page, long)
{
    _mm_setcsr(_mm_getcsr() | 0x8040);
    for (int offset=0; offset<frames;) {
        int n=std::min(64-phase,frames-offset);
        float *in[inputCount], *out[outputCount];
        for(int i=0;i<inputCount;++i)
            in[i]=static_cast<float*>(pages[i].page[page])+offset;
        for(int i=0;i<outputCount;++i)
            out[i]=static_cast<float*>(pages[inputCount+i].page[page])+offset;
        executor.process(in,out,outputCount,n);
        phase=(phase+n)%64;
        offset+=n;
    }
}
static long message(long kind,long value,void*,double*)
{
    if(kind==1) return value>=2 && value<=6;
    if(kind==2) return 2;
    if(kind>=3 && kind<=6) {issue=kind; return 1;}
    return 0;
}
int main(int argc,char **argv)
{
    if(argc!=2) return 1;
    frames=atoi(argv[1]);
    if(FAILED(CoInitialize(nullptr))) return 2;
    CLSID id;
    Asio *asio=nullptr;
    if(FAILED(CLSIDFromString(L"{A4D39126-78CB-4D89-9E0A-54494D4F5856}",&id))
       || FAILED(CoCreateInstance(id,nullptr,CLSCTX_INPROC_SERVER,id,(void**)&asio))) return 3;
    long ni,no,lo,hi,pref,step;
    double rate;
    if(!asio->init(GetDesktopWindow()) || asio->rate(&rate) || asio->channels(&ni,&no)
       || asio->buffers(&lo,&hi,&pref,&step)) return 4;
    fprintf(stderr,"ASIO %ld/%ld %.0f Hz preferred %ld need %d/%d %d\n",ni,no,rate,pref,inputCount,outputCount,frames);
    if(ni<inputCount || no<outputCount || rate!=48000 || pref!=frames) return 5;
    for(int i=0;i<inputCount+outputCount;++i)
        pages[i]={i<inputCount,i<inputCount?i:i-inputCount,{}};
    Callbacks cb{process,[](double){issue=7;},message,nullptr};
    if(asio->createBuffers(pages,inputCount+outputCount,frames,&cb)) return 6;
    for(auto &b:pages) {
        Info info{b.index,b.input};
        if(asio->channelInfo(&info) || info.type!=19) return 7;
    }
    if(asio->start()) return 8;
    puts("READY"); fflush(stdout);
    int op; char key[100]; float v;
    while(scanf("%d%99s%f",&op,key,&v)==3) {
        int index=Values::find(op,key);
        if(index<0) return 9;
        settings.at(index)=v;
    }
    asio->stop(); asio->disposeBuffers(); asio->Release(); CoUninitialize();
    return issue.load();
}
