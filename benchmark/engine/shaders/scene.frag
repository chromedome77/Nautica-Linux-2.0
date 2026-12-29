// A hall with two rows of columns, balls and boxes, a polished floor, a sun with shadows and many small lamps. All shapes are made by formulas.
#version 460
#extension GL_EXT_buffer_reference : require
#extension GL_EXT_scalar_block_layout : require
struct Point { vec3 at; vec3 up; };
struct Thing { vec3 at; float turn; vec3 size; int kind; vec3 colour; float shine; };
layout(buffer_reference,scalar) buffer Points { Point v[]; };
layout(buffer_reference,scalar) buffer Things { Thing v[]; };
layout(buffer_reference,scalar) buffer World { mat4 eye; mat4 mirrored; mat4 sun; vec3 place; float time; vec3 light; int lamps; vec4 lamp[128]; vec4 glow[128]; };
layout(push_constant,scalar) uniform C { World world; Points points; Things things; int pass; int flags; vec2 screen; };      // pass 0 picture, 1 mirror, 2 shadow. flags: 1 shadows, 2 mirror, 4 lamps
layout(set=0,binding=0) uniform sampler2D stone;
layout(set=0,binding=1) uniform sampler2D dark;
layout(set=0,binding=2) uniform sampler2D mirror;
layout(location=0) in vec3 at; layout(location=1) in vec3 up; layout(location=2) in flat int which; layout(location=3) in vec3 own; layout(location=0) out vec4 colour;
float lit() {                                                    // how much of the sun arrives: 49 looks into the shadow map
    vec4 p=world.sun*vec4(at+normalize(up)*0.03,1); vec2 uv=p.xy*0.5+0.5; if(any(lessThan(uv,vec2(0)))||any(greaterThan(uv,vec2(1)))) return 1; vec2 one=1.0/vec2(textureSize(dark,0)); float s=0;
    for(int y=-3;y<=3;++y) for(int x=-3;x<=3;++x) s+=textureLod(dark,uv+vec2(x,y)*one*1.5,0).r>=p.z-0.0012?1.0:0.0; return s/49.0;
}
void main() {
    if(pass==1&&at.y<0.002) discard;
    Thing t=things.v[which]; vec3 n=normalize(up),view=normalize(world.place-at); vec3 w=abs(n); w/=w.x+w.y+w.z; vec3 q=t.kind==0?at:own+t.at*0.37;
    vec3 grain=texture(stone,q.yz*0.45).rgb*w.x+texture(stone,q.xz*0.45).rgb*w.y+texture(stone,q.xy*0.45).rgb*w.z; vec3 base=t.colour*(0.45+0.75*grain);
    if(t.kind==0){ vec2 g=floor(at.xz*0.8); float odd=mod(g.x+g.y,2.0); base*=mix(0.35,1.0,odd); vec2 f=abs(fract(at.xz*0.8)-0.5); base*=max(f.x,f.y)>0.49?0.5:1.0; }
    float sun=max(dot(n,world.light),0.0); if((flags&1)!=0&&sun>0.0) sun*=lit(); vec3 h=normalize(view+world.light); float gloss=mix(8.0,160.0,t.shine);
    vec3 light=base*(vec3(0.055,0.065,0.10)*(0.6+0.4*n.y)+vec3(1.45,1.12,0.78)*sun)+vec3(1.3,1.0,0.7)*sun*t.shine*pow(max(dot(n,h),0.0),gloss);
    if((flags&4)!=0) for(int i=0;i<world.lamps;++i){ vec3 d=world.lamp[i].xyz-at; float r=dot(d,d),k=world.lamp[i].w/(1.0+r*r*3.0); d*=inversesqrt(r); light+=world.glow[i].rgb*k*(base*max(dot(n,d),0.0)+t.shine*pow(max(dot(n,normalize(view+d)),0.0),gloss)*0.6); }
    if(t.kind==3) light+=t.colour*3.0;
    if((flags&2)!=0&&t.kind==0&&pass==0){ vec2 uv=gl_FragCoord.xy/screen; float f=0.10+0.75*pow(1.0-max(dot(n,view),0.0),4.0); vec3 m=vec3(0); for(int i=-2;i<=2;++i) m+=texture(mirror,uv+vec2(i*0.0006,abs(i)*0.0012)+(grain.xy-0.5)*0.006).rgb; light=mix(light,m*0.2,f); }
    float far=length(world.place-at); light=mix(vec3(0.62,0.44,0.34),light,exp(-far*0.018));
    colour=vec4(pass==1?light:pow(light/(1.0+light*0.75),vec3(0.4545)),1);
}
