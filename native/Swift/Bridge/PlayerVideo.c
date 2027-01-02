#include "PlayerVideo.h"
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <libdrm/drm_fourcc.h>
#include <limits.h>
#include <string.h>

// The shell retains one context on its drawing thread for its lifetime.
static _Thread_local struct {
    EGLContext context;
    EGLDisplay display;
    PFNEGLCREATEIMAGEKHRPROC create;
    PFNEGLDESTROYIMAGEKHRPROC destroy;
    PFNGLEGLIMAGETARGETTEXTURE2DOESPROC bind;
    GLuint program;
    GLint coefficients, range, max_size;
} gpu;

static int extension(const char *list,const char *name) {
    size_t n=strlen(name);
    if (list) for (const char *s=list;(s=strstr(s,name));s+=n)
        if ((s==list || s[-1]==' ') && (!s[n] || s[n]==' ')) return 1;
    return 0;
}

int player_gpu_supported(void) {
    EGLContext context=eglGetCurrentContext();
    if (context==EGL_NO_CONTEXT) return 0;
    if (gpu.context==context) return 1;
    EGLDisplay display=eglGetCurrentDisplay();
    const char *ext=eglQueryString(display,EGL_EXTENSIONS);
    if (!extension(ext,"EGL_EXT_image_dma_buf_import") ||
        !extension(ext,"EGL_EXT_image_dma_buf_import_modifiers") ||
        !extension((const char *)glGetString(GL_EXTENSIONS),"GL_OES_EGL_image")) return 0;
    // Mesa software drivers advertise DMA-BUF import too.
    PFNEGLQUERYDISPLAYATTRIBEXTPROC query=(PFNEGLQUERYDISPLAYATTRIBEXTPROC)eglGetProcAddress("eglQueryDisplayAttribEXT");
    PFNEGLQUERYDEVICESTRINGEXTPROC device=(PFNEGLQUERYDEVICESTRINGEXTPROC)eglGetProcAddress("eglQueryDeviceStringEXT");
    EGLAttrib id;
    if (query && device && query(display,EGL_DEVICE_EXT,&id) &&
        extension(device((EGLDeviceEXT)id,EGL_EXTENSIONS),"EGL_MESA_device_software")) return 0;
    memset(&gpu,0,sizeof gpu);
    gpu.create=(PFNEGLCREATEIMAGEKHRPROC)eglGetProcAddress("eglCreateImageKHR");
    gpu.destroy=(PFNEGLDESTROYIMAGEKHRPROC)eglGetProcAddress("eglDestroyImageKHR");
    gpu.bind=(PFNGLEGLIMAGETARGETTEXTURE2DOESPROC)eglGetProcAddress("glEGLImageTargetTexture2DOES");
    if (!gpu.create || !gpu.destroy || !gpu.bind) return 0;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE,&gpu.max_size);
    gpu.context=context;
    gpu.display=display;
    return 1;
}

static EGLImageKHR plane(int fd,int width,int height,EGLint format,const uint32_t *p) {
    EGLint attrs[]={
        EGL_WIDTH,width,EGL_HEIGHT,height,EGL_LINUX_DRM_FOURCC_EXT,format,
        EGL_DMA_BUF_PLANE0_FD_EXT,fd,EGL_DMA_BUF_PLANE0_PITCH_EXT,(EGLint)p[0],
        EGL_DMA_BUF_PLANE0_OFFSET_EXT,(EGLint)p[1],
        EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT,(EGLint)p[2],
        EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT,(EGLint)p[3],EGL_NONE
    };
    // INVALID denotes an implicit layout. Zero is an explicit linear layout.
    if (((uint64_t)p[3]<<32 | p[2])==DRM_FORMAT_MOD_INVALID) attrs[12]=EGL_NONE;
    return gpu.create(gpu.display,EGL_NO_CONTEXT,EGL_LINUX_DMA_BUF_EXT,NULL,attrs);
}

static int attach(GLuint program,GLenum stage,const char *source) {
    GLuint shader=glCreateShader(stage);
    if (!shader) return 0;
    glShaderSource(shader,1,&source,NULL);
    glCompileShader(shader);
    GLint ok=0;
    glGetShaderiv(shader,GL_COMPILE_STATUS,&ok);
    if (ok) glAttachShader(program,shader);
    glDeleteShader(shader);
    return ok;
}

static GLuint converter(void) {
    // Row zero must remain at v=0 as for Renderer.video's CPU texture upload.
    static const char *vertex=
        "#version 300 es\n"
        "out highp vec2 uv;"
        "void main(){"
        " uv=vec2((gl_VertexID<<1)&2,gl_VertexID&2);"
        " gl_Position=vec4(uv*2.-1.,0.,1.);"
        "}";
    static const char *fragment=
        "#version 300 es\n"
        "precision highp float;"
        "uniform highp sampler2D luma,chroma;"
        "uniform vec4 coefficients;"
        "uniform vec3 levels;"
        "in highp vec2 uv;"
        "out vec4 color;"
        "void main(){"
        " float y=(texture(luma,uv).r-levels.x)*levels.y;"
        " vec2 c=(texture(chroma,uv).rg-128./255.)*levels.z;"
        " color=vec4(y+vec3(coefficients.x*c.y,dot(coefficients.yz,c),coefficients.w*c.x),1.);"
        "}";
    GLuint program=glCreateProgram();
    if (!program) return 0;
    GLint ok=0;
    if (attach(program,GL_VERTEX_SHADER,vertex) && attach(program,GL_FRAGMENT_SHADER,fragment)) {
        glLinkProgram(program);
        glGetProgramiv(program,GL_LINK_STATUS,&ok);
    }
    if (!ok) { glDeleteProgram(program);return 0; }
    glUseProgram(program);
    glUniform1i(glGetUniformLocation(program,"chroma"),1);
    gpu.coefficients=glGetUniformLocation(program,"coefficients");
    gpu.range=glGetUniformLocation(program,"levels");
    return program;
}

static int draw(GLuint texture,EGLImageKHR images[2],int w,int h,int bt709,int full) {
    static const GLenum caps[]={GL_BLEND,GL_SCISSOR_TEST,GL_DEPTH_TEST,GL_STENCIL_TEST,
        GL_CULL_FACE,GL_RASTERIZER_DISCARD,GL_DITHER,GL_SAMPLE_COVERAGE,GL_SAMPLE_ALPHA_TO_COVERAGE};
    enum { count=sizeof caps/sizeof *caps };
    GLint program,viewport[4],framebuffer,active,bound[2],sampler[2];
    GLboolean mask[4],enabled[count];
    glGetIntegerv(GL_CURRENT_PROGRAM,&program);
    glGetIntegerv(GL_VIEWPORT,viewport);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING,&framebuffer);
    glGetIntegerv(GL_ACTIVE_TEXTURE,&active);
    glGetBooleanv(GL_COLOR_WRITEMASK,mask);
    for (int i=0;i<count;i++) {
        enabled[i]=glIsEnabled(caps[i]);
        if (enabled[i]) glDisable(caps[i]);
    }
    glColorMask(1,1,1,1);
    GLuint fbo=0,planes[2]={0};
    glGenTextures(2,planes);
    for (int i=0;i<2;i++) {
        glActiveTexture(GL_TEXTURE0+i);
        glGetIntegerv(GL_TEXTURE_BINDING_2D,&bound[i]);
        glGetIntegerv(GL_SAMPLER_BINDING,&sampler[i]);
        glBindSampler(i,0);
        glBindTexture(GL_TEXTURE_2D,planes[i]);
        gpu.bind(GL_TEXTURE_2D,images[i]);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
    }
    glGenFramebuffers(1,&fbo);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER,fbo);
    glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,texture,0);
    int done=0;
    if (glGetError()!=GL_NO_ERROR || glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER)!=GL_FRAMEBUFFER_COMPLETE)
        goto restore;
    if (!gpu.program) gpu.program=converter();
    if (!gpu.program) goto restore;
    glUseProgram(gpu.program);
    if (bt709) glUniform4f(gpu.coefficients,1.5748f,-.187324f,-.468124f,1.8556f);
    else glUniform4f(gpu.coefficients,1.402f,-.344136f,-.714136f,1.772f);
    if (full) glUniform3f(gpu.range,0,1,1);
    else glUniform3f(gpu.range,16.f/255,255.f/219,255.f/224);
    int width=960,height=540;
    if (w*540>h*960) height=(960*h+w/2)/w;
    else width=(540*w+h/2)/h;
    if (!width || !height || glGetError()!=GL_NO_ERROR) goto restore;
    if (width!=960 || height!=540) glClearBufferfv(GL_COLOR,0,(GLfloat[]){0,0,0,1});
    glViewport((960-width)/2,(540-height)/2,width,height);
    glDrawArrays(GL_TRIANGLES,0,3);
    // Wait for sampling to finish before the decoder gets its VA surface back.
    GLsync fence=glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE,0);
    if (fence) {
        GLenum result=glClientWaitSync(fence,GL_SYNC_FLUSH_COMMANDS_BIT,16000000);
        glDeleteSync(fence);
        done=result==GL_ALREADY_SIGNALED || result==GL_CONDITION_SATISFIED;
    }
restore:
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER,framebuffer);
    glDeleteFramebuffers(1,&fbo);
    for (int i=0;i<2;i++) {
        glActiveTexture(GL_TEXTURE0+i);
        glBindTexture(GL_TEXTURE_2D,bound[i]);
        glBindSampler(i,sampler[i]);
    }
    glDeleteTextures(2,planes);
    glActiveTexture(active);
    glUseProgram(program);
    glViewport(viewport[0],viewport[1],viewport[2],viewport[3]);
    glColorMask(mask[0],mask[1],mask[2],mask[3]);
    for (int i=0;i<count;i++) if (enabled[i]) glEnable(caps[i]);
    if (glGetError()!=GL_NO_ERROR) return 0;
    return done;
}

int player_gpu_video(unsigned int texture,int y_fd,int uv_fd,const uint32_t *frame) {
    if (!texture || y_fd<0 || uv_fd<0 || !frame || !player_gpu_supported() || !glIsTexture(texture)) return 0;
    uint32_t w=frame[1],h=frame[2];
    if (!w || !h || w>(uint32_t)gpu.max_size || h>(uint32_t)gpu.max_size ||
        frame[3]>1 || frame[4]>1 || frame[13]>1 || frame[5]<w || frame[9]<(w+1)/2*2 ||
        frame[5]>INT_MAX || frame[6]>INT_MAX || frame[9]>INT_MAX || frame[10]>INT_MAX) return 0;
    EGLImageKHR images[2]={plane(y_fd,w,h,DRM_FORMAT_R8,frame+5),EGL_NO_IMAGE_KHR};
    // NVIDIA VA exports RG88 and rejects GR88. Both NV12 paths sample U,V as .rg.
    EGLint uv_format=frame[13] ? DRM_FORMAT_RG88 : DRM_FORMAT_GR88;
    if (images[0]) images[1]=plane(uv_fd,(w+1)/2,(h+1)/2,uv_format,frame+9);
    int done=0;
    if (images[1]) done=draw(texture,images,w,h,frame[3],frame[4]);
    else eglGetError();
    for (int i=0;i<2;i++) if (images[i]) gpu.destroy(gpu.display,images[i]);
    return done;
}
