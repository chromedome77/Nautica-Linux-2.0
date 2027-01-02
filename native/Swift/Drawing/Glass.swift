import Glibc

/// Four cached dual Kawase levels. Radius and saturation follow the active
/// Pacific compositor in compositor/glass.patch. No per-frame readback.
final class GlassTexture {
    private var acrylic:(Int,Int,Int,Float,Float)?
    private var passes=[GLuint](repeating:0,count:2)
    private var cache: (Int,Int,Int)?
    private var program:GLuint=0, normal:GLuint=0, framebuffer:GLuint=0
    private var source:GLint=0, crop:GLint=0, blur:GLint=0
    private var textures=[GLuint](repeating:0,count:5)
    private var scene:GLuint=0

    func prepare(_ main:GLuint) {
        normal=main
        glUniform1i(glGetUniformLocation(main,"glass"),3)
        glUniform1i(glGetUniformLocation(main,"scene"),4)
        glGenTextures(1,&scene)
        glUniform1i(glGetUniformLocation(main,"acrylic"),15)
        glGenTextures(2,&passes)
        program=glCreateProgram()
        let vertex="""
        #version 300 es
        uniform vec4 crop;
        out vec2 uv;
        void main() {
            vec2 p=vec2(gl_VertexID & 1,gl_VertexID >> 1);
            gl_Position=vec4(p*2.-1.,0.,1.);
            uv=crop.xy+p*crop.zw;
        }
        """
        let fragment="""
        #version 300 es
        precision highp float;
        uniform sampler2D source;
        uniform int soften;
        uniform vec2 stepSize, material;
        in vec2 uv;
        out vec4 result;
        void main() {
            if(soften==3 || soften==4) {
                vec3 sum=texture(source,uv).rgb;
                float total=1.;
                for(float i=1.;i<=ceil(3.*material.x);i++) {
                    float w=exp(-.5*i*i/(material.x*material.x));
                    sum+=w*(texture(source,uv+i*stepSize).rgb+texture(source,uv-i*stepSize).rgb);
                    total+=2.*w;
                }
                vec3 color=sum/total;
                if(soften==4) color=mix(vec3(dot(color,vec3(.2126,.7152,.0722))),color,material.y);
                result=vec4(color,1.);
                return;
            }
            vec2 d=stepSize, crossD=vec2(d.x,-d.y);
            vec4 corners=texture(source,uv+d)+texture(source,uv-d)
                        +texture(source,uv+crossD)+texture(source,uv-crossD);
            if (soften==0) {
                result=(texture(source,uv)*4.+corners)/8.;
            } else {
                vec2 x=vec2(2.*d.x,0.), y=vec2(0.,2.*d.y);
                result=(2.*corners+texture(source,uv+x)+texture(source,uv-x)
                       +texture(source,uv+y)+texture(source,uv-y))/12.;
                if (soften==2) {
                    float gray=dot(result.rgb,vec3(.3086,.6094,.0820));
                    result.rgb=mix(vec3(gray),result.rgb,1.5);
                }
            }
        }
        """
        for s in [compile(vertex,GL_VERTEX_SHADER),compile(fragment,GL_FRAGMENT_SHADER)] {
            glAttachShader(program,s)
            glDeleteShader(s)
        }
        glLinkProgram(program)
        var linked:GLint=0
        glGetProgramiv(program,GLenum(GL_LINK_STATUS),&linked)
        precondition(linked != 0)
        source=glGetUniformLocation(program,"source")
        crop=glGetUniformLocation(program,"crop")
        blur=glGetUniformLocation(program,"soften")
        glGenFramebuffers(1,&framebuffer)
        glGenTextures(5,&textures)
    }

    /// Copy just the panel and its blur margin after the windows below it have
    /// drawn. Unit 4 is scratch space between wallpaper updates. No CPU readback.
    func capture(_ rect:V,_ width:Int,_ height:Int,_ scale:Int,_ margin:Int)->V? {
        let x=max(0,Int(rect.x)-margin),y=max(0,Int(rect.y)-margin)
        let w=min(width,Int(ceilf(rect.x+rect.z))+margin)-x
        let h=min(height,Int(ceilf(rect.y+rect.w))+margin)-y
        guard w>0,h>0 else {return nil}
        let target=GLenum(GL_TEXTURE_2D)
        glActiveTexture(GLenum(GL_TEXTURE4))
        defer {glActiveTexture(GLenum(GL_TEXTURE0))}
        glBindTexture(target,scene)
        glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR_MIPMAP_LINEAR)
        glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
        glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_S),GL_CLAMP_TO_EDGE)
        glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_T),GL_CLAMP_TO_EDGE)
        glCopyTexImage2D(target,0,GLenum(GL_RGB),Int32(x*scale),Int32((height-y-h)*scale),Int32(w*scale),Int32(h*scale),0)
        glGenerateMipmap(target)
        guard glGetError()==GL_NO_ERROR else {return nil}
        return V(rect.x-Float(x),Float(y+h)-rect.y,rect.z,-rect.w)/V(Float(w),Float(h),Float(w),Float(h))
    }

    // Blur only the wallpaper. Two quarter-resolution passes are reused across windows and frames.
    func backdrop(_ width:Int,_ height:Int,_ image:Int,_ uv:V,_ sigma:Float,_ saturation:Float)->Bool {
        guard image>=0 else {return false}
        let key=(width,height,image,sigma,saturation)
        if let acrylic,acrylic==key {return true}
        acrylic=nil
        let w=Int32((width+3)/4),h=Int32((height+3)/4)
        let target=GLenum(GL_TEXTURE_2D),fb=GLenum(GL_FRAMEBUFFER)
        glUseProgram(program)
        glDisable(GLenum(GL_BLEND))
        glBindFramebuffer(fb,framebuffer)
        // Unit 14 belongs to Player between blur passes, including while a movie is paused.
        glActiveTexture(GLenum(GL_TEXTURE14))
        var movie:GLint=0
        glGetIntegerv(GLenum(GL_TEXTURE_BINDING_2D),&movie)
        defer {
            glBindFramebuffer(fb,0)
            glEnable(GLenum(GL_BLEND))
            glUseProgram(normal)
            glActiveTexture(GLenum(GL_TEXTURE14))
            glBindTexture(target,GLuint(bitPattern:movie))
            glActiveTexture(GLenum(GL_TEXTURE0))
        }
        glUniform2f(glGetUniformLocation(program,"material"),sigma/4,saturation)
        for i in 0...1 {
            glActiveTexture(GLenum(GL_TEXTURE14)+GLuint(i))
            glBindTexture(target,passes[i])
            glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR)
            glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
            glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_S),GL_CLAMP_TO_EDGE)
            glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_T),GL_CLAMP_TO_EDGE)
            glTexImage2D(target,0,GL_RGBA,w,h,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),nil)
            glViewport(0,0,w,h)
            glFramebufferTexture2D(fb,GLenum(GL_COLOR_ATTACHMENT0),target,passes[i],0)
            guard glCheckFramebufferStatus(fb)==GLenum(GL_FRAMEBUFFER_COMPLETE) else {return false}
            glUniform1i(source,i==0 ? 1:14)
            glUniform1i(blur,Int32(3+i))
            let v=i==0 ? uv:V(0,0,1,1)
            glUniform2f(glGetUniformLocation(program,"stepSize"),i==0 ? v.z/Float(w):0,i==1 ? 1/Float(h):0)
            glUniform4f(crop,v.x,v.y,v.z,v.w)
            glDrawArrays(GLenum(GL_TRIANGLE_STRIP),0,4)
        }
        acrylic=key
        return true
    }

    func update(_ width:Int,_ height:Int,_ image:Int,_ uv:V) {
        if let previous=cache, previous==(width,height,image) {return}
        let sizes=(0...4).map { level -> (Int32,Int32) in
            let factor=1<<level
            return (Int32((width+factor-1)/factor),Int32((height+factor-1)/factor))
        }
        let target=GLenum(GL_TEXTURE_2D),fb=GLenum(GL_FRAMEBUFFER)
        for i in 0...4 {
            let (w,h)=sizes[i]
            glActiveTexture(GLenum(GL_TEXTURE3)+GLuint(i))
            glBindTexture(target,textures[i])
            glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR)
            glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
            glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_S),GL_CLAMP_TO_EDGE)
            glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_T),GL_CLAMP_TO_EDGE)
            glTexImage2D(target,0,GL_RGBA,w,h,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),nil)
        }
        glUseProgram(program)
        glDisable(GLenum(GL_BLEND))
        glBindFramebuffer(fb,framebuffer)
        let step=glGetUniformLocation(program,"stepSize")
        for pass in 0..<8 {
            let down=pass<4
            let src=down ? pass:8-pass
            let out=down ? src+1:src-1
            let (w,h)=sizes[out]
            glViewport(0,0,w,h)
            glFramebufferTexture2D(fb,GLenum(GL_COLOR_ATTACHMENT0),target,textures[out],0)
            glUniform1i(source,pass==0 ? 1:Int32(3+src))
            glUniform1i(blur,down ? 0:out==0 ? 2:1)
            let v=pass==0 ? uv:V(0,0,1,1)
            let radius:Float=down ? 7:1.75
            glUniform2f(step,radius*v.z/Float(sizes[src].0),radius*v.w/Float(sizes[src].1))
            glUniform4f(crop,v.x,v.y,v.z,v.w)
            glDrawArrays(GLenum(GL_TRIANGLE_STRIP),0,4)
        }
        glBindFramebuffer(fb,0)
        glEnable(GLenum(GL_BLEND))
        glUseProgram(normal)
        glActiveTexture(GLenum(GL_TEXTURE0))
        cache=(width,height,image)
    }
}
