#include "../Swift/Bridge/Bridge.c"
#include "shaders.h"
#include <assert.h>

void input(int type,int a,int b) {}

static void attach(GLuint program,GLenum type,const char *version,const char *body) {
    const char *parts[]={version,body};
    GLuint s=glCreateShader(type);
    glShaderSource(s,2,parts,NULL);
    glCompileShader(s);
    GLint ok;
    glGetShaderiv(s,GL_COMPILE_STATUS,&ok);
    if (!ok) {
        char log[4096];
        glGetShaderInfoLog(s,sizeof log,NULL,log);
        fprintf(stderr,"%s\n",log);
        exit(1);
    }
    glAttachShader(program,s);
}

static void draw(int x,int side,int kind,int radius) {
    glVertexAttrib4f(0,x,0,side,side);
    glVertexAttrib4f(1,1,1,1,1);
    glVertexAttrib4f(2,0,0,1,1);
    glVertexAttrib4f(3,radius,kind,-1,kind==9);
    glVertexAttrib4f(4,0,0,width,height);
    glDrawArrays(GL_TRIANGLE_STRIP,0,4);
}

int main(int argc,char **argv) {
    assert(connect_desktop() && width>=256 && height>=96);
    GLint samples,minor,ok;
    glGetIntegerv(GL_SAMPLES,&samples);
    glGetIntegerv(GL_MINOR_VERSION,&minor);
    if (argc>1) assert(samples==atoi(argv[1]));
    int masks=samples>1 && minor>=2;
    const char *version=masks ? "#version 320 es\n":"#version 300 es\n";
    GLuint program=glCreateProgram();
    attach(program,GL_VERTEX_SHADER,version,vertex);
    attach(program,GL_FRAGMENT_SHADER,version,fragment);
    glLinkProgram(program);
    glGetProgramiv(program,GL_LINK_STATUS,&ok);
    assert(ok);
    glUseProgram(program);
    glUniform2f(glGetUniformLocation(program,"screen"),width,height);
    glUniform3f(glGetUniformLocation(program,"displayTint"),1,1,1);
    glViewport(0,0,width,height);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA);
    glClear(GL_COLOR_BUFFER_BIT);

    unsigned char checker[96][96][4],pixels[96][256][4];
    for (int y=0;y<96;y++) for (int x=0;x<96;x++) {
        memset(checker[y][x],((x+y)&1)*255,3);
        checker[y][x][3]=255;
    }
    GLuint atlas;
    glGenTextures(1,&atlas);
    glBindTexture(GL_TEXTURE_2D,atlas);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
    glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,96,96,0,GL_RGBA,GL_UNSIGNED_BYTE,checker);
    draw(0,96,1,0);
    draw(96,46,1,0);
    draw(142,46,9,0);
    draw(188,32,0,16);
    draw(220,32,0,16);
    draw(220,32,0,16);
    glReadPixels(0,height-96,256,96,GL_RGBA,GL_UNSIGNED_BYTE,pixels);
    assert(glGetError()==GL_NO_ERROR);
    int partial=0;
    for (int y=0;y<96;y++) {
        unsigned char (*row)[4]=pixels[95-y];
        for (int x=0;x<96;x++) assert(abs(row[x][0]-checker[y][x][0])<=1);
        if (y<46) for (int x=96;x<188;x++) assert(abs(row[x][0]-128)<=2);
        if (y<32) for (int x=188;x<220;x++) {
            int value=row[x][0];
            partial+=value>0 && value<255;
            // The second layer must cover exactly the same subpixels as the first.
            if (masks) assert(value==row[x+32][0]);
        }
    }
    assert(partial>0);
    present();
    assert(glGetError()==GL_NO_ERROR);
    puts("Native pixels, reduced and styled icons, rounded coverage and readback passed.");
}
