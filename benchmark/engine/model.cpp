// 3D modelling and animation: meshes that get finer, curved patches, solids cut out of solids, bones, joints, balls and cloth.
#include "base.h"

struct P3 { float x,y,z; };
static P3 operator+(P3 a,P3 b){ return {a.x+b.x,a.y+b.y,a.z+b.z}; } static P3 operator-(P3 a,P3 b){ return {a.x-b.x,a.y-b.y,a.z-b.z}; } static P3 operator*(P3 a,float k){ return {a.x*k,a.y*k,a.z*k}; }
static float dot(P3 a,P3 b){ return a.x*b.x+a.y*b.y+a.z*b.z; } static P3 cross(P3 a,P3 b){ return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x}; } static float size(P3 a){ return std::sqrt(dot(a,a)); } static P3 unit(P3 a){ float l=size(a); return l>0?a*(1/l):a; }

// ---------------------------------------------------------------- modelling
struct Mesh { vector<P3> v; vector<std::array<int,4>> f; };
static Mesh cube() { Mesh m; for(int i=0;i<8;++i) m.v.push_back({i&1?1.f:-1.f,i&2?1.f:-1.f,i&4?1.f:-1.f}); m.f={{0,2,3,1},{4,5,7,6},{0,1,5,4},{2,6,7,3},{0,4,6,2},{1,3,7,5}}; return m; }
static Mesh finer(const Mesh& m) {                               // Catmull and Clark: each face becomes four, and the mesh rounder
    const int V=int(m.v.size()),F=int(m.f.size()),E=2*F; struct Edge{int a,b,id; };  size_t slots=64; while(slots<size_t(E)*2) slots*=2; vector<Edge> table(slots,{-1,-1,-1}); vector<P3> mid(E),ends(E); vector<int> uses(E); int edges=0; vector<std::array<int,4>> of(F);
    Mesh o; o.v.resize(V+F+E); vector<P3> face(V),edge(V); vector<int> many(V);
    for(int f=0;f<F;++f){ P3 c=(m.v[m.f[f][0]]+m.v[m.f[f][1]]+m.v[m.f[f][2]]+m.v[m.f[f][3]])*.25f; o.v[V+f]=c;
        for(int k=0;k<4;++k){ int a=m.f[f][k],b=m.f[f][(k+1)&3]; face[a]=face[a]+c; ++many[a]; int lo=std::min(a,b),hi=std::max(a,b); size_t s=(u32(lo)*2654435761u^u32(hi)*2246822519u)&(slots-1); while(table[s].id>=0&&(table[s].a!=lo||table[s].b!=hi)) s=(s+1)&(slots-1);
            if(table[s].id<0){ table[s]={lo,hi,edges}; ends[edges]=m.v[a]+m.v[b]; mid[edges]={0,0,0}; ++edges; P3 h=(m.v[a]+m.v[b])*.5f; edge[a]=edge[a]+h; edge[b]=edge[b]+h; } int id=table[s].id; mid[id]=mid[id]+c; ++uses[id]; of[f][k]=id; } }
    for(int v=0;v<V;++v){ float n=float(many[v]); o.v[v]=(face[v]*(1/n)+edge[v]*(2/n)+m.v[v]*(n-3))*(1/n); } for(int e=0;e<edges;++e) o.v[V+F+e]=(ends[e]+mid[e])*.25f;
    o.v.resize(V+F+edges); o.f.reserve(size_t(F)*4); for(int f=0;f<F;++f) for(int k=0;k<4;++k) o.f.push_back({m.f[f][k],V+F+of[f][k],V+f,V+F+of[f][(k+3)&3]}); return o;
}
struct Subdivide : Work { Mesh out; u64 run() override { out=cube(); for(int i=0;i<5;++i) out=finer(out); return mix(sum_of(out.v),sum_of(out.f)); } };

struct Tessellate : Work { static constexpr int N=32,K=32; vector<P3> points=vector<P3>(N*16),at=vector<P3>(N*(K+1)*(K+1)),up=at; float b[K+1][4],d[K+1][4];      // curved patches with 16 points each become grids with normals
    Tessellate(){ Dice r{31}; for(int p=0;p<N;++p) for(int i=0;i<16;++i) points[p*16+i]={float(i&3)+r.real()*.3f,r.real()*1.5f,float(i>>2)+r.real()*.3f}; for(int i=0;i<=K;++i){ float t=float(i)/K,s=1-t; b[i][0]=s*s*s; b[i][1]=3*s*s*t; b[i][2]=3*s*t*t; b[i][3]=t*t*t; d[i][0]=-3*s*s; d[i][1]=3*s*s-6*s*t; d[i][2]=6*s*t-3*t*t; d[i][3]=3*t*t; } }
    u64 run() override { size_t n=0; for(int p=0;p<N;++p) for(int j=0;j<=K;++j){ P3 row[4],slope[4]; for(int i=0;i<4;++i){ const P3* c=&points[p*16+i]; row[i]=c[0]*b[j][0]+c[4]*b[j][1]+c[8]*b[j][2]+c[12]*b[j][3]; slope[i]=c[0]*d[j][0]+c[4]*d[j][1]+c[8]*d[j][2]+c[12]*d[j][3]; }
            for(int i=0;i<=K;++i,++n){ P3 u=row[0]*d[i][0]+row[1]*d[i][1]+row[2]*d[i][2]+row[3]*d[i][3],v=slope[0]*b[i][0]+slope[1]*b[i][1]+slope[2]*b[i][2]+slope[3]*b[i][3]; at[n]=row[0]*b[i][0]+row[1]*b[i][1]+row[2]*b[i][2]+row[3]*b[i][3]; up[n]=unit(cross(v,u)); } } return mix(sum_of(at),sum_of(up)); } };

// Solids made of flat pieces, sorted into a tree of planes. Cutting them along these planes gives the whole, the shared part and the rest.
struct Piece { vector<P3> v; P3 n; float w; }; typedef vector<Piece> Solid;
static Piece piece(vector<P3> v) { P3 n=unit(cross(v[1]-v[0],v[2]-v[0])); float w=dot(n,v[0]); return {std::move(v),n,w}; }
static Piece flip(Piece p) { std::reverse(p.v.begin(),p.v.end()); p.n=p.n*-1; p.w=-p.w; return p; }
struct Tree { P3 n{}; float w=0; bool set=false; Solid here; std::unique_ptr<Tree> front,back;
    void split(const Piece& p,Solid& cf,Solid& cb,Solid& f,Solid& b) const { constexpr float e=1e-4f; int kind=0; int k[32]; size_t c=p.v.size(); for(size_t i=0;i<c;++i){ float t=dot(n,p.v[i])-w; k[i]=t<-e?2:t>e?1:0; kind|=k[i]; }
        if(kind==0) (dot(n,p.n)>0?cf:cb).push_back(p); else if(kind==1) f.push_back(p); else if(kind==2) b.push_back(p);
        else { vector<P3> x,y; for(size_t i=0;i<c;++i){ size_t j=(i+1)%c; P3 a=p.v[i],q=p.v[j]; if(k[i]!=2) x.push_back(a); if(k[i]!=1) y.push_back(a); if((k[i]|k[j])==3){ P3 m=a+(q-a)*((w-dot(n,a))/dot(n,q-a)); x.push_back(m); y.push_back(m); } } if(x.size()>2) f.push_back({x,p.n,p.w}); if(y.size()>2) b.push_back({y,p.n,p.w}); } }
    void add(const Solid& s) { if(s.empty()) return; if(!set){ n=s[s.size()/2].n; w=s[s.size()/2].w; set=true; } Solid f,b; for(auto& p:s) split(p,here,here,f,b); if(!f.empty()){ if(!front) front=std::make_unique<Tree>(); front->add(f); } if(!b.empty()){ if(!back) back=std::make_unique<Tree>(); back->add(b); } }
    void invert() { for(auto& p:here) p=flip(p); n=n*-1; w=-w; if(front) front->invert(); if(back) back->invert(); std::swap(front,back); }
    Solid clip(const Solid& s) const { if(!set) return s; Solid f,b; for(auto& p:s) split(p,f,b,f,b); if(front) f=front->clip(f); if(back) b=back->clip(b); else b.clear(); f.insert(f.end(),b.begin(),b.end()); return f; }
    void clip_to(const Tree& t) { here=t.clip(here); if(front) front->clip_to(t); if(back) back->clip_to(t); }
    void all(Solid& s) const { s.insert(s.end(),here.begin(),here.end()); if(front) front->all(s); if(back) back->all(s); } };
static Solid join(const Solid& x,const Solid& y,bool shared) { Tree a,b; a.add(x); b.add(y); if(shared){ a.invert(); b.clip_to(a); b.invert(); a.clip_to(b); b.clip_to(a); } else { a.clip_to(b); b.clip_to(a); b.invert(); b.clip_to(a); b.invert(); } Solid s; b.all(s); a.add(s); if(shared) a.invert(); Solid o; a.all(o); return o; }
static double volume(const Solid& s) { double v=0; for(auto& p:s) for(size_t i=2;i<p.v.size();++i) v+=dot(p.v[0],cross(p.v[i-1],p.v[i]))/6.; return v; }
static Solid ball(P3 c,float r,int n) { Solid s; auto at=[&](int i,int j){ float a=float(M_PI)*2*(i%(2*n))/(2*n),b=float(M_PI)*j/n; return c+P3{std::cos(a)*std::sin(b),std::cos(b),std::sin(a)*std::sin(b)}*r; };
    for(int j=0;j<n;++j) for(int i=0;i<2*n;++i){ if(j==0) s.push_back(piece({at(i,0),at(i+1,1),at(i,1)})); else if(j==n-1) s.push_back(piece({at(i,j),at(i+1,j),at(i,n)})); else { s.push_back(piece({at(i,j),at(i+1,j),at(i+1,j+1)})); s.push_back(piece({at(i,j),at(i+1,j+1),at(i,j+1)})); } } return s; }
static Solid box(P3 c,float r) { Solid s; Mesh m=cube(); for(auto& f:m.f){ vector<P3> v; for(int k:f) v.push_back(c+m.v[k]*r); s.push_back(piece(v)); } return s; }
struct Cut : Work { Solid a=ball({.13f,.07f,-.05f},1.24f,8),b=box({0,0,0},.95f),whole,shared; u64 run() override { whole=join(a,b,false); shared=join(a,b,true); u64 h=whole.size(); for(auto& p:whole) h=mix(h,sum_of(p.v)); for(auto& p:shared) h=mix(h,sum_of(p.v)); return h; } };

struct Transform : Work { static constexpr int N=1<<14; vector<float> in=vector<float>(N*3),out=vector<float>(N*3); int seen=0; float m[16];      // points of a model to places on the screen, and which of them can be seen
    Transform(){ Dice d{33}; for(auto& v:in) v=d.real()*4-2; float a=.6f,c=std::cos(a),s=std::sin(a),f=1.7f,far=20,near=.1f; float r[16]={c*f,0,s*f,0, 0,f*1.6f,0,0, s*(far/(far-near)),0,-c*(far/(far-near)),4, s,0,-c,4.5f}; memcpy(m,r,64); }
    u64 run() override { const float *x=&in[0],*y=&in[N],*z=&in[2*N]; float *X=&out[0],*Y=&out[N],*Z=&out[2*N]; seen=0; int see=0;
        #pragma GCC ivdep
        for(int i=0;i<N;++i){ float w=1/(m[12]*x[i]+m[13]*y[i]+m[14]*z[i]+m[15]); X[i]=(m[0]*x[i]+m[1]*y[i]+m[2]*z[i]+m[3])*w; Y[i]=(m[4]*x[i]+m[5]*y[i]+m[6]*z[i]+m[7])*w; Z[i]=(m[8]*x[i]+m[9]*y[i]+m[10]*z[i]+m[11])*w; see+=(X[i]>-1)&(X[i]<1)&(Y[i]>-1)&(Y[i]<1); }
        seen=see; return mix(sum_of(out),seen); } };

// ---------------------------------------------------------------- animation
struct Q4 { float x,y,z,w; };
static Q4 turn(P3 axis,float a) { float s=std::sin(a/2); return {axis.x*s,axis.y*s,axis.z*s,std::cos(a/2)}; }
static Q4 between(Q4 a,Q4 b,float t) { float d=a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w,s=d<0?-1.f:1.f; d*=s; float p=1-t,q=t; if(d<.9995f){ float o=std::acos(d),k=1/std::sin(o); p=std::sin(p*o)*k; q=std::sin(q*o)*k; } q*=s; return {a.x*p+b.x*q,a.y*p+b.y*q,a.z*p+b.z*q,a.w*p+b.w*q}; }
struct Bone { F4 c[4]; }; static Bone bone(Q4 q,P3 t) { float x=q.x,y=q.y,z=q.z,w=q.w; return {{F4{1-2*(y*y+z*z),2*(x*y+z*w),2*(x*z-y*w),0},F4{2*(x*y-z*w),1-2*(x*x+z*z),2*(y*z+x*w),0},F4{2*(x*z+y*w),2*(y*z-x*w),1-2*(x*x+y*y),0},F4{t.x,t.y,t.z,1}}}; }
static Bone times(const Bone& a,const Bone& b) { Bone r; for(int i=0;i<4;++i) r.c[i]=a.c[0]*b.c[i][0]+a.c[1]*b.c[i][1]+a.c[2]*b.c[i][2]+a.c[3]*b.c[i][3]; return r; }
struct Skeleton : Work { static constexpr int B=64,N=8192; Q4 pose[2][B]; P3 rest[B]; vector<F4> skin=vector<F4>(N),out=skin,weight=skin; vector<std::array<u8,4>> by=vector<std::array<u8,4>>(N); bool still;      // 64 bones move a skin of 8,192 points
    Skeleton(bool still=false):still(still){ Dice d{35}; for(int b=0;b<B;++b){ rest[b]=b?P3{(d.real()-.5f)*.2f,.25f,(d.real()-.5f)*.2f}:P3{0,0,0}; for(auto& p:pose) p[b]=still?Q4{0,0,0,1}:turn(unit(P3{d.real()-.5f,d.real()-.5f,d.real()-.5f}),d.real()*.6f); }
        for(int i=0;i<N;++i){ skin[i]=F4{d.real()-.5f,d.real()*4,d.real()-.5f,1}; F4 w{d.real(),d.real(),d.real(),d.real()}; weight[i]=w/(w[0]+w[1]+w[2]+w[3]); for(auto& k:by[i]) k=u8(d.next()%B); } }
    u64 run() override { Bone world[B],base[B],ready[B]; for(int f=0;f<4;++f){ for(int b=0;b<B;++b){ Bone l=bone(between(pose[0][b],pose[1][b],f*.3f),rest[b]),r=bone({0,0,0,1},rest[b]); int up=(b-1)/2; world[b]=b?times(world[up],l):l; base[b]=b?times(base[up],r):r; Bone back=bone({0,0,0,1},{-base[b].c[3][0],-base[b].c[3][1],-base[b].c[3][2]}); ready[b]=times(world[b],back); }
            for(int i=0;i<N;++i){ F4 p=skin[i],o{}; for(int k=0;k<4;++k){ const Bone& m=ready[by[i][k]]; o+=(m.c[0]*p[0]+m.c[1]*p[1]+m.c[2]*p[2]+m.c[3])*weight[i][k]; } out[i]=o; } } return sum_of(out); } };

struct Reach : Work { static constexpr int N=256,J=16; vector<P3> goal=vector<P3>(N),arm=vector<P3>(N*J); int reached=0; Reach(){ Dice d{37}; for(auto& g:goal) g=unit(P3{d.real()-.5f,d.real()-.5f,d.real()-.5f})*(3+d.real()*10); }      // arms of 16 joints bend until the hand is at its goal (FABRIK)
    u64 run() override { reached=0; for(int n=0;n<N;++n){ P3* j=&arm[n*J]; for(int i=0;i<J;++i) j[i]={std::sin(i*.3f)*.1f,float(i),0}; P3 root=j[0]; float l[J]; for(int i=1;i<J;++i) l[i]=size(j[i]-j[i-1]);
            for(int k=0;k<24;++k){ if(size(j[J-1]-goal[n])<1e-3f){ ++reached; break; } j[J-1]=goal[n]; for(int i=J-2;i>=0;--i) j[i]=j[i+1]+unit(j[i]-j[i+1])*l[i+1]; j[0]=root; for(int i=1;i<J;++i) j[i]=j[i-1]+unit(j[i]-j[i-1])*l[i]; } } return mix(sum_of(arm),reached+1); } };

struct Balls : Work { static constexpr int N=4096,G=24; static constexpr float R=.02f; vector<P3> first=vector<P3>(N),speed0=first,at=first,last=first; vector<int> head=vector<int>(G*G*G),next=vector<int>(N); Balls(){ Dice d{39}; for(int i=0;i<N;++i){ first[i]={R+d.real()*(1-2*R),R+d.real()*(1-2*R),R+d.real()*(1-2*R)}; speed0[i]=P3{d.real()-.5f,d.real()-.5f,d.real()-.5f}*.01f; } }      // 4,096 balls fall and bump into each other
    static int cell(float v){ return std::clamp(int(v*G),0,G-1); }
    u64 run() override { for(int i=0;i<N;++i){ at[i]=first[i]; last[i]=first[i]-speed0[i]; } for(int s=0;s<6;++s) step(); return sum_of(at); }
    void step() { for(int i=0;i<N;++i){ P3 v=(at[i]-last[i])*.999f; last[i]=at[i]; at[i]=at[i]+v+P3{0,-.0004f,0}; }
        std::fill(head.begin(),head.end(),-1); for(int i=0;i<N;++i){ int c=(cell(at[i].z)*G+cell(at[i].y))*G+cell(at[i].x); next[i]=head[c]; head[c]=i; }
        for(int i=0;i<N;++i){ int cx=cell(at[i].x),cy=cell(at[i].y),cz=cell(at[i].z); for(int z=std::max(cz-1,0);z<=std::min(cz+1,G-1);++z) for(int y=std::max(cy-1,0);y<=std::min(cy+1,G-1);++y) for(int x=std::max(cx-1,0);x<=std::min(cx+1,G-1);++x) for(int j=head[(z*G+y)*G+x];j>=0;j=next[j]) if(j>i){ P3 d=at[i]-at[j]; float r=dot(d,d); if(r<4*R*R&&r>0){ float l=std::sqrt(r),k=(2*R-l)/l*.5f; at[i]=at[i]+d*k; at[j]=at[j]-d*k; } } }
        for(auto& p:at){ p.x=std::clamp(p.x,R,1-R); p.y=std::clamp(p.y,R,1-R); p.z=std::clamp(p.z,R,1-R); } } };

struct Cloth : Work { static constexpr int N=64; vector<P3> at=vector<P3>(N*N),last=at; const float gap=1.f/(N-1);      // a cloth that hangs on two corners over a ball
    void hold(int a,int b,float l,float share=.5f){ P3 d=at[b]-at[a]; float s=size(d),k=(s-l)/s; at[a]=at[a]+d*(k*share); at[b]=at[b]-d*(k*share); }
    u64 run() override { for(int y=0;y<N;++y) for(int x=0;x<N;++x) last[y*N+x]=at[y*N+x]={x*gap,1.2f,y*gap}; P3 c{.5f,.75f,.5f}; const P3 p0=at[0],p1=at[N-1];
        for(int s=0;s<12;++s){ for(int i=0;i<N*N;++i){ P3 v=(at[i]-last[i])*.99f; last[i]=at[i]; at[i]=at[i]+v+P3{0,-.0012f,0}; }
            for(int k=0;k<8;++k){ for(int y=0;y<N;++y) for(int x=0;x<N;++x){ if(x+1<N) hold(y*N+x,y*N+x+1,gap); if(y+1<N) hold(y*N+x,(y+1)*N+x,gap); } at[0]=p0; at[N-1]=p1; }
            for(auto& p:at){ P3 d=p-c; float l=size(d); if(l<.3f) p=c+d*(.3f/l); } } return sum_of(at); } };

void model_tests(vector<Test>& all) {
    auto add=[&](const char* id,const char* name,const char* kind,const char* unit,double amount,std::unique_ptr<Work>(*make)()){ all.push_back({id,name,"model",kind,unit,amount,make,nullptr,"all"}); };
    add("subdivide","Mesh Subdivision","Modelling","Mfaces/s",(24+96+384+1536+6144)/1e6,made<Subdivide>); add("patches","Tessellation","Modelling","Mpoints/s",32*33*33/1e6,made<Tessellate>); add("solids","Boolean Operations","Modelling","solids/s",2,made<Cut>); add("transform","Geometry Transformation","Modelling","Mpoints/s",16384/1e6,made<Transform>);
    add("bones","Skeletal Animation","Animation","Mpoints/s",4*8192/1e6,made<Skeleton>); add("reach","Inverse Kinematics","Animation","Karms/s",256/1e3,made<Reach>); add("balls","Particle Physics","Animation","Mparticles/s",6*4096/1e6,made<Balls>); add("cloth","Cloth Simulation","Animation","Mpoints/s",12*4096/1e6,made<Cloth>);
}
void model_checks(Checks& say) {
    { Subdivide s; s.run(); int f=int(s.out.f.size()),v=int(s.out.v.size()); float lo=9,hi=0; for(auto& p:s.out.v){ lo=std::min(lo,size(p)); hi=std::max(hi,size(p)); } say("the finer cube is closed and round; its faces",f==6144&&v==f+2&&hi/lo<1.2f,f); }
    { Tessellate t; t.run(); double e=0; for(int p=0;p<32;++p){ e=std::max(e,double(size(t.at[p*33*33]-t.points[p*16]))); e=std::max(e,double(size(t.at[p*33*33+33*33-1]-t.points[p*16+15]))); } bool ok=true; for(auto& n:t.up) ok&=std::fabs(size(n)-1)<1e-3; say("curved patches begin and end at their corners",e<1e-5&&ok,e); }
    { Cut c; c.run(); double a=volume(c.a),b=volume(c.b),w=volume(c.whole),s=volume(c.shared); say("both solids together: the whole and the shared part have their volume",std::fabs(a+b-w-s)<2e-3*(a+b)&&w>std::max(a,b)&&s<std::min(a,b)&&s>0,a+b-w-s); }
    { Transform t; t.run(); int n=0; for(int i=0;i<t.N;++i){ double x=t.in[i],y=t.in[t.N+i],z=t.in[2*t.N+i],w=t.m[12]*x+t.m[14]*z+t.m[15],X=(t.m[0]*x+t.m[2]*z)/w,Y=t.m[5]*y/w; n+=X>-1&&X<1&&Y>-1&&Y<1; } say("points on the screen; difference to a second count",std::abs(n-t.seen)<=1&&n>100,n-t.seen); }
    { Skeleton s(true); s.run(); double e=0; for(int i=0;i<s.N;++i) for(int k=0;k<3;++k) e=std::max(e,double(std::fabs(s.out[i][k]-s.skin[i][k]))); say("bones at rest don't move the skin",e<1e-4,e); }
    { Reach r; r.run(); double e=0; for(int n=0;n<r.N;++n) for(int i=1;i<r.J;++i){ float l=size(P3{(std::sin(i*.3f)-std::sin((i-1)*.3f))*.1f,1,0}); e=std::max(e,double(std::fabs(size(r.arm[n*r.J+i]-r.arm[n*r.J+i-1])-l))); } say("arms keep their length; hands at their goal",e<1e-3&&r.reached>r.N*.9,r.reached); }
    { Balls b; b.run(); auto deep=[&]{ double s=0; for(int i=0;i<b.N;++i) for(int j=i+1;j<b.N;++j){ P3 d=b.at[i]-b.at[j]; float l=dot(d,d); if(l<4*b.R*b.R) s+=2*b.R-std::sqrt(l); } return s; }; double after=deep(); b.at=b.first; double before=deep(); bool in=true; for(auto& p:b.at) in&=p.y>=0&&p.y<=1; say("balls push each other apart; overlap that is left",in&&after<before*.6,after/before); }
    { Cloth c; c.run(); double s=0; int n=0; for(int y=0;y<c.N;++y) for(int x=0;x+1<c.N;++x){ s+=std::fabs(size(c.at[y*c.N+x+1]-c.at[y*c.N+x])/c.gap-1); ++n; } bool out=true; for(auto& p:c.at) out&=size(p-P3{.5f,.75f,.5f})>=.299f; say("the cloth keeps its size and stays outside the ball; mean stretch",s/n<.1&&out,s/n); }
}

void particle_scene(const string& path) {                        // 60,000 lights that circle around two centres, drawn as light that adds up
    const int W=1280,H=720,N=60000; vector<float> sum(size_t(W)*H*3); Dice d{41}; P3 c[2]={{-.55f,.05f,0},{.6f,-.08f,.1f}}; float mass[2]={1,.6f};
    for(int i=0;i<N;++i){ int k=d.real()<.62f?0:1; float r=.04f+.75f*d.real()*d.real(),a=d.real()*6.2832f,t=k?.9f:-.5f; P3 o{std::cos(a)*r,(d.real()-.5f)*.03f,std::sin(a)*r}; P3 p=c[k]+P3{o.x,o.y*std::cos(t)-o.z*std::sin(t),o.y*std::sin(t)+o.z*std::cos(t)}; float v=std::sqrt(mass[k]/(r+.02f)); P3 g{-std::sin(a)*v,0,std::cos(a)*v}; P3 s{g.x,-g.z*std::sin(t),g.z*std::cos(t)};
        for(int q=0;q<70;++q){ for(int m=0;m<2;++m){ P3 e=c[m]-p; float l=dot(e,e)+.003f; s=s+e*(mass[m]/(l*std::sqrt(l))*.0035f); } p=p+s*.0035f; if(q<40) continue; float z=1.9f+p.z,x=W*.5f+p.x/z*W*.95f,y=H*.5f+p.y/z*W*.95f; int ix=int(x),iy=int(y); if(ix<1||iy<1||ix>=W-1||iy>=H-1) continue; float heat=std::min(1.f,size(s)*.16f),b=.028f/(z*z),fx=x-ix,fy=y-iy; for(int j=0;j<2;++j) for(int n=0;n<2;++n){ float w=b*(n?fx:1-fx)*(j?fy:1-fy); float* o2=&sum[(size_t(iy+j)*W+ix+n)*3]; o2[0]+=w*(.35f+1.5f*heat); o2[1]+=w*(.5f+.55f*heat); o2[2]+=w*(1.5f-.7f*heat); } } }
    vector<u8> rgb(sum.size()); for(size_t i=0;i<sum.size();++i){ static const float under[3]={.0015f,.002f,.006f}; float v=sum[i]*5.f+under[i%3]; rgb[i]=u8(255*std::pow(v/(1+v),.5f)); } png(path,rgb,W,H);
}
