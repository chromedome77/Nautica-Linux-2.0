// PacificBench: measures how fast a computer calculates, creates, draws and stores. Every task is our own, and every answer is checked.
//   bench                      everything, as a table
//   bench all [SECONDS]        everything, one line of JSON for each result
//   bench GROUP [SECONDS]      one part: cpu photo video model desktop memory storage opencl vulkan
//   bench check                every task against a known or a second, simpler answer
//   bench sustain [SECONDS]    processor and graphics card under full load together, one line for each second
//   bench scenes FOLDER        four pictures that the tasks can draw
//   bench info | reference     about this computer | the speeds of one fast core
// A result is the best of three rounds: other programs can only make a round slower, never faster.
#include "base.h"
#include "reference.h"
#include <dlfcn.h>
#include <new>
#include <zlib.h>
#include <filesystem>
#include <sched.h>
#include <unistd.h>

// Large blocks of memory begin at places that differ in the same way on every run. Otherwise it is luck whether two of them collide in the cache, and that alone can cost a third of the speed.
void* operator new(size_t n) { static thread_local u32 many=0; size_t away=n<16384?0:64+(++many%11)*576; char* raw=(char*)malloc(n+away+80); if(!raw) throw std::bad_alloc(); char* p=(char*)(((uintptr_t)raw+16+(away?63:15))&~uintptr_t(away?63:15))+away; ((void**)p)[-1]=raw; return p; }
void operator delete(void* p) noexcept { if(p) free(((void**)p)[-1]); }
void operator delete(void* p,size_t) noexcept { if(p) free(((void**)p)[-1]); }

// ---------------------------------------------------------------- the cores
void pin(int cpu) { cpu_set_t s; CPU_ZERO(&s); CPU_SET(cpu,&s); sched_setaffinity(0,sizeof s,&s); }
static long number(const string& path) { std::ifstream f(path); long v=0; f>>v; return v; }
// What the kernel says about a core. The capacity comes first: the highest clock is reported wrongly on some computers (Core Ultra 200, Linux 7.3).
static long speed(int cpu) { string at="/sys/devices/system/cpu/cpu"+std::to_string(cpu); long v=number(at+"/cpu_capacity"); return v?v:number(at+"/cpufreq/cpuinfo_max_freq"); }
struct Cores { vector<int> all; int fast,slow; bool two; int many; };        // two: there are two kinds of cores. many: how many fast ones
static Cores kinds() {
    Cores c{{},0,0,false,0}; cpu_set_t s; sched_getaffinity(0,sizeof s,&s); for(int i=0;i<CPU_SETSIZE;++i) if(CPU_ISSET(i,&s)) c.all.push_back(i); auto less=[](int a,int b){return speed(a)<speed(b);}; c.fast=*std::max_element(c.all.begin(),c.all.end(),less); c.slow=*std::min_element(c.all.begin(),c.all.end(),less);
    c.two=speed(c.slow)<speed(c.fast)*90/100; for(int n:c.all) c.many+=speed(n)>=speed(c.fast)*90/100; return c;
}
Settled::Settled() { static_assert(sizeof(cpu_set_t)<=128); sched_getaffinity(0,sizeof(cpu_set_t),(cpu_set_t*)was); pin(kinds().fast); } Settled::~Settled() { sched_setaffinity(0,sizeof(cpu_set_t),(cpu_set_t*)was); }
static double clock_of(int cpu) {                                // GHz, measured: each of these steps needs the one before, and takes one cycle on every processor
    double best=0; std::thread([&]{ pin(cpu); for(int i=0;i<12;++i){ u64 x=3,y=5; double a=now(); for(int k=0;k<2000000;++k) asm volatile("xor %1,%0\n\tadd %1,%0\n\txor %1,%0\n\tadd %1,%0\n\txor %1,%0\n\tadd %1,%0\n\txor %1,%0\n\tadd %1,%0":"+r"(x):"r"(y)); best=std::max(best,2e6*8/(now()-a)/1e9); } }).join(); return best;
}

// ---------------------------------------------------------------- results
static bool table=false; static std::map<string,vector<double>> marks; static vector<string> order;
static double points(const string& group,const string& id,double rate) { auto r=REFERENCE.find((group=="opencl"||group=="vulkan"?"":group+"/")+id); if(r==REFERENCE.end()) r=REFERENCE.find("cpu/"+id); return r==REFERENCE.end()||r->second<=0?0:(group=="memory"||group=="storage"||group=="gaming"?10000:1000)*rate/r->second; }
static void mark(const string& m,double p) { if(!marks.count(m)) order.push_back(m); marks[m].push_back(p); }
void tell(const char* group,const string& mode,const char* id,const char* name,const char* kind,const char* unit,double rate,bool valid) {
    double p=mode=="transfer"?0:points(group,id,rate); if(p>0){ mark(mode,p); if(string(group)=="cpu"||string(group)=="model") mark(mode+" "+kind,p); }
    if(table) printf("%-24s %-10s %12.*f %-14s %10.0f%s\n",name,mode.c_str(),rate<100?2:0,rate,unit,p,valid?"":"   WRONG ANSWER");
    else printf("{\"part\":\"result\",\"group\":\"%s\",\"mode\":\"%s\",\"id\":\"%s\",\"name\":\"%s\",\"kind\":\"%s\",\"unit\":\"%s\",\"rate\":%.6g,\"points\":%.6g,\"valid\":%s}\n",group,mode.c_str(),id,name,kind,unit,rate,p,valid?"true":"false");
    fflush(stdout);
}
static void scores() {                                            // the geometric mean, so that no task counts more than another
    if(table) printf("\n"); for(auto& m:order) { double s=0; for(double p:marks[m]) s+=std::log(p); double p=std::exp(s/marks[m].size()); if(table) printf("%-35s %10.0f points\n",m.c_str(),p); else printf("{\"part\":\"score\",\"mode\":\"%s\",\"points\":%.6g}\n",m.c_str(),p); } fflush(stdout);
}
static double measure(const Test& t,const vector<int>& on,double seconds,bool& right) {
    if(t.own) return t.own(on,seconds,right)*t.amount;
    std::atomic<bool> same{true}; std::atomic<u64> answer{0}; std::barrier line(static_cast<long>(on.size())); vector<std::thread> crew; vector<vector<double>> laps(3,vector<double>(on.size()));
    for(size_t n=0;n<on.size();++n) crew.emplace_back([&,n]{ pin(on[n]); auto work=t.make(); u64 first=work->run(),none=0; if(!first||(!answer.compare_exchange_strong(none,first)&&none!=first)) same=false;
        for(auto& lap:laps){ line.arrive_and_wait(); double start=now(),end; int runs=0; do { if(work->run()!=first) same=false; ++runs; end=now(); } while(end-start<seconds/3); lap[n]=runs/(end-start); } });
    for(auto& c:crew) c.join(); right&=same.load(); double best=0; for(auto& l:laps){ double s=0; for(double r:l) s+=r; best=std::max(best,s); } return best*t.amount;
}
static vector<Test> tests() { vector<Test> t; cpu_tests(t); photo_tests(t); video_tests(t); model_tests(t); desktop_tests(t); memory_tests(t); return t; }
static int processor(const string& group,double seconds) {
    auto c=kinds(); int bad=0; for(auto& t:tests()) { if(string(t.where)=="-"||(group!="all"&&group!=t.group)) continue; auto one=[&](const string& mode,const vector<int>& on){ bool right=true; double r=measure(t,on,seconds,right); bad+=!right; tell(t.group,mode,t.id,t.name,t.kind,t.unit,r,right); };
        if(!*t.where){ one("single",{c.fast}); if(c.two) one("efficient",{c.slow}); one("multi",c.all); } else one(t.group,string(t.where)=="all"?c.all:vector<int>{c.fast}); } return bad;
}
static void reference(double seconds) {                           // memory, storage and pictures have no single core to compare with: their reference is this whole computer
    auto c=kinds(); for(auto& t:tests()){ bool right=true; bool whole=string(t.group)=="memory"&&string(t.where)=="all"; printf("{\"%s/%s\",%.4g},\n",t.group,t.id,measure(t,whole?c.all:vector<int>{c.fast},seconds,right)); fflush(stdout); if(!right) exit(1); }
}

// ---------------------------------------------------------------- the computer
static string line_of(const char* path,const char* key) { std::ifstream f(path); string l; while(std::getline(f,l)) if(l.rfind(key,0)==0){ size_t a=l.find_first_not_of(" \t",l.find(':')+1); return a==string::npos?"":l.substr(a); } return ""; }
static void info() {
    auto c=kinds(); string name=line_of("/proc/cpuinfo","model name"),card=opencl_name(); double fast=clock_of(c.fast),slow=c.two?clock_of(c.slow):0; long memory=std::lround(atol(line_of("/proc/meminfo","MemTotal").c_str())/1048576./4)*4;      // the system keeps a part for itself: 62.5 GB are 64

    if(table) printf("%s: %d fast cores at %.2f GHz, %d efficient cores at %.2f GHz\n%s\n%ld GB of memory\n\n",name.c_str(),c.many,fast,int(c.all.size())-c.many,slow,card.empty()?"No graphics card with OpenCL":card.c_str(),memory);
    else printf("{\"part\":\"info\",\"cpu\":\"%s\",\"fast\":%d,\"efficient\":%d,\"fastClock\":%.3g,\"efficientClock\":%.3g,\"gpu\":\"%s\",\"vulkan\":%s,\"memory\":%ld}\n",name.c_str(),c.many,int(c.all.size())-c.many,fast,slow,card.c_str(),vulkan_there()?"true":"false",memory); fflush(stdout);
}
struct Heat_ { string cpu; void* device=nullptr; int(*warm)(void*,int,unsigned*)=nullptr; int(*power)(void*,unsigned*)=nullptr; int(*clock)(void*,int,unsigned*)=nullptr;      // temperatures. The graphics card's come from Nvidia's library, if there is one
    Heat_() { std::error_code e; for(auto& d:std::filesystem::directory_iterator("/sys/class/hwmon",e)){ std::ifstream f(d.path()/"name"); string n; f>>n; if(n=="coretemp"||n=="k10temp"||n=="zenpower") cpu=d.path()/"temp1_input"; }
        if(void* l=dlopen("libnvidia-ml.so.1",RTLD_NOW)){ auto init=(int(*)())dlsym(l,"nvmlInit_v2"); auto get=(int(*)(unsigned,void**))dlsym(l,"nvmlDeviceGetHandleByIndex_v2"); if(init&&get&&!init()&&!get(0,&device)){ warm=(decltype(warm))dlsym(l,"nvmlDeviceGetTemperature"); power=(decltype(power))dlsym(l,"nvmlDeviceGetPowerUsage"); clock=(decltype(clock))dlsym(l,"nvmlDeviceGetClockInfo"); } } }
    double processor() const { return cpu.empty()?0:number(cpu)/1000.; } double card() const { unsigned v=0; return warm&&!warm(device,0,&v)?v:0; } double watts() const { unsigned v=0; return power&&!power(device,&v)?v/1000.:0; } double mhz() const { unsigned v=0; return clock&&!clock(device,0,&v)?v:0; } };
static int sustain(int seconds) {                                 // all cores and the graphics card at once: does the speed stay?
    auto c=kinds(); auto all=tests(); const Test *a=nullptr,*b=nullptr; for(auto& t:all){ if(!strcmp(t.id,"matrix")) a=&t; if(!strcmp(t.id,"rays")) b=&t; } std::atomic<bool> stop{false}; std::atomic<u64> work{0}; std::atomic<double> card{0}; vector<std::thread> crew; Heat_ heat;
    for(int n:c.all) crew.emplace_back([&,n]{ pin(n); nice(5); auto x=a->make(),y=b->make(); while(!stop){ for(int i=0;i<40;++i) x->run(); y->run(); ++work; } });
    std::atomic<bool> ready{false}; std::thread gpu([&]{ auto load=opencl_load(); if(load) load->step(); ready=true; while(load&&!stop) card=card+load->step(); }); while(!ready) std::this_thread::sleep_for(std::chrono::milliseconds(20)); work=0; card=0; double last=now(); u64 w0=0; double g0=0;
    for(int s=1;s<=seconds;++s){ std::this_thread::sleep_for(std::chrono::milliseconds(1000)); double t=now(); u64 w=work; double g=card; printf("{\"part\":\"sustain\",\"second\":%d,\"cpuRate\":%.5g,\"gpuRate\":%.5g,\"cpuTemp\":%.0f,\"gpuTemp\":%.0f,\"gpuPower\":%.0f,\"gpuClock\":%.0f}\n",s,(w-w0)/(t-last),(g-g0)/(t-last),heat.processor(),heat.card(),heat.watts(),heat.mhz()); fflush(stdout); w0=w; g0=g; last=t; }
    stop=true; for(auto& t:crew) t.join(); gpu.join(); return 0;
}

// A PNG file: every line says how it differs from the one above.
void png(const string& path,const vector<u8>& rgb,int w,int h) {
    static const auto crcs=[]{ std::array<u32,256> t; for(u32 n=0;n<256;++n){ u32 c=n; for(int k=0;k<8;++k) c=c&1?0xedb88320u^c>>1:c>>1; t[n]=c; } return t; }(); std::ofstream f(path,std::ios::binary); auto big=[](u32 v){ return string{char(v>>24),char(v>>16),char(v>>8),char(v)}; };
    auto part=[&](const char* kind,const string& d){ string s=string(kind)+d; u32 c=~0u; for(u8 b:s) c=crcs[(c^b)&255]^c>>8; f<<big(u32(d.size()))<<s<<big(~c); }; f<<"\x89PNG\r\n\x1a\n"; part("IHDR",big(u32(w))+big(u32(h))+string{8,2,0,0,0});
    string raw(rgb.size()+h,'\2'); for(int y=0;y<h;++y) for(int x=0;x<w*3;++x) raw[size_t(y)*(w*3+1)+1+x]=char(rgb[size_t(y)*w*3+x]-(y?rgb[size_t(y-1)*w*3+x]:0)); uLongf size=compressBound(raw.size()); string z(size,'\0'); compress2((Bytef*)z.data(),&size,(const Bytef*)raw.data(),raw.size(),9); z.resize(size); part("IDAT",z); part("IEND","");
}

int main(int n,char** v) {
    string what=n>1?v[1]:"all"; table=n<2; double seconds=n>2?atof(v[2]):.6; int bad=0;
    if(what=="check") { Checks c; for(auto f:{cpu_checks,photo_checks,video_checks,model_checks,desktop_checks,memory_checks,opencl_checks,vulkan_checks}) f(c); printf("%d of %d checks are right\n",c.all-c.bad,c.all); return c.bad?1:0; }
    if(what=="info") { info(); return 0; }
    if(what=="reference") { reference(n>2?seconds:.6); return 0; }
    if(what=="sustain") return sustain(n>2?std::clamp(int(seconds),1,3600):60);
    if(what=="scenes"&&n>2) { string f=v[2]; std::filesystem::create_directories(f); photo_scene(f+"/Photo.png"); particle_scene(f+"/Particles.png"); desktop_scene(f+"/Desktop.png"); vulkan_scene(f+"/Architecture.png"); return 0; }
    if(!(seconds>=.1&&seconds<=60)) seconds=.6;
    static const char* groups[]={"cpu","photo","video","model","desktop","memory","storage","opencl","vulkan"}; bool all=what=="all",known=all; for(auto g:groups) known|=what==g; if(!known){ fprintf(stderr,"Usage: bench [all|cpu|photo|video|model|desktop|memory|storage|opencl|vulkan [SECONDS]] | check | sustain [SECONDS] | scenes FOLDER | info\n"); return 2; }
    info(); if(all||(what!="storage"&&what!="opencl"&&what!="vulkan")) bad+=processor(what,seconds); if(all||what=="storage") bad+=storage(seconds); if(all||what=="opencl") bad+=opencl(seconds); if(all||what=="vulkan") bad+=vulkan(seconds); scores(); return bad?1:0;
}
