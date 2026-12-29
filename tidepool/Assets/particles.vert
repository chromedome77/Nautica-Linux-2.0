#version 330 core
uniform mat4 vp;
uniform vec3 origin;
uniform vec4 params;
uniform float pixels;
uniform int mode;
out vec4 color;
uint seed;
float rnd(){
    seed^=seed<<13;seed^=seed>>17;seed^=seed<<5;
    return float(seed)/4294967296.;
}
void main(){
    seed=uint(gl_VertexID+71)*318879719u;
    float t=params.x,g=params.y,s=params.z,a=params.w;
    vec3 p=origin;
    float angle=rnd()*6.283185,rand=rnd(),size=.042;
    vec3 d=vec3(cos(angle),0,sin(angle));
    if(mode==0){
        float age=t-rnd()*.15;
        float theta=a+(rand-.5)*.09;
        vec3 vel=vec3(cos(theta),sin(theta),.036*(rnd()-.5))*s*(.91+.11*rnd());
        p+=vel*age;p.y-=.5*g*age*age;
        color=vec4(mix(vec3(1,.46,.02),vec3(1,.98,.69),rnd()),age<0.?0.:.34);
        size=.025;
    }else if(mode==1||mode==3){
        float age=t-rnd()*.22;
        if(mode==3)age=mod(t+rnd()*2.66*s/g,2.66*s/g);
        float v=mode==3?s:6.;
        p+=(d*(.17+.56*rand)+vec3(0,.48+.85*rnd(),0))*v*age;
        p.y-=.5*g*age*age;
        color=vec4(mix(vec3(.23,.81,1),vec3(1),rnd()),age<0.||p.y<origin.y-.05?0.:.52);
        if(mode==3)color.rgb=.56+.44*cos(vec3(.3,2.5,4.7)+angle+rand*2.);
    }else if(mode==2){
        float age=rnd();p+=d*(.09+age*.44)*rand;
        p.y-=age*(2.+sin(t*36.)*.21);
        color=vec4(1,.24+rand*.71,1.-age,.7*(1.-age));size=.073;
    }else{
        p+=vec3((rnd()-.5)*43.,mod(22.*rand-t*10.,22.)-3.,(rnd()-.5)*29.);
        color=vec4(.8,.92,1,.44);size=.02;
    }
    gl_Position=vp*vec4(p,1);
    if(p.y< -2.48||color.a==0.)gl_Position=vec4(-5,-5,-5,1);
    gl_PointSize=clamp(size*pixels/gl_Position.w,1.,16.);
}
