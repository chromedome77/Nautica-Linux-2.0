#version 330 core
in vec2 uv;
out vec4 outColor;
uniform sampler2D sky;
uniform mat4 invVP;
uniform float sunset;
uniform int space,profile,realSky,rain,fast;
uniform sampler3D clouds;
uniform float cloudTime;
uniform vec3 sun;
float value(vec3 p){
    vec3 q=fract(p);
    return texture(clouds,(floor(p)+q*q*(3.-2.*q)+.5)/128.).r;
}
float cloud(vec3 p){
    vec3 q=p*vec3(1.08,1.9,1.08)+vec3(3.74,13.1,-8.4);
    float f=.55*value(q)+.265*value(q*2.17)+.125*value(q*4.61)+.06*value(q*9.93);
    if(fast==0)f+=.054*(value(q*21.7)-.5)+.032*(value(q*51.23)-.5)+.021*(value(q*114.3)-.5);
    float h=(p.y-1.)*1.46;
    return clamp((f-.496+.078*float(rain)-.21*h*h)*7.8,0.,1.)*smoothstep(.0,.105,h);
}
vec3 atmosphere(vec3 d){
    float height=max(d.y,0.);
    float day=smoothstep(-.16,.16,sun.y);
    float gold=1.-smoothstep(.015,.56,sun.y);
    float noon=smoothstep(.03,.78,sun.y);
    float toward=max(0.,dot(sun,d));
    vec3 sunColor=mix(vec3(1.,.462,.18),vec3(1.,.95,.86),noon);
    vec3 horizon=mix(vec3(.88,.93,.98),vec3(1.,.54,.31),gold);
    vec3 zenith=mix(vec3(.17,.39,.65),vec3(.24,.28,.48),gold);
    vec3 base=mix(zenith,horizon,exp(-5.15*height));
    vec3 dusk=mix(vec3(.014,.024,.068),vec3(.085,.12,.2),exp(-6.*height));
    vec3 star=floor(d*770.);
    float light=fract(sin(dot(star,vec3(41.,317.,59.)))*43919.);
    dusk+=smoothstep(.9991,1.,light)*.79;
    vec3 c=mix(dusk,base,day)+day*sunColor*(.13*pow(toward,7.)+.29*pow(toward,184.)+1.7*smoothstep(.99994,.99999,toward));
    c+=vec3(.62,.78,1.)*(1.-day)*(.11*pow(max(dot(d,-sun),0.),55.)+smoothstep(.99993,.99997,dot(d,-sun)));
    if(height<.015)return c;
    vec3 v=d/max(.055,height);
    vec3 shift=vec3(-.023,0.,.009)*cloudTime;
    int steps=fast==1?9:30;
    float ds=.68/float(steps);
    float trans=1.;
    vec3 glow=vec3(0);
    float offset=fract(52.982*fract(dot(gl_FragCoord.xy,vec2(.06711,.005837))));
    for(int i=0;i<30;i++){
        if(i>=steps||trans<.013)break;
        vec3 p=v*(1.+(float(i)+offset)*ds)+shift;
        float density=cloud(p);
        if(density<.002)continue;
        float cover=1.-exp(-density*ds*13./max(.21,height));
        float shade=exp(-2.25*cloud(p+sun*.107)-1.35*cloud(p+sun*.258)-.87*cloud(p+sun*.441));
        vec3 ambient=mix(vec3(.075,.108,.17),mix(vec3(.46,.53,.63),vec3(.77,.83,.92),smoothstep(1.04,1.5,p.y)),day);
        ambient*=mix(vec3(1),vec3(.92,.68,.72),gold*day);
        vec3 col=ambient+day*sunColor*(.62+.62*pow(toward,11.))*shade;
        glow+=trans*cover*col;trans*=1.-cover;
    }
    return mix(c,glow+c*trans,smoothstep(.015,.215,height));
}
void main(){
    vec4 a=invVP*vec4(uv*2.-1.,1,1),b=invVP*vec4(uv*2.-1.,-1,1);
    vec3 ray=normalize(a.xyz/a.w-b.xyz/b.w);
    if(profile==1){
        vec2 p=a.xy/a.w;
        float unit=space==1?4.:1.;
        vec2 g=abs(fract(p/unit-.5)-.5)/max(fwidth(p/unit),vec2(.00001));
        float grid=1.-min(min(g.x,g.y),1.);
        vec3 bg=space==1?vec3(.025,.041,.087):p.y< -2.45?vec3(.035,.31,.42):vec3(.09,.18,.27);
        outColor=vec4(bg+.109*grid,1);
        return;
    }
    if(space==1){
        vec3 k=floor(ray*510.);
        float seed=fract(sin(dot(k,vec3(41.47,17.23,7.383)))*13879.34);
        float star=smoothstep(.9984,1.,seed);
        float belt=exp(-9.*abs(ray.y-.46*ray.x+.24))*(.5+.23*sin(ray.x*23.)+.19*cos(ray.y*47.));
        outColor=vec4(vec3(.015,.023,.063)+star*vec3(.86,.92,1)+vec3(.20,.14,.29)*belt,1);return;
    }
    if(realSky!=0){outColor=vec4(atmosphere(ray),1);return;}
    vec2 q=vec2(.36+atan(ray.x,-ray.z)/6.2831853,.5-asin(ray.y)/3.14159);
    vec3 s=texture(sky,q).rgb;
    float t=smoothstep(-.01,.27,ray.y);
    vec3 tint=mix(vec3(1.5,.69,.44),vec3(.85,.55,.79),t);
    s=mix(s*vec3(.94,1.05,1.19),s*tint,sunset);
    vec3 horizon=mix(vec3(.82,.92,.98),vec3(1,.71,.52),sunset);
    outColor=vec4(mix(horizon,s,smoothstep(-.035,.13,ray.y)),1);
}
