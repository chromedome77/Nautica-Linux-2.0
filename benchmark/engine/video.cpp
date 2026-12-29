// Video: scaling, finding motion, grading, and a small codec of our own (motion from the picture before, a cosine transform of 8 x 8 pixels, and short codes for small numbers).
#include "base.h"

constexpr int W=640,H=352;                                       // a tile of a video, whole blocks of 16
struct Frame { vector<u8> y=vector<u8>(W*H),u=vector<u8>(W*H/4),v=vector<u8>(W*H/4); u64 sum() const { return mix(mix(sum_of(y),sum_of(u)),sum_of(v)); } };
static Frame shot(int t) {                                       // a camera that moves over a pattern, and a ball that rolls through
    Frame f; auto at=[&](float x,float y){ x+=t*3; y+=t; return .5f+.18f*std::sin(x*.031f)*std::cos(y*.043f)+.12f*std::sin(x*.17f+y*.09f)+.07f*std::sin(x*.53f)*std::sin(y*.47f); };
    float bx=120+t*7,by=180-t*2;
    for(int y=0;y<H;++y) for(int x=0;x<W;++x){ float dx=x-bx,dy=y-by,r=dx*dx+dy*dy; f.y[y*W+x]=u8(16+219*clamp01(r<1600?.85f-r/3200:at(x,y))); }
    for(int y=0;y<H/2;++y) for(int x=0;x<W/2;++x){ float dx=2*x-bx,dy=2*y-by; bool in=dx*dx+dy*dy<1600; float a=at(2*x,2*y); f.u[y*W/2+x]=in?90:u8(110+40*a); f.v[y*W/2+x]=in?200:u8(150-40*a); }
    return f;
}
typedef char B16 __attribute__((vector_size(16))); typedef long long L2 __attribute__((vector_size(16)));
static int differ(const u8* a,const u8* b,int stride) { L2 s{}; for(int y=0;y<16;++y){ B16 p,q; memcpy(&p,a+y*stride,16); memcpy(&q,b+y*stride,16); s+=(L2)__builtin_ia32_psadbw128(p,q); } return int(s[0]+s[1]); }
struct Move { int8_t x,y; };
static Move look(const u8* now_,const u8* old,int bx,int by,int reach) {      // the place in the old picture that looks most like this block: every place is tried
    const u8* here=now_+by*W+bx; int best=differ(here,old+by*W+bx,W); Move m{0,0};
    for(int dy=-reach;dy<=reach;++dy) for(int dx=-reach;dx<=reach;++dx){ int x=bx+dx,y=by+dy; if(x<0||y<0||x+16>W||y+16>H) continue; int s=differ(here,old+y*W+x,W)+(std::abs(dx)+std::abs(dy))*2; if(s<best){ best=s; m={int8_t(dx),int8_t(dy)}; } } return m;
}

struct Scale : Work { static constexpr int OW=W*3/2,OH=H*3/2; Frame in=shot(0); vector<float> mid=vector<float>(size_t(OW)*H); vector<u8> out=vector<u8>(size_t(OW)*OH);      // one and a half times larger, with a cubic curve through four pixels
    static void curve(float t,float* k){ k[0]=t*(-.5f+t*(1-.5f*t)); k[1]=1+t*t*(-2.5f+1.5f*t); k[2]=t*(.5f+t*(2-1.5f*t)); k[3]=t*t*(-.5f+.5f*t); }
    u64 run() override { static const auto ks=[]{ std::array<std::array<float,4>,3> k; for(int i=0;i<3;++i) curve(std::fmod((i+.5f)/1.5f-.5f+1,1.f),k[i].data()); return k; }();
        for(int y=0;y<H;++y) for(int x=0;x<OW;++x){ int ix=int(std::floor((x+.5f)/1.5f-.5f)); const float* k=ks[x%3].data(); float s=0; for(int i=0;i<4;++i) s+=k[i]*in.y[y*W+std::clamp(ix+i-1,0,W-1)]; mid[size_t(y)*OW+x]=s; }
        for(int y=0;y<OH;++y){ int iy=int(std::floor((y+.5f)/1.5f-.5f)); const float* k=ks[y%3].data(); const float* r[4]; for(int i=0;i<4;++i) r[i]=&mid[size_t(std::clamp(iy+i-1,0,H-1))*OW]; u8* o=&out[size_t(y)*OW]; for(int x=0;x<OW;++x){ float v=r[0][x]*k[0]+r[1][x]*k[1]+r[2][x]*k[2]+r[3][x]*k[3]+.5f; o[x]=u8(v<0?0:v>255?255:v); } }
        return sum_of(out); } };

struct Motion : Work { Frame a=shot(0),b=shot(1); vector<Move> moves=vector<Move>(W/16*(H/16)); u64 run() override { for(int y=0;y<H/16;++y) for(int x=0;x<W/16;++x) moves[y*(W/16)+x]=look(b.y.data(),a.y.data(),x*16,y*16,8); return sum_of(moves); } };

struct Grade : Work { Frame in=shot(2); vector<float> out[3]; Grade(){ for(auto& o:out) o.resize(W*H); }      // to red, green and blue, then darker shadows, warmer lights and more colour
    u64 run() override { for(int y=0;y<H;++y){ const u8 *Y=&in.y[y*W],*U=&in.u[y/2*(W/2)],*C=&in.v[y/2*(W/2)]; float *R=&out[0][y*W],*G=&out[1][y*W],*B=&out[2][y*W];
            #pragma GCC ivdep
            for(int x=0;x<W;++x){ float l=(Y[x]-16)*(1/219.f),u=(U[x/2]-128)*(1/224.f),v=(C[x/2]-128)*(1/224.f),r=l+1.5748f*v,g=l-.1873f*u-.4681f*v,b=l+1.8556f*u; r=tone(std::max(r*1.08f-.02f,0.f)); g=tone(std::max(g*1.02f-.02f,0.f)); b=tone(std::max(b*.96f-.01f,0.f)); float m=.2126f*r+.7152f*g+.0722f*b; R[x]=m+(r-m)*1.3f; G[x]=m+(g-m)*1.3f; B[x]=m+(b-m)*1.3f; } }
        return mix(mix(sum_of(out[0]),sum_of(out[1])),sum_of(out[2])); } };

// ---------------------------------------------------------------- the codec
struct Bits { vector<u8> out; u64 hold=0; int n=0; void put(u32 v,int k){ hold=hold<<k|v; n+=k; while(n>=8){ n-=8; out.push_back(u8(hold>>n)); } } void number(u32 v){ ++v; int k=32-__builtin_clz(v); put(0,k-1); put(v,k); } void whole(int v){ number(v>0?2*v-1:-2*v); } void end(){ if(n) put(0,8-n); } };
struct Reader { const u8 *p,*e; u64 hold=0; int n=0; void fill(){ while(n<=48){ hold=hold<<8|(p<e?*p:0); ++p; n+=8; } } u32 get(int k){ fill(); n-=k; return u32(hold>>n)&u32((1ull<<k)-1); } u32 number(){ fill(); int z=0; while(z<24&&!(hold>>(n-1-z)&1)) ++z; return get(2*z+1)-1; } int whole(){ u32 v=number(); return v&1?int(v+1)/2:-int(v/2); } };
static const auto COS=[]{ std::array<std::array<float,8>,8> c; for(int k=0;k<8;++k) for(int i=0;i<8;++i) c[k][i]=float((k?.5:std::sqrt(.125))*std::cos((2*i+1)*k*M_PI/16)); return c; }();
static const auto ZIG=[]{ std::array<u8,64> z; int n=0; for(int s=0;s<15;++s) for(int i=0;i<=s;++i){ int y=s&1?i:s-i,x=s-y; if(x<8&&y<8) z[n++]=u8(y*8+x); } return z; }();
static void across(const F8* in,F8* out,bool back) { for(int k=0;k<8;++k){ F8 s{}; for(int i=0;i<8;++i) s+=in[i]*(back?COS[i][k]:COS[k][i]); out[k]=s; } }
static void turn(F8* m) { for(int y=0;y<8;++y) for(int x=y+1;x<8;++x){ float t=m[y][x]; m[y][x]=m[x][y]; m[x][y]=t; } }
static void transform(F8* m,bool back) { F8 t[8]; across(m,t,back); turn(t); across(t,m,back); turn(m); }
static int step_of(int i,int q) { return q+q*((i>>3)+(i&7))/4; }                 // fine detail may be coarser
static void rebuild(const int* c,const u8* guess,int gs,u8* out,int stride,int q) { F8 m[8]; for(int i=0;i<64;++i) ((float*)m)[i]=float(c[i]*step_of(i,q)); transform(m,true); for(int y=0;y<8;++y) for(int x=0;x<8;++x){ float v=((float*)m)[y*8+x]+(guess?guess[y*gs+x]:128)+.5f; out[y*stride+x]=u8(v<0?0:v>255?255:v); } }
static void block(Bits& b,const u8* in,const u8* guess,int gs,u8* out,int stride,int q) {
    F8 m[8]; for(int y=0;y<8;++y) for(int x=0;x<8;++x) ((float*)m)[y*8+x]=float(in[y*stride+x]-(guess?guess[y*gs+x]:128)); transform(m,false);
    int c[64],last=-1; for(int i=0;i<64;++i) c[i]=int(std::lround(((float*)m)[i]/step_of(i,q))); for(int i=0;i<64;++i) if(c[ZIG[i]]) last=i;
    b.number(last+1); for(int i=0,run=0;i<=last;++i){ int v=c[ZIG[i]]; if(!v){ ++run; continue; } b.number(run); b.whole(v); run=0; }
    rebuild(c,guess,gs,out,stride,q);
}
static void unblock(Reader& r,const u8* guess,int gs,u8* out,int stride,int q) { int c[64]={},last=int(r.number())-1; for(int i=0;i<=last&&i<64;++i){ i+=int(r.number()); if(i>63) break; c[ZIG[i]]=r.whole(); } rebuild(c,guess,gs,out,stride,q); }
template<class Each> static void blocks(Frame& now_,const Frame* old,int x,int y,Move m,Each each) {      // four blocks of light, two of colour
    for(int k=0;k<4;++k){ int bx=x+(k&1)*8,by=y+(k>>1)*8; each(0,by*W+bx,old?&old->y[(by+m.y)*W+bx+m.x]:nullptr,&now_.y[by*W+bx],W); }
    int cx=x/2,cy=y/2,mx=std::clamp(cx+(m.x>>1),0,W/2-8),my=std::clamp(cy+(m.y>>1),0,H/2-8); each(1,cy*(W/2)+cx,old?&old->u[my*(W/2)+mx]:nullptr,&now_.u[cy*(W/2)+cx],W/2); each(2,cy*(W/2)+cx,old?&old->v[my*(W/2)+mx]:nullptr,&now_.v[cy*(W/2)+cx],W/2);
}
constexpr int FRAMES=4,Q=8;
struct Film { vector<Frame> in,seen=vector<Frame>(FRAMES); Film(){ for(int i=0;i<FRAMES;++i) in.push_back(shot(i)); }
    vector<u8> encode() { Bits b; b.out.reserve(1<<18); for(int f=0;f<FRAMES;++f){ const Frame* old=f?&seen[f-1]:nullptr; for(int y=0;y<H;y+=16) for(int x=0;x<W;x+=16){ Move m{0,0}; if(old){ m=look(in[f].y.data(),old->y.data(),x,y,4); b.whole(m.x); b.whole(m.y); }
                blocks(seen[f],old,x,y,m,[&](int plane,int at,const u8* guess,u8* out,int stride){ const u8* s=(plane==0?in[f].y:plane==1?in[f].u:in[f].v).data()+at; block(b,s,guess,stride,out,stride,Q); }); } } b.end(); return b.out; } };
static void decode(const vector<u8>& s,vector<Frame>& out) { Reader r{s.data(),s.data()+s.size()}; for(int f=0;f<FRAMES;++f){ const Frame* old=f?&out[f-1]:nullptr; for(int y=0;y<H;y+=16) for(int x=0;x<W;x+=16){ Move m{0,0}; if(old){ int mx=r.whole(),my=r.whole(); m={int8_t(std::clamp(mx,-x,W-16-x)),int8_t(std::clamp(my,-y,H-16-y))}; } blocks(out[f],old,x,y,m,[&](int,int,const u8* guess,u8* o,int stride){ unblock(r,guess,stride,o,stride,Q); }); } } }
struct Encode : Work { Film film; u64 run() override { return sum_of(film.encode()); } };
struct Decode : Work { vector<u8> stream=Film().encode(); vector<Frame> out=vector<Frame>(FRAMES); u64 run() override { decode(stream,out); u64 s=1; for(auto& f:out) s=mix(s,f.sum()); return s; } };

void video_tests(vector<Test>& all) {
    const double M=W*H/1e6; auto add=[&](const char* id,const char* name,double amount,std::unique_ptr<Work>(*make)()){ all.push_back({id,name,"video","Videography","Mpixels/s",amount,make,nullptr,"all"}); };
    add("scale","Frame Scaling",M*2.25,made<Scale>); add("motion","Motion Estimation",M,made<Motion>); add("grade","Colour Grading",M,made<Grade>); add("encode","Video Encoding",M*FRAMES,made<Encode>); add("decode","Video Decoding",M*FRAMES,made<Decode>);
}
void video_checks(Checks& say) {
    { Scale s; std::fill(s.in.y.begin(),s.in.y.end(),77); s.run(); bool ok=true; for(u8 v:s.out) ok&=v==77; Scale t; for(int y=0;y<H;++y) for(int x=0;x<W;++x) t.in.y[y*W+x]=u8(20+x/4); t.run(); double e=0; for(int x=30;x<Scale::OW-30;++x) e=std::max(e,std::fabs(t.out[100*Scale::OW+x]-(20+((x+.5)/1.5-.5)/4))); say("scaled video keeps plain areas and slopes",ok&&e<1.3,e); }
    { Motion m; m.run(); int good=0,all=0; for(int y=1;y<H/16-1;++y) for(int x=8+3;x<W/16-1;++x){ auto v=m.moves[y*(W/16)+x]; ++all; good+=v.x==3&&v.y==1; } say("the movement of the camera is found; part of the blocks",good>all*.95,double(good)/all); }
    { Film f; auto s=f.encode(); vector<Frame> out(FRAMES); decode(s,out); bool same=true; double e=0; size_t raw=0; for(int i=0;i<FRAMES;++i){ same&=out[i].y==f.seen[i].y&&out[i].u==f.seen[i].u&&out[i].v==f.seen[i].v; for(int k=0;k<W*H;++k){ double d=double(out[i].y[k])-f.in[i].y[k]; e+=d*d; } raw+=W*H*3/2; }
      double db=10*std::log10(255*255/(e/(W*H*FRAMES))); say("decoded video is what the encoder saw",same); say("quality of the video in dB",db>34,db); say("size of the video against the pictures",s.size()<raw/8,double(s.size())/raw); }
    { Grade g; g.run(); bool ok=true; for(auto& p:g.out) for(float v:p) ok&=std::isfinite(v)&&v>-.6f&&v<1.7f; say("graded colours stay in their range",ok); }
}
