// The graphics card through OpenCL. Eight tasks, each with the same answer as on the processor, and how fast data gets there and back.
#define CL_TARGET_OPENCL_VERSION 120
#include <CL/cl.h>
#include "base.h"

static void must(cl_int e,const char* what) { if(e!=CL_SUCCESS){ fprintf(stderr,"The graphics card refused %s (OpenCL error %d).\n",what,e); exit(3); } }
struct Card {
    cl_device_id device=nullptr; cl_context room=nullptr; cl_command_queue queue=nullptr; cl_program program=nullptr;
    Card() {
        cl_uint n=0; if(clGetPlatformIDs(0,nullptr,&n)!=CL_SUCCESS||!n){ fprintf(stderr,"No graphics card with OpenCL was found.\n"); exit(2); }
        vector<cl_platform_id> p(n); clGetPlatformIDs(n,p.data(),nullptr); cl_int e;
        for(auto id:p) if(!device&&clGetDeviceIDs(id,CL_DEVICE_TYPE_GPU,1,&device,nullptr)!=CL_SUCCESS) device=nullptr;
        if(!device){ fprintf(stderr,"No graphics card with OpenCL was found.\n"); exit(2); }
        room=clCreateContext(nullptr,1,&device,nullptr,nullptr,&e); must(e,"a context"); queue=clCreateCommandQueue(room,device,0,&e); must(e,"a queue");
static const char source[]={
#embed "shared.h"
,'\n',
#embed "kernels.cl"
,0};
        const char* c=source; program=clCreateProgramWithSource(room,1,&c,nullptr,&e); must(e,"the program");
        if(clBuildProgram(program,1,&device,"-cl-mad-enable",nullptr,nullptr)!=CL_SUCCESS){ vector<char> log(1<<16); clGetProgramBuildInfo(program,device,CL_PROGRAM_BUILD_LOG,log.size(),log.data(),nullptr); fprintf(stderr,"%s\n",log.data()); exit(3); }
    }
    cl_mem buffer(size_t n,const void* from=nullptr) { cl_int e; cl_mem m=clCreateBuffer(room,CL_MEM_READ_WRITE|(from?CL_MEM_COPY_HOST_PTR:0),n,const_cast<void*>(from),&e); must(e,"memory"); return m; }
    cl_kernel kernel(const char* name) { cl_int e; cl_kernel k=clCreateKernel(program,name,&e); must(e,name); return k; }
    template<class... A> void set(cl_kernel k,const A&... a) { cl_uint n=0; (must(clSetKernelArg(k,n++,sizeof a,&a),"a value"),...); }
    void go(cl_kernel k,size_t w,size_t h=0,const size_t* group=nullptr) { size_t s[2]={w,h}; must(clEnqueueNDRangeKernel(queue,k,h?2:1,nullptr,s,group,0,nullptr,nullptr),"work"); }
    void wait() { must(clFinish(queue),"to finish"); }
    template<class T> vector<T> get(cl_mem m,size_t n) { vector<T> v(n); must(clEnqueueReadBuffer(queue,m,CL_TRUE,0,n*sizeof(T),v.data(),0,nullptr,nullptr),"the result"); return v; }
    string name() { char s[256]={}; clGetDeviceInfo(device,CL_DEVICE_NAME,256,s,nullptr); return s; }
};
struct Job { const char *id,*name,*unit; double amount; std::function<void()> run; std::function<double()> error; };      // error() is the largest difference from the processor's answer

template<class T> static double apart(const vector<T>& a,const vector<T>& b) { double e=0; const float *x=(const float*)a.data(),*y=(const float*)b.data(); for(size_t i=0;i<a.size()*sizeof(T)/4;++i){ double d=std::fabs(double(x[i])-y[i]); if(!(d<=e)) e=d; } return e; }

// The jobs in a size that keeps a graphics card busy, or in a small one that the processor can check.
static vector<Job> jobs(Card& c,bool small) {
    vector<Job> all; const int w=small?320:3840,h=small?180:2160;
    { int n=small?1024:1<<18; vector<u32> in(size_t(n)*256); Dice d{3}; for(auto& v:in) v=u32(d.next()); cl_mem a=c.buffer(in.size()*4,in.data()),o=c.buffer(size_t(n)*32); auto k=c.kernel("sha"); cl_int blocks=16; c.set(k,a,o,blocks);
      if(!small) in={}; all.push_back({"hash","SHA-256","MB/s",n*1024/1e6,[=,&c]{c.go(k,n);},[=,&c]{ auto got=c.get<u32>(o,size_t(n)*8); double bad=0; unsigned x[8]; for(int i=0;i<n;++i){ sha_message(&in[size_t(i)*256],16,x); bad+=memcmp(x,&got[i*8],32)!=0; } return bad; }}); }
    { cl_mem o=c.buffer(size_t(w)*h*16); auto k=c.kernel("rays"); cl_int W=w,H=h; c.set(k,o,W,H);
      all.push_back({"rays","Ray Tracing","Mpixels/s",double(w)*h/1e6,[=,&c]{c.go(k,w,h);},[=,&c]{ auto got=c.get<F4>(o,size_t(w)*h); size_t off=0; for(int y=0;y<h;++y) for(int x=0;x<w;++x){ V v=ray_at(x,y,w,h); F4 g=got[size_t(y)*w+x]; off+=std::fabs(v.x-g[0])+std::fabs(v.y-g[1])+std::fabs(v.z-g[2])>.02f; } return double(off)/(double(w)*h); }}); }      // at the rim of a ball rounding decides: the part of pixels that differ
    { auto in=picture(w,h); cl_mem a=c.buffer(in.size()*16,in.data()),m=c.buffer(in.size()*16),o=c.buffer(in.size()*16); auto k1=c.kernel("blur_across"),k2=c.kernel("blur_down"); cl_int W=w,H=h; c.set(k1,a,m,W,H); c.set(k2,m,o,W,H);
      if(!small) in={}; all.push_back({"photo","Gaussian Blur","Mpixels/s",double(w)*h/1e6,[=,&c]{c.go(k1,w,h);c.go(k2,w,h);},[=,&c]{ auto out=in; photo(in,out,w,h); return apart(out,c.get<F4>(o,in.size())); }}); }
    { int n=small?STARS:65536; auto in=stars(n); cl_mem a=c.buffer(size_t(n)*16,in.data()),o=c.buffer(size_t(n)*16); auto k=c.kernel("bodies"); cl_int N=n; c.set(k,a,o,N);
      all.push_back({"stars","Particle Simulation","Gpairs/s",double(n)*n/1e9,[=,&c]{c.go(k,n);},[=,&c]{ auto s=cpu_stars(); double big=0; for(auto& v:s) for(int i=0;i<3;++i) big=std::max(big,double(std::fabs(v[i]))); return apart(s,c.get<F4>(o,n))/big; }}); }
    { int n=small?240:2048; auto x=table_of(n,11),y=table_of(n,12); cl_mem a=c.buffer(x.size()*4,x.data()),b=c.buffer(x.size()*4,y.data()),o=c.buffer(x.size()*4); auto k=c.kernel("matrix"); cl_int N=n; c.set(k,a,b,o,N); must(clSetKernelArg(k,4,1024,nullptr),"a value"); must(clSetKernelArg(k,5,1024,nullptr),"a value");
      all.push_back({"matrix","Matrix Math","GFLOPS",2.*n*n*n/1e9,[=,&c]{ size_t g[2]={16,16}; c.go(k,n,n,g); },[=,&c]{ return apart(cpu_matrix(),c.get<float>(o,size_t(n)*n)); }}); }
    { int n=small?HEAT:8192,pairs=small?HEAT_STEPS/2:4; auto in=table_of(n,13); cl_mem a=c.buffer(in.size()*4,in.data()),b=c.buffer(in.size()*4,in.data()); auto k1=c.kernel("heat"),k2=c.kernel("heat"); cl_int N=n; c.set(k1,a,b,N,N); c.set(k2,b,a,N,N);
      if(!small) in={}; all.push_back({"heat","Heat Flow","Mcells/s",double(n-2)*(n-2)*pairs*2/1e6,[=,&c]{ for(int i=0;i<pairs;++i){c.go(k1,n-2,n-2);c.go(k2,n-2,n-2);} },[=,&c]{ return apart(cpu_heat(),c.get<float>(a,size_t(n)*n)); }}); }
    { int m=small?64:65536; vector<float> in(size_t(m)*2*FFT); Dice d{15}; for(auto& v:in) v=d.real()-.5f; cl_mem a=c.buffer(in.size()*4,in.data()),o=c.buffer(in.size()*4); auto k=c.kernel("fft"); c.set(k,a,o); must(clSetKernelArg(k,2,8*FFT,nullptr),"a value"); must(clSetKernelArg(k,3,8*FFT,nullptr),"a value");
      if(!small) in={}; all.push_back({"fft","Fourier Transform","GFLOPS",double(m)*5*FFT*10/1e9,[=,&c]{ size_t w=size_t(m)*256,g=256; must(clEnqueueNDRangeKernel(c.queue,k,1,nullptr,&w,&g,0,nullptr,nullptr),"work"); },[=,&c]{ return apart(cpu_fft(in,FFT),c.get<float>(o,in.size())); }}); }
    { int n=small?256:4096; auto in=table_of(n,16),f=filter7(); cl_mem a=c.buffer(in.size()*4,in.data()),o=c.buffer(in.size()*4,vector<float>(in.size()).data()),q=c.buffer(f.size()*4,f.data()); auto k=c.kernel("filter7"); cl_int N=n; c.set(k,a,o,q,N);
      if(!small) in={}; all.push_back({"filter","Free Convolution","Mpixels/s",double(n-6)*(n-6)/1e6,[=,&c]{c.go(k,n-6,n-6);},[=,&c]{ return apart(convolve(in,n,n),c.get<float>(o,size_t(n)*n)); }}); }
    return all;
}


int opencl(double seconds) {
    if(opencl_name().empty()) { fprintf(stderr,"No graphics card with OpenCL was found.\n"); return 0; }
    Card c; Settled here; int bad=0; vector<bool> good; for(auto& j:jobs(c,true)){ j.run(); c.wait(); good.push_back(j.error()<=.004); }
    auto all=jobs(c,false); for(size_t n=0;n<all.size();++n) { auto& j=all[n]; double end=now()+.3; while(now()<end){j.run();c.wait();}         // until the card has left its idle clock
        double best=0; for(int round=0;round<3;++round){ double start=now(),t; int runs=0; do{ j.run(); c.wait(); ++runs; t=now()-start; }while(t<seconds/3); best=std::max(best,runs/t); }
        bad+=!good[n]; tell("opencl","opencl",j.id,j.name,"OpenCL",j.unit,best*j.amount,good[n]); }
    const size_t N=size_t(256)<<20; cl_int e; cl_mem pinned=clCreateBuffer(c.room,CL_MEM_READ_WRITE|CL_MEM_ALLOC_HOST_PTR,N,nullptr,&e),card=c.buffer(N),other=c.buffer(N); must(e,"memory"); u8* p=(u8*)clEnqueueMapBuffer(c.queue,pinned,CL_TRUE,CL_MAP_READ|CL_MAP_WRITE,0,N,0,nullptr,nullptr,&e); must(e,"memory"); Dice d{91}; for(size_t i=0;i<N;i+=4096){ u64 v=d.next(); memcpy(p+i,&v,8); } const u64 sum=sum_of(p,N);
    auto time=[&](auto each){ double best=0; for(int r=0;r<4;++r){ double a=now(); each(); c.wait(); best=std::max(best,N/(now()-a)/1e9); } return best; };
    double up=time([&]{ must(clEnqueueWriteBuffer(c.queue,card,CL_FALSE,0,N,p,0,nullptr,nullptr),"data"); }),inside=time([&]{ for(int i=0;i<4;++i) must(clEnqueueCopyBuffer(c.queue,i&1?other:card,i&1?card:other,0,0,N,0,nullptr,nullptr),"data"); })*4*2; memset(p,0,N); double down=time([&]{ must(clEnqueueReadBuffer(c.queue,card,CL_FALSE,0,N,p,0,nullptr,nullptr),"data"); }); bool same=sum_of(p,N)==sum; bad+=!same;
    tell("opencl","transfer","up","To the Graphics Card","Transfers","GB/s",up,same); tell("opencl","transfer","down","From the Graphics Card","Transfers","GB/s",down,same); tell("opencl","transfer","inside","Graphics Memory","Transfers","GB/s",inside,same); return bad;
}
void opencl_checks(Checks& say) { if(opencl_name().empty()) return; Card c; for(auto& j:jobs(c,true)){ j.run(); c.wait(); double e=j.error(); say(string("OpenCL and processor agree: ")+j.name,e<=.004,e); } }
string opencl_name() { cl_uint n=0; if(clGetPlatformIDs(0,nullptr,&n)!=CL_SUCCESS||!n) return ""; vector<cl_platform_id> p(n); clGetPlatformIDs(n,p.data(),nullptr); cl_device_id d; char s[256]={}; for(auto id:p) if(clGetDeviceIDs(id,CL_DEVICE_TYPE_GPU,1,&d,nullptr)==CL_SUCCESS){ clGetDeviceInfo(d,CL_DEVICE_NAME,256,s,nullptr); return s; } return ""; }

struct CardLoad : Load { Card c; vector<Job> all=jobs(c,false); double step() override { double sum=0; for(auto& j:all) if(!strcmp(j.id,"stars")||!strcmp(j.id,"matrix")){ j.run(); c.wait(); sum+=!strcmp(j.id,"stars"); } return sum; } };
std::unique_ptr<Load> opencl_load() { return opencl_name().empty()?nullptr:std::make_unique<CardLoad>(); }
