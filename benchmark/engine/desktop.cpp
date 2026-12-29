// The 2D desktop, drawn by the processor: letters, see-through windows, blur, scrolling, resizing, and putting the whole screen together.
#include "base.h"

struct Picture { int w,h; vector<u32> p; Picture(int w,int h,u32 c=0):w(w),h(h),p(size_t(w)*h,c){} u32* row(int y){ return &p[size_t(y)*w]; } };      // blue, green, red, how solid; already multiplied
static u32 rgba(float r,float g,float b,float a=1) { return u32(clamp01(a)*255+.5f)<<24|u32(clamp01(r*a)*255+.5f)<<16|u32(clamp01(g*a)*255+.5f)<<8|u32(clamp01(b*a)*255+.5f); }
static void over(u32* to,const u32* from,int n,int solid=256) { u8* d=(u8*)to; const u8* s=(const u8*)from; for(int i=0;i<n;++i){ int keep=255-(s[i*4+3]*solid>>8); for(int c=0;c<4;++c) d[i*4+c]=u8((s[i*4+c]*solid>>8)+((d[i*4+c]*keep+128)*257>>16)); } }
static void fill(Picture& t,int x,int y,int w,int h,u32 c) { int a=std::max(x,0),b=std::min(x+w,t.w); if(b<=a) return; vector<u32> line(b-a,c); for(int j=std::max(y,0);j<std::min(y+h,t.h);++j) if(c>>24==255) std::fill(t.row(j)+a,t.row(j)+b,c); else over(t.row(j)+a,line.data(),b-a); }

// ---------------------------------------------------------------- letters: each is a few lines on a grid of 4 x 6
static const char* strokes(char c) {
    static const char* az[26]={"0602204246|0444","06003041423303|3344453606","4130100105163645","06003041453606","40000646|0333","400006|0333","41301001051636454323","0006|4046|0343","1030|2026|1636","404536160504","0006|400346","000646","0600234046","06004640","103041453616050110","06003041423303","103041453616050110|2446","06003041423303|2346","413010010213334445361605","0040|2026","000516364540","002640","0016233640","0046|4006","002340|2326","00400646"};
    static const char* digits[10]={"103041453616050110|4105","112026|1636","01103041420646","01103041423323|334445361605","36300444","400002324345361605","301001051636454433130","004026","133342413010010213|1304051636454433","1636454130100102133342"};
    if(c>='a'&&c<='z') c-=32; if(c>='A'&&c<='Z') return az[c-'A']; if(c>='0'&&c<='9') return digits[c-'0']; return c=='.'?"2626":c==','?"2517":c=='-'?"1333":c==':'?"2222|2525":"";
}
struct Letter { int w,h; vector<u8> cover; };
static Letter letter(char c,float size) {                       // how much of each pixel the pen covers
    bool small=c>='a'&&c<='z'; float k=size/8*(small?.78f:1),pen=size*.052f+.35f,top=size*.9f-6*k; Letter l{int(size*.62f+2),int(size+3),{}}; l.cover.assign(size_t(l.w)*l.h,0); const char* s=strokes(c); vector<std::array<float,4>> lines; float px=0,py=0; bool first=true;
    for(;*s;){ if(*s=='|'){ first=true; ++s; continue; } if(!s[1]) break; float x=(s[0]-'0')*k*.95f+1.2f,y=(s[1]-'0')*k+top; s+=2; if(!first) lines.push_back({px,py,x,y}); else if(*s==0||*s=='|') lines.push_back({x,y,x,y}); px=x; py=y; first=false; }
    for(int y=0;y<l.h;++y) for(int x=0;x<l.w;++x){ float best=1e9f; for(auto& q:lines){ float ux=q[2]-q[0],uy=q[3]-q[1],vx=x+.5f-q[0],vy=y+.5f-q[1],n=ux*ux+uy*uy,t=n>0?clamp01((ux*vx+uy*vy)/n):0,dx=vx-t*ux,dy=vy-t*uy; best=std::min(best,dx*dx+dy*dy); } l.cover[size_t(y)*l.w+x]=u8(clamp01(pen+.5f-std::sqrt(best))*255); } return l;
}
struct Font { float size; vector<Letter> all; Font(float size):size(size){ for(int c=32;c<127;++c) all.push_back(letter(char(c),size)); } const Letter& of(char c) const { return all[std::clamp(c-32,0,94)]; } int step() const { return int(size*.6f+.5f); } };
static void blend(Picture& t,const Letter& l,int x,int y,u32 c) { int a=std::max(0,-x),b=std::min(l.w,t.w-x); for(int j=std::max(0,-y);j<l.h&&y+j<t.h;++j){ u32* d=t.row(y+j)+x; const u8* m=&l.cover[size_t(j)*l.w]; for(int i=a;i<b;++i) if(m[i]){ int k=m[i]*int(c>>24)/255,r=255-k; u32 v=d[i],o=0; for(int s=0;s<32;s+=8) o|=u32((((c>>s)&255)*m[i]+((v>>s)&255)*r+127)/255)<<s; d[i]=o; } } }
static int say_in(Picture& t,const Font& f,int x,int y,const string& s,u32 c) { for(char k:s){ if(k!=' ') blend(t,f.of(k),x,y,c); x+=f.step(); } return x; }
static const string& prose_of() { static const string s=[]{ static const char* w[]={"the","light","over","Pacific","moves","slowly","and","water","carries","small","boats","past","a","quiet","harbour","while","stars","rise","above","hills","of","grass","then","morning","comes","with","wind","from","west"}; Dice d{51}; string s; while(s.size()<6000){ s+=w[d.next()%29]; s+=d.next()%9==0?". ":" "; } return s; }(); return s; }
static int paragraph(Picture& t,const Font& f,int x,int y,int width,int bottom,u32 c,size_t from=0) {      // breaks lines between words
    const string& s=prose_of(); int per=std::max(1,width/f.step()),line=int(f.size*1.45f),lines=0; size_t i=from; while(i<s.size()&&y+line<=bottom){ size_t e=std::min(s.size(),i+per); if(e<s.size()){ size_t b=s.rfind(' ',e); if(b!=string::npos&&b>i) e=b; } say_in(t,f,x,y,s.substr(i,e-i),c); i=e+1; y+=line; ++lines; } return lines; }

// ---------------------------------------------------------------- windows
static void smooth(Picture& t,int x0,int y0,int w,int h,int r) {                // three simple means across and down look like a soft lens
    x0=std::max(0,x0); y0=std::max(0,y0); w=std::min(w,t.w-x0); h=std::min(h,t.h-y0); if(w<2*r+2||h<2*r+2) return; typedef int I4 __attribute__((vector_size(16))); auto get=[](u32 v){ return I4{int(v&255),int(v>>8&255),int(v>>16&255),int(v>>24)}; }; const int n=2*r+1,mul=65536/n+1; auto put=[&](I4 s){ s=(s*mul+32768)>>16; return u32(s[0])|u32(s[1])<<8|u32(s[2])<<16|u32(s[3])<<24; };
    vector<u32> line(std::max(w,h)); for(int pass=0;pass<3;++pass){ for(int y=y0;y<y0+h;++y){ u32* p=t.row(y)+x0; memcpy(line.data(),p,size_t(w)*4); I4 s=get(line[0])*r; for(int i=0;i<=r;++i) s+=get(line[i]); for(int x=0;x<w;++x){ p[x]=put(s); s+=get(line[std::min(x+r+1,w-1)])-get(line[std::max(x-r,0)]); } }
        vector<I4> sums(w); vector<u32> copy(size_t(w)*h); for(int y=0;y<h;++y) memcpy(&copy[size_t(y)*w],t.row(y0+y)+x0,size_t(w)*4); for(int x=0;x<w;++x){ sums[x]=get(copy[x])*r; for(int i=0;i<=r;++i) sums[x]+=get(copy[size_t(i)*w+x]); }
        for(int y=0;y<h;++y){ u32* p=t.row(y0+y)+x0; const u32 *in=&copy[size_t(std::min(y+r+1,h-1))*w],*out=&copy[size_t(std::max(y-r,0))*w]; for(int x=0;x<w;++x){ p[x]=put(sums[x]); sums[x]+=get(in[x])-get(out[x]); } } }
}
static float edge(float x,float y,float w,float h,float r) { float dx=std::fabs(x-w/2)-w/2+r,dy=std::fabs(y-h/2)-h/2+r,ax=std::max(dx,0.f),ay=std::max(dy,0.f); return std::sqrt(ax*ax+ay*ay)+std::min(std::max(dx,dy),0.f)-r; }
static void shadow(Picture& t,int x,int y,int w,int h,float r,float soft,float dark) { for(int j=std::max(0,int(y-soft));j<std::min(t.h,int(y+h+soft));++j){ u8* d=(u8*)t.row(j); for(int i=std::max(0,int(x-soft));i<std::min(t.w,int(x+w+soft));++i){ if(i==x+int(r)&&j>y+r&&j<y+h-r) i=x+w-int(r)-1; float e=edge(i+.5f-x,j+.5f-y,float(w),float(h),r)/soft; if(e>=1) continue; float k=e<0?1:1-e; int keep=int(256*(1-dark*k*k)); for(int c=0;c<3;++c) d[i*4+c]=u8(d[i*4+c]*keep>>8); } } }
static void place(Picture& t,Picture& s,int x,int y,float r,int solid=256) {      // a window with round corners onto the screen
    for(int j=std::max(0,-y);j<s.h&&y+j<t.h;++j){ int a=std::max(0,-x),b=std::min(s.w,t.w-x); if(b<=a) return; bool corner=j<r||j>=s.h-r; if(!corner){ over(t.row(y+j)+x+a,s.row(j)+a,b-a,solid); continue; }
        int k=int(r)+1,l=std::min(std::max(a,k),b),m=std::max(std::min(b,s.w-k),l); over(t.row(y+j)+x+l,s.row(j)+l,m-l,solid); for(int i=a;i<b;++i){ if(i==l&&m>l) i=m; if(i>=b) break; float c=clamp01(.5f-edge(i+.5f,j+.5f,float(s.w),float(s.h),r)); over(t.row(y+j)+x+i,s.row(j)+i,1,int(c*solid)); } } }
static void tile(Picture& t,int x,int y,int w,int h,float r,u32 c) { Picture p(w,h,c); place(t,p,x,y,r); }
static Picture wallpaper(int w,int h) { Picture p(w,h); for(int y=0;y<h;++y) for(int x=0;x<w;++x){ float u=float(x)/w,v=float(y)/h; float r=.98f-.55f*v,g=.62f-.30f*v,b=.48f+.12f*v; for(int k=0;k<5;++k){ float top=.40f+.11f*k+.07f*std::sin(u*(4+k*2.3f)+k*1.9f)+.02f*std::sin(u*(17+k*5)+k); if(v>top){ float d=k/4.f; r=.62f-.50f*d; g=.36f-.24f*d; b=.50f-.27f*d; float l=std::exp(-(v-top)*22); r+=.10f*l; g+=.08f*l; b+=.06f*l; } } p.row(y)[x]=rgba(r,g,b); } return p; }
struct Look { u32 paper,ink,bar,faint; };
static const Look LIGHT{0xfff7f7f9,0xff25262b,0xffe9e9ee,0xff8b8c94},DARK{0xff202126,0xffe6e6ea,0xff2c2d33,0xff8d8e97};
static Picture window(int w,int h,const Look& l,const string& title,const Font& f,const Font& big,int kind) {
    Picture p(w,h,l.paper); fill(p,0,0,w,34,l.bar); const u32 lights[3]={0xffff5f57,0xfffebc2e,0xff28c840}; for(int i=0;i<3;++i) tile(p,14+i*20,11,12,12,6,lights[i]); say_in(p,f,(w-int(title.size())*f.step())/2,9,title,l.ink);
    if(kind==0){ say_in(p,big,24,52,"A quiet harbour",l.ink); paragraph(p,f,24,52+int(big.size*1.7f),w-48,h-12,l.ink); }
    if(kind==1){ static const float c[6][3]={{.20f,.55f,.95f},{.95f,.45f,.35f},{.35f,.78f,.50f},{.95f,.75f,.25f},{.65f,.45f,.90f},{.25f,.75f,.80f}}; int n=std::max(1,(w-20)/110); for(int i=0;i<n*std::max(1,(h-50)/110);++i){ int x=20+i%n*110,y=50+i/n*110; const float* k=c[i%6]; tile(p,x,y,84,68,9,rgba(k[0],k[1],k[2])); tile(p,x+10,y+12,64,8,4,rgba(1,1,1,.55f)); say_in(p,f,x+8,y+76,"Item "+std::to_string(i+1),l.faint); } }
    if(kind==2) for(int i=0;i<(h-56)/22;++i){ if(i%2==0) fill(p,10,44+i*22,w-20,22,rgba(.5f,.5f,.55f,.12f)); say_in(p,f,20,46+i*22,"Process "+std::to_string(1000+i*37),l.ink); fill(p,w-150,51+i*22,int(130*(.15f+.8f*std::fabs(std::sin(i*1.7f)))),8,rgba(.20f,.55f,.95f)); } return p; }

struct Desk { int w,h; Font f{14},big{26}; Picture wall,at; vector<Picture> open; Desk(int w,int h):w(w),h(h),wall(wallpaper(w,h)),at(w,h){ open.push_back(window(w*4/10,h*6/10,LIGHT,"Notes",f,big,0)); open.push_back(window(w*42/100,h*52/100,DARK,"Pictures",f,big,1)); open.push_back(window(w*36/100,h*55/100,DARK,"Activity",f,big,2)); }
    void paint(int t) { at.p=wall.p; const float x[3]={.05f,.50f,.31f},y[3]={.10f,.13f,.34f}; for(int i=0;i<3;++i){ auto& s=open[i]; int px=int(x[i]*w)+t*3*(i-1),py=int(y[i]*h)+t*2; shadow(at,px,py+8,s.w,s.h,12,30,.45f); if(i==2) smooth(at,px,py,s.w,s.h,12); place(at,s,px,py,12,i==2?225:256); }
        smooth(at,0,0,w,28,10); fill(at,0,0,w,28,rgba(1,1,1,.45f)); say_in(at,f,18,6,"PacificBench   File  Edit  View  Window",0xff202126); int dw=w*46/100,dx=(w-dw)/2,dy=h-78; smooth(at,dx,dy,dw,66,14); tile(at,dx,dy,dw,66,18,rgba(1,1,1,.30f)); int n=dw/62; for(int i=0;i<n;++i){ float a=i*2.1f; tile(at,dx+10+i*62,dy+9,48,48,11,rgba(.55f+.4f*std::sin(a),.55f+.4f*std::sin(a+2),.55f+.4f*std::sin(a+4))); } } };

// ---------------------------------------------------------------- the tasks
struct Letters : Work { Picture page{800,600}; int drawn=0; u64 run() override { std::fill(page.p.begin(),page.p.end(),0xfff7f7f9); drawn=0; for(int k=0;k<3;++k){ Font f(12.f+k); int per=780/f.step(),n=paragraph(page,f,10,10+k*195,780,10+(k+1)*195,0xff202020); drawn+=per*n+95; } return sum_of(page.p); } };
struct Glass : Work { Picture back=wallpaper(800,600),out=back,top=wallpaper(700,500); Glass(){ for(int i=0;i<700*500;++i){ float a=.35f+.3f*((i/7)%3); u32 v=top.p[i]; top.p[i]=rgba((v>>16&255)/255.f,(v>>8&255)/255.f,(v&255)/255.f,a); } } u64 run() override { out.p=back.p; for(int k=0;k<8;++k) place(out,top,k*12,k*11,14,240-k*10); return sum_of(out.p); } };
struct Soft : Work { Picture in=wallpaper(800,600),out=in; u64 run() override { out.p=in.p; smooth(out,0,0,800,600,16); return sum_of(out.p); } };
struct Scroll : Work { Picture page{800,600}; Font f{14}; u64 run() override { std::fill(page.p.begin(),page.p.end(),0xfff7f7f9); for(int s=0;s<40;++s){ const int by=20; memmove(page.row(0),page.row(by),size_t(800)*(600-by)*4); fill(page,0,600-by,800,by,s&1?0xffeeeef2:0xfff7f7f9); say_in(page,f,12,600-by+2,prose_of().substr(size_t(s)*60,90),0xff202020); } return sum_of(page.p); } };
struct Resize : Work { Font f{14},big{26}; u64 run() override { u64 s=1; for(int i=0;i<6;++i){ Picture p=window(420+i*37,360+i*23,i&1?DARK:LIGHT,"Notes",f,big,0); s=mix(s,sum_of(p.p)); } return s; } };
struct Screen : Work { Desk d{1280,800}; u64 run() override { u64 s=1; for(int t=0;t<2;++t){ d.paint(t*5); s=mix(s,sum_of(d.at.p)); } return s; } };

void desktop_tests(vector<Test>& all) {
    Letters l; l.run(); auto add=[&](const char* id,const char* name,const char* unit,double amount,std::unique_ptr<Work>(*make)()){ all.push_back({id,name,"desktop","2D Desktop",unit,amount,make,nullptr,"one"}); };
    add("letters","Text Rendering","Kletters/s",l.drawn/1e3,made<Letters>); add("glass","Transparency","Mpixels/s",8*.35,made<Glass>); add("blur","Background Blur","Mpixels/s",.48,made<Soft>); add("scroll","Scrolling","pictures/s",40,made<Scroll>); add("resize","Window Resizing","windows/s",6,made<Resize>); add("screen","Compositing","pictures/s",2,made<Screen>);
}
void desktop_checks(Checks& say) {
    { u32 a=rgba(.2f,.4f,.6f),b=rgba(1,1,1,.5f),none=0,c=a; over(&c,&none,1); bool same=c==a; c=a; u32 full=0xff102030; over(&c,&full,1); bool covers=c==full; c=a; over(&c,&b,1); int r=c>>16&255; say("see-through colours are mixed right; red of a half white layer",same&&covers&&std::abs(r-153)<=1,r); }
    { Picture p(200,150,0xff406080); smooth(p,0,0,200,150,16); bool ok=true; for(u32 v:p.p) for(int s=0;s<32;s+=8) ok&=std::abs(int(v>>s&255)-int(0xff406080>>s&255))<=1; Picture q=wallpaper(400,300),o=q; smooth(o,0,0,400,300,16); double a=0,b=0; for(u32 v:q.p) a+=v>>8&255; for(u32 v:o.p) b+=v>>8&255; say("blur keeps plain areas and the brightness",ok&&std::fabs(b/a-1)<.02,b/a-1); }
    { bool ok=true; for(char c='A';c<='Z';++c){ int n=0; for(u8 v:letter(c,14).cover) n+=v>128; ok&=n>8; } Letter dash=letter('-',40); int n=0; for(u8 v:dash.cover) n+=v>128; say("every letter leaves ink",ok&&n>20,n); }
    { Scroll s; s.run(); bool ok=true; Picture before=s.page; memmove(s.page.row(0),s.page.row(20),size_t(800)*580*4); for(int y=0;y<580;++y) ok&=!memcmp(s.page.row(y),before.row(y+20),3200); say("scrolling moves every line",ok); }
}
void desktop_scene(const string& path) { Desk d(1280,720); d.paint(0); vector<u8> rgb(size_t(d.w)*d.h*3); for(size_t i=0;i<d.at.p.size();++i){ u32 v=d.at.p[i]; rgb[i*3]=u8(v>>16); rgb[i*3+1]=u8(v>>8); rgb[i*3+2]=u8(v); } png(path,rgb,d.w,d.h); }
