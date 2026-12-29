#version 330 core
in vec3 world,N,color;
in vec2 st;
flat in int kind;
out vec4 outColor;
uniform sampler2D sky,soil,cliff,wood,detail,mirrorImage,earth;
uniform sampler2DShadow shadowTex;
uniform mat4 lightVP,vp;
uniform vec3 eye,sun;
uniform float time,waves,sunset;
uniform int reflection,space,ultra;
uniform float daylight;
uniform sampler2DArray flora,maps;
vec3 terrain(int layer,vec3 p,vec3 n){
    vec3 w=pow(abs(n),vec3(5));
    return (texture(maps,vec3(p.zy,layer)).rgb*w.x+texture(maps,vec3(p.xz,layer)).rgb*w.y+
            texture(maps,vec3(p.xy,layer)).rgb*w.z)/(w.x+w.y+w.z);
}
vec3 mapped(vec3 n,vec3 bump,vec2 uv){
    vec3 dp1=dFdx(world),dp2=dFdy(world);
    vec2 du=dFdx(uv),dv=dFdy(uv);
    vec3 p=cross(dp2,n),q=cross(n,dp1);
    vec3 t=p*du.x+q*dv.x,b=p*du.y+q*dv.y;
    float k=inversesqrt(max(1e-10,max(dot(t,t),dot(b,b))));
    return normalize(n*max(.25,bump.z)+(t*bump.x+b*bump.y)*k);
}

float shadow(vec3 p) {
    vec3 q=(lightVP*vec4(p,1)).xyz*.5+.5;
    if(any(greaterThan(abs(q-.5),vec3(.499))))return 1.;
    vec2 s=1./vec2(textureSize(shadowTex,0));
    float f=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)f+=texture(shadowTex,vec3(q.xy+vec2(i,j)*s,q.z-.00034));
    return .38+.62*f/9.;
}
vec3 triplanar(sampler2D tex,vec3 p,vec3 n) {
    vec3 a=pow(abs(n),vec3(4));
    return (texture(tex,p.zy).rgb*a.x+texture(tex,p.xz).rgb*a.y+texture(tex,p.xy).rgb*a.z)/max(.001,a.x+a.y+a.z);
}
void main(){
    if(reflection!=0 && world.y< -2.45)discard;
    vec3 v=normalize(eye-world),n=normalize(N),albedo=color;
    float dist=distance(eye,world);
    vec3 fog=mix(vec3(.75,.87,.94),vec3(1.,.67,.46),sunset);
    if(ultra!=0)fog=mix(vec3(.063,.097,.169),mix(vec3(.70,.823,.90),vec3(.97,.567,.351),sunset),daylight);
    if(kind==7){
        vec2 uv=vec2(.48+atan(n.x,n.z)/6.2831853+time*.002,.5-asin(n.y)/3.14159);
        vec3 map=texture(earth,uv).rgb;
        float day=smoothstep(-.23,.77,dot(n,sun));
        vec3 rim=vec3(.12,.56,1.)*pow(1.-max(0.,dot(v,n)),3.)*(.19+day);
        outColor=vec4(map*(.055+day*1.2)+rim+vec3(.02,.04,.10)*day,1);
        return;
    }
    if(kind==6){
        vec2 p=world.xz;
        vec2 uv=p*vec2(.064,.159);
        vec2 ripples=texture(detail,uv+time*vec2(.028,.019)).rg+texture(detail,uv.yx*.43-time*.017).gr-1.;
        ripples+=.17*vec2(sin(p.x*2.+.57*p.y+time),sin(p.y*3.-time*1.4));
        n=normalize(vec3(ripples.x*waves*.45,1.,ripples.y*waves*.47));
        if(ultra!=0){
            vec2 a=texture(detail,p*vec2(.024,.12)-time*vec2(.004,.018)).rg-.5;
            vec2 b=texture(detail,p*vec2(.09,.31)+time*.012).rg-.5;
            vec2 d=a*.39+b*.21+ripples*.075;
            n=normalize(vec3(d.x*waves,1.,d.y*waves));
        }
        vec3 r=reflect(-v,n);
        vec4 q=vp*vec4(world,1);
        vec2 screen=q.xy/q.w*.5+.5;
        vec3 reflected=texture(mirrorImage,clamp(screen+n.xz*.175,0.,1.)).rgb;
        float fresnel=.14+.72*pow(1.-clamp(dot(v,n),0.,1.),3.);
        float shallow=clamp((15.-abs(p.y)-.7*abs(p.x-4.))/14.,0.,1.);
        vec3 sea=mix(vec3(.014,.24,.36),vec3(.02,.67,.63),shallow);
        float sunspot=pow(max(0.,dot(sun,r)),160.);
        float foam=1.-smoothstep(.06,.32,abs(p.x-.42+ripples.x*.3));
        vec3 c=mix(sea,reflected,fresnel)+.11*ripples.y+sunspot*1.42;
        c+=.35*foam*smoothstep(0.,.4,ripples.y+.1)*(1.-step(6.,abs(p.y)));
        if(ultra!=0){
            vec3 deep=mix(vec3(.018,.113,.148),vec3(.021,.405,.382),shallow*.88);
            float f=.075+.9*pow(1.-clamp(dot(v,n),0.,1.),3.8);
            c=mix(deep*mix(.19,1.,daylight)*mix(vec3(1),vec3(.86,.65,.7),sunset),reflected,f);
            c+=pow(max(0.,dot(sun,r)),460.)*mix(vec3(.56,.71,1.),mix(vec3(1.),vec3(1.,.52,.18),sunset),daylight);
            c+=.16*foam*smoothstep(.0,.31,ripples.y)*(1.-step(5.8,abs(p.y)))*daylight;
            outColor=vec4(mix(c*(.55+.45*shadow(world)),fog,1.-exp(-.0035*dist)),1);return;
        }
        outColor=vec4(mix(c*mix(vec3(1),vec3(.93,.66,.78),sunset)*shadow(world),fog,1.-exp(-.006*dist)),1);
        return;
    }
    if(kind==5){outColor=vec4(color*1.2,1);return;}
    if(kind==1||kind==2){
        vec3 p=world*(kind==1?.115:.225);
        if(dist>28.)p*=.32;
        albedo*=kind==1?triplanar(soil,p,n)*vec3(1.12,1.32,1.01):triplanar(cliff,p,n)*1.09;
        n=normalize(n+.57*(triplanar(detail,p,n)-vec3(.5,.5,.86)));
    }
    if(kind==3)albedo*=texture(wood,st).rgb*vec3(1.32,1.46,1.61);
    if(ultra!=0){
        float ao=1.,rough=.72;
        bool leaf=kind==11||kind==12||kind==14||kind==9;
        if(kind==8){
            vec3 p=world*.37;
            float patchiness=texture(maps,vec3(world.xz*.05,0.)).r;
            float rock=clamp((1.-smoothstep(.49,.89,n.y))+.98*(1.-smoothstep(-2.34,-1.68,world.y)),0.,1.);
            float soilMix=smoothstep(.327,.486,patchiness);
            vec3 base=mix(terrain(0,p,n)*vec3(.75,1.04,.66),terrain(3,p*1.3,n),soilMix);
            albedo=mix(base,terrain(6,p*.57,n)*1.21,rock);
            vec3 arm=mix(mix(terrain(2,p,n),terrain(5,p*1.3,n),soilMix),terrain(8,p*.57,n),rock);
            ao=mix(.43,1.,arm.r);rough=arm.g;
            vec3 bump=mix(mix(terrain(1,p,n),terrain(4,p*1.3,n),soilMix),terrain(7,p*.57,n),rock)*2.-1.;
            n=normalize(n+.62*(bump.xzy-vec3(0,1,0)));
        }
        if(kind>=10){
            vec4 a=texture(flora,vec3(st,kind-10));
            if(a.a<(kind==11?.24:.39))discard;
            if(kind==12){a.rgb/=max(a.a,.01);n=normalize(vec3(.13,.88,.17));}
            albedo*=a.rgb;
            if(kind==11)albedo*=vec3(.81,1.09,.92);
            if(kind==13)n=mapped(n,texture(flora,vec3(st,5.)).rgb*2.-1.,st);
            if(kind==14 && n.y<0.)n=-n;
        }
        if(kind==8||kind==13){
            float wet=1.-smoothstep(-2.44,-2.04,world.y);
            albedo*=1.-.43*wet;rough=mix(rough,.17,wet);
        }
        float lit=shadow(world+n*.026),diff=max(0.,dot(n,sun));
        float spec=pow(max(0.,dot(n,normalize(sun+v))),mix(138.,10.,rough));
        vec3 sunCol=mix(vec3(.87,.91,1.),mix(vec3(1.1,1.02,.88),vec3(1.39,.675,.299),sunset),daylight);
        vec3 ambient=mix(vec3(.22,.215,.207),vec3(.53,.63,.76),n.y*.5+.5);
        ambient*=mix(vec3(.65,.79,1.),mix(vec3(1),vec3(.95,.70,.68),sunset),daylight);
        vec3 c=albedo*(ambient*ao*(.66+.34*lit)+sunCol*lit*diff*.82);
        if(leaf)c+=albedo*sunCol*.55*pow(max(dot(-v,sun),0.),3.)*(.35+.65*lit);
        if(!leaf)c+=sunCol*spec*lit*(kind==4?.55:.035+.14*(1.-rough));
        c*=mix(vec3(.16,.24,.37),vec3(1.),daylight);
        c+=pow(1.-clamp(dot(n,v),0.,1.),4.)*(kind==4?.17:.013)*daylight;
        float haze=1.-exp(-.0068*max(dist-12.,0.));
        outColor=vec4(mix(c,fog,haze),1);return;
    }
    float lit=shadow(world+n*.012),diff=max(0.,dot(n,sun));
    vec3 light=mix(vec3(1.09,1.025,.9),vec3(1.32,.76,.41),sunset);
    vec3 ambient=mix(vec3(.24,.26,.31),vec3(.58,.67,.78),n.y*.5+.5);
    ambient*=mix(vec3(1),vec3(.83,.68,.74),sunset);
    vec3 c=albedo*(ambient*(.61+.39*lit)+.68*light*lit*diff);
    float spec=pow(max(0.,dot(n,normalize(sun+v))),kind==4?46.:24.);
    c+=spec*lit*light*(kind==4?.74:.036);
    c+=pow(1.-clamp(dot(v,n),0.,1.),4.)*(kind==4?.27:.025);
    float mist=space==1?0.:1.-exp(-.0076*max(dist-13.,0.));
    outColor=vec4(mix(c,fog,mist),1);
}
