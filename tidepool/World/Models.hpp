#pragma once
#include "Survey.hpp"
namespace models{
using namespace survey;
void rocket(Mesh &m,V p){
    auto y=[&](float h){return p+V(0,h,0);};
    m.pole(y(0),y(.47),.31,.19,coal,Metal,24);
    m.pole(y(.33),y(.74),.26,.5,orange,Metal,28);
    m.rod(y(.72),y(3.75),.5,white,Metal,28);
    m.rod(y(1.8),y(2.06),.508,coal,Metal,28);
    m.rod(y(3.4),y(3.58),.51,orange,Metal,28);
    m.pole(y(3.75),y(4.38),.5,.34,white,Metal,28);
    m.pole(y(4.38),y(4.98),.34,.026,orange,Metal,28);
    m.oval(y(3.04)+V(0,0,.421),V(.219),coal,Metal);
    m.oval(y(3.04)+V(0,0,.468),V(.184),blue,Metal);
    for(V u:{V(1,0,0),V(-1,0,0),V(0,0,1),V(0,0,-1)})
        m.face(y(1.63)+u*.475f,y(.32)+u*.42f,y(.04)+u*1.09f,y(.47)+u*1.06f,red);
}
void satellite(Mesh &m,V p){
    m.box(p,{.87,.74,.78},brass,Metal);
    m.rod(p,p+V(0,0,.68),.25,coal,Metal);
    m.pole(p+V(0,0,.54),p+V(0,0,.84),.14,.44,snow,Metal);
    for(float s:{-1.f,1.f}){
        m.box(p+V(1.25f*s,0,0),{1.68,.64,.067},rgb(0x274ac1),Metal);
        for(int j=0;j<=7;j++)m.box(p+V((.46f+j*.23f)*s,0,0),{.021,.64,.08},snow);
        m.box(p+V(1.25f*s,0,0),{1.68,.024,.09},snow);
    }
}
void props(Mesh &m,const std::vector<Prop>& objects,bool ultra){
    for(auto &o:objects){
        auto i=m.v.size();
        switch(o.type){
        case 0:agent(m,V(0));break;
        case 1:lighthouse(m,V(0));break;
        case 2:sail(m,V(0),1);break;
        case 3:rocket(m,V(0));break;
        case 4:satellite(m,V(0));break;
        case 5:if(!ultra)pine(m,V(0),4,.4);break;
        case 6:m.oval(V(0),V(2),white,Earth,48);break;
        case 7:m.oval(V(0),V(1),V(1.46),Cliff,44,.013);break;
        }
        for(;i<m.v.size();i++)m.v[i].p=m.v[i].p*o.scale+V(o.x,o.y,o.z);
    }
}
V focus(const Frame &f){
    if(f.scene==1)return {f.ball.x,f.ball.y,0};
    if(f.scene==2)return {5+f.ball.x,sea+1.5,0};
    if(f.scene==3)return {4,1.32+f.ball.y,0};
    if(f.scene==4)return {4,1,0};
    return {f.ball.x,f.ball.y,0};
}
void frame(Mesh &m,const Frame &f){
    V at=focus(f);
    switch(f.scene){
    case 0:
        moving(m,f);
        if(f.camera.view==1)m.box({-3.5,-2.16,0},{7,.61,4.1},V(1),Wood);
        break;
    case 1:{
        m.oval({0,0,0},V(4),white,Earth,80);
        if(f.showPath)m.ring(V(0),{1,0,0},{0,1,0},length(at),.018,rgb(0x5eacd3),Glow);
        satellite(m,at);break;
    }
    case 2:{
        V origin=at-V(0,1.5,0);
        sail(m,origin+V(0,.08f*f.waves*sinf(f.clock*2),0),1.1);
        m.oval(origin+V(0,.04f,0),{2.5,.43,.77},rgb(0x113f60),Metal,32);
        m.oval(origin+V(0,.31f,0),{2.22,.22,.69},V(1),Wood,32);
        for(int j=0;j<6;j++){
            V p(5+j*5,sea,-3.7);
            m.oval(p,{.36,.6,.36},orange);
            m.rod(p+V(0,.45,0),p+V(0,1.14,0),.05,white);
        }
        if(f.showPath)for(int j=0;j<23;j++)m.oval(origin+V(-2.f-j*.3f,.035,.18*sinf(j+f.clock)),V(.055),white,Glow,8);
        break;
    }
    case 3:{
        rocket(m,at-V(0,2.4,0));
        m.rod({4,sea-.1,0},{4,-1.1,0},3,coal,Metal,36);
        m.ring({4,-1.086,0},{1,0,0},{0,0,1},2.34,.051,yellow);
        for(float x:{1.9f,2.65f})m.rod({x,-1.1,-1},{x,5.41,-1},.1,orange);
        for(int i=0;i<8;i++)m.rod({i%2?1.9:2.65,-1+i*.8,-1},{i%2?2.65:1.9,-.2+i*.8,-1},.068,snow);
        break;
    }
    case 4:m.rod({4,sea-.16,0},{4,-1.68,0},.6,coal,Metal);m.rod({4,-1.69,0},{4,-1.53,0},.68,orange);break;
    }
}
}
