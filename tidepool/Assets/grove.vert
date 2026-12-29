#version 330 core
layout(location=0) in vec3 pos;
layout(location=1) in vec3 norm;
layout(location=2) in vec2 uv;
layout(location=3) in float surface;
layout(location=4) in vec4 anchor;
layout(location=5) in vec4 style;
uniform mat4 vp;
uniform float windTime,wind;
out vec3 world,N,color;
out vec2 st;
flat out int kind;
void main(){
    int mat=int(surface);
    vec3 p=pos,n=norm;
    mat2 turn=mat2(style.x,style.y,-style.y,style.x);
    float seed=style.y*11.+style.x*27.;
    if(mat<=2){
        float h=clamp(pos.y,0.,1.);
        float width=1.06+.23*sin(seed)+.11*sin(17.*h+seed);
        p.xz*=width;
        p.xz+=vec2(sin(seed+h*4.),cos(seed+h*3.2))*.038*h;
        if(mat!=2){
            // Continuous deformation field keeps forks attached across adjacent branch segments.
            float r=length(pos.xz);
            float phase=dot(pos.xz,vec2(12.,-9.))+seed;
            p.y+=r*(.137*sin(phase+5.*h)+.059*cos(phase*2.6-9.*h));
            p.xz+=vec2(pos.z,-pos.x)*(.22*sin(seed+11.*h)+.13*cos(phase));
        }
    }
    p.xz=turn*p.xz;n.xz=turn*n.xz;
    if(mat<=2||mat==4){
        vec2 d=normalize(vec2(1.,.36));
        float h=max(0.,pos.y);
        float t=windTime*(.66+wind*.049);
        float gust=sin(dot(anchor.xz,d)*.23-t*1.32)+.43*sin(t*2.18+seed);
        float r=length(pos.xz);
        float limb=dot(pos.xz,vec2(15.,-11.))+h*14.+seed;
        float strength=wind/9.;
        p.xz+=d*(.018*h*h*gust)*strength;
        if(mat!=2){
            p.y+=r*.039*strength*(.5*gust+sin(2.6*t+limb));
            p.xz+=vec2(-d.y,d.x)*r*.033*strength*sin(3.1*t+limb);
            if(mat==1||mat==4){
                float tip=mat==4?h:clamp((.805-uv.y)*2.6,0.,1.)*.28;
                p.xz+=d*tip*.016*strength*sin(t*6.3+limb*3.);
            }
        }
    }
    world=anchor.xyz+p*anchor.w;N=n;st=uv;kind=10+mat;
    color=vec3(style.z);
    if(mat==1||mat==2)color*=mix(vec3(.58,.71,.69),vec3(1.17,1.15,.94),smoothstep(.08,1.,pos.y));
    if(mat==2)color*=vec3(1.15,1.12,1.1);
    gl_Position=vp*vec4(world,1);
}
