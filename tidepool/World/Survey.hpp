#pragma once
#include "Island.hpp"
#include "World.h"

namespace survey {
using namespace island;
const V orange=rgb(0xfe6814),blue=rgb(0x12ccff),yellow=rgb(0xffc12b),white=rgb(0xfbfdfa);
void agent(Mesh &m,V base){
    auto at=[&](float x,float y,float z=0){return base+V(x,y,z);};
    for(float s:{-1.f,1.f}){
        m.oval(at(s*.19,.084,.04),{.18,.085,.23},coal);
        m.oval(at(s*.19,.15,.065),{.173,.125,.21},snow);
        m.rod(at(s*.19,.16),at(s*.139,.66),.084,coal,Metal);
        m.rod(at(s*.19,.22),at(s*.176,.4),.124,orange);
        m.oval(at(s*.176,.41),V(.109),coal);
        m.oval(at(s*.304,1.04),V(.16),orange);
        m.oval(at(s*.397,1.49),{.093,.156,.169},coal);
        m.oval(at(s*.43,1.49),{.093,.12,.12},orange);
        V elbow=at(s*.48,.78,.06),hand=s<0?at(-.26,.62,.2):at(.62,1.04,.17);
        m.rod(at(s*.298,1.04),elbow,.091,coal);
        m.oval(elbow,V(.1),coal);
        m.pole(elbow,hand,.115,.083,snow);
        m.oval(hand,V(.118),coal);
    }
    m.oval(at(0,.86),{.298,.38,.235},snow);
    m.rod(at(0,1.11),at(0,1.34),.17,coal);
    m.box(at(0,.93,.218),{.28,.155,.07},coal);
    for(int i=-1;i<=1;i++)m.box(at(i*.065,.93,.26),{.035,.072,.018},i==1?orange:blue,Glow);
    m.oval(at(0,1.505),{.458,.326,.37},snow,Paint,32);
    m.oval(at(.042,1.49,.176),{.377,.229,.259},rgb(0x0d2131),Metal,32);
    for(float s:{-1.f,1.f})m.oval(at(.065+s*.137,1.51,.417-s*.009),{.036,.072,.022},blue,Glow);
    m.oval(at(0,1.751,.035),{.495,.063,.436},yellow);
    m.oval(at(0,1.755),{.402,.205,.365},yellow);
    m.rod(at(-.29,1.78,-.1),at(-.38,2.13,-.1),.024,coal);
    m.oval(at(-.38,2.13,-.1),V(.062),orange,Glow);
    m.box(at(.64,1.21,.18),{.153,2.42,.072},yellow);
    for(int i=0;i<=48;i++)m.box(at(.603+(i%2==0?.022f:0),i*.05,.222),{i%2==0?.118:.061,i%10==0?.032:.013,.014},coal);
}
void course(Mesh &m,Ramp s){
    float a=radians(s.angle),len=runway(s);
    V axis(cosf(a),sinf(a),0),up(-axis.y,axis.x,0),end=-up*.265f,foot=end-axis*len;
    auto plank=[&](float t,float b,float z,V size,V col,int k=Paint){
        m.box(end-axis*t+up*b+V(0,0,z),size,col,k,a);
    };
    plank(len*.5f,-.09,0,{len,.18,1.43},V(1.2),Wood);
    for(float sign:{-1.f,1.f}){
        plank(len*.5f,.018,.31*sign,{len,.042,.056},snow,Metal);
        plank(len*.5f,-.024,.71*sign,{len,.305,.086},orange);
        for(int i=0;i<len*20;i++)plank(.028+i*.05,.065,.763*sign,{.014,i%10==0?.115:(i%2?.032:.065),.015},white);
        V base(0,-1.83,sign*.59f);
        V p=base+V(end.x-.1f,0,0),q=base+V(foot.x,0,0);
        m.box((p+q)*.5f,{distance(p,q)+.42,.13,.26},coal);
        V top=end+V(-.1,-.14,sign*.59f);
        m.rod(p,top,.081,coal,Metal);
        m.rod(q,mix(top,p,.23f),.064,yellow,Metal);
        m.rod(p,mix(foot+V(0,0,sign*.59f),top,.32f),.055,coal);
    }
    agent(m,V(-3.12,-1.84,1.29));
    V p(s.target,0,0);
    for(float i:{-1.f,1.f})for(float j:{-1.f,1.f}){
        V b=p+V(i*1.22,-2.9,j*1.22);
        m.rod(b,b+V(0,2.51,0),.135,V(.83),Wood);
        m.rod(b+V(0,1.89,0),b+V(0,2.12,0),.15,orange);
        m.rod(b+V(0,.56,0),b+V(-i*2.44,2.44,0),.064,coal);
    }
    m.box(p+V(0,-.46,0),{2.9,.19,2.9},orange);
    for(int i=-5;i<=5;i++)m.box(p+V(i*.264,-.338,0),{.258,.146,2.9},V(1.17),Wood);
    for(int j=0;j<5;j++)m.rod(p+V(0,-.27,0),p+V(0,-.259+j*.003,0),1.15f-j*.23f,j%2?white:red,Paint,52);
    V flag=p+V(1.26,-.29,-1.25);
    m.rod(flag,flag+V(0,2.66,0),.037,coal);
    m.oval(flag+V(0,2.68,0),V(.067),brass,Metal);
    m.face(flag+V(0,2,0),flag+V(1.12,2.26,.13),flag+V(1.12,2.26,.13),flag+V(0,2.61,0),red);
}
void moving(Mesh &m,const Frame &f){
    V b(f.ball.x,f.ball.y,0);
    m.oval(b,V(.265),orange,Metal,32);
    V u(cosf(f.ball.spin),sinf(f.ball.spin),0),v(-u.y,u.x,0);
    m.ring(b,u,V(0,0,1),.261,.021,white);
    m.ring(b,v,V(0,0,1),.261,.01,coal);
    if(!f.showPath)return;
    auto &s=f.ramp;
    float angle=radians(s.angle),vx=s.speed*cosf(angle),vy=s.speed*sinf(angle);
    float t=2*vy/s.gravity,range=vx*t;
    int n=clamp(int(range*3.5f),26,110);
    for(int j=1;j<=n;j++){
        float a=t*j/n;
        V p(vx*a,(vy-s.gravity*.5f*a)*a,0);
        if(distance(p,b)>.3)m.oval(p,V(j==n?.102f:.043f),j==n?yellow:(f.airTime>a?blue:white),Glow,8);
    }
    if(f.camera.view==1){
        int extent=int(ceilf(max(range,s.target)))+1;
        for(int x=0;x<=extent;x++)m.box({x,-.11,.9},{.018,x%5==0?.23:.12,.02},white,Glow);
        m.box({extent*.5,-.055,.9},{extent,.018,.02},white,Glow);
    }
}
}
