// Memory and storage. The storage test writes files of its own into ~/.cache/PacificBench and deletes them again.
#include "base.h"
#include <dirent.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

// ---------------------------------------------------------------- memory
static double stream(const vector<int>& on,double seconds,bool& right,int kind) {      // all cores read, write or copy blocks that no cache can hold
    const size_t N=size_t(48)<<20,n=on.size(); std::barrier line(static_cast<long>(n)); vector<vector<double>> laps(3,vector<double>(n)); vector<std::thread> crew; std::atomic<bool> ok{true};
    for(size_t me=0;me<n;++me) crew.emplace_back([&,me]{ pin(on[me]); F8* a=(F8*)mmap(nullptr,N,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0); if(a==MAP_FAILED){ ok=false; for(int r=0;r<3;++r) line.arrive_and_wait(); return; } madvise(a,N,MADV_HUGEPAGE); const size_t c=N/32; for(size_t i=0;i<c;++i) a[i]=F8{}+1.f;
            for(auto& lap:laps){ line.arrive_and_wait(); double s=now(),e; size_t done=0; do { if(kind==0){ F8 x{},y{},z{},w{}; for(size_t i=0;i<c;i+=4){ x+=a[i]; y+=a[i+1]; z+=a[i+2]; w+=a[i+3]; } x+=y+z+w; if(x[0]!=float(c/4*4)) { double t=x[0]; if(std::fabs(t/double(c)-1)>.01) ok=false; } done+=N; }
                    else if(kind==1){ F8 v=F8{}+1.f; asm volatile("":"+x"(v)); for(size_t i=0;i<c;++i) __builtin_ia32_movntps256((float*)(a+i),v); __builtin_ia32_sfence(); done+=N; }
                    else { for(size_t i=0;i<c/2;++i) __builtin_ia32_movntps256((float*)(a+i),a[c/2+i]); __builtin_ia32_sfence(); done+=N; } e=now(); } while(e-s<seconds/3); lap[me]=done/(e-s)/1e9; } munmap(a,N); });
    for(auto& c:crew) c.join(); right&=ok.load(); double best=0; for(auto& l:laps){ double s=0; for(double v:l) s+=v; best=std::max(best,s); } return best;
}
static double read_all(const vector<int>& c,double s,bool& r) { return stream(c,s,r,0); } static double write_all(const vector<int>& c,double s,bool& r) { return stream(c,s,r,1); } static double copy_all(const vector<int>& c,double s,bool& r) { return stream(c,s,r,2); }
static double wait_for(int cpu,size_t bytes,double seconds,bool& right) {        // nanoseconds until one value is there: each place says where the next one is, in no order
    double ns=0; std::thread([&]{ pin(cpu); size_t n=bytes/64; struct alignas(64) Line{ u32 next; }; Line* l=(Line*)mmap(nullptr,n*64,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0); if(l==MAP_FAILED){ right=false; return; } madvise(l,n*64,MADV_HUGEPAGE); { vector<u32> order(n); for(size_t i=0;i<n;++i) order[i]=u32(i); Dice d{61}; for(size_t i=n-1;i;--i) std::swap(order[i],order[d.next()%i]); for(size_t i=0;i<n;++i) l[order[i]].next=order[(i+1)%n]; }
        size_t steps=std::max<size_t>(n,1<<16); if(n<=size_t(1)<<20){ u32 p=0; size_t k=0; do{ p=l[p].next; ++k; }while(p&&k<=n); if(k!=n) right=false; } u32 at=0; ns=1e9; for(int r=0;r<3;++r){ double a=now(),e; size_t done=0; do{ for(size_t i=0;i<std::min<size_t>(steps,1<<18);++i) at=l[at].next; done+=std::min<size_t>(steps,1<<18); e=now(); }while(e-a<seconds/3); ns=std::min(ns,(e-a)/done*1e9); } asm volatile(""::"r"(at)); munmap(l,n*64); }).join(); return ns;
}
static double latency(const vector<int>& c,double s,bool& right) { return 1000/wait_for(c[0],size_t(256)<<20,s,right); }
static double cache(const vector<int>& c,double s,bool& right) { double k=0; for(size_t b:{size_t(32)<<10,size_t(1)<<20,size_t(12)<<20}) k+=std::log(1000/wait_for(c[0],b,s/3,right)); return std::exp(k/3); }
struct Allocate : Work { vector<u8*> held=vector<u8*>(4096); ~Allocate(){ for(auto p:held) free(p); } u64 run() override { Dice d{63}; u64 s=1; for(int i=0;i<100000;++i){ u64 r=d.next(); size_t k=r&4095,n=16+(r>>12&(((r>>40&7)==0)?16383:511)); free(held[k]); u8* p=(u8*)malloc(n); if(!p) return 0; p[0]=u8(i); p[n-1]=u8(n); held[k]=p; s=mix(s,n+p[0]+p[n-1]); } return s; } };

void memory_tests(vector<Test>& all) {
    auto add=[&](const char* id,const char* name,const char* unit,double(*own)(const vector<int>&,double,bool&),const char* where){ all.push_back({id,name,"memory","Memory",unit,1,nullptr,own,where}); };
    add("read","Memory Reading","GB/s",read_all,"all"); add("write","Memory Writing","GB/s",write_all,"all"); add("copy","Memory Copying","GB/s",copy_all,"all"); add("latency","Memory Latency","Maccesses/s",latency,"one"); add("cache","Cache Latency","Maccesses/s",cache,"one");
    all.push_back({"allocate","Allocation","memory","Memory","Mblocks/s",.1,made<Allocate>,nullptr,"one"});
}
void memory_checks(Checks& say) { bool ok=true; double near=wait_for(0,32<<10,.02,ok),far=wait_for(0,size_t(128)<<20,.05,ok); say("memory is further away than the first cache, and no place is left out; times as long",ok&&far>near*5,far/near); }

// ---------------------------------------------------------------- storage
static string folder() { const char* c=getenv("XDG_CACHE_HOME"); const char* h=getenv("HOME"); string base=c&&*c?c:string(h?h:"/tmp")+"/.cache"; mkdir(base.c_str(),0700); return base+"/PacificBench"; }
struct Place { string at=folder(); bool good; vector<string> files; Place(){ mkdir(at.c_str(),0700); at+="/"+std::to_string(getpid()); good=mkdir(at.c_str(),0700)==0; } string file(const string& n){ files.push_back(at+"/"+n); return files.back(); } ~Place(){ for(auto& f:files) unlink(f.c_str()); if(good) rmdir(at.c_str()); rmdir(folder().c_str()); } };      // deletes only what it made
int storage(double seconds) {
    Place place; if(!place.good){ fprintf(stderr,"The storage test can't write into %s.\n",place.at.c_str()); return 1; } int bad=0; auto out=[&](const char* id,const char* name,const char* unit,double rate,bool ok){ bad+=!ok; tell("storage","storage",id,name,"Storage",unit,rate,ok); };
    const size_t BLOCK=1<<20,SIZE=size_t(1)<<30; const int CREW=8; string big=place.file("big"); auto open_big=[&](int flags){ int f=open(big.c_str(),flags|O_DIRECT|O_CREAT,0600); return f>=0?f:open(big.c_str(),flags|O_CREAT,0600); }; vector<u8*> room(CREW); for(auto& r:room){ r=(u8*)aligned_alloc(4096,BLOCK); Dice d{u64(&r-&room[0])+71}; for(size_t i=0;i<BLOCK;i+=8){ u64 v=d.next(); memcpy(r+i,&v,8); } }
    auto crew=[&](auto each){ std::atomic<bool> ok{true}; vector<std::thread> t; double a=now(); for(int n=0;n<CREW;++n) t.emplace_back([&,n]{ if(!each(n)) ok=false; }); for(auto& x:t) x.join(); return std::pair(now()-a,ok.load()); };
    { int f=open_big(O_WRONLY); auto [t,ok]=crew([&](int n){ for(size_t b=n;b<SIZE/BLOCK;b+=CREW){ if(pwrite(f,room[n],BLOCK,off_t(b*BLOCK))!=ssize_t(BLOCK)) return false; } return true; }); double a=now(); fsync(f); t+=now()-a; close(f); out("seqwrite","Sequential Writing","MB/s",SIZE/1e6/t,ok); }
    { int f=open_big(O_RDONLY); posix_fadvise(f,0,0,POSIX_FADV_DONTNEED); double best=0; bool good=true; for(int r=0;r<2;++r){ auto [t,ok]=crew([&](int n){ u8* p=(u8*)aligned_alloc(4096,BLOCK); bool ok=true; for(size_t b=n;b<SIZE/BLOCK;b+=CREW) ok&=pread(f,p,BLOCK,off_t(b*BLOCK))==ssize_t(BLOCK); ok&=!memcmp(p,room[n],BLOCK); free(p); return ok; }); best=std::max(best,SIZE/1e6/t); good&=ok; } close(f); out("seqread","Sequential Reading","MB/s",best,good); }
    for(bool write:{false,true}){ int f=open_big(write?O_WRONLY:O_RDONLY); std::atomic<size_t> many{0}; const int LINES=32; vector<std::thread> t; std::atomic<bool> ok{true}; double a=now(),end=a+std::min(seconds,2.); for(int n=0;n<LINES;++n) t.emplace_back([&,n]{ u8* p=(u8*)aligned_alloc(4096,4096); memcpy(p,room[n%CREW],4096); Dice d{u64(n)+81}; size_t c=0; while(now()<end){ off_t at=off_t(d.next()%(SIZE/4096)*4096); if((write?pwrite(f,p,4096,at):pread(f,p,4096,at))!=4096){ ok=false; break; } ++c; } many+=c; free(p); }); for(auto& x:t) x.join(); if(write) fsync(f); double e=now()-a; close(f); out(write?"randwrite":"randread",write?"Random Writing, 4 KB":"Random Reading, 4 KB","Kblocks/s",many/e/1e3,ok); }
    { const int N=4000; vector<string> names; for(int i=0;i<N;++i){ string f=place.file("f"+std::to_string(i)); int d=open(f.c_str(),O_CREAT|O_WRONLY,0600); if(d>=0){ if(write(d,f.data(),f.size())<0) ++bad; close(d); } } double best=0; bool ok=true; Settled here; for(double end=now()+std::min(seconds,1.);now()<end;){ double a=now(); DIR* d=opendir(place.at.c_str()); int n=0; size_t bytes=0; if(d){ while(auto e=readdir(d)){ struct stat s; if(e->d_name[0]=='f'&&!fstatat(dirfd(d),e->d_name,&s,0)){ ++n; bytes+=s.st_size; } } closedir(d); } ok&=n==N&&bytes>0; best=std::max(best,n/(now()-a)/1e3); } out("enumerate","File Enumeration","Kfiles/s",best,ok); }
    { const int N=600; const size_t B=24<<10; vector<string> names; for(int i=0;i<N;++i) names.push_back(place.file("t"+std::to_string(i))); u8* p=(u8*)aligned_alloc(4096,BLOCK); bool ok=true; double best=0; Settled here; for(double end=now()+std::min(seconds,1.);now()<end;){ double a=now(); for(int i=0;i<N;++i){ string tmp=names[i]+".new"; int f=open(tmp.c_str(),O_CREAT|O_WRONLY|O_TRUNC,0600); ok&=f>=0&&write(f,room[0]+i*512,B)==ssize_t(B); if(f>=0) close(f); ok&=rename(tmp.c_str(),names[i].c_str())==0; } for(int i=0;i<N;++i){ int f=open(names[i].c_str(),O_RDONLY); ok&=f>=0&&read(f,p,B)==ssize_t(B)&&!memcmp(p,room[0]+i*512,B); if(f>=0) close(f); } best=std::max(best,2*N/(now()-a)/1e3); } free(p); out("thumbs","Thumbnail Cache","Kfiles/s",best,ok); }
    for(auto r:room) free(r); return bad;
}
