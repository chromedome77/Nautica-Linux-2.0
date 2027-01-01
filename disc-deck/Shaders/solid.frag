#version 330 core
in vec3 world,N,local; in vec2 st; flat in int material; layout(location=0,index=0) out vec4 color; layout(location=0,index=1) out vec4 cover; // cover: how much of what is behind goes away
in vec3 own; uniform sampler2D behind; uniform vec2 screen; uniform mat3 toEye; uniform vec4 foot[8]; uniform float lift[8],reach,soft; uniform vec2 spot; uniform int standing;
uniform vec4 paint[64],finish[64],extra[64]; // rgb+rough, metal+grain+size+kind, glow+alpha
uniform vec2 lights[64]; uniform vec3 eye,key,view; uniform float fill,shade; uniform int flatView,mode,shadowSamples; uniform mat4 light; uniform sampler2DShadow shadowMap; uniform sampler2D ink; uniform vec4 inkColor; uniform vec3 ground; uniform float halfWide; uniform int bare;
in vec2 sheet;
float hash(vec3 p){p=fract(p*.3183099+.1);p*=17.;return fract(p.x*p.y*p.z*(p.x+p.y+p.z));}
float noise(vec3 x){vec3 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+1.),f.x),f.y),f.z)*2.-1.;}
// The room the materials reflect: a large soft box above on the left, a strip on the right, a pale wall and a darker floor.
vec3 room(vec3 d,float r){float s=.06+r*.7;float up=smoothstep(-s-.15,s+.25,d.y);vec3 c=mix(ground*.55,vec3(.80,.81,.83),up);
 float box=smoothstep(.55-s,.9+s*.2,dot(d,normalize(key)));float strip=smoothstep(.9-s,1.,dot(d,normalize(vec3(.95,.25,.35))));
 return (c+vec3(1.5)*box/(1.+3.*r)+vec3(.6)*strip/(1.+3.*r))*fill;}
float seen(vec3 p,vec3 n){vec4 q=light*vec4(p+n*.6,1);vec3 s=q.xyz*.5+.5;if(any(greaterThan(abs(s-.5),vec3(.499))))return 1.;float a=6.2831853*hash(vec3(gl_FragCoord.xy,1)),t=0.;
 for(int i=0;i<shadowSamples;i++){float r=sqrt((float(i)+.5)/float(shadowSamples)),b=a+float(i)*2.3999632;t+=texture(shadowMap,vec3(s.xy+vec2(cos(b),sin(b))*r*soft,s.z-.0016));}return t/float(shadowSamples);}
void main(){
 if(mode==5)return; // opaque depth only
 vec3 L=normalize(key),v=flatView!=0?view:normalize(eye-world),n=normalize(N);
 if(mode==3){if(finish[material].w<7.5)discard;float e=smoothstep(.02,.25,1.-max(max(abs(own.x),abs(own.y)),abs(own.z)));if(hash(vec3(gl_FragCoord.xy,3.))>.10+.4*e)discard;return;} // plastic holds back a little light, more at its edges
 if(mode==1){ // the table: only what falls on it
  float s=1.-seen(world,vec3(0,1,0)),away=min(length(world.xz-vec2(0,-97.))/halfWide,1.154);vec3 c=ground*(1.05-.13*away)*(1.-shade*s);
  float near=0.;for(int i=0;i<standing;i++){vec2 q=abs(world.xz-foot[i].xy)-foot[i].zw;float d=length(max(q,0.))+min(max(q.x,q.y),0.);near=max(near,exp(-max(d,0.)/7.-lift[i]/9.));}float touch=1.-.62*near;
  if(bare!=0){color=vec4(0,0,0,(1.-(1.-shade*1.25*s)*touch)*smoothstep(reach,reach*.66,length(world.xz-spot)));return;} // no table, only its shadow over whatever is behind
  c*=touch;color=vec4(pow(c,vec3(1./2.2)),1);return;}
 if(mode==2){float a=texture(ink,sheet).a;if(a<.004)discard;vec3 c=inkColor.rgb;if(inkColor.a<=0.)c*=.35+.65*(fill*.55+max(dot(n,L),0.)*seen(world,n)*.6);else c*=mix(.22,1.+inkColor.a,lights[63].x);color=vec4(pow(c,vec3(1./2.2)),a);return;}
 vec4 P=paint[material],F=finish[material],X=extra[material];vec3 base=P.rgb;float rough=P.a,metal=F.x,g=F.y,size=max(F.z,.01);int kind=int(F.w);float hole=1.;
 float lamp=lights[63].x;vec3 glow=P.rgb;
 if(kind==10){vec2 n=vec2(metal,40.),q=vec2(st.x/size,st.y/g)+n*.5,i=floor(q),f=q-i,w=max(fwidth(q),1e-4);vec2 l=lights[int(clamp(i.x,0.,47.))]; // columns of lamps; edges are smoothed by hand, there is no geometry
  float in1=step(0.,i.x)*step(i.x,n.x-1.)*step(0.,i.y)*step(i.y,n.y-1.),bar=smoothstep(.16-w.x,.16+w.x,f.x)*smoothstep(.84+w.x,.84-w.x,f.x)*mix(smoothstep(.12-w.y,.12+w.y,f.y)*smoothstep(.80+w.y,.80-w.y,f.y),.68,smoothstep(.5,1.,w.y))*in1;
  float on=clamp(l.x-i.y,0.,1.),stay=l.y>.5&&i.y==floor(l.y)?.75:0.;vec2 d=abs(vec2(fract(q.x/2.+.5)-.5,fract(q.y/5.+.5)-.5)*vec2(2.*size,5.*g));float dot1=smoothstep(.42,.2,max(d.x,d.y))*.16;
  lamp*=bar*max(on*(.42+.58*exp(-i.y/11.)+.5*smoothstep(1.6,.4,l.x-i.y)),stay)+bar*.012+dot1;glow=mix(glow,glow.bgr,lights[62].x);base=vec3(.012,.011,.009);metal=1.;g=0.;rough=.9;}
 if(kind==11){lamp=lights[int(size)].x;base*=.3;}
 float px=length(fwidth(st)); // fine patterns fade before they get smaller than a pixel
 if(kind==1){vec3 q=local/size;n=normalize(n+g*vec3(noise(q),noise(q+31.),noise(q+67.))*smoothstep(1.5,.3,px/size));}
 if(kind==2||kind==6)rough+=g*.35*noise(vec3(length(st)/size,3,7))*smoothstep(1.5,.3,px/size);
 if(kind==3){float a=atan(st.y,st.x)*size,w=smoothstep(1.4,.4,fwidth(a));base*=1.-g*.55*(.5+.5*cos(a*6.2831853))*w;n=normalize(n+g*.6*sin(a*6.2831853)*w*vec3(-sin(a/size),cos(a/size),0));}
 if(kind==9){float r=length(st)/size,q=noise(vec3(r*1.7,1,5))+.7*noise(vec3(r*5.3,9,2))*smoothstep(1.,.3,px*5.3/size);base*=max(.2,1.+g*1.6*q);rough+=g*.15*q;} // layers of wound tape
 if(kind==4)rough+=g*noise(vec3(local.x/(size*30.),local.yz/size));
 if(kind==5){float w=noise(vec3(local.x*.9,local.y*.05,local.z*.9)/size)+.5*noise(vec3(local.x*3.1,local.y*.16,local.z*3.1)/size);base*=exp(g*w);}
 if(kind==7){vec2 q=mod(st+size*.5,size)-size*.5;float aa=fwidth(st.x);hole=smoothstep(size*.27-aa,size*.27+aa,length(q));}
 if(kind==8&&dot(n,v)<0.)n=-n;
 float lit=seen(world,n),nl=max(dot(n,L),0.),nv=max(abs(dot(n,v)),.02);vec3 h=normalize(L+v),f0=mix(vec3(.04),base,metal);float a=max(rough*rough,.01),nh=max(dot(n,h),0.);
 float D=a*a/(3.14159*pow(nh*nh*(a*a-1.)+1.,2.)),G=.5/mix(2.*nl*nv,nl+nv,a);vec3 Fr=f0+(1.-f0)*pow(1.-max(dot(h,v),0.),5.);
 vec3 r=reflect(-v,n),env=vec3(0);
 if(kind==2||kind==6||kind==9){ // grooves around the middle spread the reflection across them, which makes the bright wedges of turned metal
  vec2 dx=dFdx(st),dy=dFdy(st);float det=dx.x*dy.y-dx.y*dy.x;det=abs(det)<1e-9?1e-9:det;vec3 U=(dFdx(world)*dy.y-dFdy(world)*dx.y)/det,W=(dFdy(world)*dx.x-dFdx(world)*dy.x)/det;
  vec2 o=normalize(st+1e-5);vec3 across=normalize(U*o.x+W*o.y);for(int i=-4;i<=4;i++){vec3 m=normalize(n+across*float(i)*.16);env+=room(reflect(-v,m),rough)*exp(-float(i*i)*.09);}env/=5.6;float w=atan(dot(across,vec3(0,1,0)),dot(across,cross(vec3(0,1,0),n)+1e-4))-dot(v,cross(vec3(0,1,0),n))*1.2;env*=.72+.75*pow(abs(cos(w-1.35)),14.)+.3*pow(abs(cos(w-.35)),6.)-.22*pow(abs(cos(w-2.3)),5.);
  if(kind==6){float c=dot(normalize(v+L),across)*9.;env*=1.+g*.35*(cos(c*6.28+vec3(0,2.1,4.2)));}
 }else env=room(r,rough);
 if(kind==8){ // clear plastic: flat faces let through, edges bend and gather light, a rough one is frosted
  float e=smoothstep(.015,.22,1.-max(max(abs(own.x),abs(own.y)),abs(own.z))),F=.04+.96*pow(1.-nv,5.),frost=smoothstep(.2,.5,rough);vec3 q=toEye*n;vec2 at=gl_FragCoord.xy/screen;
  vec4 b=textureLod(behind,at-q.xy*vec2(screen.y/screen.x,1.)*(.055*e+.02*frost),rough*8.);float w=max(e*.8,frost*.55);
  vec3 r2=room(refract(-v,n,.67),.12),c=env*F*(.4+.6*smoothstep(0.,.45,1.-nv)+.6*e)*(.5+.5*lit)+vec3(D*G*nl*lit)*.10+r2*base*(e*g+frost*.36*(.45+.55*lit)+X.y);
  float a=max(c.r,max(c.g,c.b));c=pow(max(c,0.)/max(a,1e-4),vec3(1./2.2))*min(a,1.);a=min(a,1.); // as much light as it adds, so much it covers
color=vec4(b.rgb*mix(vec3(1.),base,.35)*w*(1.-a)+c,b.a*w*(1.-a)+a);cover=vec4(w*(1.-a)+a);return;}
 vec3 sky=room(n,1.)*.62;vec3 kd=base*(1.-metal);
 vec3 c=kd*(sky*(.55+.45*lit)+nl*lit*.62)+Fr*D*G*nl*lit*1.1+env*(f0+(max(vec3(1.-rough),f0)-f0)*pow(1.-nv,5.))*(metal>.5?(.6+.4*lit):(.35+.65*lit));
 c*=mix(.03,1.,hole);c+=glow*X.x*lamp;float alpha=X.y;if(alpha<1.)alpha=clamp(alpha+pow(1.-nv,4.)*.55+dot(env,vec3(.02)),0.,1.);
 color=vec4(pow(max(c,0.),vec3(1./2.2)),alpha);if(mode==4){color.rgb*=alpha;cover=vec4(alpha);}}
