// The graphics card through Vulkan: four of the computing tasks, and real-time 3D pictures of a hall as in a game.
#include "base.h"
#include "vk.h"

#define SHADER(name,file) alignas(4) static const unsigned char name[]={
SHADER(STARS_CODE,)
#embed "../build/stars.comp.spv"
};
SHADER(MATRIX_CODE,)
#embed "../build/matrix.comp.spv"
};
SHADER(HEAT_CODE,)
#embed "../build/heat.comp.spv"
};
SHADER(PHOTO_CODE,)
#embed "../build/photo.comp.spv"
};
SHADER(SCENE_VERT,)
#embed "../build/scene.vert.spv"
};
SHADER(SCENE_FRAG,)
#embed "../build/scene.frag.spv"
};
SHADER(FLAT_VERT,)
#embed "../build/flat.vert.spv"
};
SHADER(FLAT_FRAG,)
#embed "../build/flat.frag.spv"
};

static void must(int e,const char* what) { if(e){ fprintf(stderr,"The graphics card refused %s (Vulkan error %d).\n",what,e); exit(3); } }
static vk::Handle best_device() {                               // a card of its own before a graphics part inside the processor
    if(!vk::open()) return nullptr; vk::U n=16; vk::Handle all[16]; if(vk::EnumeratePhysicalDevices(vk::instance,&n,all)<0||!n) return nullptr; vk::Handle best=nullptr; int rank=0;
    for(vk::U i=0;i<n;++i){ alignas(8) u8 raw[4096]={}; vk::GetPhysicalDeviceProperties(all[i],raw); u32 api,kind; memcpy(&api,raw,4); memcpy(&kind,raw+16,4); int r=kind==2?3:kind==1?2:kind==3?1:0; if(api>=((1u<<22)|(3u<<12))&&r>rank){ best=all[i]; rank=r; } } return best;
}
bool vulkan_there() { static const bool there=best_device()!=nullptr; return there; }

struct Buf { vk::Object it=0,memory=0; u64 at=0; size_t size=0; void* p=nullptr; };
struct Img { vk::Object it=0,view=0; u32 w=0,h=0,format=0,mips=1,aspect=1; };
struct Vulkan {
    vk::Handle card,device,queue,cmd; vk::Object pool,fence; vk::U family=0; vk::MemoryKinds kinds; vector<Buf> all;
    Vulkan():card(best_device()) {
        vk::Family f[16]; vk::U n=16,pick=0; vk::GetPhysicalDeviceQueueFamilyProperties(card,&n,f); while(pick<n&&(f[pick].flags&3)!=3) ++pick; float one=1; vk::QueueInfo q{.family=pick,.priority=&one}; vk::AddressFeatures af; vk::RenderingFeatures rf; rf.next=&af; vk::U features[55]={}; features[19]=1;
        struct { vk::U type=1000221000; void* next=nullptr; vk::U on=1; } scalar; af.next=&scalar; vk::DeviceInfo d{.queue=&q,.features=features}; d.next=&rf; must(vk::CreateDevice(card,&d,nullptr,&device),"a device"); vk::GetDeviceQueue(device,pick,0,&queue); vk::GetPhysicalDeviceMemoryProperties(card,&kinds);
        family=pick; commands(); vk::FenceInfo fi; must(vk::CreateFence(device,&fi,nullptr,&fence),"a fence"); }
    void commands() { vk::PoolInfo p{.family=family}; must(vk::CreateCommandPool(device,&p,nullptr,&pool),"commands"); vk::CommandInfo c{.pool=pool}; must(vk::AllocateCommandBuffers(device,&c,&cmd),"commands"); }
    vk::Object room(const vk::Need& n,vk::U want,bool address) { for(vk::U i=0;i<kinds.count;++i) if((n.kinds>>i&1)&&(kinds.kind[i].flags&want)==want){ vk::AllocateFlags a; vk::Allocate m{.size=n.size,.kind=i}; if(address) m.next=&a; vk::Object o; if(!vk::AllocateMemory(device,&m,nullptr,&o)) return o; } must(-2,"memory"); return 0; }
    Buf buffer(size_t size,const void* from=nullptr,bool near=false) {      // near: the processor can write into it at any time
        Buf b; b.size=size; vk::BufferInfo i{.size=size,.usage=0x20023}; must(vk::CreateBuffer(device,&i,nullptr,&b.it),"a buffer"); vk::Need n; vk::GetBufferMemoryRequirements(device,b.it,&n); b.memory=room(n,near?6:1,true); must(vk::BindBufferMemory(device,b.it,b.memory,0),"memory"); vk::AddressInfo a{.buffer=b.it}; b.at=vk::GetBufferDeviceAddress(device,&a);
        if(near) must(vk::MapMemory(device,b.memory,0,size,0,&b.p),"memory"); if(from){ if(near) memcpy(b.p,from,size); else { Buf s=buffer(size,from,true); go([&]{ vk::Z part[3]={0,0,size}; vk::CmdCopyBuffer(cmd,s.it,b.it,1,part); }); drop(s); } } return b; }
    void drop(Buf& b) { vk::DestroyBuffer(device,b.it,nullptr); vk::FreeMemory(device,b.memory,nullptr); b={}; }
    template<class T> vector<T> get(const Buf& b,size_t n) { Buf s=buffer(n*sizeof(T),nullptr,true); go([&]{ vk::Z part[3]={0,0,n*sizeof(T)}; vk::CmdCopyBuffer(cmd,b.it,s.it,1,part); }); vector<T> v(n); memcpy((void*)v.data(),s.p,n*sizeof(T)); drop(s); return v; }
    template<class R> void go(R record) { vk::Begin b; must(vk::BeginCommandBuffer(cmd,&b),"commands"); record(); fence_in(); must(vk::EndCommandBuffer(cmd),"commands"); vk::Submit s{.commands=&cmd}; must(vk::QueueSubmit(queue,1,&s,fence),"work"); must(vk::WaitForFences(device,1,&fence,1,~0ull),"to finish"); vk::ResetFences(device,1,&fence); }
    void fence_in() { vk::Barrier b{.from=0x18000}; vk::CmdPipelineBarrier(cmd,0x10000,0x14000,0,1,&b,0,nullptr,0,nullptr); }      // everything before is finished before anything after it begins
    vk::Object module(const void* code,size_t size) { vk::ModuleInfo m{.size=size,.code=(const vk::U*)code}; vk::Object o; must(vk::CreateShaderModule(device,&m,nullptr,&o),"a program"); return o; }
    vk::Object layout(vk::U stages,vk::U bytes,const vk::Object* set=nullptr) { vk::Push p{stages,0,bytes}; vk::LayoutInfo l{.sets=set?1u:0u,.set=set,.push=&p}; vk::Object o; must(vk::CreatePipelineLayout(device,&l,nullptr,&o),"a layout"); return o; }
    Img image(u32 w,u32 h,u32 format,u32 usage,u32 mips=1) { Img m; m.w=w; m.h=h; m.format=format; m.mips=mips; m.aspect=format==126?2:1; vk::ImageInfo i{.format=format,.w=w,.h=h,.mips=mips,.usage=usage}; must(vk::CreateImage(device,&i,nullptr,&m.it),"a picture"); vk::Need n; vk::GetImageMemoryRequirements(device,m.it,&n); must(vk::BindImageMemory(device,m.it,room(n,1,false),0),"memory");
        vk::ViewInfo v{.image=m.it,.format=format,.range={.aspect=m.aspect,.mips=mips}}; must(vk::CreateImageView(device,&v,nullptr,&m.view),"a view"); go([&]{ vk::ImageBarrier b{.image=m.it,.range={.aspect=m.aspect,.mips=mips}}; vk::CmdPipelineBarrier(cmd,1,0x10000,0,0,nullptr,0,nullptr,1,&b); }); return m; }
};
struct Compute { Vulkan& v; vk::Object layout,it; vk::U bytes; Compute(Vulkan& v,const void* code,size_t size,vk::U bytes):v(v),layout(v.layout(0x20,bytes)),bytes(bytes){ vk::ComputeInfo c{.stage={.stage=0x20,.module=v.module(code,size)},.layout=layout}; must(vk::CreateComputePipelines(v.device,0,1,&c,nullptr,&it),"a program"); }
    template<class P> void operator()(const P& p,u32 x,u32 y=1){ static_assert(sizeof(P)>=8); vk::CmdBindPipeline(v.cmd,1,it); vk::CmdPushConstants(v.cmd,layout,0x20,0,bytes,&p); vk::CmdDispatch(v.cmd,x,y,1); v.fence_in(); } };

struct Task { const char *id,*name,*unit; double amount; std::function<void()> run; std::function<double()> error; };
static double apart(const float* a,const float* b,size_t n) { double e=0; for(size_t i=0;i<n;++i){ double d=std::fabs(double(a[i])-b[i]); if(!(d<=e)) e=d; } return e; }
static vector<Task> computing(Vulkan& v,bool small) {
    vector<Task> all;
    { int n=small?STARS:65536; auto in=stars(n); Buf a=v.buffer(size_t(n)*16,in.data()),o=v.buffer(size_t(n)*16); auto k=std::make_shared<Compute>(v,STARS_CODE,sizeof STARS_CODE,20); struct P{u64 a,o;int n;} __attribute__((packed)) p{a.at,o.at,n};
      all.push_back({"stars","Particle Simulation","Gpairs/s",double(n)*n/1e9,[=,&v]{ v.go([&]{ (*k)(p,(n+255)/256); }); },[=,&v]{ auto c=cpu_stars(); auto g=v.get<F4>(o,n); double big=0; for(auto& s:c) for(int i=0;i<3;++i) big=std::max(big,double(std::fabs(s[i]))); return apart((float*)c.data(),(float*)g.data(),size_t(n)*4)/big; }}); }
    { int n=small?MATRIX:2048; auto x=table_of(n,11),y=table_of(n,12); Buf a=v.buffer(x.size()*4,x.data()),b=v.buffer(x.size()*4,y.data()),o=v.buffer(x.size()*4); auto k=std::make_shared<Compute>(v,MATRIX_CODE,sizeof MATRIX_CODE,28); struct P{u64 a,b,o;int n;} __attribute__((packed)) p{a.at,b.at,o.at,n};
      all.push_back({"matrix","Matrix Math","GFLOPS",2.*n*n*n/1e9,[=,&v]{ v.go([&]{ (*k)(p,n/16,n/16); }); },[=,&v]{ auto c=cpu_matrix(); auto g=v.get<float>(o,c.size()); return apart(c.data(),g.data(),c.size()); }}); }
    { int n=small?HEAT:8192,pairs=small?HEAT_STEPS/2:4; auto in=table_of(n,13); Buf a=v.buffer(in.size()*4,in.data()),b=v.buffer(in.size()*4,in.data()); auto k=std::make_shared<Compute>(v,HEAT_CODE,sizeof HEAT_CODE,24); struct P{u64 a,b;int w,h;} p{a.at,b.at,n,n},q{b.at,a.at,n,n};
      all.push_back({"heat","Heat Flow","Mcells/s",double(n-2)*(n-2)*pairs*2/1e6,[=,&v]{ v.go([&]{ for(int i=0;i<pairs;++i){ (*k)(p,(n+13)/16,(n+13)/16); (*k)(q,(n+13)/16,(n+13)/16); } }); },[=,&v]{ auto c=cpu_heat(); auto g=v.get<float>(a,c.size()); return apart(c.data(),g.data(),c.size()); }}); }
    { int w=small?320:3840,h=small?180:2160,times=small?1:8; auto in=picture(w,h);      // eight times, as one blur takes less than a millisecond
       Buf a=v.buffer(in.size()*16,in.data()),m=v.buffer(in.size()*16),o=v.buffer(in.size()*16),s=v.buffer(sizeof SOFT,SOFT); auto k=std::make_shared<Compute>(v,PHOTO_CODE,sizeof PHOTO_CODE,36); struct P{u64 a,b,s;int w,h,down;} __attribute__((packed)) p{a.at,m.at,s.at,w,h,0},q{m.at,o.at,s.at,w,h,1}; if(!small) in={};
      all.push_back({"photo","Gaussian Blur","Mpixels/s",double(w)*h*times/1e6,[=,&v]{ v.go([&]{ for(int i=0;i<times;++i){ (*k)(p,(w+15)/16,(h+15)/16); (*k)(q,(w+15)/16,(h+15)/16); } }); },[=,&v]{ auto c=in; photo(in,c,w,h); auto g=v.get<F4>(o,c.size()); return apart((float*)c.data(),(float*)g.data(),c.size()*4); }}); }
    return all;
}

// ---------------------------------------------------------------- the hall
struct M4 { float m[16]; };
static M4 operator*(const M4& a,const M4& b) { M4 r{}; for(int c=0;c<4;++c) for(int k=0;k<4;++k) for(int i=0;i<4;++i) r.m[c*4+i]+=a.m[k*4+i]*b.m[c*4+k]; return r; }
struct V3 { float x,y,z; }; static V3 less(V3 a,V3 b){ return {a.x-b.x,a.y-b.y,a.z-b.z}; } static float dot3(V3 a,V3 b){ return a.x*b.x+a.y*b.y+a.z*b.z; } static V3 cross3(V3 a,V3 b){ return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x}; } static V3 one(V3 a){ float l=1/std::sqrt(dot3(a,a)); return {a.x*l,a.y*l,a.z*l}; }
static M4 looking(V3 from,V3 to) { V3 f=one(less(to,from)),s=one(cross3(f,{0,1,0})),u=cross3(s,f); return {{s.x,u.x,-f.x,0,s.y,u.y,-f.y,0,s.z,u.z,-f.z,0,-dot3(s,from),-dot3(u,from),dot3(f,from),1}}; }
static M4 lens(float f,float wide,float near,float far) { return {{f/wide,0,0,0,0,-f,0,0,0,0,far/(near-far),-1,0,0,near*far/(near-far),0}}; }
static M4 flat(float r,float near,float far) { return {{1/r,0,0,0,0,-1/r,0,0,0,0,-1/(far-near),0,0,0,-near/(far-near),1}}; }
struct Point { V3 at,up; }; struct Thing { V3 at; float turn; V3 size; int kind; V3 colour; float shine; }; struct World { M4 eye,mirrored,sun; V3 place; float time; V3 light; int lamps; F4 lamp[128],glow[128]; };
struct Draw { u32 first,points,thing,things; };

struct Hall {
    static constexpr u32 W=2560,H=1440,DARK=4096,CALLS=20000; Vulkan& v; Img colour,depth,shadow,mirror,far,stone; Buf points,things,world; vector<Draw> draws; Draw box; vk::Object layout,set,main_,mirrored,dark,flat_,flat_layout; vector<Thing> list; u32 calls_from=0;
    struct P { u64 world,points,things; int pass,flags; float w,h; };
    Hall(Vulkan& v):v(v) {
        vector<Point> p; auto quad=[&](Point a,Point b,Point c,Point d){ for(auto& q:{a,b,c,a,c,d}) p.push_back(q); }; u32 from[5]; from[0]=0; quad({{-.5f,0,-.5f},{0,1,0}},{{.5f,0,-.5f},{0,1,0}},{{.5f,0,.5f},{0,1,0}},{{-.5f,0,.5f},{0,1,0}}); from[1]=u32(p.size());
        const int S=96; for(int i=0;i<S;++i){ auto at=[&](int k,float y){ float a=k*2*float(M_PI)/S,r=.5f*(1-.06f*std::pow(std::fabs(std::cos(a*10)),.5f)),t=1-.12f*y*y; return Point{{std::cos(a)*r*t,y,std::sin(a)*r*t},one({std::cos(a)+.35f*std::sin(a*20)*std::sin(a),.05f,std::sin(a)-.35f*std::sin(a*20)*std::cos(a)})}; }; for(int y=0;y<6;++y) quad(at(i,y/6.f),at(i+1,y/6.f),at(i+1,(y+1)/6.f),at(i,(y+1)/6.f)); } from[2]=u32(p.size());
        for(int j=0;j<24;++j) for(int i=0;i<48;++i){ auto at=[&](int a,int b){ float u=a*2*float(M_PI)/48,t=b*float(M_PI)/24; V3 n{std::cos(u)*std::sin(t),std::cos(t),std::sin(u)*std::sin(t)}; return Point{{n.x*.5f,n.y*.5f+.5f,n.z*.5f},n}; }; quad(at(i,j),at(i+1,j),at(i+1,j+1),at(i,j+1)); } from[3]=u32(p.size());
        for(int a=0;a<3;++a) for(int s=-1;s<=1;s+=2){ auto at=[&](float x,float y){ float c[3]; c[a]=s*.5f; c[(a+1)%3]=x; c[(a+2)%3]=y; float n[3]={}; n[a]=float(s); return Point{{c[0],c[1]+.5f,c[2]},{n[0],n[1],n[2]}}; }; quad(at(-.5f,-.5f),at(.5f,-.5f),at(.5f,.5f),at(-.5f,.5f)); } from[4]=u32(p.size());
        vector<Thing> kinds[4]; Dice d{101}; kinds[0].push_back({{0,0,-6},0,{40,1,40},0,{.62f,.60f,.58f},.75f});
        for(int i=0;i<9;++i) for(int s=-1;s<=1;s+=2){ float z=4-i*2.3f,x=s*2.4f; kinds[1].push_back({{x,.22f,z},0,{.62f,3.5f,.62f},1,{.86f,.80f,.72f},.25f}); kinds[3].push_back({{x,0,z},0,{.95f,.22f,.95f},2,{.80f,.74f,.66f},.2f}); kinds[3].push_back({{x,3.72f,z},0,{.95f,.2f,.95f},2,{.80f,.74f,.66f},.2f}); }
        for(int s=-1;s<=1;s+=2) kinds[3].push_back({{s*2.4f,3.92f,-5.2f},0,{.8f,.5f,20.6f},2,{.82f,.76f,.69f},.15f}); for(int i=0;i<9;++i) kinds[3].push_back({{0,4.42f,4-i*2.3f},0,{6.2f,.22f,.4f},2,{.50f,.34f,.24f},.1f}); kinds[3].push_back({{0,0,-16.5f},0,{12,5.5f,.5f},2,{.78f,.66f,.56f},.1f});
        static const V3 tint[6]={{.95f,.95f,.97f},{.85f,.25f,.18f},{.16f,.42f,.75f},{.90f,.66f,.20f},{.20f,.55f,.38f},{.55f,.30f,.70f}}; for(int i=0;i<26;++i){ float r=.25f+.55f*d.real(),z=3-i*.62f,x=(d.real()-.5f)*3.2f; (i%4==3?kinds[3]:kinds[2]).push_back({{x,0,z},d.real()*3,{r,r,r},2,tint[i%6],i%4==3?.3f:.95f}); }
        World w{}; w.lamps=96; for(int i=0;i<96;++i){ int side=i&1?1:-1; float z=4.2f-(i/2)*.42f,x=side*(1.75f+.25f*std::sin(i*2.3f)),y=.35f+.3f*((i/2)%4); float h=i*.61f; V3 g{.55f+.45f*std::sin(h),.45f+.35f*std::sin(h+2.1f),.55f+.45f*std::sin(h+4.2f)}; w.lamp[i]=F4{x,y,z,.45f}; w.glow[i]=F4{g.x*2.2f,g.y*2.2f,g.z*2.2f,1}; kinds[2].push_back({{x,y-.03f,z},0,{.06f,.06f,.06f},3,g,0}); }
        for(int k=0;k<4;++k){ draws.push_back({from[k],from[k+1]-from[k],u32(list.size()),u32(kinds[k].size())}); list.insert(list.end(),kinds[k].begin(),kinds[k].end()); } box={from[3],36,0,1}; calls_from=u32(list.size()); for(u32 i=0;i<CALLS;++i) list.push_back({{(d.real()-.5f)*9,d.real()*4.5f,3-d.real()*14},d.real()*6,{.05f,.05f,.05f},2,tint[i%6],.4f});
        w.place={.75f,1.55f,6.6f}; w.light=one({.62f,.60f,.42f}); M4 up{{1,0,0,0,0,-1,0,0,0,0,1,0,0,0,0,1}},see=lens(1.55f,16/9.f,.1f,60)*looking(w.place,{-.15f,1.45f,-4}); w.eye=see; w.mirrored=see*up; V3 mid{0,1.5f,-5}; w.sun=flat(13,.1f,45)*looking({mid.x+w.light.x*22,mid.y+w.light.y*22,mid.z+w.light.z*22},mid);
        points=v.buffer(p.size()*sizeof(Point),p.data()); things=v.buffer(list.size()*sizeof(Thing),list.data()); world=v.buffer(sizeof w,&w);
        colour=v.image(W,H,37,0x11); depth=v.image(W,H,126,0x20); shadow=v.image(DARK,DARK,126,0x24); mirror=v.image(W/2,H/2,97,0x14); far=v.image(W/2,H/2,126,0x20); stone=marble();
        vk::Object s[3]; vk::SamplerInfo a{.aniso=1,.most=16},b{.mag=0,.min=0,.mip=0,.u=2,.v=2,.w=2},c{.u=2,.v=2,.w=2}; must(vk::CreateSampler(v.device,&a,nullptr,&s[0]),"a sampler"); must(vk::CreateSampler(v.device,&b,nullptr,&s[1]),"a sampler"); must(vk::CreateSampler(v.device,&c,nullptr,&s[2]),"a sampler");
        vk::Binding bs[3]={{0,1,1,0x10},{1,1,1,0x10},{2,1,1,0x10}}; vk::SetLayoutInfo sl{.count=3,.bindings=bs}; vk::Object l,pool; must(vk::CreateDescriptorSetLayout(v.device,&sl,nullptr,&l),"a set"); vk::PoolSize ps{1,3}; vk::SetPoolInfo pi{.sets=1,.size=&ps}; must(vk::CreateDescriptorPool(v.device,&pi,nullptr,&pool),"a set"); vk::SetAllocate sa{.pool=pool,.layouts=&l}; must(vk::AllocateDescriptorSets(v.device,&sa,&set),"a set");
        vk::ImageUse use[3]={{s[0],stone.view},{s[1],shadow.view},{s[2],mirror.view}}; vk::WriteSet ws[3]; for(int i=0;i<3;++i) ws[i]={.set=set,.binding=vk::U(i),.image=&use[i]}; vk::UpdateDescriptorSets(v.device,3,ws,0,nullptr);
        layout=v.layout(0x11,sizeof(P),&l); vk::Object vert=v.module(SCENE_VERT,sizeof SCENE_VERT),frag=v.module(SCENE_FRAG,sizeof SCENE_FRAG); main_=pipeline(vert,frag,37,true); mirrored=pipeline(vert,frag,97,true); dark=pipeline(vert,0,0,true); flat_=pipeline(v.module(FLAT_VERT,sizeof FLAT_VERT),v.module(FLAT_FRAG,sizeof FLAT_FRAG),37,false);
    }
    Img marble() { const int N=1024; vector<u8> t(size_t(N)*N*4); vector<float> grid[7]; Dice d{103}; for(int o=0;o<7;++o){ int n=4<<o; grid[o].resize(size_t(n)*n); for(auto& g:grid[o]) g=d.real(); }
        for(int y=0;y<N;++y) for(int x=0;x<N;++x){ float s=0,k=.5f; for(int o=0;o<7;++o,k*=.55f){ int n=4<<o; float fx=float(x)*n/N,fy=float(y)*n/N; int ix=int(fx),iy=int(fy); fx-=ix; fy-=iy; fx=fx*fx*(3-2*fx); fy=fy*fy*(3-2*fy); auto g=[&](int a,int b){ return grid[o][size_t(b%n)*n+a%n]; }; s+=k*((g(ix,iy)*(1-fx)+g(ix+1,iy)*fx)*(1-fy)+(g(ix,iy+1)*(1-fx)+g(ix+1,iy+1)*fx)*fy); } float vein=std::pow(1-std::fabs(std::sin((s*5+float(x)/N*2)*3.14159f)),6.f),b=.55f+.4f*s-.45f*vein; u8* q=&t[(size_t(y)*N+x)*4]; q[0]=u8(clamp01(b)*255); q[1]=u8(clamp01(b*.97f)*255); q[2]=u8(clamp01(b*.92f+.03f*vein)*255); q[3]=255; }
        Img m=v.image(N,N,37,7,11); Buf b=v.buffer(t.size(),t.data(),true); v.go([&]{ vk::BufferCopy c{.size={N,N,1}}; vk::CmdCopyBufferToImage(v.cmd,b.it,m.it,1,1,&c); v.fence_in(); for(vk::U i=1;i<11;++i){ int a=N>>(i-1),e=N>>i; vk::Blit x{{.mip=i-1},{{0,0,0},{a,a,1}},{.mip=i},{{0,0,0},{e,e,1}}}; vk::CmdBlitImage(v.cmd,m.it,1,m.it,1,1,&x,1); v.fence_in(); } }); v.drop(b); return m; }
    vk::Object pipeline(vk::Object vert,vk::Object frag,vk::U format,bool deep) { vk::Stage st[2]={{.stage=1,.module=vert},{.stage=0x10,.module=frag}}; vk::VertexInput in; vk::Assembly as; vk::Viewports vp; vk::Raster r; if(!format){ r.bias=1; r.constant=1.5f; r.slope=2; } vk::Samples s; vk::Depth z{.test=deep,.write=deep}; vk::Mixing mix_; vk::Blend b{.count=format?1u:0u,.parts=&mix_}; vk::U dyn[2]={0,1}; vk::Dynamic dy{.states=dyn}; vk::PipelineRendering pr{.colours=format?1u:0u,.formats=&format,.depth=deep?126u:0u};
        vk::GraphicsInfo g{.next=&pr,.stages=frag?2u:1u,.stage=st,.input=&in,.assembly=&as,.views=&vp,.raster=&r,.samples=&s,.depth=&z,.blend=&b,.dynamic=&dy,.layout=layout}; vk::Object o; must(vk::CreateGraphicsPipelines(v.device,0,1,&g,nullptr,&o),"a pipeline"); return o; }
    template<class R> void pass(vk::Object pipe,const Img* c,const Img* z,R record) { const Img& any=c?*c:*z; vk::Attachment ca{.view=c?c->view:0,.clear={.66f,.47f,.36f,1}},za{.view=z?z->view:0,.clear={1,0,0,0}}; vk::Rendering r{.w=any.w,.h=any.h,.colours=c?1u:0u,.colour=&ca,.depth=z?&za:nullptr}; vk::CmdBeginRendering(v.cmd,&r); vk::View vw{.w=float(any.w),.h=float(any.h)}; vk::Rect cut{.w=any.w,.h=any.h}; vk::CmdSetViewport(v.cmd,0,1,&vw); vk::CmdSetScissor(v.cmd,0,1,&cut); vk::CmdBindPipeline(v.cmd,0,pipe); vk::CmdBindDescriptorSets(v.cmd,0,layout,0,1,&set,0,nullptr); record(); vk::CmdEndRendering(v.cmd); v.fence_in(); }
    void scene(int which,int flags,const Img& on) { P p{world.at,points.at,things.at,which,flags,float(on.w),float(on.h)}; vk::CmdPushConstants(v.cmd,layout,0x11,0,sizeof p,&p); for(auto& d:draws) vk::CmdDraw(v.cmd,d.points,d.things,d.first,d.thing); }
    void frame(int flags) { if(flags&1) pass(dark,nullptr,&shadow,[&]{ scene(2,flags,shadow); }); if(flags&2) pass(mirrored,&mirror,&far,[&]{ scene(1,flags&~2,mirror); }); pass(main_,&colour,&depth,[&]{ scene(0,flags,colour); }); }
    void frames(int flags,int n=4) { v.go([&]{ for(int i=0;i<n;++i) frame(flags); }); }
    void textures(int n=8) { v.go([&]{ for(int i=0;i<n;++i) pass(flat_,&colour,nullptr,[&]{ vk::CmdDraw(v.cmd,3,1,0,0); }); }); }
    void calls() { v.go([&]{ pass(main_,&colour,&depth,[&]{ P p{world.at,points.at,things.at,0,0,float(W),float(H)}; for(u32 i=0;i<CALLS;++i){ p.flags=int(i&1)<<8; vk::CmdPushConstants(v.cmd,layout,0x11,0,sizeof p,&p); vk::CmdDraw(v.cmd,box.points,1,box.first,calls_from+i); } }); }); }
    vector<u8> read() { Buf b=v.buffer(size_t(W)*H*4,nullptr,true); v.go([&]{ vk::BufferCopy c{.size={W,H,1}}; vk::CmdCopyImageToBuffer(v.cmd,colour.it,1,b.it,1,&c); }); vector<u8> t(size_t(W)*H*4); memcpy(t.data(),b.p,t.size()); v.drop(b); return t; }
};
struct Game { const char *id,*name,*unit; double amount; std::function<void()> run; };
// Each run() keeps the card busy for about 8 ms, so that waiting for it hardly counts.
static vector<Game> games(Hall& h) { return {{"calls","Draw Calls","Mcalls/s",Hall::CALLS/1e6,[&]{h.calls();}},{"lights","Dynamic Lighting","pictures/s",4,[&]{h.frames(4);}},{"shadows","Shadows","pictures/s",16,[&]{h.frames(1,16);}},{"mirrors","Reflections","pictures/s",32,[&]{h.frames(2,32);}},{"hall","Architecture Scene","pictures/s",4,[&]{h.frames(7);}},{"textures","Texture Sampling","Gsamples/s",double(Hall::W)*Hall::H*32*8/1e9,[&]{h.textures();}}}; }

template<class R> static double rate(R run,double seconds) { double end=now()+.25; while(now()<end) run(); double best=0; for(int r=0;r<3;++r){ double a=now(),t; int n=0; do{ run(); ++n; t=now()-a; }while(t<seconds/3); best=std::max(best,n/t); } return best; }
int vulkan(double seconds) {
    if(!vulkan_there()) { fprintf(stderr,"No graphics card with Vulkan 1.3 was found.\n"); return 0; } int bad=0; Settled here; { Vulkan v; vector<bool> good; for(auto& t:computing(v,true)){ t.run(); good.push_back(t.error()<=.004); }
    { auto all=computing(v,false); for(size_t i=0;i<all.size();++i){ auto& t=all[i]; double r=rate(t.run,seconds); bad+=!good[i]; tell("vulkan","vulkan",t.id,t.name,"Vulkan",t.unit,r*t.amount,good[i]); } } }
    // A device of its own, and the draw calls first: with the memory of other tasks on the same device, the driver sometimes needs 30 times as long to draw them.
    Vulkan v; Hall h(v); for(auto& g:games(h)){ g.run(); u64 first=sum_of(h.read()); double r=rate(g.run,seconds); bool same=sum_of(h.read())==first; bad+=!same; tell("gaming","gaming",g.id,g.name,"Gaming",g.unit,r*g.amount,same); } return bad;
}
void vulkan_checks(Checks& say) {
    if(!vulkan_there()) return; Vulkan v; for(auto& t:computing(v,true)){ t.run(); double e=t.error(); say(string("Vulkan and processor agree: ")+t.name,e<=.004,e); }
    Hall h(v); auto shot=[&](int f){ h.frames(f,1); return h.read(); }; auto plain=shot(0),dark=shot(1),lamps=shot(4),mirror=shot(2); size_t n=plain.size(),darker=0,wrong=0,brighter=0,wrong2=0,changed=0,top=0; for(size_t i=0;i<n;++i){ if(i%4==3) continue; darker+=dark[i]+2<plain[i]; wrong+=dark[i]>plain[i]+1; brighter+=lamps[i]>plain[i]+2; wrong2+=lamps[i]+1<plain[i]; bool c=std::abs(int(mirror[i])-plain[i])>2; changed+=c; top+=c&&i<n/3; }
    say("shadows only make the picture darker; part that is darker",!wrong&&darker>n/50,double(darker)/n); say("lamps only make it brighter; part that is brighter",!wrong2&&brighter>n/50,double(brighter)/n); say("reflections are on the floor alone; part that changes",changed>n/50&&!top,double(changed)/n);
    h.textures(); auto t=h.read(); double s=0; for(size_t i=0;i<n;i+=4) s+=t[i]; s/=n/4; say("32 looks into the texture give its mean brightness",s>90&&s<200,s); h.calls(); auto c=h.read(); size_t hit=0; for(size_t i=0;i<n;i+=4) hit+=std::abs(int(c[i])-168)>3||std::abs(int(c[i+1])-120)>3; say("20,000 single calls draw boxes; part of the picture",hit>n/4/20,double(hit)/(n/4));
}
bool vulkan_scene(const string& path) { if(!vulkan_there()) return false; Vulkan v; Hall h(v); h.frames(7,1); auto t=h.read(); const int W=Hall::W/2,H=Hall::H/2; vector<u8> rgb(size_t(W)*H*3); for(int y=0;y<H;++y) for(int x=0;x<W;++x) for(int c=0;c<3;++c){ auto at=[&](int i,int j){ return t[(size_t(y*2+j)*Hall::W+x*2+i)*4+c]; }; rgb[(size_t(y)*W+x)*3+c]=u8((at(0,0)+at(1,0)+at(0,1)+at(1,1)+2)/4); } png(path,rgb,W,H); return true; }
