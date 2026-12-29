#pragma once
#include <glm/glm.hpp>
#include <glm/gtc/matrix_transform.hpp>
#include <vector>
#include <random>
using namespace glm;
using V=vec3;
constexpr float fullTurn=6.28318531f;
inline V rgb(int hex){return V(hex>>16&255,hex>>8&255,hex&255)/255.f;}
enum Surface {Paint,Soil,Cliff,Wood,Metal,Glow,Sea,Earth};
struct Vertex {V p,n,color;vec2 uv;float kind;};
struct Mesh{
    std::vector<Vertex> v;
    void face(V a,V b,V c,V d,V col,int k=Paint,float scale=1){
        V n=normalize(cross(b-a,d-a));
        float u=distance(b,a)*scale,w=distance(d,a)*scale;
        Vertex A{a,n,col,{0,0},float(k)},B{b,n,col,{u,0},float(k)},C{c,n,col,{u,w},float(k)},D{d,n,col,{0,w},float(k)};
        v.insert(v.end(),{A,B,C,A,C,D});
    }
    void box(V center,V size,V color,int k=Paint,float theta=0){
        V x=V(cosf(theta),sinf(theta),0)*size.x*.5f,y=V(-sinf(theta),cosf(theta),0)*size.y*.5f,z(0,0,size.z*.5f);
        auto pair=[&](V a,V b,V c){
            for(float i:{-1.f,1.f}){
                V p=center+i*c;
                face(p-i*a-b,p+i*a-b,p+i*a+b,p-i*a+b,color,k,.42f);
            }
        };
        pair(x,y,z);pair(z,x,y);pair(y,z,x);
    }
    void pole(V a,V b,float r,float top,V color,int k=Paint,int count=12){
        V h=normalize(b-a),x=normalize(cross(h,abs(h.z)<.8f?V(0,0,1):V(1,0,0))),y=cross(h,x);
        auto at=[&](int i){float t=fullTurn*i/count;return x*cosf(t)+y*sinf(t);};
        for(int i=0;i<count;i++){
            V j=at(i),l=at(i+1);
            face(a+j*r,a+l*r,b+l*top,b+j*top,color,k);
            face(b+j*top,b+l*top,b,b,color,k);
            face(a+l*r,a+j*r,a,a,color,k);
        }
    }
    void rod(V a,V b,float r,V color,int k=Paint,int count=12){pole(a,b,r,r,color,k,count);}
    void oval(V p,V size,V color,int k=Paint,int n=16,float rough=0){
        auto vert=[&](int u,int j){
            float h=fullTurn*(j/float(n)-.25f),t=fullTurn*(u%n)/n;
            V q(cosf(t)*cosf(h),sinf(h),sinf(t)*cosf(h));
            V d=q*(1.f+rough*sinf(q.x*9+q.z*7+q.y*5));
            return Vertex{p+d*size,normalize(q/size),color,{t,h},float(k)};
        };
        for(int j=0;j<n/2;j++)for(int i=0;i<n;i++){
            auto a=vert(i,j),b=vert(i,j+1),c=vert(i+1,j+1),d=vert(i+1,j);
            v.insert(v.end(),{a,b,c,a,c,d});
        }
    }
    void ring(V p,V u,V v,float r,float line,V col,int k=Paint){
        V a=p+u*r;
        for(int j=1;j<=40;j++){
            float t=fullTurn*j/40;
            V b=p+(u*cosf(t)+v*sinf(t))*r;
            rod(a,b,line,col,k,6);a=b;
        }
    }
};
struct Random{
    std::mt19937 rng{20261227};
    float operator()(float a=0,float b=1){return std::uniform_real_distribution<float>(a,b)(rng);}
};
