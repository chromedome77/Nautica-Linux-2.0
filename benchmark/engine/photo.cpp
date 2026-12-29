// Photography: the steps from the raw picture of a camera to a finished photo. Pictures are three planes of numbers from 0 to 1.
#include "base.h"

constexpr int S=256;                                             // one tile, as photo programs cut large pictures, so that it stays in the cache
struct Photo3 { int w=S,h=S; vector<float> p[3]; Photo3(int w=S,int h=S):w(w),h(h){ for(auto& c:p) c.resize(size_t(w)*h); } u64 sum() const { return mix(mix(sum_of(p[0]),sum_of(p[1])),sum_of(p[2])); } };

// A landscape made of formulas: a sky, a sun, hills, a lake and a wall with fine lines.
static V view(float u,float v) {
    float hill=.42f+.10f*std::sin(u*5.1f+.6f)+.04f*std::sin(u*17.f)+.012f*std::sin(u*61.f),near=.62f+.06f*std::sin(u*3.3f+2.f)+.015f*std::sin(u*29.f);
    if(v<hill){ float k=v/hill,sx=u-.7f,sy=v-.22f,sun=std::exp(-(sx*sx+sy*sy)*160.f); return {clamp01(.25f+.55f*k+.7f*sun),clamp01(.42f+.25f*k+.5f*sun),clamp01(.78f-.22f*k+.2f*sun)}; }
    float grain=.5f+.5f*std::sin(u*310.f+std::sin(v*190.f)*2.f)*std::sin(v*270.f);
    if(v<near) return {.24f+.16f*grain,.30f+.12f*grain,.22f+.07f*grain};
    if(u>.62f&&u<.88f&&v>.60f&&v<.86f){ float bx=std::fmod(u*46.f+(int(v*60.f)&1)*.5f,1.f),by=std::fmod(v*60.f,1.f); bool gap=bx<.08f||by<.12f; return gap?V{.62f,.60f,.56f}:V{.58f+.1f*grain,.27f,.20f}; }
    float wave=.5f+.5f*std::sin(v*420.f+std::sin(u*35.f)*3.f); return {.10f+.12f*wave,.24f+.16f*wave,.36f+.18f*wave};
}
static const Photo3& clean() { static const Photo3 c=[]{ Photo3 c; for(int y=0;y<S;++y) for(int x=0;x<S;++x){ V s=view(.4f+(x+.5f)/512,.15f+(y+.5f)/512); c.p[0][y*S+x]=s.x; c.p[1][y*S+x]=s.y; c.p[2][y*S+x]=s.z; } return c; }(); return c; }
static Photo3 noisy(float much) { Photo3 n=clean(); Dice d{21}; for(auto& c:n.p) for(auto& v:c) v=clamp01(v+(d.real()+d.real()+d.real()-1.5f)*much); return n; }
static double rms(const Photo3& a,const Photo3& b,int edge=8,int to=0) { double s=0; size_t n=0; for(int c=0;c<3;++c) for(int y=edge;y<(to?to:a.h-edge);++y) for(int x=edge;x<a.w-edge;++x){ double d=a.p[c][y*a.w+x]-b.p[c][y*a.w+x]; s+=d*d; ++n; } return std::sqrt(s/n); }

struct Demosaic : Work {                                         // each pixel of a camera sees one colour: work out the other two, after Malvar, He and Cutler
    vector<float> raw=vector<float>(S*S); Photo3 out; Demosaic(){ auto& c=clean(); for(int y=0;y<S;++y) for(int x=0;x<S;++x) raw[y*S+x]=c.p[(y&1)+(x&1)][y*S+x]; }
    u64 run() override {
        for(int y=2;y<S-2;++y) { const float* r=&raw[y*S]; float *R=&out.p[0][y*S],*G=&out.p[1][y*S],*B=&out.p[2][y*S]; const bool odd=y&1;
            #pragma GCC ivdep
            for(int x=2;x<S-2;++x) { float c=r[x],ns=r[x-S]+r[x+S],we=r[x-1]+r[x+1],n2=r[x-2*S]+r[x+2*S],w2=r[x-2]+r[x+2],di=r[x-S-1]+r[x-S+1]+r[x+S-1]+r[x+S+1];
                float g=(4*c+2*(ns+we)-n2-w2)*.125f,opp=(6*c+2*di-1.5f*(n2+w2))*.125f,hor=(5*c+4*we-di-w2+.5f*n2)*.125f,ver=(5*c+4*ns-di-n2+.5f*w2)*.125f;
                bool col=x&1,green=col!=odd; float same=c; G[x]=green?c:g; float a=green?(odd?ver:hor):(odd?opp:same),b=green?(odd?hor:ver):(odd?same:opp); R[x]=a; B[x]=b; } }
        return out.sum(); }
};

static void across(const float* s,float* o,int w) { for(int x=2;x<w-2;++x) o[x]=(s[x]*6+(s[x-1]+s[x+1])*4+s[x-2]+s[x+2])*(1/16.f); for(int x:{0,1,w-2,w-1}) o[x]=s[x]; }      // 1 4 6 4 1
struct Sharpen : Work { Photo3 in=noisy(.01f),out; vector<float> rows=vector<float>(S*5),soft=vector<float>(S);      // more contrast at edges, but not in the grain of flat areas
    u64 run() override { auto row=[&](int y){ return &rows[size_t(y%5)*S]; };
        for(int c=0;c<3;++c){ int ready=0; float* b=soft.data();
            for(int y=0;y<S;++y){ for(;ready<S&&ready<=y+2;++ready) across(&in.p[c][ready*S],row(ready),S); const float* m=row(y);
                if(y<2||y>=S-2) memcpy(b,m,S*4); else { const float *u=row(y-1),*d=row(y+1),*uu=row(y-2),*dd=row(y+2); for(int x=0;x<S;++x) b[x]=(m[x]*6+(u[x]+d[x])*4+uu[x]+dd[x])*(1/16.f); }
                const float* s=&in.p[c][y*S]; float* o=&out.p[c][y*S]; for(int x=0;x<S;++x){ float d=s[x]-b[x],k=d*d/(d*d+.0004f),v=s[x]+1.2f*d*k; o[x]=v<0?0:v>1?1:v; } } }
        return out.sum(); } };

struct Denoise : Work { Photo3 in,out; vector<float> sum=vector<float>(S*S); float much; Denoise(float noise=.12f):in(noisy(noise)),much(noise){}      // a mean of the pixels around that look alike
    u64 run() override {
        const float limit=1/(much*much*2.5f); std::fill(sum.begin(),sum.end(),0); for(auto& c:out.p) std::fill(c.begin(),c.end(),0);
        for(int top=3;top<S-3;top+=24) for(int dy=-3;dy<=3;++dy) for(int dx=-3;dx<=3;++dx) { float far=1/(1+.12f*(dx*dx+dy*dy)); int off=dy*S+dx;
            for(int y=top;y<std::min(top+24,S-3);++y){ const float *r=&in.p[0][y*S],*g=&in.p[1][y*S],*b=&in.p[2][y*S]; float *R=&out.p[0][y*S],*G=&out.p[1][y*S],*B=&out.p[2][y*S],*W=&sum[y*S];
                #pragma GCC ivdep
                for(int x=3;x<S-3;++x){ float dr=r[x+off]-r[x],dg=g[x+off]-g[x],db=b[x+off]-b[x],e=1+(dr*dr+dg*dg+db*db)*limit,w=far/(e*e); R[x]+=w*r[x+off]; G[x]+=w*g[x+off]; B[x]+=w*b[x+off]; W[x]+=w; } } }
        for(int c=0;c<3;++c) for(int i=0;i<S*S;++i) out.p[c][i]=sum[i]>0?out.p[c][i]/sum[i]:in.p[c][i];
        return out.sum(); } };

struct Colour : Work { static constexpr int L=33; vector<F4> cube=vector<F4>(L*L*L); vector<F4> in=vector<F4>(S*S),out=in;      // a table of 33 x 33 x 33 colours, with values between them worked out
    Colour(bool plain=false){ auto& c=clean(); for(int i=0;i<S*S;++i) in[i]=F4{c.p[0][i],c.p[1][i],c.p[2][i],1};
        for(int b=0;b<L;++b) for(int g=0;g<L;++g) for(int r=0;r<L;++r){ float x=r/32.f,y=g/32.f,z=b/32.f; if(!plain){ float l=.2126f*x+.7152f*y+.0722f*z,k=l*l*(3-2*l); x=clamp01(k+(x-l)*1.25f+.03f); y=clamp01(k+(y-l)*1.15f); z=clamp01(k+(z-l)*1.1f-.02f+.04f*(1-l)); } cube[(b*L+g)*L+r]=F4{x,y,z,1}; } }
    u64 run() override { for(int i=0;i<S*S;++i){ F4 p=in[i]*31.9999f*(32/31.9999f); int r=std::min(int(p[0]),31),g=std::min(int(p[1]),31),b=std::min(int(p[2]),31); float x=p[0]-r,y=p[1]-g,z=p[2]-b; const F4* c=&cube[(b*L+g)*L+r]; const F4* d=c+L*L;
            F4 a0=c[0]+(c[1]-c[0])*x,a1=c[L]+(c[L+1]-c[L])*x,b0=d[0]+(d[1]-d[0])*x,b1=d[L]+(d[L+1]-d[L])*x; a0+=(a1-a0)*y; b0+=(b1-b0)*y; out[i]=a0+(b0-a0)*z; } return sum_of(out); } };

struct Merge : Work { static constexpr int K=3; vector<u16> shot[K][3]; Photo3 light,out; const float time[K]={.25f,1.f,4.f};      // three photos with short, middle and long exposure become one
    static float real(float v,int i){ return v*v*4.f+((i*7)%13==0?2.5f:0.f); }
    Merge(){ for(int k=0;k<K;++k) for(int c=0;c<3;++c){ shot[k][c].resize(S*S); for(int i=0;i<S*S;++i) shot[k][c][i]=u16(std::min(1.f,real(clean().p[c][i],i)*time[k]*.5f)*65535.f+.5f); } }
    u64 run() override { for(int c=0;c<3;++c){ const u16 *a=shot[0][c].data(),*b=shot[1][c].data(),*d=shot[2][c].data(); float *l=light.p[c].data(),*o=out.p[c].data();
            for(int i=0;i<S*S;++i){ float x=a[i]*(1/65535.f),y=b[i]*(1/65535.f),z=d[i]*(1/65535.f),wx=x*(1.0001f-x)+1e-4f,wy=(1-y)*y+(y<.98f?1e-6f:0),wz=(1-z)*z; wy=y<.98f?wy:0; wz=z<.98f?wz:0; float v=(wx*x*8+wy*y*2+wz*z*.5f)/(wx+wy+wz); l[i]=v; o[i]=v*(1+v*(1/16.f))/(1+v); } } return mix(light.sum(),out.sum()); } };

struct Lens : Work { Photo3 in=clean(),out; float k1,k2,red,blue,dark; Lens(bool plain=false):k1(plain?0:-.08f),k2(plain?0:.02f),red(plain?1:1.0015f),blue(plain?1:.9985f),dark(plain?0:.35f){}      // straight lines, no coloured edges, no dark corners
    u64 run() override { const float half=S*.5f,one=1/half; for(int c=0;c<3;++c){ const float* s=in.p[c].data(); float* o=out.p[c].data(); float size=c==0?red:c==2?blue:1;
            for(int y=0;y<S;++y){ float v=(y+.5f)*one-1; for(int x=0;x<S;++x){ float u=(x+.5f)*one-1,r=u*u+v*v,k=(1+r*(k1+r*k2))*size,px=(u*k+1)*half-.5f,py=(v*k+1)*half-.5f; px=std::min(std::max(px,0.f),S-1.001f); py=std::min(std::max(py,0.f),S-1.001f); int ix=int(px),iy=int(py); float fx=px-ix,fy=py-iy; const float* q=s+iy*S+ix; float a=q[0]+(q[1]-q[0])*fx,b=q[S]+(q[S+1]-q[S])*fx; o[y*S+x]=(a+(b-a)*fy)*(1+dark*r); } } } return out.sum(); } };

void photo_tests(vector<Test>& all) {
    const double M=S*S/1e6; auto add=[&](const char* id,const char* name,std::unique_ptr<Work>(*make)()){ all.push_back({id,name,"photo","Photography","Mpixels/s",M,make,nullptr,"all"}); };
    add("raw","RAW Development",made<Demosaic>); add("sharpen","Sharpening",made<Sharpen>); add("denoise","Noise Reduction",made<Denoise>); add("colour","Colour Transformation",made<Colour>); add("hdr","HDR Merging",made<Merge>); add("lens","Lens Correction",made<Lens>);
}
void photo_checks(Checks& say) {
    { Demosaic d; d.run(); double e=rms(d.out,clean()); say("RAW development against the true colours",e<.06,e); }
    { Denoise d; d.run(); double a=rms(d.in,clean(),8,S/4),b=rms(d.out,clean(),8,S/4),c=rms(d.in,clean()),e=rms(d.out,clean()); say("noise left in the smooth sky",b<a*.4,b/a); say("noise and lost detail in the whole photo",e<c*.7,e/c); }
    { Sharpen s; s.run(); double a=0,b=0; for(int i=1;i<S*S;++i){ a+=std::fabs(s.in.p[1][i]-s.in.p[1][i-1]); b+=std::fabs(s.out.p[1][i]-s.out.p[1][i-1]); } say("sharpening makes edges stronger",b>a*1.05&&b<a*3,b/a); }
    { Colour c(true); c.run(); double e=0; for(int i=0;i<S*S;++i) for(int k=0;k<3;++k) e=std::max(e,double(std::fabs(c.in[i][k]-c.out[i][k]))); say("a neutral colour table changes nothing",e<1e-5,e); }
    { Merge m; m.run(); double e=0; for(int c=0;c<3;++c) for(int i=0;i<S*S;++i){ double t=std::min(8.f,Merge::real(clean().p[c][i],i)); e=std::max(e,std::fabs(m.light.p[c][i]-t)/(t+.02)); } say("merged light against the true light",e<.02,e); }
    { Lens l(true); l.run(); double e=rms(l.in,l.out,1); say("a lens without faults changes nothing",e<1e-4,e); }
}

static u8 byte(float v) { return u8(clamp01(v)*255+.5f); }
void photo_scene(const string& path) {                           // left as the camera saw it, right developed, with less noise, sharper and with better colours
    const int W=1280,H=720; vector<u8> rgb(size_t(W)*H*3); vector<float> raw(size_t(W)*H); Dice d{77};
    for(int y=0;y<H;++y) for(int x=0;x<W;++x){ V s=view((x+.5f)/W,(y+.5f)/H); float c=((y&1)+(x&1))==0?s.x:((y&1)+(x&1))==1?s.y:s.z; raw[size_t(y)*W+x]=clamp01(c*.62f+(d.real()+d.real()-1.f)*.09f); }
    auto at=[&](int x,int y){ return raw[size_t(std::clamp(y,0,H-1))*W+std::clamp(x,0,W-1)]; }; Photo3 p(W,H),q(W,H);
    for(int y=0;y<H;++y) for(int x=0;x<W;++x){ float s[3]={},n[3]={}; for(int j=-1;j<=1;++j) for(int i=-1;i<=1;++i){ int xx=std::clamp(x+i,0,W-1),yy=std::clamp(y+j,0,H-1),c=(yy&1)+(xx&1); s[c]+=at(xx,yy); ++n[c]; } for(int c=0;c<3;++c) p.p[c][size_t(y)*W+x]=s[c]/n[c]/.62f; }
    for(int y=0;y<H;++y) for(int x=0;x<W;++x){ float s[3]={},w=0; const size_t i=size_t(y)*W+x; for(int j=-4;j<=4;++j) for(int k=-4;k<=4;++k){ size_t o=size_t(std::clamp(y+j,0,H-1))*W+std::clamp(x+k,0,W-1); float e=0; for(int c=0;c<3;++c){ float v=p.p[c][o]-p.p[c][i]; e+=v*v; } float g=1/(1+.08f*(j*j+k*k))/((1+e*70)*(1+e*70)); w+=g; for(int c=0;c<3;++c) s[c]+=g*p.p[c][o]; } for(int c=0;c<3;++c) q.p[c][i]=s[c]/w; }
    Colour look; for(int y=0;y<H;++y) for(int x=0;x<W;++x){ size_t i=size_t(y)*W+x; u8* o=&rgb[i*3]; if(x<W/2-1){ int c=(y&1)+(x&1); o[0]=o[1]=o[2]=0; o[c]=byte(raw[i]*1.25f); if(c==1) o[1]=byte(raw[i]*.8f); } else if(x<=W/2) o[0]=o[1]=o[2]=255;
        else { float v[3]; for(int c=0;c<3;++c){ float a=q.p[c][i]; int l=x>0?-1:0,u=y>0?-W:0,r=x<W-1?1:0,b=y<H-1?W:0; v[c]=clamp01(a+.7f*(a-.25f*(q.p[c][i+l]+q.p[c][i+r]+q.p[c][i+u]+q.p[c][i+b]))); } int L=Colour::L; F4 k=look.cube[(int(v[2]*32+.5f)*L+int(v[1]*32+.5f))*L+int(v[0]*32+.5f)]; for(int c=0;c<3;++c) o[c]=byte(k[c]+(v[c]*32-int(v[c]*32+.5f))/32.f); } }
    png(path,rgb,W,H);
}
