#pragma once
#include "Island.hpp"
#include <array>
#include <algorithm>
#include <cstdint>
namespace wild {
using namespace island;
struct Instance {vec4 anchor,style;};
struct Range {unsigned count,first;};
struct Command {unsigned count,copies,first,base,instance;};
inline float hash(int x,int y){
    uint32_t a=uint32_t(x)*0x95a69dd9u+uint32_t(y)*0x67519b29u;
    a=(a^(a>>16))*0x7feb352du;
    return float(a^(a>>15))/4294967295.f;
}
inline float noise(float x,float y){
    int a=floorf(x),b=floorf(y);
    float u=smoothstep(0.f,1.f,x-a),v=smoothstep(0.f,1.f,y-b);
    return mix(mix(hash(a,b),hash(a+1,b),u),mix(hash(a,b+1),hash(a+1,b+1),u),v);
}
struct Land {
    float x,z,rx,rz,height;
    bool bank=false;
    float at(float a,float b)const{
        float u=(a-x)/rx,v=(b-z)/rz;
        if(bank){
            float d=max(max(-a-16.6f,a+.1f),abs(b)-5.7f);
            float t=smoothstep(0.f,2.7f,max(abs(b)-1.96f,-a-6.6f));
            return -1.99f+t*(.62f*noise(a*.48,b*.48)+.14f*(noise(a*2,b*2)-.5f))-
                1.58f*smoothstep(-.84f,.46f,d+.62f*(noise(a,b)-.5f));
        }
        float q=u*u+v*v;
        float f=0,amp=.34f;
        float wx=u*2.2f+x,wz=v*2.2f+z;
        for(int i=0;i<6;i++){
            f+=amp*(noise(wx,wz)-.42f);
            float next=1.68f*wx-1.24f*wz;
            wz=1.24f*wx+1.68f*wz;wx=next;amp*=.54f;
        }
        return sea+height*(.75f-1.32f*q+f*1.33f);
    }
    V normal(float a,float b)const{
        float e=bank?.045f:max(.064f,rx*.003f);
        return normalize(V(at(a-e,b)-at(a+e,b),2*e,at(a,b-e)-at(a,b+e)));
    }
};
inline bool visible(mat4 clip,V p,float radius){
    auto t=transpose(clip);
    for(int i=0;i<3;i++)for(float s:{-1.f,1.f}){
        vec4 plane=t[3]+s*t[i];
        if(dot(plane,vec4(p,1)) < -radius*length(V(plane)))return false;
    }
    return true;
}
// Every patch retains the exact same 64 edge samples at every level.
// A fan on boundary cells joins the reduced interior to the dense rim.
constexpr int side=16,stride=side+1,page=stride*stride;
inline std::vector<unsigned short> pattern(int step){
    std::vector<unsigned short> elements;
    for(int j=0;j<side;j+=step)for(int i=0;i<side;i+=step){
        int a=i+j*stride,b=a+step*stride,c=b+step,d=a+step;
        if(step==1||(i&&j&&i+step!=side&&j+step!=side)){
            for(int k:{a,b,c,a,c,d})elements.push_back(k);
        }else{
            int center=(a+c)/2;
            auto fan=[&](int from,int to,bool edge){
                int n=edge?step:1,delta=(to-from)/n;
                for(int k=from;k!=to;k+=delta)
                    for(int h:{center,k,k+delta})elements.push_back(h);
            };
            fan(a,b,i==0);fan(b,c,j+step==side);fan(c,d,i+step==side);fan(d,a,j==0);
        }
    }
    return elements;
}
struct Tile {
    Land land;
    float x,z,dx,dz;
    V center;
    float radius;
    std::array<float,4> error{};
    int slot=-1,level=-1;
    Tile(Land l,float a,float b,float u,float v):land(l),x(a),z(b),dx(u),dz(v){
        float low=1e5,high=-1e5;
        float heights[page];
        for(int j=0;j<=side;j++)for(int i=0;i<=side;i++){
            float y=land.at(x+dx*i,z+dz*j);
            heights[j*stride+i]=y;low=min(low,y);high=max(high,y);
        }
        center={x+dx*8,(low+high)/2,z+dz*8};radius=length(V(dx*8,(high-low)/2,dz*8));
        for(int n=1;n<4;n++){
            int s=1<<n;
            for(int j=1;j<side;j++)for(int i=1;i<side;i++){
                int k=(j/s*s)*stride+i/s*s;
                float p=float(i%s)/s,q=float(j%s)/s;
                float a=heights[k],b=heights[k+s],c=heights[k+stride*s],d=heights[k+stride*s+s];
                float interp=a+(b-a)*p+(c-a)*q+(a+d-b-c)*min(p,q);
                error[n]=max(error[n],abs(heights[j*stride+i]-interp));
            }
            error[n]=max(error[n],error[n-1]);
        }
    }
    int select(float pixels)const{
        for(int l=3;l>0;l--)if(error[l]*pixels< (level==l?2.15f:1.65f))return l;
        return 0;
    }
    Vertex sample(int i)const{
        float a=x+dx*(i%stride),b=z+dz*(i/stride);
        V n=land.normal(a,b);
        return {{a,land.at(a,b),b},n,V(1),{a,b},8};
    }
};
struct Landscape {
    std::vector<Tile> tiles;
    std::vector<Instance> plants;
    Mesh fixed;
    Random r;
    void add(int type,V p,float size){
        float angle=r(0,fullTurn);
        plants.push_back({{p,size},{cosf(angle),sinf(angle),r(.77,1.22),float(type)}});
    }
    void island(Land l,int blocks,bool beacon=false){
        float dx=l.rx*2/blocks,dz=l.rz*2/blocks;
        for(int i=0;i<blocks;i++)for(int j=0;j<blocks;j++){
            Tile t(l,l.x-l.rx+i*dx,l.z-l.rz+j*dz,dx/side,dz/side);
            if(t.center.y+t.radius>sea)tiles.push_back(t);
        }
        auto ground=[&](float x,float z){return V(x,l.at(x,z),z);};
        if(l.bank){
            dock(fixed,r);
            for(int i=0;i<190;i++){
                float x=i<54?r(-.42,.23):r(-16.7,.05);
                float z=i<54?r(-5.85,5.85):(i%2?1:-1)*r(5.42,6.1);
                add(2+i%6,V(x,r(-2.52,-2.26),z),r(.4,1.67));
            }
            for(int i=0;i<110;i++){
                V p=ground(r(-15,-.45),r(-5.5,5.5));
                if(abs(p.z)<2.28 && p.x>-7)continue;
                if(i%3==0 && p.x<-6.9)add(i%3?0:1,p-V(0,.17,0),r(4.1,8));
                else add(8+i%4,p,r(.46,1.35));
            }
            for(auto p:{vec2(-3.8,-4.4),vec2(-5.4,-3.6),vec2(-1.25,-5.25),vec2(-6.7,3.6)})
                add(p.x<-3?0:1,ground(p.x,p.y)-V(0,.1,0),r(4,6.8));
            Random grove;
            for(int i=0;i<230;i++){
                float x=grove(-16,-6.6),z=grove(-5.5,5.5);
                if(abs(z)<.65 && x>-11)continue;
                V p=ground(x,z);
                bool rock=i%6==0;
                plants.push_back({{p-V(0,rock?.17:.043,0),grove(.39,1.29)},{cosf(i),sinf(i),grove(.76,1.22),float(rock?2+(i/6)%6:8+i%4)}});
            }
            for(int i=0;i<4600;i++){
                V p=ground(r(-16.8,-.03),r(-5.88,5.88));
                if((abs(p.z)<2.06 && p.x>-6.86)||p.y<sea+.2||noise(.61*p.x,p.z)<.29)continue;
                float h=r(.074,.294);
                for(int j=0;j<5;j++){
                    float a=r(0,fullTurn);
                    V q=p+V(r(-.064,.064),-.03,r(-.064,.064)),d(cosf(a),0,sinf(a)),w(-d.z*.008,0,d.x*.008);
                    V tip=q+V(0,h,0)+d*h*.55f;
                    V green=mix(rgb(0x456022),rgb(0xb6aa50),r());
                    V n=normalize(d+V(0,1,0));
                    fixed.v.insert(fixed.v.end(),{{q-w,n,green*.45f,{},9},{q+w,n,green*.45f,{},9},{tip,n,green*1.36f,{1,1},9}});
                }
            }
            return;
        }
        if(beacon){
            lighthouse(fixed,ground(l.x,l.z)-V(0,.44,0),true);
            Random foliage;
            for(int i=0;i<540;i++){
                V p=ground(l.x+foliage(-12,12),l.z+foliage(-7,10));
                if(p.y<sea+.19 || (p.z<l.z+2 && p.z>l.z-2 && p.x>l.x-2 && p.x<l.x+5))continue;
                if(abs(p.x-l.x-2.7f+1.62f*sinf(p.z*.7f))<.88f)continue;
                plants.push_back({{p-V(0,.08,0),foliage(.52,1.48)},{cosf(i),sinf(i),foliage(.78,1.17),float(8+i%4)}});
            }
        }
        float spacing=l.rx>35?3.9f:1.65f;
        for(float u=-l.rx;u<l.rx;u+=spacing)for(float v=-l.rz;v<l.rz;v+=spacing){
            V p=ground(l.x+u+r(0,spacing),l.z+v+r(0,spacing));
            if(p.y<sea-.45)continue;
            if(p.y<sea+.67 || l.normal(p.x,p.z).y<.65){
                add(2+int(r(0,5.999)),p-V(0,.41,0),r(.88,1.84)*spacing);continue;
            }
            if(beacon && ((abs(u)<5 && v>-4)||length(vec2(u,v))<4.7))continue;
            if(noise(p.x*.092,p.z*.092)+r(-.24,.24)<.26)continue;
            float h=r(2.3,6.5)*(l.rx>35?1.7f:1.f);
            add(r()>.55?1:0,p-V(0,.35,0),h);
        }
    }
    Landscape(){
        island({-8,0,9,7,0,true},8);
        island({-3,-35,15,13,4.5},8,true);
        island({39,-36,25,18,8.9},8);
        island({-32,4,23,17,10},8);
        for(int k=0;k<15;k++){
            float a=fullTurn*(k+.33f)/15,d=r(115,175),x=d*cosf(a),z=d*sinf(a);
            if(abs(z)<49 && x>0)continue;
            island({x,z,r(55,88),r(41,64),r(12,29)},6);
        }
        sail(fixed,V(20,sea,-22),.87f);sail(fixed,V(-10,sea,32),1.4f);
    }
};
}
