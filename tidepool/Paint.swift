import AppKit
import Foundation
extension NSColor {
    convenience init(_ hex:Int,_ alpha:CGFloat=1) {
        self.init(srgbRed:CGFloat(hex>>16&255)/255,green:CGFloat(hex>>8&255)/255,blue:CGFloat(hex&255)/255,alpha:alpha)
    }
}
@MainActor extension Lab {
    func paint(){
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        let w=bounds.width,h=bounds.height,v=canvas,u=v.width,x=u+18,wide:CGFloat=244
        let dark=NSApp._isDark
        let paper=NSColor(dark ? 0x1c222b:0xffffff),fog=NSColor(dark ? 0x2c3540:0xeff3f7)
        let ink=NSColor(dark ? 0xf6f8fc:0x162839),muted=NSColor(dark ? 0xb3bfce:0x566779)
        let blue=NSColor(0x0876ee),link=NSColor(dark ? 0x7ebdff:0x075fca),edge=NSColor(dark ? 0x3a4656:0xdce3eb)
        let mint=NSColor(0x62e4c8),white=NSColor(0xffffff),glass=NSColor(0x0e2337,0.81),strong=NSColor(dark ? 0x78e4ce:0x097961)
        let state=self.state,box=state.box
        hits=[]
        func rect(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat)->CGRect{CGRect(x:x,y:y,width:a,height:b)}
        func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor,_ width:CGFloat=220,_ bold:Bool=false,_ align:NSTextAlignment = .left){
            let font=NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular)
            c._text(text,font,color,x:x,baseline:y+font._drop,width:width,align:align)
        }
        func hit(_ r:CGRect,_ body:@escaping()->Void){hits.append((r,{_ in body()}))}
        func dot(_ a:CGFloat,_ b:CGFloat,_ radius:CGFloat,_ color:NSColor){c._fill(rect(a-radius,b-radius,radius*2,radius*2),color,radius:radius)}
        func line(_ a:CGFloat,_ b:CGFloat,_ width:CGFloat,_ height:CGFloat,_ color:NSColor){c._fill(rect(a,b,width,height),color,radius:min(width,height)/2)}
        func icon(_ name:String,_ a:CGFloat,_ b:CGFloat,_ side:CGFloat,_ color:NSColor){
            if name=="ruler" {
                let k=side/22
                func tick(_ points:[(CGFloat,CGFloat)]){c._line(points.map{CGPoint(x:a+($0.0+$0.1)*k*0.81,y:b+($0.1-$0.0)*k*0.66)},color,width:1.4,round:true)}
                tick([(-10,-4),(10,-4),(10,4),(-10,4),(-10,-4)])
                for i in -2...2 {let u=CGFloat(i*3);tick([(u,-4),(u,i%2==0 ? -0.5:-2)])}
            } else if name.hasPrefix("scene"),let i=Int(name.dropFirst(5)){symbol(i,a,b,color)}
            else if let img=NSImage(systemSymbolName:name,accessibilityDescription:name){
                img._draw(rect(a-side/2,b-side/2,side,side),[Double(color.redComponent),Double(color.greenComponent),Double(color.blueComponent),1])
            }
        }
        func tool(_ mark:String,_ caption:String,_ r:CGRect,_ tone:NSColor,_ fill:NSColor?=nil,_ size:CGFloat=19,_ action:@escaping()->Void){
            let hovered=self.hover.map(r.contains) ?? false
            if let bg=fill ?? (hovered ? NSColor(0x829ab3,0.17):nil){c._fill(r,bg,radius:9)}
            let y=caption.isEmpty ? r.midY:r.midY-7
            icon(mark,r.midX,y,size,tone)
            if !caption.isEmpty {label(caption,r.midX,r.midY+size/2+3,r.width<62 ? 10.5:11,tone,r.width-2,true,.center)}
            self.toolRects.append(r);hit(r,action)
        }
        let activeFill=NSColor(dark ? 0x223f60:0xe8f2ff)
        self.toolRects=[]
        func slider(_ title:String,_ value:String,_ y:CGFloat,_ fraction:Float,_ apply:@escaping(Float)->Void){
            label(title,x,y,13,ink,148,true)
            label(value,x+wide,y,13,link,105,true,.right)
            let loc=x+CGFloat(fraction)*wide
            line(x,y+18,wide,4,edge);line(x,y+18,loc-x,4,blue)
            dot(loc,y+20,7,blue);dot(loc,y+20,4.8,white)
            hits.append((rect(x-8,y+6,wide+16,29),{[weak self] p in
                self?.remember()
                let update:(CGPoint)->Void={q in apply(Float((q.x-x)/wide).limited(0,1))}
                self?.dragging=update;update(p)
            }))
        }
        func field(_ key:Field,_ y:CGFloat){
            let s=key.spec,n=state[key]
            slider(s.label,key.display(n),y,(n-s.low)/(s.high-s.low)){ [weak self] f in
                guard let self else{return}
                var r=self.state;r[key]=((s.low+f*(s.high-s.low))/s.step).rounded()*s.step
                r[key]=r[key].limited(s.low,s.high)
                if r != self.state {self.put(r,record:false)}
            }
        }
        func symbol(_ i:Int,_ a:CGFloat,_ b:CGFloat,_ col:NSColor){
            func path(_ points:[(CGFloat,CGFloat)],_ width:CGFloat=1.7){
                c._line(points.map{CGPoint(x:a+$0.0,y:b+$0.1)},col,width:width,round:true)
            }
            switch i{
            case 0:path([(-9,7),(8,7),(8,-4),(-9,7)]);dot(-2+a,b-5,3,col)
            case 1:dot(a,b,5,col);path([(-9,4),(-9,7),(-4,6),(6,0),(10,-5),(9,-7),(5,-7)],1.5)
            case 2:path([(-10,4),(9,4),(5,8),(-6,8),(-10,4)]);path([(-1,1),(-1,-9),(-8,1),(-1,1)]);path([(2,-6),(7,1),(2,1)])
            case 5:
                path([(-5,9),(5,9),(3,-2),(-3,-2),(-5,9)])
                path([(-3,-3),(-3,-7),(0,-10),(3,-7),(3,-3)])
                path([(-9,-7),(-6,-6)]);path([(6,-6),(9,-7)])
                path([(-3,3),(3,3)]);path([(-4,-2),(4,-2)])
            case 6:
                path([(0,-10),(-6,-2),(-3,-2),(-8,5),(8,5),(3,-2),(6,-2),(0,-10)]);path([(0,5),(0,10)])
            case 7:
                path([(-6,-5),(-8,-3),(-8,3),(-5,5),(5,5),(8,3),(8,-3),(6,-5),(-6,-5)])
                path([(0,-8),(0,-5)]);dot(a,b-9,1.6,col);dot(a-3,b,1.3,col);dot(a+3,b,1.3,col)
                path([(-4,9),(4,9)])
            case 3:path([(-5,1),(-1,-5),(8,-9),(6,0),(1,5),(-5,1)]);path([(-8,2),(-8,-2),(-3,-3)]);path([(1,8),(5,7),(5,1)]);path([(-7,7),(-4,4)]);dot(a+2,b-3,1.6,col)
            default:for (j,k) in [(-6,5),(6,-5),(-6,-6),(2,3),(9,7)]{dot(a+CGFloat(j),b+CGFloat(k),j==2 ? 3.6:2.4,col)}
            }
        }
        c._fill(bounds,paper)
        let tab=min(91,(w-508)/5.6),modeW=min(69,(w-545)/6.5),rightW:CGFloat=62
        for b in Box.allCases {
            let a=rect(10+CGFloat(b.rawValue)*tab,5,tab-4,47)
            let active=b==box
            tool("scene"+String(b.rawValue),b.title,a,active ? link:ink,active ? activeFill:nil,21){
                if box != b{self.put(state.switching(to:b))};self.panel=0
            }
        }
        let viewStart=(10+tab*5+w-3*rightW-10-modeW*5)/2
        line((viewStart+10+tab*5)/2,13,1,31,edge)
        for (i,title) in ["3D","2D","Top","Follow","Ruler"].enumerated(){
            let active=measure ? i==4:state.lens.view==i
            let a=rect(viewStart+CGFloat(i)*modeW,5,modeW-3,47)
            tool(["cube","grid","square.3.layers.3d","scope","ruler"][i],title,a,active ? link:muted,active ? activeFill:nil,20){
                if i==4 {self.ruler()}else{self.homeView(i)}
            }
        }
        let right=w-3*rightW-10
        line((right+viewStart+modeW*5)/2,13,1,31,edge)
        tool("square.and.arrow.down","Save",rect(right,5,rightW,47),ink,nil,20){self.saveAs()}
        tool("rectangle.stack","Library",rect(right+rightW,5,rightW,47),panel==2 ? link:ink,panel==2 ? activeFill:nil,20){self.panel=self.panel==2 ? 0:2;self.offset=0}
        tool("questionmark.circle","Guide",rect(right+rightW*2,5,rightW,47),panel==3 ? link:ink,panel==3 ? activeFill:nil,20){self.panel=self.panel==3 ? 0:3}
        line(0,55,w,1,edge)
        if let coast {
            coastDraw(coast,run.frame(state,time),c._handle,0,Int32(v.minY),Int32(u),Int32(v.height))
            func screen(_ a:Float,_ b:Float)->CGPoint{
                let q=projectXY(coast,a,b);return CGPoint(x:CGFloat(q.x),y:CGFloat(q.y)+v.minY)
            }
            if box == .ramps && state.path && state.lens.view != 3 {
                let p=screen(state.range/2,state.height)
                if p.x>56 && p.x<u-56 && p.y>v.minY+44 && p.y<v.maxY-15 {
                    c._fill(rect(p.x-48,p.y-38,96,25),glass,radius:7)
                    label("Peak  "+state.height.digits(2)+" m",p.x,p.y-26,12,white,90,true,.center)
                    dot(p.x,p.y,4.5,mint)
                }
            }
            if state.lens.view==1 && box == .ramps && state.path {
                for j in stride(from:0,through:Int(max(state.range,state[.target]))+1,by:5){
                    let p=screen(Float(j),0)
                    if p.x>30 && p.x<u-30 && p.y<v.maxY-70 && p.y>v.minY+30 && (j==0 || abs(screen(Float(j),0).x-screen(Float(j-5),0).x)>42) {
                        c._fill(rect(p.x-20,p.y+10,40,20),glass,radius:5)
                        label("\(j) m",p.x,p.y+20,11,white,38,true,.center)
                    }
                }
            }
            if let (a,b)=self.line,measure {
                let scale=hypot(screen(1,0).x-screen(0,0).x,screen(1,0).y-screen(0,0).y)
                c._line([a,b],NSColor(0xffd54a),width:2,round:true)
                dot(a.x,a.y,5,white);dot(b.x,b.y,5,white)
                let px=max(55,min(u-55,(a.x+b.x)/2)),py=max(v.minY+65,min(v.maxY-25,(a.y+b.y)/2-22))
                c._fill(rect(px-50,py-14,100,28),glass,radius:8)
                let distance=Float(hypot(a.x-b.x,a.y-b.y)/max(0.001,scale))
                label(box == .astronomy ? (distance*1592.75).digits(0)+" km":distance.digits(2)+" m",px,py,13,white,96,true,.center)
            }
        }else{label("Unable to open OpenGL. See the app log.",22,120,16,ink,u-30)}
        let cy=v.maxY-63
        c._fill(rect(14,cy,159,49),glass,radius:12)
        tool("minus.magnifyingglass","Out",rect(17,cy+2,51,45),white,nil,18){self.state.lens.dolly(1.17);self.line=nil}
        tool("plus.magnifyingglass","In",rect(68,cy+2,51,45),white,nil,18){self.state.lens.dolly(0.85);self.line=nil}
        tool("house","Home",rect(119,cy+2,51,45),white,nil,18){self.homeView(0)}
        if measure {
            c._fill(rect(15,v.minY+14,221,29),glass,radius:8)
            label("Drag between points to measure",26,v.minY+28,12,white,205,true)
        }
        if box != .astronomy {
            if state.lens.view != 1 {
                if state.ultra {
                    tool("cloud.sun","Sky & Wind",rect(u-353,cy,86,49),white,glass,20){self.panel=self.panel==6 ? 0:6}
                }
                let q=rect(u-259,cy,172,49)
                c._fill(q,glass,radius:11)
                for (i,name) in ["Classic","Ultra Real"].enumerated(){
                    let active=state.ultra == (i==1)
                    let a=rect(q.minX+4+CGFloat(i)*82,cy+5,82,39)
                    if active{c._fill(a,NSColor(0xe6f2ff),radius:8)}
                    label(name,a.midX,a.midY,12,active ? NSColor(0x075fca):white,80,true,.center)
                    hit(a){self.quality(i==1)}
                }
            }
            tool(state.sunset ? "sun.max":"sun.and.horizon",state.sunset ? "Day":"Sunset",rect(u-78,cy,64,49),white,glass,20){self.submit(state.sunset ? "daylight":"sunset")}
        }
        line(u,56,1,v.height,edge)
        for (i,title) in ["Controls","Assets","Camera"].enumerated(){
            let index=[0,1,4][i]
            let selected=panel==index
            let a=rect(u+9+87*CGFloat(i),62,85,46)
            tool(["slider.horizontal.3","square.grid.2x2","camera"][i],title,a,selected ? link:muted,selected ? activeFill:nil,19){self.panel=index}
        }
        line(u+1,114,279,1,edge)
        let bottom=v.maxY,compact=v.height<480
        let spacing=min(59,(v.height-262)/4)
        switch panel {
        case 0:
            label(box.heading,x,141,17,ink,wide,true)
            for (i,k) in box.tools.enumerated(){field(k,176+CGFloat(i)*spacing)}
            let y=176+CGFloat(box.tools.count)*spacing+1
            var metrics:[(String,String)]=[]
            switch box{
            case .ramps:
                tool("sparkles","Design",rect(u+9,bottom-56,69,49),link,nil,20){self.submit("design ramp")}
                tool("chart.xyaxis.line","Copy plot",rect(u+78,bottom-56,67,49),ink,nil,20){self.copyCurve()}
                metrics=[("Predicted range",state.range.digits(2)+" m")]
                if let f=run.flight {
                    let landed=time>=run.feed+landing(f)
                    metrics.append((landed ? (hitDeck(f)==1 ? "Deck hit":"Water entry"):"PhysX impact",landed ? sampleAt(f,landing(f)).x.digits(2)+" m":"—"))
                }
            case .astronomy:
                label("Circular orbit  ·  Earth radius fixed",x,y+5,12,muted,wide)
                metrics=[("Orbital speed",state.orbitalSpeed.digits(2)+" km/s"),("Period",(state.period/60).digits(1)+" min"),("Time elapsed",(time*state[.warp]/60).digits(1)+" min")]
            case .nautical:
                label("Wind and current along the channel",x,y+6,12,muted,wide)
                metrics=[("Boat speed",state.sailingSpeed.digits(2)+" m/s"),("Displacement",state.position(time).x.digits(2)+" m")]
            case .aerospace:
                label("Vertical burn  ·  Constant mass, no drag",x,y+6,12,muted,wide)
                metrics=[("Peak altitude",state.rocketPeak.digits(1)+" m"),("Altitude",state.position(time).y.digits(2)+" m"),("Velocity",state.position(time).vy.digits(2)+" m/s")]
            case .particles:
                label("Ballistic spray  ·  GPU vertex shader",x,y+6,12,muted,wide)
                metrics=[("Particle budget",String(Int(state[.particles]))),("Elapsed",time.digits(2)+" s")]
            }
            for (i,item) in metrics.enumerated(){
                let ay=y+(box == .ramps ? 11:36)+CGFloat(i)*24
                label(item.0,x,ay,13,muted,139);label(item.1,x+wide,ay,14,strong,107,true,.right)
            }
            line(x,bottom-61,wide,1,edge)
            let start=box == .ramps ? u+149:u+57
            tool("arrow.uturn.left","Undo",rect(start,bottom-56,60,49),muted,nil,18){self.undo()}
            tool("arrow.counterclockwise","Reset",rect(start+(box == .ramps ? 60:102),bottom-56,60,49),muted,nil,18){self.put(state.switching(to:box))}
        case 1:
            label("Add an object",x,138,16,ink,wide,true)
            let marks=["scene7","scene5","scene2","rocket","dot.radiowaves.left.right","scene6","globe","moon.stars"]
            for a in Asset.allCases {
                let r=rect(u+5+CGFloat(a.rawValue%4)*67,157+CGFloat(a.rawValue/4)*60,66,56)
                tool(marks[a.rawValue],a.name,r,ink,nil,23){self.add(a)}
            }
            line(x,282,wide,1,edge)
            if state.assets.isEmpty {
                label("Add a model, then adjust its position",x,325,12,muted,wide)
                label("and size. Save the scene to reuse it.",x,345,12,muted,wide)
            }else{
                let j=chosen,o=state.assets[j]
                label("\(j+1)/\(state.assets.count)   "+o.asset.name,x,313,14,ink,149,true)
                for (n,i) in ["chevron.left","chevron.right","trash"].enumerated(){
                    tool(i,"",rect(x+149+CGFloat(n)*33,297,29,31),n==2 ? NSColor(0xd44338):ink,nil,15){
                        if n==2 {var r=state;r.assets.remove(at:j);self.put(r,rewind:false)}
                        else{self.chosen=(j+state.assets.count+(n==0 ? -1:1))%state.assets.count}
                    }
                }
                for (n,p) in [\Instance.x,\.y,\.z,\.scale].enumerated(){
                    let lo:Float=n==3 ? 0.1:-20,hi:Float=n==3 ? 4:20
                    slider(["X","Y","Z","Size"][n],o[keyPath:p].digits(),337+CGFloat(n)*(compact ? 37:46),((o[keyPath:p]-lo)/(hi-lo)).limited(0,1)){[weak self] f in
                        guard let self,self.state.assets.indices.contains(j) else{return}
                        var r=self.state;r.assets[j][keyPath:p]=lo+f*(hi-lo)
                        self.put(r,rewind:false,record:false)
                    }
                }
            }
        case 2:
            label("Scene library",x,140,17,ink,158,true)

            let count=max(1,Int((bottom-209)/48)),start=min(offset,max(0,items.count-count))
            for (i,pair) in items.dropFirst(start).prefix(count).enumerated(){
                let y=163+48*CGFloat(i),r=rect(x,y,wide,43)
                c._fill(r,fog,radius:8);symbol(pair.1.box.rawValue,x+20,y+21,link)
                label(pair.0,x+43,y+14,13,ink,pair.1.assets.isEmpty || start+i<5 ? 193:129,true)
                label(pair.1.box.title+"  ·  "+(start+i<5 ? "Example":"Saved"),x+43,y+30,11,muted,193)
                hit(r){self.put(pair.1);self.panel=0;self.message(pair.0)}
                if start+i>=5 && !pair.1.assets.isEmpty{
                    tool("plus.square.on.square","Kit",rect(x+184,y+1,52,41),link,nil,16){self.importGroup(pair.0)}
                }
            }
            label("Open a scene or add its kit here",x,bottom-22,12,muted,wide)
        case 3:
            label("Quick guide",x,139,17,ink,155,true)
            tool("info.circle","About",rect(x+187,118,57,41),link,nil,16){self.about()}
            for (i,n) in ["Combine commands with “and”.","Land 12 m away and launch","Ultra Real  ·  Classic     U","Forest trail  ·  Lighthouse cove","Save as bay  ·  Open bay","Controls","Space   Play / pause     .   Step","0–3   Camera       R   Ruler","Shift + drag   Pan     WASD   Pan","Option + drag   Roll","Shift + scroll   Field of view","⌘Z   Undo world change","⌘S   Save a scene"].enumerated(){
                label(n,x,172+CGFloat(i)*min(26,(v.height-136)/13),12,i==5 ? ink:muted,wide,i==5)
            }
        case 6:
            label("Sky & Wind",x,138,17,ink,wide,true)
            slider("Time of day",state.hourLabel,175,state.hour/24){[weak self] t in
                guard let self else{return}
                self.state.cycle=false;self.state.hour=min(23.99,t*24);self.updateWeather()
            }
            slider("Wind speed",Field.wind.display(state[.wind]),224,state[.wind]/16){[weak self] t in
                guard let self else{return}
                var r=self.state;r[.wind]=t*16
                self.put(r,rewind:box == .nautical,record:false)
            }
            for (i,key) in [\Recipe.clouds,\.cycle,\.breeze].enumerated(){
                let y=270+CGFloat(i)*42,on=state[keyPath:key]
                label(["Cloud motion","Day cycle","Branch motion"][i],x,y+14,13,ink,177,true)
                c._fill(rect(x+201,y+3,43,23),on ? blue:muted,radius:12)
                dot(x+(on ? 232:213),y+14.5,9,white)
                hit(rect(x,y,wide,34)){
                    var r=self.state;r[keyPath:key].toggle()
                    self.put(r,rewind:false)
                }
            }
            label("One full day takes 3 min 20 sec.",x,411,12,muted,wide)
            label("The sky runs independently of Play.",x,432,12,muted,wide)
            tool("arrow.counterclockwise","Noon",rect(x+81,bottom-51,82,45),link){self.submit("noon and freeze time")}
        case 5:
            symbol(2,x+wide/2,151,link)
            label("Tidepool",x+wide/2,187,22,ink,wide,true,.center)
            label("Version 1.1.0  ·  Build 2",x+wide/2,217,13,muted,wide,false,.center)
            label("User 0101 + Codex",x+wide/2,240,13,ink,wide,true,.center)
            line(x,269,wide,1,edge)
            for (i,text) in ["NVIDIA PhysX 5.9.1  ·  OpenGL",device,"Art by Poly Haven and Strebe / NASA","See Credits.txt in Resources."].enumerated(){
                label(text,x+wide/2,298+CGFloat(i)*26,12,muted,wide,false,.center)
            }
            tool("chevron.left","Guide",rect(x+79,bottom-61,86,46),link){self.panel=3}
        default:
            label("Lens & motion",x,139,17,ink,wide,true)
            let limits:[(String,WritableKeyPath<Lens,Float>,Float,Float)]=[("Yaw",\.yaw,-180,180),("Pitch",\.pitch,-86,89),("Roll",\.roll,-180,180),("Field of view",\.fov,18,85),("Zoom",\.zoom,0.09,5)]
            for (i,(name,p,lo,hi)) in limits.enumerated(){
                let n=state.lens[keyPath:p]
                slider(name,i==4 ? (1/n).digits(2)+"×":n.digits(0)+"°",169+CGFloat(i)*min(59,(v.height-192)/5),((n-lo)/(hi-lo)).limited(0,1)){[weak self] f in
                    guard let self else{return}
                    if self.state.lens.view==1 || self.state.lens.view==2 {self.homeView(0)}
                    self.state.lens[keyPath:p]=lo+f*(hi-lo)
                }
            }
            tool("arrow.counterclockwise","Reset lens",rect(x+75,bottom-56,94,46),link){self.homeView(0)}
        }
        line(0,bottom,w,1,edge)
        let by=bottom+12
        let row=bottom+5
        tool(playing ? "pause.fill":"play.fill",playing ? "Pause":time>0 && time<run.duration ? "Resume":box.action,rect(13,row,80,46),white,blue,18){self.toggle()}
        tool("backward.end.fill","Rewind",rect(103,row,56,46),muted,nil,16){self.pause();self.time=0}
        tool("forward.end.fill","Step",rect(162,row,48,46),muted,nil,16){self.step()}
        let sx:CGFloat=228,len=u-384,f=CGFloat(time/run.duration)
        line(sx,by+15,len,4,edge);line(sx,by+15,f*len,4,blue);dot(sx+f*len,by+17,6,blue)
        hits.append((rect(sx-7,by,len+14,33),{ [weak self] p in
            self?.pause()
            let seek:(CGPoint)->Void={ [weak self] q in guard let self else{return};self.time=Float((q.x-sx)/len).limited(0,1)*self.run.duration }
            self?.dragging=seek;seek(p)
        }))
        label(time.digits(2)+" / "+run.duration.digits(2)+" s",u-135,by+17,12,muted,130,true)
        line(u,by+2,1,28,edge)
        let fields=(box == .ramps || box == .nautical) ? 3:2
        let controlWidth=264/CGFloat(fields)
        tool("speedometer",state.slow ? "¼ speed":"1× speed",rect(u+8,row,controlWidth,46),state.slow ? link:muted,nil,19){self.state.slow.toggle()}
        if [.ramps,.astronomy,.nautical].contains(box) {
            tool("point.topleft.down.curvedto.point.bottomright.up","Path",rect(u+8+controlWidth,row,controlWidth,46),state.path ? link:muted,nil,18){self.state.path.toggle()}
        }
        let end=rect(w-controlWidth-8,row,controlWidth,46)
        if [.ramps,.aerospace,.particles].contains(box) {
            let count=Int(state[.particles])
            let particles=count>=10000 ? (Float(count)/1000).digits(count%1000==0 ? 0:1)+"k":String(count)
            tool("scene4",particles+" particles",end,muted,nil,17){
                let options:[Float]=[0,512,4096,16384,50000,100000]
                self.submit("particles "+String(Int(options.first{$0>state[.particles]} ?? 0)))
            }
        }else if box == .nautical {tool("cloud.rain","Rain",end,state.rain ? link:muted){self.submit(state.rain ? "rain off":"rain")}}
        line(0,h-92,w,1,edge)
        icon("sparkles",29,h-65,21,link)
        tool("paperplane.fill","Apply",rect(w-75,h-88,62,44),link,nil,18){self.submit(self.prompt.stringValue)}
        if !notice.isEmpty {
            label(notice,49,h-24,12,warning ? NSColor(0xe1533c):strong,w-160,true)
            tool("lightbulb","Examples",rect(w-84,h-42,76,40),muted,nil,16){self.message("")}
        }else{
            var a:CGFloat=48
            for n in box.examples {
                let width=CGFloat(n.count)*6.75+10
                if a+width>w-12{break}
                label(n,a,h-24,12,link,width,true)
                hit(rect(a,h-39,width,29)){self.submit(n)}
                a+=width+12
            }
        }
    }
}
