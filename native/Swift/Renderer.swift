import PacificNativeKit
import Glibc

typealias V = SIMD4<Float>
extension Box {
    var vector: V { V(Float(x),Float(y),Float(w),Float(h)) }
}
private struct Quad {
    let rect, tint, uv, params, clip: V
}
private struct Letter {
    let tile: V
    let x, y, width, height, advance: Int
}

private let vertex = """
#version 300 es
layout(location=0) in vec4 bounds;
layout(location=1) in vec4 color;
layout(location=2) in vec4 coords;
layout(location=3) in vec4 style;
layout(location=4) in vec4 clip;
uniform vec2 screen;
out vec4 ink;
out vec2 uv;
out vec2 local;
flat out vec4 spec;
out vec4 margins;
flat out vec2 stops;
void main() {
    vec2 p=vec2(gl_VertexID & 1, gl_VertexID >> 1);
    vec2 pos=bounds.xy+p*bounds.zw;
    if (style.y!=-2. && style.w!=0.) {
        pos=bounds.xy+0.5*bounds.zw+mat2(style.z,style.w,-style.w,style.z)*((p-0.5)*bounds.zw);
    }
    vec2 xy=pos/screen;
    gl_Position=vec4(xy*vec2(2.,-2.)+vec2(-1.,1.),0.,1.);
    uv=coords.xy+p*coords.zw;
    ink=color;
    stops=style.zw;
    local=(p-.5)*bounds.zw;
    spec=vec4(bounds.zw*.5,style.xy);
    margins=vec4(pos-clip.xy,clip.zw+clip.xy-pos);
}
"""
private let fragment = """
#version 300 es
precision highp float;
in vec4 ink;
in vec2 uv;
in vec2 local;
flat in vec4 spec;
in vec4 margins;
flat in vec2 stops;
uniform sampler2D atlas;
uniform sampler2D wallpaper;
uniform sampler2D previews;
uniform sampler2D glass;
uniform sampler2D quickImage;
uniform sampler2D localImages;
uniform vec3 displayTint;
out vec4 result;
void main() {
    if(any(lessThan(margins,vec4(0.)))) discard;
    vec4 c=ink;
    if(spec.w==-2.) {
        vec3 mid=vec3(float((int(stops.x)>>16)&255),float((int(stops.x)>>8)&255),float(int(stops.x)&255))/255.;
        vec3 end=vec3(float((int(stops.y)>>16)&255),float((int(stops.y)>>8)&255),float(int(stops.y)&255))/255.;
        float f=local.x/spec.x;
        c.rgb=mix(mid,f>0. ? end : ink.rgb,abs(f));
    } else if(spec.w<0.) {
        vec2 q=abs(local)-spec.xy+spec.z+32.;
        float d=max(0.,length(max(q,0.))+min(max(q.x,q.y),0.)-spec.z);
        result=vec4(0.,0.,0.,ink.a*exp((spec.w==-3. ? -0.043 : -0.004)*d*d));
        return;
    }
    if (spec.w==1.) c*=texture(atlas,uv);
    if (spec.w==2.) c*=texture(wallpaper,uv);
    if (spec.w==3.) c*=texture(previews,uv);
    if (spec.w==6.) c*=texture(localImages,uv);
    if (spec.w==5.) c*=texture(quickImage,uv);
    if (spec.w==4.) c*=texture(glass,uv);
    if (spec.z!=0.) {
        vec2 q=abs(local)-spec.xy+abs(spec.z);
        float d=length(max(q,0.))+min(max(q.x,q.y),0.)-abs(spec.z);
        if(spec.z<0.) d=abs(d+.5)-.5;
        c.a*=clamp(.5-d,0.,1.);
    }
    result=vec4(c.rgb*displayTint,c.a);
}
"""

func compile(_ code: String,_ kind: Int32) -> GLuint {
    let id=glCreateShader(GLenum(kind))
    code.withCString { ptr in
        var p: UnsafePointer<CChar>?=ptr
        glShaderSource(id,1,&p,nil)
    }
    glCompileShader(id)
    var status: GLint=0
    glGetShaderiv(id,GLenum(GL_COMPILE_STATUS),&status)
    if status==0 {
        var message=[CChar](repeating:0,count:1024)
        glGetShaderInfoLog(id,1024,nil,&message)
        fatalError(String(cString:message))
    }
    return id
}

// All rectangles, icons and cached glyphs share one instanced draw per changed frame.
final class Renderer {
    private let target=GLenum(GL_TEXTURE_2D)
    var clip=Box(0,0,100000,100000)
    func clipped(_ bounds:Box,_ body:()->Void) {
        let saved=clip
        clip=saved.intersection(bounds)
        body()
        clip=saved
    }
    func paint(_ b:Box,_ color:Color,_ radius:Int=0) { rect(b,color.rgb,radius,color.opacity) }
    func gradient(_ b:Box,_ radius:Int,_ start:Color,_ middle:Color,_ end:Color) {
        rect(b,start.rgb,radius,1,-2,V(Float(middle.rgb),Float(end.rgb),0,0))
    }
    private let glass=GlassTexture()
    private var stream=[Quad]()
    private var glyphs=[UInt64:Letter]()
    private var images=[String:V]()
    private var tx=1, ty=1, row=0
    private(set) var scale=1
    private let side=2048
    private var displayUniform:GLint=0
    private var screen: GLint=0
    private var aspect: Float=16/9
    private var visibleUV=V(0,0,1,1)
    private var dimensions=[Int:(Int,Int)]()
    private var loaded=Set<Int>(), unavailable=Set<Int>()
    private let tiles=ImageDecoder(thumbnail:true), selection=ImageDecoder(thumbnail:false)
    private var quickTexture:GLuint=0
    private var currentQuick = -1
    private let previewDecoder=ImageDecoder(thumbnail:false)
    private var desired:Int?
    private(set) var wallpaperID = -1
    private(set) var lightTop = false
    var resolution:String {
        guard let (w,h)=dimensions[wallpaperID] else { return "" }
        return "\(w) × \(h)"
    }
    private var textures=[GLuint](repeating:0,count:3)
    private var initialized=false

    func prepare() {
        let program=glCreateProgram()
        for shader in [compile(vertex,GL_VERTEX_SHADER),compile(fragment,GL_FRAGMENT_SHADER)] {
            glAttachShader(program,shader)
            glDeleteShader(shader)
        }
        glLinkProgram(program)
        var linked: GLint=0
        glGetProgramiv(program,GLenum(GL_LINK_STATUS),&linked)
        precondition(linked != 0)
        glUseProgram(program)
        glUniform1i(glGetUniformLocation(program,"quickImage"),8)
        glUniform1i(glGetUniformLocation(program,"localImages"),9)
        glGenTextures(1,&quickTexture)
        glass.prepare(program)
        screen=glGetUniformLocation(program,"screen")
        displayUniform=glGetUniformLocation(program,"displayTint")
        var buffer: GLuint=0
        glGenBuffers(1,&buffer)
        glBindBuffer(GLenum(GL_ARRAY_BUFFER),buffer)
        for i: GLuint in 0..<5 {
            glEnableVertexAttribArray(i)
            glVertexAttribPointer(i,4,GLenum(GL_FLOAT),0,Int32(MemoryLayout<Quad>.stride),UnsafeRawPointer(bitPattern:Int(i)*16))
            glVertexAttribDivisor(i,1)
        }
        glGenTextures(3,&textures)
        for (i,name) in ["atlas","wallpaper","previews"].enumerated() {
            glUniform1i(glGetUniformLocation(program,name),Int32(i))
            glActiveTexture(GLenum(GL_TEXTURE0)+GLuint(i))
            glBindTexture(target,textures[i])
            glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR)
            glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
            glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_S),GL_CLAMP_TO_EDGE)
            glTexParameteri(target,GLenum(GL_TEXTURE_WRAP_T),GL_CLAMP_TO_EDGE)
            if i != 1 {
                glTexImage2D(target,0,GL_RGBA,Int32(side),Int32(side),0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),nil)
            } else {
                glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR_MIPMAP_LINEAR)
            }
        }
        glActiveTexture(GLenum(GL_TEXTURE0))
        glEnable(GLenum(GL_BLEND))
        glBlendFunc(GLenum(GL_SRC_ALPHA),GLenum(GL_ONE_MINUS_SRC_ALPHA))
        stream.reserveCapacity(2400)
        initialized=true
    }
    private func upload(_ w: Int,_ h: Int,_ pixels: UnsafeRawPointer) -> V {
        if tx+w+1>side { tx=1; ty+=row+2; row=0 }
        guard ty+h+1<side else { return .zero }
        glTexSubImage2D(target,0,Int32(tx),Int32(ty),Int32(w),Int32(h),GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),pixels)
        let pos=V(Float(tx),Float(ty),Float(w),Float(h)) / Float(side)
        tx+=w+2
        row=max(row,h)
        return pos
    }
    func outline(_ b:Box,_ radius:Int,_ color:Int,_ alpha:Float=1) {
        rect(b,color,-max(1,radius),alpha)
    }
    func rect(_ box: Box,_ rgb: Int,_ radius: Int=0,_ alpha: Float=1,_ texture: Float=0,_ uv:V = .zero) {
        quad(box.vector,rgb,radius,alpha,texture,uv)
    }
    private var rotation:V = .zero
    func rotated(_ cx:Int,_ cy:Int,_ radians:Float,_ draw:()->Void) {
        let saved=rotation
        rotation=V(Float(cx),Float(cy),cosf(radians),sinf(radians))
        draw()
        rotation=saved
    }
    private func quad(_ bounds:V,_ rgb:Int,_ radius:Int,_ alpha:Float,_ texture:Float,_ uv:V) {
        let color=V(Float((rgb>>16)&255)/255,Float((rgb>>8)&255)/255,Float(rgb&255)/255,alpha)
        var b=bounds
        if rotation.w != 0 {
            let x=b.x+b.z/2-rotation.x,y=b.y+b.w/2-rotation.y
            b.x+=x*(rotation.z-1)-y*rotation.w
            b.y+=x*rotation.w+y*(rotation.z-1)
        }
        let params=texture == -2 ? V(Float(radius),texture,uv.x,uv.y):V(Float(radius),texture,rotation.z,rotation.w)
        stream.append(Quad(rect:b,tint:color,uv:uv,params:params,clip:clip.vector))
    }
    func changeWallpaper(_ index:Int) {
        desired=index
        if index != wallpaperID {selection.request(index)}
    }
    private var localAtlas:GLuint=0,localSlot=0,localCache=[Int:(V,Float)](),slots=[Int]()
    private var visibleThumbnails=Set<Int>()
    private let localDecoder=ImageDecoder(thumbnail:true)
    func localThumbnail(_ index:Int,_ path:String,_ x:Int,_ y:Int,_ size:Int)->Bool {
        if visibleThumbnails.count<36 {visibleThumbnails.insert(index)}
        guard visibleThumbnails.contains(index) else {return false}
        guard let (uv,aspect)=localCache[index] else {
            if !unavailable.contains(index) {localDecoder.request(index,path:path)}
            return false
        }
        let w=max(4,Int(Float(size)*min(1,aspect))),h=max(4,Int(Float(size)*min(1,1/aspect)))
        let box=Box(x-w/2,y-h/2,w,h)
        let border=max(1,size/24)
        rect(box.offset(0,2).inset(-1),0,3,0.18)
        rect(box,0xffffff,1)
        rect(box.inset(min(border,min(w,h)/4)),0xffffff,0,1,6,uv)
        return true
    }
    private func receiveLocalImages() {
        guard let item=localDecoder.take() else {return}
        guard let data=item.bytes else {unavailable.insert(item.index);return}
        glActiveTexture(GLenum(GL_TEXTURE9))
        if localAtlas==0 {
            glGenTextures(1,&localAtlas);glBindTexture(target,localAtlas)
            glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR)
            glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
            glTexImage2D(target,0,GL_RGBA,1024,1024,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),nil)
        }
        let slot=localSlot;localSlot=(localSlot+1)%36
        if slots.count>=36 {localCache[slots[slot]]=nil;slots[slot]=item.index}
        else {slots.append(item.index)}
        let x=Int32(slot%6*168+1),y=Int32(slot/6*168+1)
        glTexSubImage2D(target,0,x,y,item.width,item.height,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),data)
        let w=Float(item.width),h=Float(item.height)
        localCache[item.index]=(V(Float(x)+0.5,Float(y)+0.5,w-1,h-1)/1024,w/h)
        glActiveTexture(GLenum(GL_TEXTURE0))
    }
    func fullPreview(_ index:Int,_ b:Box,path:String="") {
        if currentQuick != index {
            previewDecoder.request(index,path:path)
            if index<120 {thumbnail(index,b,14)}
            return
        }
        guard let (w,h)=dimensions[index] else {return}
        let ratio=min(Double(b.w)/Double(w),Double(b.h)/Double(h))
        let rw=Int(Double(w)*ratio),rh=Int(Double(h)*ratio)
        rect(Box(b.cx-rw/2,b.cy-rh/2,rw,rh),0xffffff,14,1,5,V(0,0,1,1))
    }
    func receiveImages() {
        visibleThumbnails.removeAll(keepingCapacity:true)
        receiveLocalImages()
        if let item=previewDecoder.take() {
            if let bytes=item.bytes {
                glActiveTexture(GLenum(GL_TEXTURE8))
                glBindTexture(target,quickTexture)
                glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR)
                glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
                glTexImage2D(target,0,GL_RGBA,item.width,item.height,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),bytes)
                glActiveTexture(GLenum(GL_TEXTURE0))
                currentQuick=item.index
                dimensions[item.index]=(Int(item.width),Int(item.height))
            } else {overlay="";message="This image is unavailable."}
        }
        if let item=tiles.take() {
            let index=item.index
            if let bytes=item.bytes {
                let x=(index%8)*240+1, y=(index/8)*136+1
                glActiveTexture(GLenum(GL_TEXTURE2))
                glTexSubImage2D(target,0,Int32(x),Int32(y),236,133,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),bytes)
                glActiveTexture(GLenum(GL_TEXTURE0))
                loaded.insert(index)
            } else { unavailable.insert(index) }
        }
        if let item=selection.take(),let index=desired {
            if index==wallpaperID {return}
            if index != item.index {selection.request(index)}
            else if !apply(item) {message="This picture could not be loaded."}
        }
    }
    @discardableResult
    func setWallpaper(_ index:Int)->Bool {
        apply(ImageDecoder.Picture(index,thumbnail:false))
    }
    private func apply(_ item:ImageDecoder.Picture)->Bool {
        guard let data=item.bytes else {return false}
        let w=item.width,h=item.height,index=item.index
        dimensions[index]=(Int(w),Int(h))
        aspect=Float(w)/Float(h)
        let factor=min(Float(w)/Float(width),Float(h)/Float(height))
        let startX=(Float(w)-factor*Float(width))/2,startY=(Float(h)-factor*Float(height))/2
        var sum=0
        for row in 0..<4 {
            for col in 0..<128 {
                let x=min(Int(w)-1,max(0,Int(startX+factor*Float(width)*Float(col)/128)))
                let y=min(Int(h)-1,max(0,Int(startY+factor*Float(row*8))))
                let offset=4*(Int(w)*y+x)
                sum+=Int(data[offset])*213+Int(data[offset+1])*715+Int(data[offset+2])*72
            }
        }
        lightTop=sum>512*158100
        glActiveTexture(GLenum(GL_TEXTURE1))
        glTexImage2D(target,0,GL_RGBA,w,h,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),data)
        glGenerateMipmap(target)
        glActiveTexture(GLenum(GL_TEXTURE0))
        wallpaperID=index
        return true
    }
    func background(_ w:Int,_ h:Int,_ blurred:Bool=false) {
        let factor=Int(pixel_scale())
        if factor != scale {
            // All atlas coordinates must belong to the same density.
            scale=factor
            glyphs.removeAll(keepingCapacity:true)
            images.removeAll(keepingCapacity:true)
            tx=1;ty=1;row=0
        }
        let ratio=Float(w)/Float(max(1,h))/aspect
        let x=min(1,ratio), y=min(1,1/ratio)
        visibleUV=V((1-x)/2,(1-y)/2,x,y)
        glass.update(w,h,wallpaperID,visibleUV)
        rect(Box(0,0,w,h),0xffffff,0,1,blurred ? 4:2,blurred ? V(0,0,1,1):visibleUV)
    }
    func frost(_ b:Box,_ radius:Int) {
        if on("reduceTransparency") {rect(b,panel,radius);return}
        rect(b,0xffffff,radius,1,4,b.vector/V(Float(width),Float(height),Float(width),Float(height)))
    }
    func thumbnail(_ index:Int,_ box:Box,_ radius:Int=8,inset:Int=0) {
        let x=(index%8)*240+1, y=(index/8)*136+1
        if !loaded.contains(index) {
            if !unavailable.contains(index) { tiles.request(index) }
            rect(box,0x80808c,radius,0.2)
            return
        }
        let scale=max(Float(box.w+2*inset)/236,Float(box.h+2*inset)/133)
        let u=Float(box.w)/scale,v=Float(box.h)/scale
        rect(box,0xffffff,radius,1,3,V(Float(x)+(236-u)/2,Float(y)+(133-v)/2,u,v)/Float(side))
    }
    func light(_ id:Int,_ mode:String,_ x:Int,_ y:Int,_ size:Int) {
        let pixels=size*min(2,scale)
        icon("light-\(pixels)-\(id)-"+mode,x,y,size)
    }
    func icon(_ name: String,_ x: Int,_ y:Int,_ size:Int,_ color:Int=0xffffff,_ alpha:Float=1) {
        let name=desktopIconsStyle[name] ?? name
        if images[name]==nil {
            var w:Int32=0,h:Int32=0
            if let data=load_png("icons/"+name+".png",&w,&h) {
                images[name]=upload(Int(w),Int(h),data)
                free(data)
            } else if name != "portal" { icon("portal",x,y,size); return }
        }
        if let uv=images[name] { rect(Box(x-size/2,y-size/2,size,size),color,0,alpha,1,uv) }
    }
    private func letter(_ c:Unicode.Scalar,_ size:Int,_ face:Typeface)->Letter {
        let key=(UInt64(size*32+Int(face.rawValue))<<32)+UInt64(c.value)
        if let cached=glyphs[key] { return cached }
        if glyphs.count>=3000 && c.value != 63 { return letter("?",size,face) }
        let g=glyph(c.value,Int32(size),face.rawValue)
        let n=Int(g.width*g.height)
        var uv=V.zero
        if let bitmap=g.pixels, n>0 {
            var data=[UInt32](repeating:0xffffff,count:n)
            for i in 0..<n { data[i] |= UInt32(bitmap[i])<<24 }
            uv=data.withUnsafeBytes { upload(Int(g.width),Int(g.height),$0.baseAddress!) }
        }
        let item=Letter(tile:uv,x:Int(g.left),y:Int(g.top),width:Int(g.width),height:Int(g.height),advance:Int(g.advance))
        glyphs[key]=item
        return item
    }
    func measure(_ string:String,_ size:Int,_ bold:Bool=false,face:Typeface?=nil)->Int {
        let font=face ?? (bold ? (size>=22 ? .display:.semibold):.regular)
        return string.unicodeScalars.reduce(0) { $0+letter($1,size,font).advance-(size>=40 ? 1:0) }
    }
    func fitted(_ string:String,_ width:Int,_ size:Int,face:Typeface = .regular)->String {
        guard measure(string,size,face:face)>width else {return string}
        var room=width-measure("…",size,face:face)
        var result=""
        for c in string.unicodeScalars {
            room-=letter(c,size,face).advance
            if room<0 {break}
            result.unicodeScalars.append(c)
        }
        return result+"…"
    }
    func text(_ string:String, _ x:Int,_ y:Int,_ size:Int,_ color:Int,_ bold:Bool=false,
              center:Bool=false, limit:Int=1800, alpha:Float=1, face:Typeface?=nil) {
        let font=face ?? (bold ? (size>=22 ? .display:.semibold):.regular)
        var left=x
        if center {
            var width=0
            for c in string.unicodeScalars {
                width+=letter(c,size,font).advance
                if width>=limit { break }
            }
            left-=min(width,limit)/2
        }
        let edge=left+limit
        for c in string.unicodeScalars {
            let item=letter(c,size,font)
            if left+item.advance>edge { break }
            if item.width>0 {
                let origin=V(Float(left),Float(y+size*3/8),0,0)
                let bitmap=V(Float(item.x),Float(-item.y),Float(item.width),Float(item.height))
                quad(origin+bitmap/Float(scale),color,0,alpha,1,item.tile)
            }
            left+=item.advance-(size>=40 ? 1:0)
        }
    }
    func flush(_ w:Int,_ h:Int) {
        precondition(initialized)
        glViewport(0,0,Int32(w*scale),Int32(h*scale))
        glUniform2f(screen,Float(w),Float(h))
        let t=displayAdjustments()
        glUniform3f(displayUniform,t.0,t.1,t.2)
        stream.withUnsafeBytes { glBufferData(GLenum(GL_ARRAY_BUFFER),$0.count,$0.baseAddress,GLenum(GL_STREAM_DRAW)) }
        glDrawArraysInstanced(GLenum(GL_TRIANGLE_STRIP),0,4,GLsizei(stream.count))
        stream.removeAll(keepingCapacity:true)
        readCapture()
        present()
    }
}
