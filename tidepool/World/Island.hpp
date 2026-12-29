#pragma once
#include "Mesh.hpp"

namespace island {
constexpr float sea=-2.45f;
const V snow=rgb(0xf9f4df),red=rgb(0xde4626),coal=rgb(0x233748),brass=rgb(0xe9a241);
inline void pine(Mesh &m,V p,float h,float tint){
    V y(0,h,0),green=mix(rgb(0x184b3d),rgb(0x578440),tint);
    m.pole(p,p+.65f*y,h*.025f,.01f,coal,Paint,5);
    for(int j=0;j<3;j++){
        float f=j*.16f;
        m.pole(p+y*(.16f+f),p+y*(.67f+f),h*(.22f-f*.24f),.004f,green*(.8f+f),Paint,7);
    }
}
inline void lighthouse(Mesh &m,V p,bool detail=false){
    auto level=[&](float y){return p+V(0,y,0);};
    for(int i=0;i<5;i++)m.pole(level(i*1.3f),level((i+1)*1.3f),1.38f-i*.11f,1.27f-i*.11f,i==2?red:snow,Paint,24);
    m.rod(level(6.5),level(6.8),1.23,coal);
    m.rod(level(6.8),level(8),.74,brass,Glow);
    m.pole(level(8),level(8.75),1.08,.09,red,Metal);
    m.rod(level(8.75),level(9.3),.045,coal);
    for(int i=0;i<12;i++){
        V d(cosf(fullTurn*i/12),0,sinf(fullTurn*i/12));
        m.rod(level(6.8)+.75f*d,level(8)+.75f*d,.053,coal);
        m.rod(level(6.8)+d*1.19f,level(7.32)+d*1.19f,.027,coal);
    }
    m.ring(level(7.32),{1,0,0},{0,0,1},1.19,.032,coal);
    for(float y:{1.8f,4.6f})m.box(level(y)+V(0,0,1.34f-y*.08f),{.42,.77,.16},coal);
    if(detail){
        m.rod(level(-.51),level(.27),1.49f,rgb(0x72665c),Cliff,32);
        for(float y:{.29f,2.57f,3.9f,6.44f})m.rod(level(y),level(y+.06f),1.43f-y*.084f,y>6?coal:snow,Paint,32);
        m.ring(level(7.06),{1,0,0},{0,0,1},1.18,.017,coal);
        m.box(p+V(2.7,.03,0),{3.78,.71,2.86},rgb(0x9e9588),Cliff);
        m.box(p+V(2.66,1.02,1.44),{.64,1.67,.09},rgb(0x9b3421));
        for(float x:{1.74f,3.64f}){
            m.box(p+V(x,1.21,1.43),{.64,.85,.08},coal);
            m.box(p+V(x,1.21,1.48),{.52,.72,.04},brass,Glow);
            m.box(p+V(x,1.21,1.52),{.044,.75,.04},coal);
            m.box(p+V(x,1.21,1.52),{.56,.044,.04},coal);
            m.box(p+V(x,.76,1.48),{.74,.09,.21},snow);
        }
        for(int j=0;j<3;j++)m.box(p+V(2.66,.22-.12*j,1.60+.25*j),{1.06,.16,.29},V(.91),Cliff);
        m.box(p+V(3.69,2.46,-.84),{.38,1.22,.41},rgb(0x944735));
        m.box(p+V(3.69,3.08,-.84),{.47,.1,.5},coal);
    }
    m.box(p+V(2.7,1.05,0),{3.6,2.4,2.8},snow);
    for(int s:{-1,1})m.box(p+V(2.7f+s*1.f,2.05f,0),{2.34,.2,3.2},red,Paint,-s*.38f);
}
inline void sail(Mesh &m,V p,float size){
    auto q=[&](float x,float y,float z=0){return p+V(x,y,z)*size;};
    m.box(q(0,.15),V(3.5,.4,1)*size,snow);
    m.box(q(0,.32),V(3.52,.085,1.02)*size,red);
    m.rod(q(0,0),q(0,4.8),size*.036f,coal);
    m.face(q(-1.72,.71),q(-.1,.71),q(-.1,4.55),q(-.65,3.3,.26),snow);
    m.face(q(.08,.6),q(1.67,.6),q(1.04,2.25,.15),q(.08,3.9),snow);
    m.face(q(.08,.95,.12),q(1.56,.95,.12),q(1.41,1.34,.16),q(.08,1.34,.16),red);
}
inline void dock(Mesh &m,Random &rnd);
inline void build(Mesh &m){
    Random rnd;
    // Open channel along +X for the entire range of launch speeds.
    for(int k=0;k<22;k++){
        float a=fullTurn*(k+.27f)/22,r=rnd(110,190);
        V p=V(r*cosf(a),sea,r*sinf(a));
        float w=rnd(38,88),h=rnd(9,23);
        if(k==18){p=V(-3,sea,-35);w=12;h=4;}
        if(k==20){p=V(39,sea,-36);w=22;h=8;}
        if(k==10){p=V(-32,sea,4);w=23;h=9;}
        if(abs(p.z)<w*.68f && p.x>0)continue;
        auto point=[&](float u,float v){
            float l=sqrtf(u*u+v*v);
            float b=.87f+.11f*cosf(7*u+3*v)+.09f*sinf(11*v-8*u)+.055f*sinf(14*u+19*v)+.037f*cosf(29*u-16*v);
            return p+V(u*w,h*(b-l*l),v*w*.67f);
        };
        int n=k==18||k==20||k==10?50:31;
        for(int i=-n/2;i<n/2;i++)for(int j=-n/2;j<n/2;j++){
            float t=2.2f/n,u=i*t,v=j*t;
            V b=point(u,v);
            if(b.y<sea-4)continue;
            V c=point(u,v+t),d=point(u+t,v);
            float slope=normalize(cross(c-b,d-b)).y;
            m.face(b,c,point(u+t,v+t),d,slope<.82f?V(.83f):V(.85,1,.82),slope<.82f?Cliff:Soil);
            if(b.y>sea+.6f && slope>.82 && rnd()<.35 && (k!=18 || distance(b,p)>5))
                pine(m,b-V(0,.4,0),rnd(1.35f,3.8f),rnd());
        }
        if(k==18)lighthouse(m,point(0,0)-V(0,.45,0));
    }
    sail(m,V(20,sea,-22),.87f);sail(m,V(-10,sea,32),1.4f);
    // Near bank with a timber apron, stone breakwater and tufts of dune grass.
    m.box({-8.5,-3.18,0},{17,2.4,12},V(.91,1,.84),Soil);
    for(int i=0;i<210;i++){
        V p(i<75?rnd(-.2,.15):rnd(-17,0),-2.2,i<75?rnd(-6,6):(i%2?1:-1)*rnd(5.6,6.3));
        m.oval(p,V(rnd(.24,.94),rnd(.28,.65),rnd(.29,.87)),V(rnd(.68,1.14)),Cliff,8,.14);
    }
    for(int i=0;i<650;i++){
        V p(rnd(-12,-.1),-2,rnd(-6,6));
        if(abs(p.z)<2 && p.x>-7)continue;
        if(i%32==0 && p.x<-6)pine(m,p,rnd(2,4),rnd());
        for(int j=0;j<7;j++){
            V q=p+V(rnd(-.09,.09),0,rnd(-.09,.09)),d(rnd(-.12,.12),rnd(.15,.46),rnd(-.1,.1));
            V l(.013,0,rnd(-.02,.02));
            m.face(q-l,q+l,q+d,q+d,mix(rgb(0x739534),rgb(0xe7cc67),rnd()));
        }
        if(i%5==0)m.oval(p+V(0,.29,0),{.048,.037,.048},i%3==0?snow:brass,Paint,6);
    }
    dock(m,rnd);
}
inline void dock(Mesh &m,Random &rnd){
    for(int i=0;i<23;i++)m.box({-6.44f+i*.28f,-1.93f,0},{.27,.15,4.1},V(rnd(.83,1.13)),Wood);
    for(int i=0;i<9;i++){
        V p(-6.25f+i*.75f,-1.88f,-1.96);
        m.rod(p,p+V(0,.7,0),.07,V(1),Wood);
        if(i)m.rod(p+V(0,.54,0),p+V(-.75,.54,0),.028,snow);
    }
}
}
