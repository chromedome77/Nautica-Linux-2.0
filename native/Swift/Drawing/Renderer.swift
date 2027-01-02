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
layout(location=0) in vec4 bounds;
layout(location=1) in vec4 color;
layout(location=2) in vec4 coords;
layout(location=3) in vec4 style;
layout(location=4) in vec4 clip;
uniform vec2 screen;
uniform vec4 plane, tilt;
out vec4 ink;
out vec2 uv;
out vec2 local;
flat out vec4 spec;
out vec4 margins;
flat out vec2 stops;
flat out vec4 tile;
void main() {
    vec2 p=vec2(gl_VertexID & 1, gl_VertexID >> 1);
    vec2 pos=bounds.xy+p*bounds.zw;
    bool icon=style.y==9. || (style.y<=-6. && coords.z>0.);
    if (!icon && style.y!=-2. && style.y!=12. && style.y!=14. && style.y!=19. && (style.y<15. || style.y>17.) && style.w!=0.) {
        pos=bounds.xy+0.5*bounds.zw+mat2(style.z,style.w,-style.w,style.z)*((p-0.5)*bounds.zw);
    }
    float depth=1.;
    vec2 xy=pos;
    if (plane.z>0.) {
        vec2 v=pos-plane.xy;
        depth=1.+v.x*plane.w+v.y*tilt.z;
        xy=plane.xy*depth+vec2(v.x*plane.z,v.x*tilt.x+v.y*tilt.y);
    }
    gl_Position=vec4(xy/screen*vec2(2.,-2.)+vec2(-depth,depth),0.,depth);
    uv=coords.xy+p*coords.zw;
    ink=color;
    stops=style.zw;
    tile=coords;
    local=(p-.5)*bounds.zw;
    spec=vec4(bounds.zw*.5,style.xy);
    margins=vec4(pos-clip.xy,clip.zw+clip.xy-pos);
}
"""
private let fragment = """
precision highp float;
in vec4 ink;
in vec2 uv;
in vec2 local;
flat in vec4 spec;
in vec4 margins;
flat in vec2 stops;
flat in vec4 tile;
uniform sampler2D atlas;
uniform sampler2D wallpaper;
uniform sampler2D previews;
uniform sampler2D glass, acrylic, scene;
uniform sampler2D quickImage;
uniform sampler2D localImages;
uniform sampler2D photos;
uniform sampler2D canvas;
uniform sampler2D plot;
uniform sampler2D shot;
uniform sampler2D movie;
uniform vec3 displayTint;
out vec4 result;

// The atlas mixes exact-size glyphs and larger artwork. Filter only reductions, within the tile.
vec4 artwork(vec2 at,vec2 dx,vec2 dy) {
    vec2 size=vec2(textureSize(atlas,0));
    float span=max(length(dx*size),length(dy*size));
    if(span<1.5) return textureLod(atlas,at,0.);
    int n=int(min(4.,floor(span+.5)));
    float stepSize=min(1.,2.-2./span)/float(n);
    vec2 lo=tile.xy+.5/size, hi=tile.xy+tile.zw-.5/size;
    vec4 sum=vec4(0.);
    for(int y=0;y<n;y++) for(int x=0;x<n;x++) {
        vec2 p=(vec2(x,y)-.5*float(n-1))*stepSize;
        vec4 s=textureLod(atlas,clamp(at+p.x*dx+p.y*dy,lo,hi),0.);
        sum+=vec4(s.rgb*s.a,s.a);
    }
    return vec4(sum.rgb/max(sum.a,1e-6),sum.a/float(n*n));
}

float edge(vec2 p) {
    vec2 q=abs(p)-spec.xy+abs(spec.z);
    float d=length(max(q,0.))+min(max(q.x,q.y),0.)-abs(spec.z);
    if (spec.z>=0.) return d;
    float halfWidth=spec.w==0. && tile.x>0. ? tile.x : .5;
    return abs(d+halfWidth)-halfWidth;
}

// The shape casts inward from above. Only darken existing pixels, including during fades.
float innerShade() {
    float blur=spec.x*.072;
    float d=edge(local-vec2(0.,.75*blur));
    return .46/(1.+exp(-1.7*d/blur));
}

// No solid plate: blur the inverted alpha of this tile, never its atlas neighbours.
float artworkShade(vec2 at,float alpha) {
    vec2 inset=.5/(tile.zw*vec2(textureSize(atlas,0)));
    float sum=0.,weight=0.;
    for(int y=-2;y<=2;y++) for(int x=-2;x<=2;x++) {
        vec2 p=vec2(x,y);
        float w=exp(-.5*dot(p,p));
        // Tilt the taps to avoid steps along horizontal and vertical edges.
        vec2 q=at+(mat2(.89,.45,-.45,.89)*p-vec2(0.,.75))*.036/stops.y;
        if(all(greaterThanEqual(q,vec2(0.))) && all(lessThanEqual(q,vec2(1.))))
            sum+=w*textureLod(atlas,tile.xy+clamp(q,inset,1.-inset)*tile.zw,0.).a;
        weight+=w;
    }
    return .46*max(0.,1.-sum/(weight*alpha));
}

void main() {
    vec2 across=dFdx(uv),down=dFdy(uv);
    float pixel=length(dFdx(local));
#if __VERSION__ >= 320
    gl_SampleMask[0]=-1;
#endif
    if(any(lessThan(margins,vec4(0.)))) discard;
    vec4 c=ink;
    bool logo=spec.w>=15. && spec.w<=17.;
    if(spec.w==-2. || logo) {
        vec3 mid=vec3(float((int(stops.x)>>16)&255),float((int(stops.x)>>8)&255),float(int(stops.x)&255))/255.;
        vec3 end=vec3(float((int(stops.y)>>16)&255),float((int(stops.y)>>8)&255),float(int(stops.y)&255))/255.;
        float f=local.x/spec.x;
        if(logo) {
            // ink.a carries a bounded phase. The cached mask keeps the silhouette still.
            vec2 p=local/spec.xy;
            float t=ink.a;
            if(spec.w==15.) f=sin(2.4*p.y+1.5*p.x+.8*sin(3.*p.x-t)+t);
            else if(spec.w==16.) f=sin(2.4*dot(p,vec2(cos(t),sin(t))));
            else f=cos(5.*length(p)-t+.8*dot(p,vec2(sin(t),cos(t))));
            c.a=artwork(uv,across,down).a*(.89+.11*cos(2.*t));
        }
        c.rgb=mix(mid,f>0. ? end : ink.rgb,abs(f));
    } else if(spec.w==-5.) {
        // Tight contact at the true outline plus a wider, downward-shifted soft edge.
        vec2 halfSize=spec.xy-tile.xy;
        vec2 q=abs(local)-halfSize+spec.z;
        if(max(q.x,q.y)<0.) discard;
        float d=length(max(q,0.))-spec.z;
        if(d < -pixel) discard;
        q.y=abs(local.y-tile.w)-halfSize.y+spec.z;
        float shifted=length(max(q,0.))+min(max(q.x,q.y),0.)-spec.z;
        float soft=1./(1.+exp(1.7*shifted/tile.z));
        float contact=exp(-max(0.,d)*3./tile.z);
        result=vec4(0.,0.,0.,ink.a*mix(soft,contact,.22));
        return;
    } else if(spec.w==-6.) {
        c.rgb*=1.-innerShade();
    } else if(spec.w<0. && spec.w!=-7.) {
        vec2 q=abs(local)-spec.xy+spec.z+32.;
        float d=max(0.,length(max(q,0.))+min(max(q.x,q.y),0.)-spec.z);
        result=vec4(0.,0.,0.,ink.a*exp((spec.w==-3. ? -0.043 : spec.w==-4. ? -0.0078125 : -0.004)*d*d));
        return;
    }
    if (spec.w==14.) {
        vec3 paper=stops.x<0. ? texture(glass,uv).rgb:texture(acrylic,uv).rgb;
        c.rgb=mix(paper,ink.rgb,abs(stops.x));
        // Constrain only the wallpaper that would obscure the labels. Work in
        // linear light so a blue backdrop keeps its hue as it darkens.
        if(stops.y!=0.) {
            vec3 rgb=mix(pow((c.rgb+.055)/1.055,vec3(2.4)),c.rgb/12.92,lessThanEqual(c.rgb,vec3(.04045)));
            float l=dot(rgb,vec3(.2126,.7152,.0722));
            if((stops.y>0. && l>stops.y) || (stops.y<0. && l< -stops.y)) {
                rgb=stops.y>0. ? rgb*(stops.y/l):mix(rgb,vec3(1.),(-stops.y-l)/(1.-l));
                c.rgb=mix(1.055*pow(rgb,vec3(1./2.4))-.055,12.92*rgb,lessThanEqual(rgb,vec3(.0031308)));
            }
        }
    }
    if (spec.w==19.) {
        // Filter at the blur scale. The captured pixels already include display tint.
        vec2 d=exp2(stops.y)/vec2(textureSize(scene,0));
        vec3 blurred=vec3(0.);
        for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
            float weight=(x==0?.5:.25)*(y==0?.5:.25);
            blurred+=weight*textureLod(scene,uv+d*vec2(x,y),stops.y).rgb;
        }
        c.rgb=mix(blurred/max(displayTint,vec3(.001)),ink.rgb,stops.x);
    }
    if (spec.w==12. || spec.w==13.) {
        // Draw the rim over the clipped client. Its cutout shares the client's logical bounds.
        float scale=spec.z>0. ? spec.z/\(DiminutiveTitleBar.corner). : 1.;
        float rim=spec.z>0. ? \(DiminutiveTitleBar.rim).*scale : 0., top=\(DiminutiveTitleBar.height).*scale;
        float r=spec.z>0. ? \(DiminutiveTitleBar.inner).*scale : 0.;
        vec2 inset=vec2(rim,(top+rim)*.5);
        vec2 q=abs(local-vec2(0.,(top-rim)*.5))-spec.xy+inset+r;
        float inside=length(max(q,0.))+min(max(q.x,q.y),0.)-r;
        if(inside<-.5*pixel) discard;
        c.a*=clamp(.5+inside/pixel,0.,1.);
        if(spec.w==12.) {
            c.rgb=mix(texture(acrylic,uv).rgb,ink.rgb,stops.x);
            // Keep the title readable even when the wallpaper supplies the entire background.
            float l=dot(c.rgb,vec3(.213,.715,.072));
            if(stops.y>0. && l>.30) c.rgb*=(.30+.18*(l-.30))/l;
            if(stops.y<0. && l<.63) c.rgb=mix(c.rgb,vec3(1.),.8*(.63-l)/(1.-l));
        }
    }
    if (spec.w==0. && spec.z<0. && tile.x>0.) c.a*=mix(1.,tile.y,clamp(.5+.5*local.y/spec.y,0.,1.));
    if (spec.w==1.) c*=artwork(uv,across,down);
    if (spec.w==2.) c*=texture(wallpaper,uv);
    if (spec.w==3.) c*=texture(previews,uv);
    if (spec.w==6.) c*=texture(localImages,uv);
    if (spec.w==7.) {
        vec4 sum=vec4(0.);
        for(int i=0;i<9;i++) sum+=textureLod(photos,uv+across*(float(i%3)-1.)/3.+down*(float(i/3)-1.)/3.,0.);
        c*=sum/9.;
    }
    if (spec.w==8.) {
        // Nine samples, each of a third of the pixel: sharper than one of the whole, and without a shimmer.
        vec4 sum=vec4(0.);
        for(int i=0;i<9;i++) sum+=textureGrad(canvas,uv+across*(float(i%3)-1.)/3.+down*(float(i/3)-1.)/3.,across/3.,down/3.);
        c=sum/9.;
        // The corners belong to the place where it is shown, not to the photo, which can be turned or larger.
        vec2 m=min(margins.xy,margins.zw);
        if(ink.g>0. && m.x<ink.g && m.y<ink.g) c.a*=clamp(ink.g-length(vec2(ink.g)-m)+.5,0.,1.);
    }
    if (spec.w==9. || spec.w==-7. || (spec.w==-6. && tile.z>0.)) {
        // An icon on a plate: its own size, nothing outside of it, and one colour from its brightness.
        vec2 at=local/(2.*spec.xy)/stops.y+.5;
        vec4 s=artwork(tile.xy+clamp(at,0.,1.)*tile.zw,across/stops.y,down/stops.y);
        if(any(lessThan(at,vec2(0.)))||any(greaterThan(at,vec2(1.)))) s.a=0.;
        if(stops.x>=0.) {
            vec3 k=vec3(float((int(stops.x)>>16)&255),float((int(stops.x)>>8)&255),float(int(stops.x)&255))/255.;
            float l=dot(s.rgb,vec3(.213,.715,.072));
            s.rgb=l<.5 ? mix(k*.22,k,l*2.) : mix(k,vec3(1.),(l-.5)*1.8);
        }
        if(spec.w==-7. && s.a>0.) s.rgb*=1.-max(innerShade(),artworkShade(at,s.a));
        c*=s;
    }
    if (spec.w==10.) c*=texture(plot,uv);
    // It was taken with the display's own colours already.
    if (spec.w==18.) {result=vec4(texture(movie,uv).rgb,1.)*ink.a;return;}
    if (spec.w==11.) {result=vec4(texture(shot,uv).rgb,1.);return;}
    if (spec.w==5.) c*=texture(quickImage,uv);
    if (spec.w==4.) c*=texture(glass,uv);
    if (spec.z!=0.) {
        float d=edge(local);
#if __VERSION__ >= 320
        // MSAA covers the quad. Its curved fill and rim must cover the same physical samples on every layer.
        if(d>.708*pixel) discard;
        if(d>-.708*pixel) {
            int mask=0;
            for(int i=0;i<gl_NumSamples;i++)
                if(edge(interpolateAtSample(local,i))<=0.) mask|=1<<i;
            gl_SampleMask[0]=mask;
        }
#else
        c.a*=clamp(.5-d/pixel,0.,1.);
#endif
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

// Rectangles, icons and cached glyphs share an instanced draw until a live backdrop needs the pixels below it.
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
    private var previousStack=[String](),previousStash=[String](),motionScale=1
    var shownPlaces:[String:V]?,overviewFrom=[String:V](),overviewBegan=0.0
    private var layers=[String:WindowLayer](),departing=[(String,WindowLayer)]()
    private var previousDock=[String:Box]()
    private var glyphs=[UInt64:Letter]()
    private var images=[String:V]()
    private struct EmojiKey:Hashable {let text:Character,size:Int}
    private var pictures=[EmojiKey:Letter?]()
    private var crowded=false,frames=0
    private var tx=1, ty=1, row=0
    private(set) var scale=1
    private(set) var typography=InterfaceFont()
    private(set) var fontAvailable=true
    private let side=2048
    private var displayUniform:GLint=0
    private var screen: GLint=0,planeUniform:GLint=0,tiltUniform:GLint=0
    private var planeChanges=[(Int,V,V)]()
    private var aspect: Float=16/9
    private var visibleUV=V(0,0,1,1)
    private var dimensions=[Int:(Int,Int)]()
    private var loaded=Set<Int>(), unavailable=Set<Int>()
    private let tiles=ImageDecoder(thumbnail:true), selection=ImageDecoder(thumbnail:false)
    private var quickTexture:GLuint=0
    // One full-size texture, shared with the document viewer. Only the frontmost request
    // in a frame can replace it. A previous image can stand in only in its own viewer.
    private enum Source:Equatable {case file(Int),photo(String)}
    private var displayed:(source:Source,w:Int,h:Int)?
    private var wanted:(source:Source,path:String,viewer:String)?
    private var previousViewer="",failedFile:(index:Int,viewer:String)?
    private var decodedPhotos=[PhotoLoader.Item]()
    private let previewDecoder=ImageDecoder(thumbnail:false)
    private(set) var wallpaperID = -1
    private(set) var lightTop = false
    func previewReady(_ index:Int)->Bool {displayed?.source == .file(index)}
    func previewAspect(_ index:Int)->Double? {
        if let (w,h)=dimensions[index] {return Double(w)/Double(h)}
        return localCache[index].map{Double($0.1)}
    }
    func resolution(_ index:Int)->String {
        guard let (w,h)=dimensions[index] else { return "" }
        return "\(w) × \(h)"
    }
    private var textures=[GLuint](repeating:0,count:3)
    private var initialized=false

    func prepare() {
        let program=glCreateProgram()
        var samples:GLint=0,minor:GLint=0
        glGetIntegerv(GLenum(GL_SAMPLES),&samples)
        glGetIntegerv(GLenum(GL_MINOR_VERSION),&minor)
        let version=samples>1 && minor>=2 ? "#version 320 es\n":"#version 300 es\n"
        for shader in [compile(version+vertex,GL_VERTEX_SHADER),compile(version+fragment,GL_FRAGMENT_SHADER)] {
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
        glUniform1i(glGetUniformLocation(program,"photos"),10)
        glUniform1i(glGetUniformLocation(program,"canvas"),11)
        glUniform1i(glGetUniformLocation(program,"plot"),12)
        glUniform1i(glGetUniformLocation(program,"shot"),13)
        glUniform1i(glGetUniformLocation(program,"movie"),14)
        glGenTextures(1,&quickTexture)
        glass.prepare(program)
        screen=glGetUniformLocation(program,"screen")
        planeUniform=glGetUniformLocation(program,"plane")
        tiltUniform=glGetUniformLocation(program,"tilt")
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
    /// The atlas is full. The next frame begins with an empty one, unless this one just did.
    private func crowd() {
        if !crowded {crowded=true;if frames>20 {dirty()}}
    }
    private func upload(_ w: Int,_ h: Int,_ pixels: UnsafeRawPointer) -> V {
        if tx+w+1>side { tx=1; ty+=row+2; row=0 }
        guard ty+h+1<side else { crowd();return .zero }
        glTexSubImage2D(target,0,Int32(tx),Int32(ty),Int32(w),Int32(h),GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),pixels)
        let pos=V(Float(tx),Float(ty),Float(w),Float(h)) / Float(side)
        tx+=w+2
        row=max(row,h)
        return pos
    }
    // One device pixel inside the crop. Keep the ordinary point-wide outlines for controls and focus.
    func hairline(_ b:Box,_ radius:Int,_ color:Int,_ alpha:Float,fade:Float=1) {
        rect(b,color,-max(1,radius),alpha,0,V(0.5/Float(scale),fade,0,0))
    }
    func bottomHairline(_ b:Box,_ color:Int) {
        let pixel=1/Float(scale)
        quad(V(Float(b.x),Float(b.bottom)-pixel,Float(b.w),pixel),color,0,1,0,.zero)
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
    // The photo in Preview, lines of its curve. They lie between the pixels, so they take fractions.
    private var canvasTexture:GLuint=0,canvasSize=(0,0)
    func loadCanvas(_ path:String)->Bool {
        glActiveTexture(GLenum(GL_TEXTURE11))
        var w:Int32=0,h:Int32=0
        if canvasTexture==0 {glGenTextures(1,&canvasTexture)} else {w=Int32(canvasSize.0);h=Int32(canvasSize.1)}
        glBindTexture(target,canvasTexture)
        let done=upload_frame(path,&w,&h) != 0
        if done {
            canvasSize=(Int(w),Int(h))
            for (key,value) in [(GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR),(GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE),(GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)] {
                glTexParameteri(target,GLenum(key),value)
            }
        }
        glActiveTexture(GLenum(GL_TEXTURE0))
        return done
    }
    // Calculator's 3D drawing.
    private var plotTexture:GLuint=0,plotSize=(0,0)
    var hasPlot:Bool {plotTexture != 0}
    func loadPlot(_ pixels:[UInt32],_ w:Int,_ h:Int) {
        guard w>0,h>0,pixels.count==w*h else {return}
        glActiveTexture(GLenum(GL_TEXTURE12))
        if plotTexture==0 {
            glGenTextures(1,&plotTexture);glBindTexture(target,plotTexture)
            for (key,value) in [(GL_TEXTURE_MIN_FILTER,GL_LINEAR),(GL_TEXTURE_MAG_FILTER,GL_LINEAR),(GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE),(GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)] {glTexParameteri(target,GLenum(key),value)}
        }
        if plotSize==(w,h) {glTexSubImage2D(target,0,0,0,Int32(w),Int32(h),GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),pixels)}
        else {glTexImage2D(target,0,GL_RGBA,Int32(w),Int32(h),0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),pixels);plotSize=(w,h)}
        glActiveTexture(GLenum(GL_TEXTURE0))
    }
    func plot(_ b:Box) {if hasPlot {rect(b,0xffffff,0,1,10,V(0,0,1,1))}}
    // The whole screen as it was when the person began to choose a part of it.
    private var movieTexture:GLuint=0
    private var surfaceTexture=false
    func surface(_ ticket:UInt32)->Bool {
        if !surfaceTexture {
            dropVideo()
            glActiveTexture(GLenum(GL_TEXTURE14))
            glGenTextures(1,&movieTexture)
            glBindTexture(target,movieTexture)
            for (key,value) in [(GL_TEXTURE_MIN_FILTER,GL_LINEAR),(GL_TEXTURE_MAG_FILTER,GL_LINEAR),(GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE),(GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)] {glTexParameteri(target,GLenum(key),value)}
            glTexImage2D(target,0,GL_RGBA,960,540,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),nil)
            glActiveTexture(GLenum(GL_TEXTURE0))
            surfaceTexture=true
        }
        return player_surface_show(movieTexture,ticket) != 0
    }
    func video(_ rgb:UnsafeRawPointer) {
        if surfaceTexture {dropVideo()}
        glActiveTexture(GLenum(GL_TEXTURE14))
        if movieTexture==0 {
            glGenTextures(1,&movieTexture);glBindTexture(target,movieTexture)
            for (key,value) in [(GL_TEXTURE_MIN_FILTER,GL_LINEAR),(GL_TEXTURE_MAG_FILTER,GL_LINEAR),(GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE),(GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)] {glTexParameteri(target,GLenum(key),value)}
            glTexImage2D(target,0,GL_RGB,960,540,0,GLenum(GL_RGB),GLenum(GL_UNSIGNED_BYTE),rgb)
        } else {glTexSubImage2D(target,0,0,0,960,540,GLenum(GL_RGB),GLenum(GL_UNSIGNED_BYTE),rgb)}
        glActiveTexture(GLenum(GL_TEXTURE0))
    }
    func movie(_ b:Box,alpha:Float) {if movieTexture != 0 {rect(b,0xffffff,0,alpha,18,V(0,0,1,1))}}
    func dropVideo() {surfaceTexture=false;if movieTexture != 0 {glDeleteTextures(1,&movieTexture);movieTexture=0}}
    private var shotTexture:GLuint=0
    func loadShot(_ rgb:UnsafePointer<UInt8>,_ w:Int,_ h:Int) {
        dropShot()
        glActiveTexture(GLenum(GL_TEXTURE13))
        glGenTextures(1,&shotTexture);glBindTexture(target,shotTexture)
        for (key,value) in [(GL_TEXTURE_MIN_FILTER,GL_LINEAR),(GL_TEXTURE_MAG_FILTER,GL_LINEAR),(GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE),(GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)] {glTexParameteri(target,GLenum(key),value)}
        glPixelStorei(GLenum(GL_UNPACK_ALIGNMENT),1)
        glTexImage2D(target,0,GL_RGB,Int32(w),Int32(h),0,GLenum(GL_RGB),GLenum(GL_UNSIGNED_BYTE),rgb)
        glPixelStorei(GLenum(GL_UNPACK_ALIGNMENT),4)
        glActiveTexture(GLenum(GL_TEXTURE0))
    }
    func shot(_ b:Box) {if shotTexture != 0 {rect(b,0xffffff,0,1,11,V(0,0,1,1))}}
    func dropShot() {
        if shotTexture != 0 {glDeleteTextures(1,&shotTexture);shotTexture=0}
    }
    func dropCanvas() {
        if canvasTexture != 0 {glDeleteTextures(1,&canvasTexture);canvasTexture=0}
    }
    func canvas(_ cx:Double,_ cy:Double,_ w:Double,_ h:Double,_ co:Double,_ si:Double,mirrored:Bool,corner:Int=0) {
        guard canvasTexture != 0 else {return}
        // Single pixels are shown as squares once they are large enough.
        glActiveTexture(GLenum(GL_TEXTURE11))
        glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),w*Double(scale)/Double(max(1,canvasSize.0))>=5 ? GL_NEAREST:GL_LINEAR)
        glActiveTexture(GLenum(GL_TEXTURE0))
        let turn=abs(si)<1e-6 ? (co<0 ? Float(1e-6):0):Float(si)
        stream.append(Quad(rect:V(Float(cx-w/2),Float(cy-h/2),Float(w),Float(h)),tint:V(1,Float(corner),1,1),uv:mirrored ? V(1,0,-1,1):V(0,0,1,1),
                           params:V(0,8,Float(co),turn),clip:clip.vector))
    }
    private func tone(_ rgb:Int)->V {V(Float((rgb>>16)&255)/255,Float((rgb>>8)&255)/255,Float(rgb&255)/255,1)}
    func stroke(_ x0:Double,_ y0:Double,_ x1:Double,_ y1:Double,_ width:Double,_ rgb:Int,_ alpha:Float=1) {
        let long=hypot(x1-x0,y1-y0),w=Float(long+width),h=Float(width+0.25)
        guard long>0 else {return}
        stream.append(Quad(rect:V(Float((x0+x1)/2)-w/2,Float((y0+y1)/2)-h/2,w,h),tint:tone(rgb)*V(1,1,1,alpha),uv:.zero,
                           params:V(h/2,0,Float((x1-x0)/long),Float((y1-y0)/long)),clip:clip.vector))
    }
    func dot(_ x:Double,_ y:Double,_ radius:Double,_ rgb:Int) {
        let r=Float(radius)+0.3
        stream.append(Quad(rect:V(Float(x)-r,Float(y)-r,2*r,2*r),tint:tone(rgb),uv:.zero,params:V(r,0,0,0),clip:clip.vector))
    }
    // Previews of a camera: slots of one texture, the longest unseen one goes first.
    private struct PhotoSlot {var uv=V.zero,w=0,h=0,used=0}
    private var photoTexture:GLuint=0,photoSide=0,photoTile=0,photoFrame=0
    private var photoSlots=[String:PhotoSlot](),photoCells=[String:Int](),freeCells=[Int](),emptyPhotos=Set<String>()
    private let photoLoader=PhotoLoader()
    /// The size of a preview when it is ready, zero when there is none to wait for, nil when it has to be asked for.
    func photoSize(_ path:String)->(Int,Int)? {
        if let slot=photoSlots[path] {photoSlots[path]!.used=photoFrame;return (slot.w,slot.h)}
        if emptyPhotos.contains(path) {return (0,0)}
        let limit=scale>1 ? 420:210
        if access(path,R_OK)==0 {photoLoader.request(path,limit)}
        return nil
    }
    func photo(_ path:String,_ b:Box,_ radius:Int,_ alpha:Float) {
        if let slot=photoSlots[path] {rect(b,0xffffff,radius,alpha,7,slot.uv)}
    }
    private func fitImage(_ b:Box,_ aspect:Float,sized:Bool=false)->Box {
        // A panel sized to the picture already rounded its short edge. Don't truncate it a second time.
        if sized && abs(Float(b.w)-Float(b.h)*aspect)<=max(1,aspect)*0.501 {return b}
        let w=max(1,min(b.w,Int(Float(b.h)*aspect))),h=max(1,min(b.h,Int(Float(b.w)/aspect)))
        return Box(b.cx-w/2,b.cy-h/2,w,h)
    }
    private func showImage(_ b:Box,_ corner:Int,holding:Bool=false,sized:Bool=false) {
        guard let image=displayed else {return}
        rect(fitImage(b,Float(image.w)/Float(image.h),sized:sized),0xffffff,corner,1,5,V(0,0,1,1))
        if holding {opening(b)}
    }
    func opening(_ b:Box) {
        let badge=Box(b.cx-48,b.y+12,96,26)
        rect(badge,0x202125,13,0.85)
        text("Opening…",badge.cx,badge.cy,12,0xffffff,center:true)
    }
    func photo(_ path:String,filling b:Box,corner:Int,viewer:String="",thumbnail:String?=nil)->Bool {
        let source=Source.photo(path)
        wanted=(source,path,viewer)
        if displayed?.source==source {showImage(b,corner);return true}
        if let thumbnail,let (w,h)=photoSize(thumbnail),w>0 {
            photo(thumbnail,fitImage(b,Float(w)/Float(h)),corner,1)
            return true
        }
        if emptyPhotos.contains(path) {
            text("No preview for this file.",b.cx,b.cy,13,muted,center:true)
            return true
        }
        if !viewer.isEmpty,viewer==previousViewer,case .photo=displayed?.source {
            showImage(b,corner,holding:true);return true
        }
        return false
    }
    func forgetPhotos() {
        photoSlots.removeAll();photoCells.removeAll();emptyPhotos.removeAll();decodedPhotos.removeAll(keepingCapacity:true)
        if case .photo=displayed?.source {displayed=nil}
        if photoTexture != 0 {glDeleteTextures(1,&photoTexture);photoTexture=0}
        photoLoader.forget()
    }
    // Window layers and overview can replay several pages in the same frame.
    // Never reuse a layer's identifier for another window or for Quick Look.
    private var webPages=[Float:GLuint](),nextPage:Float=20
    func loadReviewPhoto(_ item:PhotoLoader.Item)->Float {
        guard let bytes=item.bytes,item.width>0,item.height>0 else {return 0}
        var texture:GLuint=0
        glGenTextures(1,&texture)
        glActiveTexture(GLenum(GL_TEXTURE8));glBindTexture(target,texture)
        glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR_MIPMAP_LINEAR)
        glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
        for edge in [GL_TEXTURE_WRAP_S,GL_TEXTURE_WRAP_T] {glTexParameteri(target,GLenum(edge),GL_CLAMP_TO_EDGE)}
        glTexImage2D(target,0,GL_RGBA,item.width,item.height,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),bytes)
        glGenerateMipmap(target)
        glBindTexture(target,quickTexture);glActiveTexture(GLenum(GL_TEXTURE0))
        let id=nextPage;nextPage+=1
        webPages[id]=texture
        return id
    }
    func loadWebPage(_ id:inout Float)->(Int,Int) {
        if id==0 {
            id=nextPage;nextPage+=1
            var texture:GLuint=0
            glGenTextures(1,&texture)
            webPages[id]=texture
        }
        return loadDocumentPage(webPages[id])
    }
    func forgetWebPage(_ id:Float) {
        if var texture=webPages.removeValue(forKey:id) {glDeleteTextures(1,&texture)}
    }
    func loadDocumentPage(_ page:GLuint?=nil)->(Int,Int) {
        var w:Int32=0,h:Int32=0
        guard let data=load_png("/run/documents/page.png",&w,&h) else {return (0,0)}
        defer {free(data)}
        glActiveTexture(GLenum(GL_TEXTURE8));glBindTexture(target,page ?? quickTexture)
        glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR_MIPMAP_LINEAR)
        glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
        glTexImage2D(target,0,GL_RGBA,w,h,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),data)
        if page != nil {
            glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR)
            glBindTexture(target,quickTexture)
        } else {
            glGenerateMipmap(target)
            displayed=nil
        }
        glActiveTexture(GLenum(GL_TEXTURE0))
        return (Int(w),Int(h))
    }
    private func receivePhotos() {
        photoFrame+=1
        for item in photoLoader.take() {
            guard let data=item.bytes,item.width>0,item.height>0 else {emptyPhotos.insert(item.path);continue}
            if item.large {decodedPhotos.append(item);continue}
            let tile=(scale>1 ? 420:210)+2
            glActiveTexture(GLenum(GL_TEXTURE10))
            if photoTexture==0 || tile != photoTile {
                if photoTexture != 0 {glDeleteTextures(1,&photoTexture)}
                var most:GLint=0
                glGetIntegerv(GLenum(GL_MAX_TEXTURE_SIZE),&most)
                photoTile=tile;photoSide=min(Int(most),scale>1 ? 8192:4096)
                photoSlots.removeAll();photoCells.removeAll()
                freeCells=Array((0..<(photoSide/tile)*(photoSide/tile)).reversed())
                glGenTextures(1,&photoTexture);glBindTexture(target,photoTexture)
                for (key,value) in [(GL_TEXTURE_MIN_FILTER,GL_LINEAR),(GL_TEXTURE_MAG_FILTER,GL_LINEAR),
                                    (GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE),(GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)] {
                    glTexParameteri(target,GLenum(key),value)
                }
                glTexImage2D(target,0,GL_RGBA,Int32(photoSide),Int32(photoSide),0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),nil)
            }
            guard Int(item.width)<=tile-2,Int(item.height)<=tile-2 else {glActiveTexture(GLenum(GL_TEXTURE0));continue}
            if freeCells.isEmpty,let oldest=photoSlots.min(by:{$0.value.used<$1.value.used})?.key {
                photoSlots[oldest]=nil
                if let cell=photoCells.removeValue(forKey:oldest) {freeCells.append(cell)}
            }
            if let cell=photoCells[item.path] ?? freeCells.popLast() {
                let n=photoSide/tile,x=cell%n*tile+1,y=cell/n*tile+1,w=Int(item.width),h=Int(item.height)
                glTexSubImage2D(target,0,Int32(x),Int32(y),item.width,item.height,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),data)
                // Half a texel inside, so a neighbour never shows at the edge.
                let uv=V(Float(x)+0.5,Float(y)+0.5,Float(w)-1,Float(h)-1)/Float(photoSide)
                photoCells[item.path]=cell
                photoSlots[item.path]=PhotoSlot(uv:uv,w:w,h:h,used:photoFrame)
            }
            glActiveTexture(GLenum(GL_TEXTURE0))
        }
    }
    private var localAtlas:GLuint=0,localSlot=0,localCache=[Int:(V,Float)](),slots=[Int]()
    private var visibleThumbnails=Set<Int>()
    private let localDecoder=ImageDecoder(thumbnail:true)
    func localThumbnail(_ index:Int,_ path:String,_ x:Int,_ y:Int,_ size:Int,maxHeight:Int?=nil)->Bool {
        if visibleThumbnails.count<36 {visibleThumbnails.insert(index)}
        guard visibleThumbnails.contains(index) else {return false}
        guard let (uv,aspect)=localCache[index] else {
            if !unavailable.contains(index) {localDecoder.request(index,path:path)}
            return false
        }
        let height=Float(maxHeight ?? size)
        let w=max(4,Int(min(Float(size),height*aspect))),h=max(4,Int(min(height,Float(size)/aspect)))
        let box=Box(x-w/2,y-h/2,w,h)
        let border=maxHeight==nil ? max(1,size/24):1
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
    func fullPreview(_ index:Int,_ b:Box,path:String="",corner:Int=14,sized:Bool=false) {
        let viewer=drawing.isEmpty ? "quick":drawing,source=Source.file(index)
        wanted=(source,path,viewer)
        if displayed?.source==source {showImage(b,corner,sized:sized)}
        else if failedFile?.index==index && failedFile?.viewer==viewer {text("This image is unavailable.",b.cx,b.cy,13,muted,center:true)}
        else if let (uv,aspect)=localCache[index] {rect(fitImage(b,aspect,sized:sized),0xffffff,corner,1,6,uv)}
        else if index<120 && loaded.contains(index) {thumbnail(index,fitImage(b,236.0/133),corner)}
        else if viewer==previousViewer,case .file=displayed?.source {showImage(b,corner,holding:true)}
        else {text("Opening…",b.cx,b.cy,12,muted,center:true)}
    }
    // All quads sampling the old texture must be submitted before replacing its contents.
    private func finishPreview() {
        let decoded=previewDecoder.take()
        defer {wanted=nil;decodedPhotos.removeAll(keepingCapacity:true)}
        guard let request=wanted,overlay != "document" else {previousViewer="";failedFile=nil;return}
        let source=request.source
        if case let .file(index)=source,index==failedFile?.index,failedFile?.viewer==request.viewer {return}
        failedFile=nil
        if displayed?.source==source {previousViewer=request.viewer;return}
        if request.viewer != previousViewer {previousViewer=""}
        let data:UnsafeMutablePointer<UInt8>,w:Int32,h:Int32
        switch source {
        case let .file(index):
            guard let item=decoded,item.index==index else {previewDecoder.request(index,path:request.path);return}
            guard let bytes=item.bytes else {failedFile=(index,request.viewer);previousViewer="";dirty();return}
            data=bytes;w=item.width;h=item.height
            dimensions[index]=(Int(w),Int(h))
        case let .photo(path):
            guard let item=decodedPhotos.first(where:{$0.path==path}),let bytes=item.bytes else {
                if access(path,R_OK)==0 && !emptyPhotos.contains(path) {photoLoader.request(path,2048,large:true)}
                return
            }
            data=bytes;w=item.width;h=item.height
        }
        glActiveTexture(GLenum(GL_TEXTURE8));glBindTexture(target,quickTexture)
        glTexParameteri(target,GLenum(GL_TEXTURE_MIN_FILTER),GL_LINEAR)
        glTexParameteri(target,GLenum(GL_TEXTURE_MAG_FILTER),GL_LINEAR)
        withExtendedLifetime((decoded,decodedPhotos)) {
            glTexImage2D(target,0,GL_RGBA,w,h,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),data)
        }
        glActiveTexture(GLenum(GL_TEXTURE0))
        displayed=(source,Int(w),Int(h));previousViewer=request.viewer
        dirty()
    }
    func receiveImages() {
        receivePhotos()
        visibleThumbnails.removeAll(keepingCapacity:true)
        receiveLocalImages()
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
        if let item=selection.take() {
            let wanted=item.index==desktopPapers[activeDesktop]
            let success=wanted ? apply(item):item.bytes != nil
            desktopPapers.decoded(item.index,success:success)
            if !success && wanted {complain("This picture could not be loaded.")}
            nativePrefs.changed()
        }
        if let index=desktopPapers.nextLoad(on:activeDesktop,displaying:wallpaperID) {
            if index==wallpaperID {
                desktopPapers.decoded(index,success:true)
                nativePrefs.changed()
                dirty()
            } else if SolidWallpaper(id:index) != nil {
                setWallpaper(index)
            } else {selection.request(index)}
        }
    }
    @discardableResult
    func setWallpaper(_ index:Int)->Bool {
        if let color=SolidWallpaper(id:index) {
            let rgb=color.rgb
            let pixel:[UInt8]=[UInt8(rgb>>16),UInt8((rgb>>8)&255),UInt8(rgb&255),255]
            lightTop=MenuColors.luminance(rgb)>0.179
            uploadWallpaper(index,1,1,pixel)
            return true
        }
        return apply(ImageDecoder.Picture(index,thumbnail:false))
    }
    private func apply(_ item:ImageDecoder.Picture)->Bool {
        guard let data=item.bytes else {return false}
        let w=item.width,h=item.height,index=item.index
        dimensions[index]=(Int(w),Int(h))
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
        uploadWallpaper(index,w,h,data)
        return true
    }
    private func uploadWallpaper(_ index:Int,_ w:Int32,_ h:Int32,_ data:UnsafeRawPointer) {
        aspect=Float(w)/Float(h)
        glActiveTexture(GLenum(GL_TEXTURE1))
        glTexImage2D(target,0,GL_RGBA,w,h,0,GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),data)
        glGenerateMipmap(target)
        glActiveTexture(GLenum(GL_TEXTURE0))
        wallpaperID=index
    }
    private func wallpaperCrop(_ w:Int,_ h:Int)->V {
        let ratio=Float(max(1,w))/Float(max(1,h))/aspect
        let x=min(1,ratio), y=min(1,1/ratio)
        return V((1-x)/2,(1-y)/2,x,y)
    }
    func menuBarBackdrop(_ box:Box,_ radius:Int,_ blur:Int) {
        let uv=V(visibleUV.x,visibleUV.y,visibleUV.z,visibleUV.w*Float(Metric.barHeight)/Float(height))
        rect(box,0xffffff,radius,1,2,uv)
        // Sample the frosted wallpaper here so nearby controls never bleed into the miniature.
        if blur>0 {rect(box,0xffffff,radius,Float(blur)/40,4,V(0,0,1,Float(Metric.barHeight)/Float(height)))}
    }
    func wallpaperPreview(_ index:Int,_ box:Box,_ radius:Int) {
        guard index>=0 else {return}
        if index==wallpaperID {rect(box,0xffffff,radius,1,2,wallpaperCrop(box.w,box.h))}
        else {thumbnail(index,box,radius)}
    }
    func prepareAtlas() {
        let factor=Int(pixel_scale())
        frames+=1
        let next=InterfaceFont(prefs)
        if factor != scale || next != typography || (crowded && frames>20) {
            if next.family != typography.family {fontAvailable=interface_font(next.family) != 0}
            typography=next
            crowded=false;frames=0;pictures.removeAll(keepingCapacity:true)
            // Advance widths and atlas coordinates belong to one font and density.
            scale=factor
            glyphs.removeAll(keepingCapacity:true)
            images.removeAll(keepingCapacity:true);circleScales.removeAll(keepingCapacity:true)
            ownPictures.removeAll(keepingCapacity:true)
            tx=1;ty=1;row=0
        }
    }
    func background(_ w:Int,_ h:Int,_ blurred:Bool=false) {
        prepareAtlas()
        visibleUV=wallpaperCrop(w,h)
        glass.update(w,h,wallpaperID,visibleUV)
        let chosen=desktopPapers[activeDesktop]
        if !blurred && chosen != wallpaperID && loaded.contains(chosen) {
            thumbnail(chosen,Box(0,0,w,h),0)
        } else {
            rect(Box(0,0,w,h),0xffffff,0,1,blurred ? 4:2,blurred ? V(0,0,1,1):visibleUV)
        }
    }
    // All quads sample one cached wallpaper texture, including independent Dock and menu styles.
    private func frameBackground(_ palette:TitleBarTheme.Material)->(Color,Bool) {
        let contrast=on("contrast"),reduce=on("reduceTransparency")
        let ready=palette.tint.opacity<1 && !contrast && !reduce && glass.backdrop(width,height,wallpaperID,visibleUV,
            Float(frameAppearance.blur),frameAppearance.saturation)
        return (palette.background(contrast:contrast,reduceTransparency:reduce,backdrop:ready),ready)
    }
    func standardMaterial(_ b:Box,_ radius:Int,height barHeight:Int=DiminutiveTitleBar.height) {
        guard frameAppearance.standardTint else {return}
        let (bg,ready)=frameBackground(frameAppearance.material)
        // The integrated toolbar has already drawn its controls. Tint it lightly and keep the full material at the edge.
        func paint(_ rect:Box,_ corner:Int,_ alpha:Float) {
            let v=rect.vector/V(Float(width),Float(height),Float(width),Float(height))
            var color=tone(bg.rgb)
            color.w=alpha
            stream.append(Quad(rect:rect.vector,tint:color,uv:v,params:V(Float(corner),ready ? 14:0,bg.opacity,0),clip:clip.vector))
        }
        if !on("contrast") {
            clipped(b.child(0,0,b.w,barHeight)){paint(b,radius,dark ? 0.18:0.22)}
        }
        if dark || on("contrast") {for i in 0...1 {paint(b.inset(i),-max(1,radius-i),1)}}
    }
    func titleMaterial(_ b:Box,_ radius:Int,_ theme:TitleBarTheme,panel:Bool=false,dock:DockLook?=nil,rim:Color?=nil) {
        let contrast=on("contrast")
        let neutralPanel=panel && dock==nil && (theme.acrylicColor != nil || theme.id=="Graphite" && !dark)
        let panelTheme=neutralPanel && theme.acrylicColor != TitleBarTheme.neutralAcrylic.acrylicColor ? TitleBarTheme.grayAcrylic:theme
        let palette = !panel || dock == .match ? frameAppearance.material:panelTheme.material(dark:dark)
        let (bg,ready)=rim.map{($0,false)} ?? frameBackground(palette)
        let v=b.vector/V(Float(width),Float(height),Float(width),Float(height))
        let kind:Float=panel ? (ready ? 14:0):(ready ? 12:13)
        let foreground:Float=kind==12 ? (MenuColors.luminance(palette.text)>0.5 ? 1:-1):0
        var fill=tone(bg.rgb)
        fill.w=rim?.opacity ?? 1
        stream.append(Quad(rect:b.vector,tint:fill,uv:v,params:V(Float(radius),kind,bg.opacity,foreground),clip:clip.vector))
        if radius>0 && (theme.rimmed && (dark || panel) || contrast) {
            outline(b,radius,0,contrast ? 1:0.24)
            outline(b.inset(1),radius-1,0xffffff,contrast ? 1:dark ? 0.15:0.55)
        }
    }
    func menuSurface(_ b:Box,_ radius:Int,_ surface:MenuSurface,_ look:MenuColors) {
        let opacity:Float
        switch surface {
        case .plain:paint(b,colors.menu,radius);return
        case .acrylic(let material):
            let (bg,ready)=frameBackground(material)
            guard ready else {paint(b,bg,radius);return}
            opacity=bg.opacity
        case .frost(let color):
            guard color.opacity<1,wallpaperID>=0,!on("contrast"),!on("reduceTransparency") else {
                rect(b,color.rgb,radius);return
            }
            opacity = -color.opacity
        }
        let limit=abs(opacity)<look.background.opacity ? look.backdropLimit:0
        stream.append(Quad(rect:b.vector,tint:tone(look.background.rgb),uv:b.vector/V(Float(width),Float(height),Float(width),Float(height)),
                           params:V(Float(radius),14,opacity,limit),clip:clip.vector))
    }
    func frameMark(_ name:String,_ target:Box,_ alpha:Float,scale:Float=frameAppearance.buttonScale) {
        guard let uv=tile(name) else {return}
        let box=DiminutiveTitleBar.mark(target).vector
        let w=box.z*scale,h=box.w*scale
        quad(V(box.x+(box.z-w)/2,box.y+(box.w-h)/2,w,h),0xffffff,0,alpha,1,uv)
    }
    func frost(_ b:Box,_ radius:Int) {
        if on("reduceTransparency") {rect(b,panel,radius);return}
        rect(b,0xffffff,radius,1,4,b.vector/V(Float(width),Float(height),Float(width),Float(height)))
    }
    func acrylic(_ box:Box,_ radius:Int,_ rgb:Int,_ opacity:Float,blur:Int?=nil) {
        guard !on("reduceTransparency"),opacity<1 else {rect(box,rgb,radius);return}
        if noteProcess {rect(box,rgb,radius,max(0.79,opacity));return}
        let blur=blur ?? max(12,frameAppearance.blur)
        let style=V(Float(radius),19,opacity,log2f(Float(blur*scale)))
        stream.append(Quad(rect:box.vector,tint:tone(rgb),uv:.zero,params:style,clip:clip.vector))
    }
    func desktopPicture(_ index:Int,_ box:Box,_ radius:Int) {
        if index==wallpaperID && index>=0 {rect(box,0xffffff,radius,1,2,visibleUV)}
        else if index>=0 {thumbnail(index,box,radius)}
    }
    func thumbnail(_ index:Int,_ box:Box,_ radius:Int=8,inset:Int=0) {
        if let color=SolidWallpaper(id:index) {rect(box,color.rgb,radius);return}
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
        let size=frameAppearance.buttonScale==1 ? size:frameAppearance.buttonSize
        let pixels=size*min(2,scale)
        if let uv=tile("light-\(pixels)-\(id)-"+mode) {
            let d=Float(size)
            quad(V(Float(x)-d/2,Float(y)-d/2,d,d),0xffffff,0,1,1,uv)
        }
    }
    var iconSurface:Int?
    func icon(_ name: String,_ x: Int,_ y:Int,_ size:Int,_ color:Int=0xffffff,_ alpha:Float=1) {
        if let worn=desktopIconsStyle[name] {face(worn,x,y,size,color,alpha,dark:dark);return}
        if isShared(name) || isWindowsApp(name),let role=IconRole(launcher:name,name:"") {
            face(iconFace(role,activeIcons),x,y,size,color,alpha,dark:dark);return
        }
        if isOutsideWindow(name) {
            let item=app(name)
            if activeIcons.letters != nil,(item.fallback != nil || tile(name)==nil),
               let worn=activeIcons.fallback(process:item.fallback ?? item.name,name:item.name) {
                face(worn,x,y,size,color,alpha,dark:dark);return
            }

        }
        picture(name,x,y,size,color,alpha)
    }
    func iconFace(_ role:IconRole,_ icons:IconSelection)->IconFace {
        let face=icons.face(role,system:systemIcons)
        guard role.installed,icons.overrides[role]==nil else {return face}
        let item=app(role.rawValue)
        if let letters=icons.letters,item.fallback != nil || tile(role.rawValue)==nil {
            return IconFace(asset:"portal",finish:face.finish,mark:letters.processMark(item.fallback ?? item.name,name:item.name))
        }
        if isWindowsApp(role.rawValue),item.fallback != nil {return IconFace(asset:"windowsapp",finish:face.finish)}
        return face
    }
    /// The icon of a role in its style. Only the roles have one, never a sign or a control.
    func face(_ worn:IconFace,_ x:Int,_ y:Int,_ size:Int,_ color:Int=0xffffff,_ alpha:Float=1,dark night:Bool) {
        let s=worn.finish.style(dark:night)
        let inner=s.shadow == .inner
        let outer=size>=20 && (s.shadow == .soft || s.shadow == .strong)
        let fill:Float=inner ? -6:0
        if let mark=worn.mark {
            let colors=mark.colors(s,dark:night,accent:tint,surface:iconSurface)
            let d=max(4,size*9/10),side=s.shape == .circle ? d/2*2:d
            let b=Box(x-side/2,y-side/2,side,side)
            let r=s.shape == .circle ? side/2:s.shape == .square ? max(1,d/16):max(1,d/4)
            if let bg=colors.bg {
                if outer {
                    rect(b.inset(-32).offset(0,max(1,size/26)),0,r,(s.shadow == .strong ? 0.30:0.15)*alpha,-3)
                }
                rect(b.offset(0,1),0,r,0.18*alpha)
                rect(b,bg,r,alpha,fill);outline(b,r,0xffffff,0.25*alpha)
            }
            let scaled=side*s.size/100
            if mark.download {
                let u=Double(scaled)/100,line=max(1.5,u*7)
                func segment(_ x1:Double,_ y1:Double,_ x2:Double,_ y2:Double) {
                    stroke(Double(x)+x1*u,Double(y)+y1*u,Double(x)+x2*u,Double(y)+y2*u,line,colors.fg,alpha)
                }
                segment(0,-24,0,8)
                for i in [-1.0,1.0] {
                    segment(i*13,-4,0,9)
                    segment(i*22,11,i*22,22)
                }
                segment(-22,22,22,22)
            } else {
                let textSize=max(6,scaled*(mark.text.count==1 ? 58:45)/100)
                let span=measure(mark.text,textSize,face:.bold)
                let fit=min(textSize,max(6,textSize*side*74/max(1,span*100)))
                text(mark.text,x,y,fit,colors.fg,center:true,alpha:alpha,face:.bold)
            }
            return
        }
        guard s != IconStyle(),rotation.w==0,let uv=tile(worn.asset) else {picture(worn.asset,x,y,size,color,alpha);return}
        let circle=s.shape == .circle
        let plate=circle && s.background=="none" ? min(100,s.size):100
        let side=s.hasPlate ? max(2,size*46*plate/10000*2):max(2,size*s.size/100)
        let zoom=circle ? max(1.0/0.92,circleScales[worn.asset] ?? 1)*Float(s.size)/Float(plate):Float(size*s.size/100)/Float(side)
        let b=Box(x-side/2,y-side/2,side,side)
        let radius=s.shape == .circle ? side/2:s.shape == .square ? max(1,side/16):side*225/1000
        let plateColor=IconStyle.rgb(s.background,accent:tint)
        let texture:Float=inner ? (plateColor == nil ? -7:fill):9
        func art(_ box:Box,_ shade:V,_ single:Float) {
            stream.append(Quad(rect:box.vector,tint:shade,uv:uv,
                               params:V(s.hasPlate ? Float(radius):0,texture,single,zoom),clip:clip.vector))
        }
        if outer {
            let deep:Float=s.shadow == .strong ? 1:0.5
            // Without a background the shape itself is empty, so the shadow is that of the artwork.
            if plateColor != nil {rect(b.inset(-32).offset(0,max(1,size/26)),0,radius,0.3*deep*alpha,-3)}
            else {for n in 1...3 {art(b.offset(0,n*max(1,size/48)),V(0,0,0,0.16*deep*alpha),-1)}}
        }
        if let plate=plateColor {rect(b,plate,radius,alpha,fill)}
        art(b,V(1,1,1,alpha),IconStyle.rgb(s.tint,accent:tint).map{Float($0)} ?? -1)
    }
    /// A picture of another app's window. False while there is none.
    func windowPicture(_ path:String,_ b:Box)->Bool {
        if images[path]==nil {
            var w:Int32=0,h:Int32=0
            guard let data=load_png(path,&w,&h) else {return false}
            images[path]=upload(Int(w),Int(h),data)
            free(data)
        }
        guard let uv=images[path],uv.z>0 else {return false}
        rect(b,0xffffff,10,1,1,uv)
        return true
    }
    /// Apps from outside show the picture they installed. Native's own drawing only stands in where there is none.
    private func outside(_ name:String)->Bool {
        isShared(name) || (exceptionIDs.contains(name) && access("/run/applications/icons/"+name+".png",R_OK)==0)
    }
    func artwork(_ name:String,_ kind:ArtworkKind)->V? {
        if let uv=images[name] {return uv == .zero ? nil:uv}
        guard let pixels=volume.artwork(kind,name) else {images[name] = .zero;return nil}
        return made(name,kind.width,kind.height,pixels)
    }
    private var circleScales=[String:Float]()
    private func tile(_ name:String)->V? {
        if ArtworkKind.icon.accepts(name) {return artwork(name,.icon)}
        if images[name]==nil {
            var w:Int32=0,h:Int32=0
            if let data=load_png((isOutsideWindow(name) ? "/run/front/icons/":outside(name) ? "/run/applications/icons/":isWindowsApp(name) ? "/run/windows/icons/":"icons/")+name+".png",&w,&h) {
                // One-colour signs: what is empty must not darken the edges when the texture is made smaller.
                if Self.isSign(name) {
                    data.withMemoryRebound(to:UInt32.self,capacity:Int(w*h)) {p in for i in 0..<Int(w*h) where p[i]>>24==0 {p[i]=0xffffff}}
                }
                if w==h,w<=512,!Self.isSign(name) {
                    circleScales[name]=IconStyle.circleScale(Int(w)){x,y in data[4*(y*Int(w)+x)+3]}
                }
                images[name]=upload(Int(w),Int(h),data)
                free(data)
            }
        }
        return images[name]
    }
    static func isSign(_ name:String)->Bool {name.hasPrefix("pk-") || name.hasPrefix("control-") || name.hasPrefix("pref-")}
    /// A sign made for exactly this many pixels, see symbolkit.py. Others are made smaller from the large picture.
    private var noSmall=Set<String>()
    private func small(_ name:String,_ pixels:Int)->V? {
        guard pixels<=48,Self.isSign(name) else {return nil}
        let exact=name+"@"+String(pixels)
        if noSmall.contains(exact) {return nil}
        let uv=tile(exact)
        if uv==nil {noSmall.insert(exact)}
        return uv
    }
    /// A picture that Native made itself, such as a screenshot's thumbnail, by a name of its own.
    /// The atlas forgets it when it starts over, and it is made again from the same pixels.
    func made(_ name:String,_ w:Int,_ h:Int,_ pixels:[UInt8])->V {
        if let uv=images[name] {return uv}
        guard w>0,h>0,pixels.count>=w*h*4 else {return .zero}
        let uv=pixels.withUnsafeBytes{upload(w,h,$0.baseAddress!)}
        images[name]=uv
        return uv
    }
    /// A PNG out of the person's own folders, kept in the size of the menu bar.
    private var ownPictures=[String:V]()
    func forgetOwnPictures() {ownPictures.removeAll()}
    func hasPicture(_ path:String)->Bool {
        if ownPictures[path]==nil {
            ownPictures[path] = .zero
            let fd=volume.openImage(path)
            guard fd>=0 else {return false}
            defer {close(fd)}
            var w:Int32=0,h:Int32=0
            guard let data=load_png("/proc/self/fd/\(fd)",&w,&h) else {return false}
            defer {free(data)}
            guard w>0,h>0,w<=4096,h<=4096 else {return false}
            let side=24*max(2,scale)
            ownPictures[path]=reduced(data,Int(w),Int(h),side).withUnsafeBytes{upload(side,side,$0.baseAddress!)}
        }
        return ownPictures[path] != .zero
    }
    func ownPicture(_ path:String,_ x:Int,_ y:Int,_ size:Int,_ alpha:Float=1)->Bool {
        guard hasPicture(path),let uv=ownPictures[path] else {return false}
        rect(Box(x-size/2,y-size/2,size,size),0xffffff,0,alpha,1,uv)
        return true
    }
    func gradientLogo(_ mask:String,_ b:Box,_ mark:GradientLogo,_ colors:(Int,Int,Int),_ phase:Float) {
        guard let uv=tile(mask) else {return}
        let kind:Float
        switch mark {
        case .aurora:kind=15
        case .prism:kind=16
        case .solar:kind=17
        }
        var color=tone(colors.0)
        color.w=phase
        stream.append(Quad(rect:b.vector,tint:color,uv:uv,params:V(0,kind,Float(colors.1),Float(colors.2)),clip:clip.vector))
    }
    /// The artwork as it is.
    func picture(_ name:String,_ x:Int,_ y:Int,_ size:Int,_ color:Int=0xffffff,_ alpha:Float=1) {
        guard let uv=small(name,size*scale) ?? tile(name) else {
            if name != "portal" {picture("portal",x,y,size)}
            return
        }
        do { rect(Box(x-size/2,y-size/2,size,size),color,0,alpha,1,uv) }
    }
    /// A drawing of About, made for exactly this size at both densities.
    func sketch(_ name:String,_ b:Box,_ color:Int=0xffffff) {
        if let uv=tile("pk-about-"+name+"-"+String(min(2,scale))) {rect(b,color,0,1,1,uv)}
    }
    private func letter(_ c:Unicode.Scalar,_ size:Int,_ face:Typeface)->Letter {
        let key=(UInt64(size*32+Int(face.rawValue))<<32)+UInt64(c.value)
        if let cached=glyphs[key] { return cached }
        if glyphs.count>=6000 && c.value != 63 { crowd();return letter("?",size,face) }
        let g=glyph(c.value,Int32(typography.points(size,face)),typography.resolve(face).rawValue)
        let n=Int(g.width*g.height)
        var uv=V.zero
        if let bitmap=g.pixels, n>0 {
            var data=[UInt32](repeating:0xffffff,count:n)
            for i in 0..<n { data[i] |= UInt32(bitmap[i])<<24 }
            uv=data.withUnsafeBytes { upload(Int(g.width),Int(g.height),$0.baseAddress!) }
        }
        let item=Letter(tile:uv,x:Int(g.left),y:Int(g.top),width:n>0 && uv == .zero ? 0:Int(g.width),height:Int(g.height),advance:Int(g.advance))
        if n==0 || uv != .zero {glyphs[key]=item}
        return item
    }
    private func picture(_ c:Character,_ size:Int)->Letter? {
        let key=EmojiKey(text:c,size:size)
        if let known=pictures[key] {return known}
        let codes=c.unicodeScalars.map{$0.value},index=emoji_index(codes,Int32(codes.count))
        let g=index==0 ? Glyph():emoji_glyph(index,Int32(size))
        guard let pixels=g.pixels else {pictures[key]=Letter?.none;return nil}
        defer {free(pixels)}
        let uv=upload(Int(g.width),Int(g.height),pixels)
        let item=Letter(tile:uv,x:Int(g.left),y:Int(g.top),width:uv == .zero ? 0:Int(g.width),height:Int(g.height),advance:Int(g.advance))
        if uv != .zero {pictures[key]=item}
        return item
    }
    func hasPicture(_ c:Character)->Bool {
        let codes=c.unicodeScalars.map{$0.value}
        return emoji_index(codes,Int32(codes.count)) != 0
    }
    /// The parts of one visible character: a single picture, or a letter with its marks.
    private func parts(_ c:Character,_ size:Int,_ face:Typeface,_ body:(Letter,Bool)->Void) {
        if TextCluster.isEmoji(c),let whole=picture(c,typography.points(size,face)) {body(whole,true);return}
        for s in c.unicodeScalars where s.value != 0xfe0f && s.value != 0xfe0e && s.value != 0x200d {body(letter(s,size,face),false)}
    }
    private func plain(_ string:String)->Bool {string.utf8.allSatisfy{$0<0x80}}
    private func advance(_ c:Character,_ size:Int,_ face:Typeface)->Int {
        var n=0
        parts(c,size,face){item,_ in n+=item.advance-(size>=40 ? 1:0)}
        return n
    }
    func measure(_ string:String,_ size:Int,_ bold:Bool=false,face:Typeface?=nil)->Int {
        let font=face ?? (bold ? (size>=22 ? .display:.semibold):.regular)
        if plain(string) {return string.unicodeScalars.reduce(0) { $0+letter($1,size,font).advance-(size>=40 ? 1:0) }}
        return string.reduce(0) {$0+advance($1,size,font)}
    }
    /// Keep both ends of a filename without splitting a character.
    func fittedMiddle(_ text:String,_ width:Int,_ size:Int,face:Typeface = .regular,tail:Int=1)->String {
        guard measure(text,size,face:face)>width else {return text}
        var room=width-measure("…",size,face:face),rest=text[...],turn=0
        guard room>=0 else {return ""}
        if let dot=text.lastIndex(of:"."),dot != text.startIndex {
            let ext=text[dot...],needed=measure(String(ext),size,face:face)
            if needed<=room {room-=needed;rest=text[..<dot]}
        }
        while !rest.isEmpty {
            let front=turn%(tail+1)==0
            room-=advance(front ? rest.first!:rest.last!,size,face)
            if room<0 {break}
            if front {rest.removeFirst()} else {rest.removeLast()}
            turn+=1
        }
        return String(text[..<rest.startIndex])+"…"+String(text[rest.endIndex...])
    }
    /// The gap between two characters that is next to this place.
    func column(_ text:String,_ x:Int,_ size:Int)->Int {
        var left=0
        for (i,c) in text.enumerated() {
            let w=advance(c,size,.regular)
            if x<left+w/2 {return i}
            left+=w
        }
        return text.count
    }
    /// A file name under its icon, as on a Mac: two lines, and what is too long loses its middle, so that the end can be read.
    func nameLines(_ text:String,_ width:Int,_ size:Int,face:Typeface = .regular)->[String] {
        guard measure(text,size,face:face)>width else {return [text]}
        var room=width,fits=text.startIndex
        while fits<text.endIndex {
            room-=advance(text[fits],size,face)
            if room<0 {break}
            fits=text.index(after:fits)
        }
        // After a space or a dash, unless that leaves the first line half empty.
        var cut=fits
        while cut>text.startIndex,![" ","-","_"].contains(text[text.index(before:cut)]) {cut=text.index(before:cut)}
        if text.distance(from:text.startIndex,to:cut)*2<text.distance(from:text.startIndex,to:fits) {cut=fits}
        if cut==text.startIndex {return [fittedMiddle(text,width,size,face:face)]}
        return [String(text[..<cut]),fittedMiddle(String(text[cut...]),width,size,face:face,tail:3)]       // the seconds of a screenshot are at the end
    }
    /// The end of a text that is still being typed.
    func fittedEnd(_ string:String,_ width:Int,_ size:Int)->String {
        guard measure(string,size)>width else {return string}
        var room=width-measure("…",size),result=[Character]()
        for c in string.reversed() {
            room-=advance(c,size,.regular)
            if room<0 {break}
            result.append(c)
        }
        return "…"+String(result.reversed())
    }
    func fitted(_ string:String,_ width:Int,_ size:Int,face:Typeface = .regular)->String {
        guard measure(string,size,face:face)>width else {return string}
        var room=width-measure("…",size,face:face)
        var result=""
        for c in string {
            room-=advance(c,size,face)
            if room<0 {break}
            result.append(c)
        }
        return result+"…"
    }
    func text(_ string:String, _ x:Int,_ y:Int,_ size:Int,_ color:Int,_ bold:Bool=false,
              center:Bool=false, limit:Int=1800, alpha:Float=1, face:Typeface?=nil) {
        let font=face ?? (bold ? (size>=22 ? .display:.semibold):.regular)
        var left=x
        if center {
            left-=min(measure(string,size,face:font),limit)/2
        }
        drawText(string,left,Float(y+typography.points(size,font)*3/8),size,color,font,alpha,left+limit)
    }
    /// Use the painted face, never the expanded input target. Fit the label before measuring.
    func controlLabel(_ string:String,_ box:Box,_ size:Int,_ color:Int,x:Int?=nil,alpha:Float=1,face:Typeface = .medium) {
        var top=Int.max,bottom=Int.min,width=0
        func include(_ item:Letter,_ colored:Bool) {
            width+=item.advance-(size>=40 ? 1:0)
            guard item.width>0 else {return}
            top=min(top,-item.y)
            bottom=max(bottom,item.height-item.y)
        }
        if plain(string) {for s in string.unicodeScalars {include(letter(s,size,face),false)}}
        else {for c in string {parts(c,size,face,include)}}
        guard top<bottom else {return}
        let base=InterfaceFont.controlBaseline(box,scale:scale,top:top,bottom:bottom)
        drawText(string,x ?? box.cx-width/2,Float(base)/Float(scale),size,color,face,alpha,box.right)
    }
    private func drawText(_ string:String,_ start:Int,_ baseline:Float,_ size:Int,_ color:Int,_ font:Typeface,_ alpha:Float,_ edge:Int) {
        var left=start
        func put(_ item:Letter,_ colored:Bool) {
            if item.width>0 {
                let origin=V(Float(left),baseline,0,0)
                let bitmap=V(Float(item.x),Float(-item.y),Float(item.width),Float(item.height))
                quad(origin+bitmap/Float(scale),colored ? 0xffffff:color,0,alpha,1,item.tile)
            }
            left+=item.advance-(size>=40 ? 1:0)
        }
        if plain(string) {
            for c in string.unicodeScalars {
                let item=letter(c,size,font)
                if left+item.advance>edge { break }
                put(item,false)
            }
            return
        }
        for c in string {
            if left+advance(c,size,font)>edge { break }
            parts(c,size,font,put)
        }
    }
    func flush(_ w:Int,_ h:Int) {
        probe_flush()
        precondition(initialized)
        glViewport(0,0,Int32(w*scale),Int32(h*scale))
        glUniform2f(screen,Float(w),Float(h))
        let t=displayAdjustments()
        glUniform3f(displayUniform,t.0,t.1,t.2)
        var first=0
        func submit(_ end:Int) {
            guard end>first else {return}
            stream[first..<end].withUnsafeBytes {glBufferData(GLenum(GL_ARRAY_BUFFER),$0.count,$0.baseAddress,GLenum(GL_STREAM_DRAW))}
            glDrawArraysInstanced(GLenum(GL_TRIANGLE_STRIP),0,4,GLsizei(end-first))
            first=end
        }
        var plane=0
        for i in stream.indices {
            if plane<planeChanges.count && i==planeChanges[plane].0 {
                submit(i)
                let p=planeChanges[plane].1
                glUniform4f(planeUniform,p.x,p.y,p.z,p.w)
                let q=planeChanges[plane].2
                glUniform4f(tiltUniform,q.x,q.y,q.z,0)
                plane+=1
            }
            guard stream[i].params.y>=19 else {continue}
            submit(i)
            let q=stream[i]
            var style=q.params
            if style.y>=20 {
                guard let texture=webPages[style.y] else {first=i+1;continue}
                glActiveTexture(GLenum(GL_TEXTURE8));glBindTexture(target,texture)
                style.y=5
                stream[i]=Quad(rect:q.rect,tint:q.tint,uv:q.uv,params:style,clip:q.clip)
                submit(i+1)
                glBindTexture(target,quickTexture);glActiveTexture(GLenum(GL_TEXTURE0))
                continue
            }
            let uv=on("liveBlur") ? glass.capture(q.rect,w,h,scale,Int(ceilf(3*exp2f(style.w)/Float(scale)))):nil
            if uv==nil {style=V(style.x,0,0,0)}
            stream[i]=Quad(rect:q.rect,tint:q.tint,uv:uv ?? .zero,params:style,clip:q.clip)
        }
        submit(stream.count)
        if !planeChanges.isEmpty {
            glUniform4f(planeUniform,0,0,0,0)
            planeChanges.removeAll(keepingCapacity:true)
        }
        stream.removeAll(keepingCapacity:true)
        readCapture()
        present()
        finishPreview()
    }
}

// Keep the last submitted window primitives for dismissal. No framebuffer
// readback, saved pixels or extra draws of a closed app are needed.
private struct WindowLayer {
    let box:Box,zoomed:Bool,items:[Quad],dockID:String
    var motion:WindowMotion?
}
extension Renderer {
    private func compact(_ b:Box)->V {
        let dx=max(1,b.w/29),dy=max(1,b.h/29)
        return b.child(dx,dy+9,b.w-2*dx,b.h-2*dy).vector
    }
    private func dockTarget(_ id:String,_ b:Box)->V {
        let tile=previousDock[id] ?? Box(width/2-20,height-45,40,40)
        let w=Float(max(16,tile.w)),h=w*Float(b.h)/Float(max(1,b.w))
        return V(Float(tile.cx)-w/2,Float(tile.cy)-h/2,w,h)
    }
    private func transform(_ range:Range<Int>,_ box:Box,_ to:V,_ alpha:Float,within:Box?=nil) {
        let sx=to.z/Float(max(1,box.w)),sy=to.w/Float(max(1,box.h))
        let scale=V(sx,sy,sx,sy),delta=V(to.x-Float(box.x)*sx,to.y-Float(box.y)*sy,0,0)
        for i in range {
            let q=stream[i]
            var tint=q.tint,params=q.params
            tint.w*=alpha
            params.x*=min(sx,sy)
            let uv=params.y == -5 ? q.uv*V(sx,sy,min(sx,sy),sy):q.uv
            var bounds=q.clip*scale+delta
            if let within {
                let left=max(bounds.x,Float(within.x)),top=max(bounds.y,Float(within.y))
                bounds=V(left,top,min(bounds.x+bounds.z,Float(within.right))-left,min(bounds.y+bounds.w,Float(within.bottom))-top)
            }
            stream[i]=Quad(rect:q.rect*scale+delta,tint:tint,uv:uv,params:params,clip:bounds)
        }
    }
    /// Where a window flies when it leaves the screen, and where it comes back from.
    private func dockPlace(_ window:String,_ b:Box)->V {
        if previousDock["min:"+window] != nil {return dockTarget("min:"+window,b)}
        // The picture isn't there yet. It appears just before the Trash.
        return dockTarget(isMinimized(window) ? "trash":appID(window),b)
    }
    /// Reuse this frame’s window when possible. A miniature never registers input.
    func drawMiniature(_ id:String,_ place:Box) {
        guard let b=windowBox(id),b.w>0,b.h>0 else {return}
        let px=pointerX,py=pointerY,oldPage=page,oldLimit=maxScroll,oldDrawing=drawing
        let start=stream.count,buttons=hits.count
        let areas=(textAreas.count,pictureAreas.count,fileAreas.count,desktopAreas.count,dropAreas.count)
        if (showingOverview ? shownPlaces?[id] != nil:shownStack.contains(id)),let layer=layers[id] {
            stream.append(contentsOf:layer.items)
        } else {
            pointerX = -10000;pointerY = -10000;drawing=id
            let saved=clip
            clip=full
            drawWithNavigation(id)
            clip=saved
        }
        let part=min(Float(place.w)/Float(b.w),Float(place.h)/Float(b.h)),w=Float(b.w)*part,h=Float(b.h)*part
        transform(start..<stream.count,b,V(Float(place.cx)-w/2,Float(place.cy)-h/2,w,h),1,within:clip)
        hits.removeSubrange(buttons...)
        textAreas.removeSubrange(areas.0...);pictureAreas.removeSubrange(areas.1...);fileAreas.removeSubrange(areas.2...)
        desktopAreas.removeSubrange(areas.3...);dropAreas.removeSubrange(areas.4...)
        pointerX=px;pointerY=py;page=oldPage;maxScroll=oldLimit;drawing=oldDrawing
    }
    /// How much was drawn so far.
    var drawn:Int {stream.count}
    /// The solid boxes among what was drawn since `start`, without shadows, thin veils and whatever lies inside another box.
    /// So a window, the Dock or a menu tells its place by itself, also while it moves.
    func collectPanes(_ window:String,since start:Int,from smallest:Float) {
        var found=[(box:Box,radius:Int)]()
        let id=paneIDs.number(window)
        for q in stream[start...] {
            let kind=q.params.y
            guard q.rect.z>=smallest,q.rect.w>=smallest,q.params.x>=0,(kind>=0 || kind == -2),q.tint.w>=0.8 || kind==4 else {continue}
            let l=max(q.rect.x,q.clip.x),t=max(q.rect.y,q.clip.y)
            let r=min(q.rect.x+q.rect.z,q.clip.x+q.clip.z),b=min(q.rect.y+q.rect.w,q.clip.y+q.clip.w)
            guard r-l>=smallest,b-t>=smallest else {continue}
            let box=Box(Int(l.rounded()),Int(t.rounded()),Int((r-l).rounded()),Int((b-t).rounded()))
            // An icon is a picture with round corners of its own.
            let radius=kind==1 && q.params.x==0 ? min(box.w,box.h)*22/100:Int(q.params.x)
            if found.contains(where:{box.x>=$0.box.x-1 && box.y>=$0.box.y-1 && box.right<=$0.box.right+1 && box.bottom<=$0.box.bottom+1}) {continue}
            found.removeAll{$0.box.x>=box.x-1 && $0.box.y>=box.y-1 && $0.box.right<=box.right+1 && $0.box.bottom<=box.bottom+1}
            found.append((box,radius))
        }
        for f in found {paneBoxes.append(Pane(id:id,box:f.box,radius:f.radius))}
    }
    func rememberDock() {
        previousDock.removeAll(keepingCapacity:true)
        for (box,id) in dockItems {previousDock[id]=box}
    }
    /// All windows side by side. They are drawn live, as everywhere, and only their primitives are moved.
    func drawOverview() {
        let now=frame_time(),animate = on("windowTransitions") && !on("reduceMotion") && !on("lowPower")
        let ids=overviewWindows()+overviewOutside(),base=desktopWork.inset(34)
        let area=overlay=="overview" ? desktopStrip.windowArea(base):base
        let boxes=ids.map{windowBox($0) ?? outsideBox($0)}
        windowStack.layout(ids,boxes,desktopWork,now,animate)
        let depth=inWindowStack
        if depth {
            rect(full,0x060e21,0,on("reduceTransparency") ? 1:0.49)
            overviewPlaces=Array(zip(ids,boxes))
        } else {
            overviewPlaces=overviewGrid(ids,OverviewLayout(boxes,in:area).places,area)
        }
        let first=shownPlaces==nil
        if first {overviewBegan=now;overviewFrom=[:];departing.removeAll()}
        let px=pointerX,py=pointerY,oldPage=page
        // Nothing inside a small window reacts to the pointer.
        pointerX = -10000;pointerY = -10000
        var shown=[String:V]()
        let order=depth ? windowStack.planes.map{($0.id,$0.box)}:overviewPlaces
        for (index,item) in order.enumerated() {
            let id=item.0,b=windowBox(id) ?? outsideBox(id),plane=depth ? windowStack.planes[index]:nil
            let to=item.1.vector
            if let plane {
                planeChanges.append((stream.count,plane.projection,plane.tilt))
                shadow(plane.box,9)
                if plane.distance<0.5 {
                    rect(plane.box.inset(-4),0x3196ff,12)
                    rect(plane.box.inset(-2),0xc6e3ff,10)
                }
            }
            let start=stream.count
            drawing=id;maxScroll=0
            if isOutsideTile(id) {drawOutside(id,b)} else {drawWindow(id)}
            let begin=overviewFrom[id] ?? (stack.contains(id) || isOutsideTile(id) ? b.vector:dockTarget(appID(id),b))
            overviewFrom[id]=begin
            let original=Array(stream[start...])
            let v=WindowMotion(begin,to,at:overviewBegan,duration:animate && !depth ? 0.26:0,fadeFrom:stack.contains(id) || isOutsideTile(id) ? 1:0).sample(now)
            transform(start..<stream.count,b,v.bounds,v.alpha)
            if let plane {
                let shade=min(0.56,plane.distance*0.19)
                if shade>0 {rect(plane.box,0x040b1c,8,shade)}
                outline(plane.box,8,0xffffff,0.42)
            }
            shown[id]=v.bounds
            if !v.done {dirty()}
            if !isOutsideTile(id) {layers[id]=WindowLayer(box:b,zoomed:isTiled(id),items:original,dockID:appID(id),motion:nil)}
        }
        if depth {planeChanges.append((stream.count,.zero,.zero))}
        drawing="";pointerX=px;pointerY=py;page=oldPage;maxScroll=0
        textAreas.removeAll(keepingCapacity:true);pictureAreas.removeAll(keepingCapacity:true)
        fileAreas.removeAll(keepingCapacity:true);desktopAreas.removeAll(keepingCapacity:true);dropAreas.removeAll(keepingCapacity:true)
        if let previous=shownPlaces {
            for id in previous.keys where shown[id]==nil {layers[id]=nil;overviewFrom[id]=nil}
        }
        shownPlaces=shown
        previousStack=stack;previousStash=stashed
    }
    func drawWindows() {
        let now=frame_time()
        let animate = on("windowTransitions") && !on("reduceMotion") && !on("lowPower")
        if let shown=shownPlaces {
            for (id,place) in shown {
                if stack.contains(id),let b=windowBox(id) {layers[id]?.motion=WindowMotion(place,b.vector,at:now,duration:0.22)}
                else {layers[id]=nil}
            }
            shownPlaces=nil;overviewPlaces=[]
        }
        if !animate || motionScale != scale {
            departing.removeAll()
            layers.removeAll()
            motionScale=scale
        }
        for id in previousStack where !stack.contains(id) {
            guard var layer=layers.removeValue(forKey:id),animate else {continue}
            let minimized=stashed.contains(id) && !isHidden(id)
            let end=minimized ? dockPlace(id,layer.box):compact(layer.box)
            let current=layer.motion?.sample(now)
            layer.motion=WindowMotion(current?.bounds ?? layer.box.vector,end,at:now,
                                      duration:minimized ? 0.24:0.15,fadeFrom:current?.alpha ?? 1,fadeTo:0)
            departing.append((id,layer))
        }
        for id in shownStack {
            if id==tintedWindow,let b=windowBox(id) {
                paneBoxes.append(Pane(id:paneIDs.number(id),box:b,radius:8))
                continue
            }
            drawing=id
            maxScroll=0
            let start=stream.count,firstHit=hits.count
            drawWithNavigation(id);windowQuestion(id,from:firstHit)
            var moving:Box?
            defer {
                // A fading window still owns a slot. Otherwise its raise goes to the window below it.
                if let r=moving {paneBoxes.append(Pane(id:paneIDs.number(id),box:r,radius:isTiled(id) ? 0:Metric.windowRadius))}
                else {collectPanes(id,since:start,from:24)}
            }
            guard animate,let b=windowBox(id),b.w>0,b.h>0 else {continue}
            let zoomed=isTiled(id),old=layers[id]
            let bounds=b.vector
            var motion=old?.motion
            if old==nil {
                let reversing=departing.first{$0.0==id}?.1.motion?.sample(now)
                departing.removeAll{$0.0==id}
                let restore=previousStash.contains(id)
                let from=reversing?.bounds ?? (restore ? dockPlace(id,b):compact(b))
                motion=WindowMotion(from,bounds,at:now,duration:restore ? 0.25:0.18,
                                    fadeFrom:reversing?.alpha ?? (restore ? 0.15:0.35))
            } else if let old=old,old.zoomed != zoomed {
                let current=old.motion?.sample(now)
                motion=WindowMotion(current?.bounds ?? old.box.vector,bounds,at:now,duration:0.22,
                                    fadeFrom:current?.alpha ?? 1)
            } else if old?.box != b {motion=nil}
            let range=start..<stream.count
            let original=Array(stream[range])
            if let value=motion?.sample(now),!value.done {
                transform(range,b,value.bounds,value.alpha)
                // Never activate a button at its invisible final position.
                hits.removeSubrange(firstHit...)
                let r=value.bounds
                let visible=Box(Int(r.x),Int(r.y),Int(r.z),Int(r.w))
                moving=visible
                button(visible){}
                dirty()
            } else {motion=nil}
            layers[id]=WindowLayer(box:b,zoomed:zoomed,items:original,dockID:appID(id),motion:motion)
        }
        drawing=""
        departing.removeAll{$0.1.motion?.sample(now).done != false}
        for (_,layer) in departing {
            guard let value=layer.motion?.sample(now) else {continue}
            let start=stream.count
            stream+=layer.items
            transform(start..<stream.count,layer.box,value.bounds,value.alpha)
            if value.alpha>0.3 {
                let r=value.bounds
                // A closing animation is decoration and cannot take the next raise.
                paneBoxes.append(Pane(id:0,box:Box(Int(r.x),Int(r.y),Int(r.z),Int(r.w)),radius:8))
            }
            dirty()
        }
        previousStack=stack;previousStash=stashed
    }
}
