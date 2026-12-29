#include "Models.hpp"
#include "Terrain.hpp"
#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <cairo.h>
#include <jpeglib.h>
#include <glm/gtc/type_ptr.hpp>
#include <fstream>
#include <cstring>
#include <sstream>
#include <stdexcept>
#include <memory>

using std::string;
namespace {
struct Context{
    EGLDisplay d=EGL_NO_DISPLAY;
    EGLContext c=EGL_NO_CONTEXT;
    bool start(EGLDisplay display){
        if(!display||!eglInitialize(display,nullptr,nullptr))return false;
        eglBindAPI(EGL_OPENGL_API);
        const EGLint attrs[]={EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_BIT,EGL_NONE};
        EGLConfig cfg; EGLint n=0;
        if(!eglChooseConfig(display,attrs,&cfg,1,&n)||!n)return false;
        EGLint req[]={EGL_CONTEXT_MAJOR_VERSION,4,EGL_CONTEXT_MINOR_VERSION,3,EGL_CONTEXT_OPENGL_PROFILE_MASK,EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,EGL_NONE};
        c=eglCreateContext(display,cfg,EGL_NO_CONTEXT,req);
        if(!c){req[1]=3;c=eglCreateContext(display,cfg,EGL_NO_CONTEXT,req);}
        if(!c||!eglMakeCurrent(display,0,0,c))return false;
        d=display;
        return true;
    }
    Context(){
        auto displays=(PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
        auto list=(PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT");
        EGLDeviceEXT devices[16];EGLint n=0;
        if(displays&&list&&!getenv("TIDEPOOL_SOFTWARE")&&list(16,devices,&n))
            for(int i=0;i<n;i++)if(start(displays(EGL_PLATFORM_DEVICE_EXT,devices[i],nullptr)))return;
        if(displays&&start(displays(EGL_PLATFORM_SURFACELESS_MESA,nullptr,nullptr)))return;
        throw std::runtime_error("OpenGL 3.3 is unavailable");
    }
    ~Context(){eglMakeCurrent(d,0,0,0);eglDestroyContext(d,c);eglTerminate(d);}
};
struct Program {
    GLuint id=0;
    void compile(string folder,string vert,string frag=""){
        id=glCreateProgram();
        auto check=[](GLuint item,bool prog){
            int ok;char log[4096]={};
            if(prog)glGetProgramiv(item,GL_LINK_STATUS,&ok);else glGetShaderiv(item,GL_COMPILE_STATUS,&ok);
            if(ok)return;
            if(prog)glGetProgramInfoLog(item,sizeof(log),nullptr,log);else glGetShaderInfoLog(item,sizeof(log),nullptr,log);
            throw std::runtime_error(log);
        };
        for(int i=0;i<2;i++){
            auto file=i?frag:vert;
            std::stringstream in; if(file.empty())in<<"#version 330 core\nvoid main(){}";else in<<std::ifstream(folder+"/"+file).rdbuf();
            auto data=in.str();auto p=data.c_str();
            auto s=glCreateShader(i?GL_FRAGMENT_SHADER:GL_VERTEX_SHADER);
            glShaderSource(s,1,&p,nullptr);glCompileShader(s);check(s,false);glAttachShader(id,s);glDeleteShader(s);
        }
        glLinkProgram(id);check(id,true);
    }
    int loc(const char *name){return glGetUniformLocation(id,name);}
    void set(const char *name,float x){glUniform1f(loc(name),x);}
    void set(const char *name,int x){glUniform1i(loc(name),x);}
    void set(const char *name,V x){glUniform3fv(loc(name),1,value_ptr(x));}
    void set(const char *name,mat4 x){glUniformMatrix4fv(loc(name),1,GL_FALSE,value_ptr(x));}
    void use(){glUseProgram(id);}
};
struct Batch{
    GLuint vao=0,buffer=0;
    int count=0;
    void load(const Mesh &m,bool stream=false){
        if(!vao){glGenVertexArrays(1,&vao);glGenBuffers(1,&buffer);}
        glBindVertexArray(vao);glBindBuffer(GL_ARRAY_BUFFER,buffer);
        count=m.v.size();
        glBufferData(GL_ARRAY_BUFFER,count*sizeof(Vertex),m.v.data(),stream?GL_STREAM_DRAW:GL_STATIC_DRAW);
        int stride=0;
        for(int i=0;i<5;i++){
            int n=i==4?1:i==3?2:3;
            glEnableVertexAttribArray(i);
            glVertexAttribPointer(i,n,GL_FLOAT,GL_FALSE,sizeof(Vertex),(void*)(stride*sizeof(float)));
            stride+=n;
        }
    }
    void draw(){if(count){glBindVertexArray(vao);glDrawArrays(GL_TRIANGLES,0,count);}}
};
struct Target{
    GLuint fb=0,tex=0,depth=0;
    int w=0,h=0;
    void allocate(int width,int height,bool shadow=false){
        if(w==width&&h==height)return;
        w=width;h=height;
        if(!fb){glGenFramebuffers(1,&fb);glGenTextures(1,&tex);glGenRenderbuffers(1,&depth);}
        glBindFramebuffer(GL_FRAMEBUFFER,fb);glBindTexture(GL_TEXTURE_2D,tex);
        glTexImage2D(GL_TEXTURE_2D,0,shadow?GL_DEPTH_COMPONENT24:GL_RGBA8,w,h,0,shadow?GL_DEPTH_COMPONENT:GL_RGBA,GL_UNSIGNED_BYTE,nullptr);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
        for(auto d:{GL_TEXTURE_WRAP_S,GL_TEXTURE_WRAP_T})glTexParameteri(GL_TEXTURE_2D,d,GL_CLAMP_TO_EDGE);
        glFramebufferTexture2D(GL_FRAMEBUFFER,shadow?GL_DEPTH_ATTACHMENT:GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,tex,0);
        if(shadow){
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_COMPARE_MODE,GL_COMPARE_REF_TO_TEXTURE);
            glDrawBuffer(GL_NONE);glReadBuffer(GL_NONE);
        }else{
            glBindRenderbuffer(GL_RENDERBUFFER,depth);
            glRenderbufferStorage(GL_RENDERBUFFER,GL_DEPTH_COMPONENT24,w,h);
            glFramebufferRenderbuffer(GL_FRAMEBUFFER,GL_DEPTH_ATTACHMENT,GL_RENDERBUFFER,depth);
        }
        if(glCheckFramebufferStatus(GL_FRAMEBUFFER)!=GL_FRAMEBUFFER_COMPLETE)throw std::runtime_error("Frame buffer failed");
    }
    void bind(){glBindFramebuffer(GL_FRAMEBUFFER,fb);glViewport(0,0,w,h);glClear(GL_COLOR_BUFFER_BIT|GL_DEPTH_BUFFER_BIT);}
};
void bind(int unit,GLuint tex){glActiveTexture(GL_TEXTURE0+unit);glBindTexture(GL_TEXTURE_2D,tex);}
struct Texels{int w,h;std::vector<unsigned char> bytes;};
Texels decode(string file,bool reduce=false){
    auto fileIn=fopen(file.c_str(),"rb");
    if(!fileIn)throw std::runtime_error("Missing "+file);
    jpeg_decompress_struct codec{};
    jpeg_error_mgr err;
    codec.err=jpeg_std_error(&err);
    jpeg_create_decompress(&codec);
    jpeg_stdio_src(&codec,fileIn);
    jpeg_read_header(&codec,TRUE);codec.out_color_space=JCS_RGB;
    if(reduce&&codec.image_width==2048)codec.scale_denom=2;
    jpeg_start_decompress(&codec);
    int w=codec.output_width,h=codec.output_height;
    std::vector<unsigned char> bytes(w*h*3);
    while(codec.output_scanline<codec.output_height){
        auto ptr=bytes.data()+codec.output_scanline*w*3;
        jpeg_read_scanlines(&codec,&ptr,1);
    }
    jpeg_finish_decompress(&codec);jpeg_destroy_decompress(&codec);fclose(fileIn);
    return {w,h,std::move(bytes)};
}
GLuint loadTexture(string file){
    auto [w,h,bytes]=decode(file);
    GLuint t;glGenTextures(1,&t);glBindTexture(GL_TEXTURE_2D,t);
    glPixelStorei(GL_UNPACK_ALIGNMENT,1);
    glTexImage2D(GL_TEXTURE_2D,0,GL_RGB8,w,h,0,GL_RGB,GL_UNSIGNED_BYTE,bytes.data());
    glGenerateMipmap(GL_TEXTURE_2D);
    return t;
}
}
#include "Grove.hpp"
namespace {
GLuint maps(string dir,std::initializer_list<string> names){
    GLuint tex;glGenTextures(1,&tex);glBindTexture(GL_TEXTURE_2D_ARRAY,tex);
    const int size=1024*1024;
    glTexImage3D(GL_TEXTURE_2D_ARRAY,0,GL_RGBA8,1024,1024,names.size(),0,GL_RGBA,GL_UNSIGNED_BYTE,nullptr);
    int i=0;
    std::vector<unsigned char> rgba(size*4);
    for(auto name:names){
        if(name=="fir"){
            if(!std::ifstream(dir+"/fir.rgba",std::ios::binary).read((char*)rgba.data(),size*4))throw std::runtime_error("Missing crown atlas");
        }else{
            auto image=decode(dir+"/"+name+".jpg",true);
            std::vector<unsigned char> alpha;
            if(name=="fern"||name=="twig_diff")alpha=decode(dir+(name=="fern"?"/fern_alpha.jpg":"/twig_alpha.jpg"),true).bytes;
            if(image.w!=1024||image.h!=1024||(!alpha.empty()&&alpha.size()!=size*3))throw std::runtime_error("Invalid map size");
            for(int j=0;j<size;j++){
                memcpy(&rgba[j*4],&image.bytes[j*3],3);
                rgba[j*4+3]=alpha.empty()?255:alpha[j*3];
            }
        }
        glTexSubImage3D(GL_TEXTURE_2D_ARRAY,0,0,0,i++,1024,1024,1,GL_RGBA,GL_UNSIGNED_BYTE,rgba.data());
    }
    glTexParameteri(GL_TEXTURE_2D_ARRAY,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR);
    glGenerateMipmap(GL_TEXTURE_2D_ARRAY);return tex;
}
struct Ultra{
    Program forest,occlusion;
    wild::Grove grove;
    wild::Ground ground;
    Batch fixed;
    GLuint flora,stone,volume;
    Ultra(string dir,bool software){
        forest.compile(dir,"grove.vert","scene.frag");
        occlusion.compile(dir,"grove.vert","groveDepth.frag");
        forest.use();
        forest.set("shadowTex",7);forest.set("flora",8);forest.set("maps",9);
        occlusion.use();occlusion.set("flora",8);
        glActiveTexture(GL_TEXTURE8);
        flora=maps(dir,{"bark_diff","twig_diff","fir","stones","fern","stones_n"});
        glActiveTexture(GL_TEXTURE9);
        stone=maps(dir,{"meadow","meadow_n","meadow_arm","floor","floor_n","floor_arm","granite","granite_n","granite_arm"});
        glActiveTexture(GL_TEXTURE10);
        glGenTextures(1,&volume);glBindTexture(GL_TEXTURE_3D,volume);
        std::vector<unsigned char> seeds(128*128*128);
        Random rnd;for(auto &v:seeds)v=rnd.rng()&255;
        glTexImage3D(GL_TEXTURE_3D,0,GL_R8,128,128,128,0,GL_RED,GL_UNSIGNED_BYTE,seeds.data());
        glTexParameteri(GL_TEXTURE_3D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
        glTexParameteri(GL_TEXTURE_3D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
        wild::Landscape nature;
        fixed.load(nature.fixed);ground.load(std::move(nature.tiles));
        grove.load(dir,std::move(nature.plants),software);
        fprintf(stderr,"Tidepool · Ultra Real · %zu terrain clusters · %zu instances · %s culling\n",
                ground.tiles.size(),grove.plants.size(),grove.compute?"GPU":"CPU");
    }
};
}
struct Coast{
    Context context;
    string folder;
    std::unique_ptr<Ultra> ultra;
    bool failed=false,priorUltra=false;
    Program paint,sky,depth,spray;
    Batch bank,ramp,water,live,extras;
    Target shadow,reflection,screen;
    std::vector<Prop> objects;
    std::vector<unsigned char> pixels;
    bool software=false,changed=true;
    GLuint textures[6];
    string device;
    float lastAngle=-1,lastTarget=-1;
    mat4 vp;
    V eye;
    float width=0,height=0;
    Frame previous{};
    Coast(string dir):folder(dir){
        device=(const char*)glGetString(GL_RENDERER);
        software=device.find("llvmpipe")!=string::npos||device.find("softpipe")!=string::npos;
        fprintf(stderr,"Tidepool · %s\n",device.c_str());
        sky.compile(dir,"sky.vert","sky.frag");
        paint.compile(dir,"scene.vert","scene.frag");
        depth.compile(dir,"scene.vert");
        spray.compile(dir,"particles.vert","particles.frag");
        paint.use();
        int i=0;
        for(auto name:{"sky","soil","cliff","wood","detail","earth"}){
            textures[i]=loadTexture(dir+"/"+(i==4?"normal":name)+".jpg");
            paint.set(name,i++);
        }
        paint.set("mirrorImage",6);paint.set("shadowTex",7);paint.set("flora",8);paint.set("maps",9);
        sky.use();sky.set("clouds",10);
        Mesh m;island::build(m);bank.load(m);
        m.v.clear();
        m.face({-390,-2.45,-390},{-390,-2.45,390},{390,-2.45,390},{390,-2.45,-390},V(1),Sea);
        water.load(m);
        int dim=software?1024:2048;
        shadow.allocate(dim,dim,true);
        glEnable(GL_DEPTH_TEST);glEnable(GL_PROGRAM_POINT_SIZE);
    }
    void render(const Frame &f,int w,int h){
        const auto &c=f.camera;
        const auto &s=f.ramp;
        bool space=f.scene==1;
        bool real=f.ultra&&!space&&c.view!=1&&!failed;
        if(real&&!ultra){
            try{ultra=std::make_unique<Ultra>(folder,software);}
            catch(std::exception &e){failed=true;real=false;fprintf(stderr,"Tidepool · Classic fallback · %s\n",e.what());}
        }
        if(priorUltra!=real){changed=true;priorUltra=real;}
        width=w;height=h;
        float factor=software?min(1.f,960.f/w):min(1.5f,2020.f/w);
        int W=std::max(2,int(w*factor)),H=std::max(2,int(h*factor));
        shadow.allocate(software?1024:real?4096:2048,software?1024:real?4096:2048,true);
        screen.allocate(W,H);reflection.allocate(W/2,H/2);
        for(int i=0;i<6;i++)bind(i,textures[i]);
        Mesh m;
        if(changed){if(real)ultra->grove.update(objects);models::props(m,objects,real);extras.load(m);changed=false;m.v.clear();}
        if(!f.scene&&(lastAngle!=s.angle||lastTarget!=s.target)){
            survey::course(m,s);ramp.load(m);m.v.clear();lastAngle=s.angle;lastTarget=s.target;
        }
        models::frame(m,f);live.load(m,true);
        float aspect=width/height,angle=radians(s.angle),reach=s.speed*s.speed*sin(2*angle)/s.gravity;
        float peak=powf(s.speed*sinf(angle),2)/(2*s.gravity),extent=max(reach,s.target);
        float half=max((extent+9.5f)/aspect*.53f,(peak+5.7f)*.59f);
        V center((extent-2.6f)*.5f,peak*.37f-.45f,0);
        if(space){center=V(0);half=1.39f*length(models::focus(f));}
        if(f.scene==2){center=V(6+f.ball.x,-.39,0);half=4.9;}
        if(f.scene==3){center=V(4,2.1+f.ball.y*.86f,0);half=5.5+f.ball.y*.17f;}
        if(f.scene==4){
            float apex=powf(1.33f*s.speed,2)/(2*s.gravity);
            center=V(4,max(.3f,apex*.47f-1.5f),0);
            half=max(6.2f,apex*.65f);
        }
        if(c.view==3){center=models::focus(f);half=3.3f;}
        if(real&&c.focused&&c.view==0){center=V(c.x,c.y,c.z);half=5;}
        half*=c.zoom;
        float pitch=radians(c.view==1?0.f:c.view==2?89.98f:c.pitch),yaw=radians(c.view==1||c.view==2?0.f:c.yaw);
        V dir(cosf(pitch)*sinf(yaw),sinf(pitch),cosf(pitch)*cosf(yaw));
        V right=normalize(cross(V(0,1,0),dir)),up=cross(dir,right);
        up=V(rotate(mat4(1),radians(c.roll),dir)*vec4(up,0));
        center+=half*(cross(up,dir)*c.panX+up*c.panY);
        float dist=half/tanf(radians(c.fov*.5f));
        bool flat=c.view==1||c.view==2;
        eye=center+dir*(flat?max(42.f,dist):dist);
        if(!space && !flat && eye.y< -2.29){
            center.y+=-2.29f-eye.y;eye.y=-2.29f;
        }
        float farPlane=max(2000.f,dist+2*half+100.f);
        mat4 projection=flat?ortho(-half*aspect,half*aspect,-half,half,.04f,farPlane):perspective(radians(c.fov),aspect,max(.055f,dist*.001f),farPlane);
        vp=projection*lookAt(eye,center,up);
        V sun=normalize(V(-.62f,1.1f-.89f*f.sunset,.42f));
        float hour=(f.hour-6.f)*fullTurn/24.f;
        V daylight=real?normalize(V(cosf(hour),sinf(hour)*.88f,-.46f+.29f*sinf(hour))):sun;
        float dusk=real?1.f-smoothstep(.015f,.48f,daylight.y):f.sunset;
        float day=real?smoothstep(-.16f,.12f,daylight.y):1.f;
        if(real)sun=daylight.y<0?normalize(V(-daylight.x,.25f-daylight.y,-daylight.z)):daylight;
        V aim=space?V(0):V(5,0,0);
        float extentLight=real?54.f:18.f;
        if(real)aim=V(4,0,-10);
        auto light=ortho(-extentLight,extentLight,-extentLight,extentLight,.1f,real?210.f:104.f)*lookAt(aim+sun*(real?105.f:51.f),aim,V(0,1,0));
        float pixels=H/(flat?2*half:2*tanf(radians(c.fov*.5f)));
        if(software)pixels*=.48f;
        auto wind=[&](Program &p){
            p.set("windTime",f.windTime);p.set("wind",f.wind);
        };
        auto geometry=[&]{
            if(!space&&c.view!=1)(real?ultra->fixed:bank).draw();
            if(!f.scene)ramp.draw();
            extras.draw();live.draw();
        };
        shadow.bind();depth.use();depth.set("vp",light);
        glEnable(GL_POLYGON_OFFSET_FILL);glPolygonOffset(2,2);geometry();
        if(real){
            ultra->ground.draw(light,vp,pixels);
            auto &p=ultra->occlusion;p.use();p.set("vp",light);wind(p);
            ultra->grove.draw(light,float(shadow.h)/(2*extentLight),p.id);
        }
        glDisable(GL_POLYGON_OFFSET_FILL);
        bind(7,shadow.tex);
        auto pass=[&](mat4 transform,bool mirrored){
            sky.use();sky.set("invVP",inverse(transform));sky.set("sunset",dusk);sky.set("realSky",int(real));sky.set("sun",daylight);sky.set("cloudTime",f.cloudTime);sky.set("rain",f.rain);sky.set("fast",int(software));sky.set("space",int(space));sky.set("profile",int(c.view==1));
            glDepthFunc(GL_LEQUAL);glDrawArrays(GL_TRIANGLES,0,3);glDepthFunc(GL_LESS);
            auto setup=[&](Program &p){
                p.use();p.set("vp",transform);p.set("lightVP",light);p.set("eye",eye);p.set("sun",sun);
                p.set("space",int(space));p.set("reflection",int(mirrored));p.set("time",f.clock);
                p.set("waves",f.waves);p.set("sunset",dusk);p.set("daylight",day);p.set("ultra",int(real));wind(p);
            };
            setup(paint);geometry();
            if(real){
                ultra->ground.draw(transform,vp,pixels);
                setup(ultra->forest);
                ultra->grove.draw(transform,pixels*(mirrored?.52f:1.f),ultra->forest.id);
                paint.use();
            }
        };
        if(!space && c.view!=1){
            bind(6,0);reflection.bind();
            pass(vp*scale(translate(mat4(1),V(0,-4.90,0)),V(1,-1,1)),true);
        }
        bind(6,reflection.tex);screen.bind();pass(vp,false);
        if(!space && c.view!=1)water.draw();
        glEnable(GL_BLEND);glBlendFunc(GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA);glDepthMask(GL_FALSE);
        spray.use();spray.set("vp",vp);spray.set("pixels",H/(2*tanf(radians(c.fov*.5f)))*(flat?1.f/dist:1.f));
        auto burst=[&](int mode,float t,V start,int count){
            if(!count)return;
            spray.set("origin",start);spray.set("mode",mode);
            glUniform4f(spray.loc("params"),t,s.gravity,s.speed,angle);
            glDrawArrays(GL_POINTS,0,count);
        };
        if(!f.scene && f.airTime>0){
            if(f.airTime<f.impactTime)burst(0,f.airTime,V(0),f.particles);
            else if(f.airTime<f.impactTime+2)burst(1,f.airTime-f.impactTime,V(f.impactX,f.hit?0:-2.4,0),f.particles);
        }
        if(f.scene==3&&f.airTime>0&&f.airTime<f.burn)burst(2,f.airTime,models::focus(f)-V(0,2.22,0),f.particles);
        if(f.scene==4)burst(3,f.airTime,V(4,-1.53,0),f.particles);
        if(!space&&f.rain)burst(4,f.clock,center,12000);
        glDepthMask(GL_TRUE);glDisable(GL_BLEND);
        this->pixels.resize(W*H*4);
        glReadPixels(0,0,W,H,GL_BGRA,GL_UNSIGNED_BYTE,this->pixels.data());
    }
};
Coast* coastCreate(const char* path){
    try{return new Coast(path);}catch(std::exception &e){fprintf(stderr,"Tidepool: %s\n",e.what());return nullptr;}
}
const char* coastDevice(Coast *d){return d->device.c_str();}
void coastProps(Coast*d,const Prop *p,int n){d->objects.clear();if(n)d->objects.assign(p,p+n);d->changed=true;}
void coastDraw(Coast *d,Frame f,pk_context *ctx,int x,int y,int w,int h){
    if(w<2||h<2)return;
    if(d->changed || d->width!=w || d->height!=h || memcmp(&d->previous,&f,sizeof(f))){
        eglMakeCurrent(d->context.d,0,0,d->context.c);
        d->render(f,w,h);d->previous=f;
    }
    auto cr=reinterpret_cast<cairo_t*>(ctx);
    if(!cr)return;
    auto &s=d->screen;
    auto image=cairo_image_surface_create_for_data(d->pixels.data(),CAIRO_FORMAT_RGB24,s.w,s.h,s.w*4);
    cairo_save(cr);cairo_translate(cr,x,y+h);cairo_scale(cr,double(w)/s.w,-double(h)/s.h);
    cairo_set_source_surface(cr,image,0,0);
    cairo_pattern_set_extend(cairo_get_source(cr),CAIRO_EXTEND_PAD);
    cairo_rectangle(cr,0,0,s.w,s.h);cairo_fill(cr);cairo_restore(cr);
    cairo_surface_destroy(image);
}
Point2 projectXY(Coast*d,float x,float y){
    vec4 q=d->vp*vec4(x,y,0,1);
    if(q.w<=0)return {-10000,-10000};
    return {(q.x/q.w+1)*d->width*.5f,(1-q.y/q.w)*d->height*.5f};
}
void coastFree(Coast*d){delete d;}
int coastPreview(Coast *d,Frame f,const char *path){
    if(!d)return 0;
    coastDraw(d,f,nullptr,0,0,1440,900);
    if(d->failed && f.ultra)return 0;
    auto &s=d->screen;
    auto image=cairo_image_surface_create(CAIRO_FORMAT_RGB24,s.w,s.h);
    auto ptr=cairo_image_surface_get_data(image);
    for(int y=0;y<s.h;y++)memcpy(ptr+y*s.w*4,d->pixels.data()+(s.h-y-1)*s.w*4,s.w*4);
    cairo_surface_mark_dirty(image);
    auto status=cairo_surface_write_to_png(image,path);
    cairo_surface_destroy(image);
    return status==CAIRO_STATUS_SUCCESS;
}
