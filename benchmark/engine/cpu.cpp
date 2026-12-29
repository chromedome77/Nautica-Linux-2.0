// The processor: whole numbers, numbers with a point, and many small tasks shared by all cores.
#include "base.h"

// ---------------------------------------------------------------- whole numbers
static string prose(size_t bytes,u64 seed) {                    // text with words as unequally common as in a language
    Dice d{seed}; vector<string> words;
    for(int i=0;i<4000;++i){ string w; int n=2+d.next()%9; for(int k=0;k<n;++k) w+="etaoinshrdlucmfwypvbgkqjxz"[std::min<u64>(d.next()%26,d.next()%26)]; words.push_back(w); }
    string out; out.reserve(bytes+32); bool start=true;
    while(out.size()<bytes){ float r=d.real(); string w=words[size_t(4000*r*r*r)]; if(start) w[0]-=32; start=false; out+=w; u64 k=d.next()%14; if(!k){out+=". ";start=true;} else out+=k==1?", ":" "; if(d.next()%90==0) out+='\n'; }
    out.resize(bytes); return out;
}

struct Pack : Work {                                            // LZ77 in the block format of LZ4, there and back
    static constexpr size_t N=1<<20; string in=prose(N,1); vector<u8> out=vector<u8>(N+N/200+64); vector<u8> back=vector<u8>(N+16); vector<u32> table=vector<u32>(1<<14);
    static u32 at(const u8* p){u32 v;memcpy(&v,p,4);return v;}
    static void length(u8*& o,size_t n){ for(;n>=255;n-=255)*o++=255; *o++=u8(n); }
    size_t pack(const u8* s,size_t n,u8* o0) {
        std::fill(table.begin(),table.end(),0); u8* o=o0; size_t i=1,from=0;
        while(i+12<n) {
            u32 v=at(s+i),&slot=table[(v*2654435761u)>>18]; size_t j=slot; slot=u32(i);
            if(i-j>65535||at(s+j)!=v||j>=i){ i+=1+((i-from)>>6); continue; }
            size_t m=4; while(i+m+5<n&&s[i+m]==s[j+m]) ++m;
            size_t lit=i-from; u8* token=o++; *token=u8(std::min<size_t>(lit,15)<<4|std::min<size_t>(m-4,15));
            if(lit>=15) length(o,lit-15);
            memcpy(o,s+from,lit); o+=lit; *o++=u8(i-j); *o++=u8((i-j)>>8); if(m-4>=15) length(o,m-19);
            i+=m; from=i;
        }
        size_t lit=n-from; *o++=u8(std::min<size_t>(lit,15)<<4); if(lit>=15) length(o,lit-15); memcpy(o,s+from,lit); return o+lit-o0;
    }
    static size_t unpack(const u8* s,size_t n,u8* o0) {
        const u8* e=s+n; u8* o=o0;
        while(s<e) {
            u8 t=*s++; size_t lit=t>>4; if(lit==15){u8 b;do{b=*s++;lit+=b;}while(b==255);} memcpy(o,s,lit); o+=lit; s+=lit; if(s>=e) break;
            size_t off=s[0]|s[1]<<8; s+=2; size_t m=(t&15); if(m==15){u8 b;do{b=*s++;m+=b;}while(b==255);} m+=4;
            const u8* p=o-off; if(off>=8) { size_t k=0; for(;k+8<=m;k+=8) memcpy(o+k,p+k,8); for(;k<m;++k) o[k]=p[k]; } else for(size_t k=0;k<m;++k) o[k]=p[k];
            o+=m;
        }
        return o-o0;
    }
    size_t small=0;
    u64 run() override { small=pack((const u8*)in.data(),N,out.data()); size_t n=unpack(out.data(),small,back.data()); if(n!=N||memcmp(back.data(),in.data(),N)) return 0; return mix(small,n); }
};

struct Route : Work {                                           // Dijkstra's shortest ways through a town of 512 x 512 crossings
    static constexpr int S=512; vector<u32> way[4]; vector<u32> dist=vector<u32>(S*S);
    Route() { Dice d{7}; for(auto& w:way){ w.resize(S*S); for(auto& v:w) v=1+d.next()%100; } }
    static int step(int n,int k) { int x=n%S,y=n/S; if(k==0) return x+1<S?n+1:-1; if(k==1) return x?n-1:-1; if(k==2) return y+1<S?n+S:-1; return y?n-S:-1; }
    u64 run() override {
        std::fill(dist.begin(),dist.end(),~0u); std::priority_queue<std::pair<u32,int>,vector<std::pair<u32,int>>,std::greater<>> q; dist[0]=0; q.push({0,0});
        while(!q.empty()) { auto [far,n]=q.top(); q.pop(); if(far>dist[n]) continue;
            for(int k=0;k<4;++k){ int m=step(n,k); if(m<0) continue; u32 v=far+way[k][n]; if(v<dist[m]){dist[m]=v;q.push({v,m});} } }
        return sum_of(dist.data(),dist.size()*4);
    }
};

struct Text : Work {                                            // count the words of a text, and sort them by how common they are
    static constexpr size_t N=1<<20; string in=prose(N,2); struct Entry{u64 hash;u32 from,size,many;}; vector<Entry> table=vector<Entry>(1<<14); vector<Entry> list; vector<char> low=vector<char>(N);
    u64 run() override {
        std::fill(table.begin(),table.end(),Entry{}); list.clear();
        for(size_t i=0;i<N;++i){ char c=in[i]; low[i]=c>='A'&&c<='Z'?c+32:c; }
        for(size_t i=0;i<N;) { if(low[i]<'a'||low[i]>'z'){++i;continue;} size_t a=i; u64 h=1469598103934665603ull; while(i<N&&low[i]>='a'&&low[i]<='z') h=(h^u8(low[i++]))*1099511628211ull;
            size_t p=(h^(h>>32))&(table.size()-1); while(table[p].many&&(table[p].hash!=h||table[p].size!=i-a||memcmp(&low[table[p].from],&low[a],i-a))) p=(p+1)&(table.size()-1);
            if(!table[p].many) table[p]={h,u32(a),u32(i-a),0}; ++table[p].many; }
        for(auto& e:table) if(e.many) list.push_back(e);
        std::sort(list.begin(),list.end(),[&](const Entry& a,const Entry& b){ if(a.many!=b.many) return a.many>b.many; int c=memcmp(&low[a.from],&low[b.from],std::min(a.size,b.size)); return c?c<0:a.size<b.size; });
        u64 h=list.size(); for(auto& e:list) h=mix(h,e.hash+e.many); return h;
    }
};

struct Hash : Work {                                            // SHA-256 of 1024 messages of 1 KB
    vector<u32> words=vector<u32>(256*1024); Hash(){Dice d{3};for(auto& w:words)w=u32(d.next());}
    u64 run() override { u64 s=0; unsigned h[8]; for(int n=0;n<1024;++n){ sha_message(&words[n*256],16,h); s=mix(s,u64(h[0])<<32|h[7]); } return s; }
};

struct Primes : Work {                                          // which of 2,000 numbers near 10^12 are primes? Miller and Rabin's test
    static u64 power(u64 b,u64 e,u64 m) { u64 r=1; for(;e;e>>=1){ if(e&1) r=u64((unsigned __int128)r*b%m); b=u64((unsigned __int128)b*b%m); } return r; }
    static bool prime(u64 n) { if(n%2==0) return n==2; u64 d=n-1; int s=__builtin_ctzll(d); d>>=s; for(u64 b:{2,13,23,1662803}){ if(n==b) return true; u64 x=power(b,d,n); if(x==1||x==n-1) continue; int k=1; for(;k<s;++k){ x=u64((unsigned __int128)x*x%n); if(x==n-1) break; } if(k==s) return false; } return true; }
    int found=0; u64 run() override { found=0; u64 h=7; for(u64 n=1000000000001ull;n<1000000004001ull;n+=2) if(prime(n)){ ++found; h=mix(h,n); } return h; }
};

struct Sort : Work {                                            // merge sort of 131,072 numbers
    static constexpr size_t N=1<<17; vector<u64> in=vector<u64>(N),a=in,b=in; Sort(){ Dice d{4}; for(auto& v:in) v=d.next(); }
    u64 run() override {
        a=in; for(size_t s=0;s<N;s+=16) for(size_t i=s+1;i<s+16;++i){ u64 v=a[i]; size_t j=i; for(;j>s&&a[j-1]>v;--j) a[j]=a[j-1]; a[j]=v; }
        for(size_t w=16;w<N;w*=2){ for(size_t s=0;s<N;s+=2*w){ const u64 *x=&a[s],*xe=x+w,*y=xe,*ye=y+w; u64* o=&b[s]; while(x<xe&&y<ye){ bool l=*y<*x; *o++=l?*y:*x; y+=l; x+=!l; } while(x<xe) *o++=*x++; while(y<ye) *o++=*y++; } a.swap(b); }
        return sum_of(a);
    }
};

// ---------------------------------------------------------------- numbers with a point
V ray_at(int x,int y,int w,int h) { return ray_colour((x+.5f-w*.5f)/(h*.5f),(h*.5f-y-.5f)/(h*.5f)); }
struct Rays : Work { static constexpr int W=320,H=180; vector<F4> out=vector<F4>(W*H);
    u64 run() override { for(int y=0;y<H;++y) for(int x=0;x<W;++x){ V c=ray_at(x,y,W,H); out[y*W+x]=F4{c.x,c.y,c.z,1}; } return sum_of(out.data(),out.size()*16); } };

vector<F4> picture(int w,int h) { Dice d{5}; vector<F4> p(size_t(w)*h); for(auto& v:p) v=F4{d.real(),d.real(),d.real(),1}; return p; }
void photo(const vector<F4>& in,vector<F4>& out,int w,int h) {      // both directions in one go, so that only the rows still needed have to stay in the cache
    constexpr int KEPT=2*REACH+1; vector<F4> rows(size_t(w)*KEPT),line(w); int ready=0; auto row=[&](int y){ return &rows[size_t(y%KEPT)*w]; };
    for(int y=0;y<h;++y){
        for(;ready<h&&ready<=y+REACH;++ready){ const F4* s=&in[size_t(ready)*w]; F4* o=row(ready);
            for(int x=0;x<w;++x){ F4 v=s[x]*SOFT[0]; if(x>=REACH&&x+REACH<w) for(int i=1;i<=REACH;++i) v+=(s[x-i]+s[x+i])*SOFT[i]; else for(int i=1;i<=REACH;++i) v+=(s[std::max(x-i,0)]+s[std::min(x+i,w-1)])*SOFT[i]; o[x]=v; } }
        const F4* s=row(y); for(int x=0;x<w;++x) line[x]=s[x]*SOFT[0];
        for(int i=1;i<=REACH;++i){ const F4 *a=row(std::max(y-i,0)),*b=row(std::min(y+i,h-1)); for(int x=0;x<w;++x) line[x]+=(a[x]+b[x])*SOFT[i]; }
        F4* o=&out[size_t(y)*w];
        for(int x=0;x<w;++x){ F4 v=line[x]; float g=v[0]*.2126f+v[1]*.7152f+v[2]*.0722f; o[x]=F4{tone(g+(v[0]-g)*1.2f),tone(g+(v[1]-g)*1.2f),tone(g+(v[2]-g)*1.2f),v[3]}; } }
}
struct Photo : Work { static constexpr int S=256; vector<F4> in=picture(S,S),out=in; u64 run() override { photo(in,out,S,S); return sum_of(out.data(),out.size()*16); } };

vector<F4> stars(int n) { Dice d{9}; vector<F4> p(n); for(auto& v:p) v=F4{d.real()*2-1,d.real()*2-1,d.real()*2-1,d.real()}; return p; }
struct Stars : Work { static constexpr int N=STARS; alignas(32) float x[N],y[N],z[N],m[N]; vector<F4> pull=vector<F4>(N);
    Stars(){ auto p=stars(N); for(int i=0;i<N;++i){x[i]=p[i][0];y[i]=p[i][1];z[i]=p[i][2];m[i]=p[i][3];} }
    static float all(F8 v){float s=0;for(int i=0;i<8;++i)s+=v[i];return s;}
    static F8 root(F8 v){ return __builtin_ia32_sqrtps256(v); }
    u64 run() override { for(int i=0;i<N;++i){ F8 px=x[i]-F8{},py=y[i]-F8{},pz=z[i]-F8{},ax{},ay{},az{};
            for(int j=0;j<N;j+=8){ F8 dx=*(F8*)(x+j)-px,dy=*(F8*)(y+j)-py,dz=*(F8*)(z+j)-pz,r=dx*dx+dy*dy+dz*dz+.01f,s=*(F8*)(m+j)/(r*root(r)); ax+=dx*s;ay+=dy*s;az+=dz*s; }
            pull[i]=F4{all(ax),all(ay),all(az),0}; } return sum_of(pull.data(),N*16); } };

vector<float> table_of(int n,u64 seed) { Dice d{seed}; vector<float> t(size_t(n)*n); for(auto& v:t) v=d.real()-.5f; return t; }
struct Matrix : Work { static constexpr int N=MATRIX; vector<float> a=table_of(N,11),b=table_of(N,12),c=vector<float>(N*N+16); vector<float> strip=vector<float>(N*16);
    u64 run() override {                                        // 6 rows of the result at once, 16 columns wide
        for(int x=0;x<N;x+=16){ for(int k=0;k<N;++k) memcpy(&strip[k*16],&b[k*N+x],64);
            for(int y=0;y<N;y+=6){ F8 r[6][2]={}; const float* s=strip.data(); const float* q=&a[y*N];
                for(int k=0;k<N;++k,s+=16){ F8 u,v; memcpy(&u,s,32); memcpy(&v,s+8,32);
                    #pragma GCC unroll 6
                    for(int i=0;i<6;++i){ F8 w=q[i*N+k]-F8{}; r[i][0]+=w*u; r[i][1]+=w*v; } }
                for(int i=0;i<6;++i) memcpy(&c[(y+i)*N+x],r[i],64); } }
        return sum_of(c.data(),size_t(N)*N*4);
    } };

static void heat(const float* in,float* out,int w,int h) { for(int y=1;y+1<h;++y){ const float* s=in+size_t(y)*w; float* o=out+size_t(y)*w; for(int x=1;x+1<w;++x) o[x]=s[x]+.2f*(s[x-1]+s[x+1]+s[x-w]+s[x+w]-4.f*s[x]); } }
struct Heat : Work { static constexpr int S=HEAT,STEPS=HEAT_STEPS; vector<float> first=table_of(S,13),room=vector<float>(2*S*S+1024); float *a=(float*)((uintptr_t(room.data())+63)&~uintptr_t(63)),*b=a+S*S+528;      // the 528 keep both grids apart in the cache
    u64 run() override { float *x=a,*y=b; memcpy(x,first.data(),S*S*4); memcpy(y,x,S*S*4); for(int i=0;i<STEPS;++i){ heat(x,y,S,S); std::swap(x,y); } return sum_of(a,S*S*4); } };


// Fourier transform of 1,024 points, Stockham's way: no sorting of the numbers afterwards.
static vector<float> turns(int n) { vector<float> t(n); for(int i=0;i<n/2;++i){ t[2*i]=float(std::cos(-2*M_PI*i/n)); t[2*i+1]=float(std::sin(-2*M_PI*i/n)); } return t; }
static void fft(float* x,float* y,const vector<float>& t,int n) {      // the answer is in x: n must be a power of 4
    for(int l=n/2,m=1;l>=1;l/=2,m*=2) { for(int j=0;j<l;++j){ float wr=t[2*j*m],wi=t[2*j*m+1]; const float *a=x+2*j*m,*b=x+2*(j*m+l*m); float *c=y+4*j*m,*d=c+2*m;
            for(int k=0;k<2*m;k+=2){ float sr=a[k]-b[k],si=a[k+1]-b[k+1]; c[k]=a[k]+b[k]; c[k+1]=a[k+1]+b[k+1]; d[k]=wr*sr-wi*si; d[k+1]=wr*si+wi*sr; } } std::swap(x,y); }
}
vector<float> cpu_fft(const vector<float>& in,int n) { vector<float> out=in,other(2*n),t=turns(n); for(size_t i=0;i<in.size();i+=2*n) fft(&out[i],other.data(),t,n); return out; }
struct Fourier : Work { vector<float> in=vector<float>(2*FFT*64),a=in,b=vector<float>(2*FFT),t=turns(FFT); Fourier(){ Dice d{15}; for(auto& v:in) v=d.real()-.5f; }
    u64 run() override { a=in; for(int i=0;i<64;++i) fft(&a[size_t(i)*2*FFT],b.data(),t,FFT); return sum_of(a); } };

vector<float> filter7() { vector<float> f(49); float s=0; for(int y=0;y<7;++y) for(int x=0;x<7;++x) s+=f[y*7+x]=1/(1+float((x-3)*(x-3)+(y-3)*(y-3)))+(x==y?.2f:0); for(auto& v:f) v/=s; return f; }
vector<float> convolve(const vector<float>& in,int w,int h) { static const vector<float> f=filter7(); vector<float> out(in.size()); for(int y=3;y<h-3;++y) for(int j=0;j<7;++j) for(int i=0;i<7;++i){ float k=f[j*7+i]; const float* s=&in[size_t(y+j-3)*w+i]; float* o=&out[size_t(y)*w+3]; for(int x=0;x<w-6;++x) o[x]+=k*s[x]; } return out; }
struct Convolution : Work { vector<float> in=table_of(256,16); u64 run() override { return sum_of(convolve(in,256,256)); } };

vector<F4> cpu_stars() { auto s=std::make_unique<Stars>(); s->run(); return s->pull; }
vector<float> cpu_matrix() { Matrix m; m.run(); m.c.resize(size_t(MATRIX)*MATRIX); return m.c; }
vector<float> cpu_heat() { Heat h; h.run(); return vector<float>(h.a,h.a+HEAT*HEAT); }

// ---------------------------------------------------------------- many small tasks
// Each task starts two others, 131,071 in all. Every core has a list of its own, and takes from another one when it is empty.
// A list has no lock (after Chase and Lev, 2005): its owner works at one end, the others take from the other end.
struct alignas(64) List { static constexpr long ROOM=1024; std::atomic<long> top{0}; alignas(64) std::atomic<long> bottom{0}; alignas(64) std::atomic<u64> made{0},done{0}; std::atomic<u32> ring[ROOM];
    void add(u32 t){ long b=bottom.load(std::memory_order_relaxed); ring[b%ROOM].store(t,std::memory_order_relaxed); bottom.store(b+1,std::memory_order_release); }
    bool last(u32& t){ long b=bottom.load(std::memory_order_relaxed)-1; bottom.store(b); long a=top.load(); if(a>b){ bottom.store(b+1,std::memory_order_relaxed); return false; } t=ring[b%ROOM].load(std::memory_order_relaxed); if(a<b) return true; bool ok=top.compare_exchange_strong(a,a+1); bottom.store(b+1,std::memory_order_relaxed); return ok; }
    bool steal(u32& t){ long a=top.load(),b=bottom.load(); if(a>=b) return false; t=ring[a%ROOM].load(std::memory_order_relaxed); return top.compare_exchange_strong(a,a+1); }
    void count(std::atomic<u64>& c,u64 n){ c.store(c.load(std::memory_order_relaxed)+n,std::memory_order_release); } };      // only the owner writes, so nobody has to wait
// Everything is done when as many tasks are finished as were made. Finished ones are counted first: both numbers only grow, so equal means that nothing was open at that moment.
static bool all_done(const vector<List>& lists) { u64 done=0,made=0; for(auto& l:lists) done+=l.done.load(); for(auto& l:lists) made+=l.made.load(); return done==made; }
static double tasks(const vector<int>& on,double seconds,bool& right) {
    constexpr u32 ALL=(1u<<17)-1; size_t n=on.size(); vector<List> lists(n); std::atomic<u64> done{0},answer{0}; std::atomic<bool> stop{false}; std::barrier line(long(n+1)); vector<std::thread> crew;
    for(size_t me=0;me<n;++me) crew.emplace_back([&,me]{ pin(on[me]); Dice d{me+1}; List& my=lists[me]; for(;;){ line.arrive_and_wait(); if(stop) return; u64 mine=0,sum=0; u32 t;
            for(;;){ if(!my.last(t)&&!(n>1&&lists[d.next()%n].steal(t))){ if(all_done(lists)) break; __builtin_ia32_pause(); continue; }
                u64 v=t; for(int i=0;i<120;++i) v=(v^(v>>31))*0x9e3779b97f4a7c15ull; sum+=v; ++mine; if(2*t<=ALL){ my.count(my.made,2); my.add(2*t); my.add(2*t+1); } my.count(my.done,1); }
            done+=mine; answer+=sum; line.arrive_and_wait(); } });
    double best=0; u64 first=0; for(double end=now()+seconds;now()<end;){ done=0; answer=0; lists[0].made=lists[0].made+1; lists[0].add(1); double a=now(); line.arrive_and_wait(); line.arrive_and_wait(); double b=now()-a; if(!first) first=answer; right&=done==ALL&&answer==first; best=std::max(best,ALL/b/1e6); }
    stop=true; line.arrive_and_wait(); for(auto& c:crew) c.join(); return best;
}

void cpu_tests(vector<Test>& all) {
    const char *I="Integer",*F="Floating Point";
    all.insert(all.end(),{
        {"primes","Integer Math","cpu",I,"Mnumbers/s",.002,made<Primes>}, {"pack","File Compression","cpu",I,"MB/s",1.048576,made<Pack>}, {"sort","Sorting","cpu",I,"Mnumbers/s",.131072,made<Sort>},
        {"text","Text Processing","cpu",I,"MB/s",1.048576,made<Text>}, {"hash","SHA-256","cpu",I,"MB/s",1.048576,made<Hash>}, {"route","Navigation","cpu",I,"Mcrossings/s",.262144,made<Route>}, {"tasks","Task Scheduling","cpu",I,"Mtasks/s",1,nullptr,tasks},
        {"rays","Ray Tracing","cpu",F,"Mpixels/s",320*180/1e6,made<Rays>}, {"photo","Image Convolution","cpu",F,"Mpixels/s",256*256/1e6,made<Photo>}, {"stars","Gravity Simulation","cpu",F,"Gpairs/s",1024.*1024/1e9,made<Stars>},
        {"matrix","Matrix Math","cpu",F,"GFLOPS",2.*240*240*240/1e9,made<Matrix>}, {"heat","Heat Flow","cpu",F,"Mcells/s",254*254*32/1e6,made<Heat>}, {"fft","Fourier Transform","cpu",F,"GFLOPS",64*5.*1024*10/1e9,made<Fourier>},
        {"filter","Free Convolution","cpu",F,"Mpixels/s",250*250/1e6,made<Convolution>,nullptr,"-"}});
}

void cpu_checks(Checks& say) {
    { unsigned w[16]={0x61626380},h[8]={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}; w[15]=24; sha_block(h,w); say("SHA-256 of \"abc\" is the published one",h[0]==0xba7816bf&&h[7]==0xf20015ad); }
    { Pack p; bool ok=p.run(); say("compressed text comes back whole; size after compression",ok,double(p.small)/Pack::N); }
    { Route r; r.run(); bool ok=r.dist[0]==0; for(int n=0;n<Route::S*Route::S;++n){ bool from=n==0; for(int k=0;k<4;++k){ int m=Route::step(n,k); if(m<0) continue; ok&=r.dist[m]<=r.dist[n]+r.way[k][n]; from|=r.dist[m]+r.way[k^1][m]==r.dist[n]; } ok&=from; } say("no way through the town is shorter",ok); }
    { Text t; t.run(); size_t words=0,many=0; for(size_t i=0;i<Text::N;++i) words+=isalpha(u8(t.in[i]))&&(!i||!isalpha(u8(t.in[i-1]))); for(auto& e:t.list) many+=e.many; say("every word is counted; different words",words==many&&std::is_sorted(t.list.begin(),t.list.end(),[](auto& a,auto& b){return a.many>b.many;}),double(t.list.size())); }
    { Matrix m; m.run(); double e=0; for(int y=0;y<m.N;++y) for(int x=0;x<m.N;++x){ double s=0; for(int k=0;k<m.N;++k) s+=double(m.a[y*m.N+k])*m.b[k*m.N+x]; e=std::max(e,std::fabs(s-m.c[y*m.N+x])); } say("matrix product against the plain sum",e<1e-4,e); }
    { Stars s; s.run(); double e=0,big=0; for(int i=0;i<s.N;++i){ double a=0; for(int j=0;j<s.N;++j){ double dx=double(s.x[j])-s.x[i],dy=double(s.y[j])-s.y[i],dz=double(s.z[j])-s.z[i],r=dx*dx+dy*dy+dz*dz+.01; a+=dx*s.m[j]/(r*std::sqrt(r)); } big=std::max(big,std::fabs(a)); e=std::max(e,std::fabs(a-s.pull[i][0])); } say("gravity against double precision",e/big<1e-4,e/big); }
    { Primes p; p.run(); int n=0; for(u64 v=1000000000001ull;v<1000000004001ull;v+=2){ bool ok=true; for(u64 k=3;k*k<=v&&ok;k+=2) ok=v%k!=0; n+=ok; } say("primes against plain division; primes found",n==p.found,n); }
    { Sort s; s.run(); auto t=s.in; std::sort(t.begin(),t.end()); say("sorted numbers against the library's sorting",t==s.a); }
    { Fourier f; f.run(); double e=0; for(int k=0;k<FFT;k+=37){ double re=0,im=0; for(int i=0;i<FFT;++i){ double w=-2*M_PI*double(i)*k/FFT; re+=f.in[2*i]*std::cos(w)-f.in[2*i+1]*std::sin(w); im+=f.in[2*i]*std::sin(w)+f.in[2*i+1]*std::cos(w); } e=std::max({e,std::fabs(re-f.a[2*k]),std::fabs(im-f.a[2*k+1])}); } say("Fourier transform against its definition",e<1e-3,e); }
    { bool ok=true; tasks({0,1,2,3},.05,ok); say("131,071 tasks are each done once",ok); }
}
