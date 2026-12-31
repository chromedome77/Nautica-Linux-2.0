"""Ready-made controls for front panels. Each one brings its shape, what moves, and how it behaves; `Controls.swift` runs them without further code.
A Panel works in the coordinates of the picture that was measured: x to the right, y DOWN, in pixels. z is the distance in front of the plate.
    d=Device(NODES,scale); p=Panel(d,x=223.5,bottom=1008)      # which x is the middle, which y the ground
    p.knob("bass",36,867,18,value=.5); p.switch("hue",160,387,11,18,positions=2)
    d.write(...,controls=p.controls,materials=MATERIALS|{...}|p.materials)
    q=p.face(right,451); q.cover(4,0,300,456,q.slots(80,60,270,90))          # the same parts on another side
On a side x is the distance behind the plate; on top y is; on the back x stays the picture's. y stays the height.
Every moving part has to be in the device's list of nodes under the name given here."""
from parts import *
import copy
# Dark parts are metal: plastic would mirror the room and turn grey behind glass.
MATERIALS=dict(plate=m("#eadcc7",.5,grain=.014,size=.5,finish=1),case=m("#dccfba",.52,grain=.02,size=.5,finish=1),cover=m("#c2b49d",.56,grain=.035,size=.42,finish=1),lid=m("#c2b49d",.56,grain=.035,size=.42,finish=1),washer=m("#6f695f",.35,1),white=m("#e6e0d4",.5),groove=m("#4a4238",.7),black=m("#15130f",.6,.8),well=m("#13110e",.9,.93),lining=m("#6e675a",.7),door=m("#bdb19f",.5,grain=.014,size=.5,finish=1),bezel=m("#3a3732",.32,.5,.1,.5,4),
 face=m("#d2c8b8",.27,1,.35,.5,2),side=m("#1d1a17",.4,.75),mark=m("#2b2721",.6),screw=m("#8f887c",.3,1,.3,.3,2),slot=m("#1c1a17",.6,.7),key=m("#aea695",.34,.7,.08,.6,4),symbol=m("#2a2218",.8,.6),red=m("#cc2f08",.45),
 thumb=m("#8b867b",.32,.6,.06,.5,4),glass=m("#1a1a1a",.04,alpha=0),scale=m("#e8d9bd",.5,glow=.55),hot=m("#d8402c",.5,glow=.5),needle=m("#efe3cc",.5,glow=.45),amber=m("#f08a34",.5,glow=.85),
 tape=m("#4d3a2d",.34,.25,.9,.5,9),shell=m("#2a2620",.34,.75),smoke=m("#2a2823",.12,.6,alpha=.3),hub=m("#d8d1c2",.42),paper=m("#a39a87",.6,grain=.01,size=.5,finish=1),steel=m("#a8a296",.25,1,.3,.4,2),display=m("#f0952f",.5,36,1,1,10,1.05),pilot=m("#2b2824",.3))
INK="#2e2a24"
class Panel:
    def __init__(p,d,x=0,bottom=0,z=0): p.d,p.x,p.bottom,p.z,p.controls,p.materials,p.lamps=d,x,bottom,z,{},{},{}; p.axis,p.level=front,0; p.base,p.units="body",[]
    def unit(p,name,y0,y1): p.base=name; p.d.node(name,parent=0); p.units.append(dict(name=name,bottom=(p.bottom-y1)*p.d.k,height=(y1-y0)*p.d.k)) # what follows belongs to a section that can be taken off: `Rack` in Controls.swift. y0 to y1 with its feet
    def own(p,node): return p.base if node=="body" else node
    def node(p,name,**q): p.d.node(name,**({"parent":p.base}|q))
    def face(p,axis,level): q=copy.copy(p); q.axis,q.level=axis,level; return q # level: where that side lies; x of the picture for left and right, y for the top, distance behind the plate for the back
    def at(p,x,y): return {front:(x-p.x,p.bottom-y),right:(x,p.bottom-y),left:(-x,p.bottom-y),up:(x-p.x,y),back:(p.x-x,p.bottom-y)}[p.axis] # in the plane of the side, as seen from outside
    def out(p,a,b,z): l=p.level; return {front:(a,b,p.z+z),right:(l-p.x+z,b,p.z-a),left:(l-p.x-z,b,p.z+a),up:(a,p.bottom-l+z,p.z-b),back:(-a,b,p.z-l-z)}[p.axis] # from there into the room
    def pt(p,x,y,z=0): return [*p.at(x,y),p.z+z]
    # --- plain shapes
    def slab(p,mat,x0,y0,x1,y1,z,depth,r=0,bevel=0,node="body",part=""): p.d.s(p.own(node),PLATE,mat,p.axis,*p.out(*p.at((x0+x1)/2,(y0+y1)/2),z),abs(x1-x0),abs(y1-y0),depth,r,bevel,part=part)
    def frame(p,mat,x0,y0,x1,y1,z,depth,wall,r=0,bevel=0,node="body",part=""): # wall: one width, or left, top, right, bottom
        l,t,g,b=(wall,)*4 if isinstance(wall,(int,float)) else wall; p.d.s(p.own(node),FRAME,mat,p.axis,*p.out(*p.at((x0+x1)/2,(y0+y1)/2),z),x1-x0,y1-y0,depth,r,bevel,(l-g)/2,(b-t)/2,x1-x0-l-g,y1-y0-t-b,max(.01,r-min(l,t,g,b)),part=part)
    def disc(p,mat,x,y,r,z,depth,inner=0,bevel=0,node="body",part=""): p.d.s(p.own(node),TURNED,mat,p.axis,*p.out(*p.at(x,y),z),2*r,2*r,depth,0,bevel,inner,part=part)
    def cut(p,mat,z,depth,outline,*holes,bevel=0,node="body",part=""): # outlines as (x,y,radius) in the picture
        f=lambda l:[(*p.at(x,y),r) for x,y,r in l]; X,Y,Z=p.out(0,0,z); p.d.sheet(p.own(node),mat,Z,depth,f(outline),*map(f,holes),bevel=bevel,x=X,y=Y,axis=p.axis,part=part)
    def text(p,s,x,y,cap,w=0,z=0,**q): q["node"]=p.own(q.get("node","body")); X,Y,Z=p.out(*p.at(x,y),z); q.setdefault("themed",q["node"]==p.base and not q.get("glow")); p.d.t(s,X,Y,cap,w or max(12,len(s)*cap*1.15),z=Z,axis=p.axis,**({"color":INK}|q)) # cap: height of a capital
    # --- panel furniture
    def screw(p,x,y,r=5.5,z=0): p.disc("slot",x,y,r+.7,z,.3); p.disc("screw",x,y,r,z+.2,2,0,1); p.cut("slot",z+2.0,.3,[(x+r*.46*math.cos(math.radians(60*k+15)),y+r*.46*math.sin(math.radians(60*k+15)),0) for k in range(6)])
    def plate(p,x0,y0,x1,y1,*openings,depth=8,screws=(),mat="plate"): p.cut(mat,-depth,depth,[(x0,y0,2),(x1,y0,2),(x1,y1,2),(x0,y1,2)],*[box((a+c)/2,(b+e)/2,c-a,e-b,2) for a,b,c,e in openings],bevel=.9); [p.screw(*s) for s in screws]
    def cabinet(p,x0,y0,x1,y1,depth=300,hollow=62,mat="case"): p.slab(mat,x0,y0,x1,y1,-depth,depth-hollow,3); p.frame(mat,x0,y0,x1,y1,-hollow,hollow-8,6,3)
    def slots(p,x0,y0,x1,y1,pitch=10,wide=4.4): n=int((x1-x0+pitch-wide)//pitch); a=(x0+x1-(n-1)*pitch)/2; return [box(a+k*pitch,(y0+y1)/2,wide,y1-y0,wide*.49) for k in range(n)] # holes for `cover`
    def cover(p,x0,y0,x1,y1,slots=(),screws=(),thick=2.6,mat="cover",r=2): # bent sheet metal over a side; one sees through the slots into the dark
        p.slab("well",x0+2,y0+2,x1-2,y1-2,0,.3); p.cut(mat,.3,thick-.3,[(x0,y0,r),(x1,y0,r),(x1,y1,r),(x0,y1,r)],*slots,bevel=.8)
        for x,y in screws: p.disc("washer",x,y,6.4,thick,.7,0,.4); p.screw(x,y,4.4,thick+.5)
    def socket(p,x,y,color="red"): p.disc("steel",x,y,7.4,0,1.6,0,.5); p.disc(color,x,y,5.6,1.6,5,2.6,.5); p.disc("black",x,y,2.6,1.6,1) # round audio connector
    def post(p,x,y,color="red"): p.disc("black",x,y,9,0,2,0,.5); p.disc("steel",x,y,3,2,15,0,.6); p.disc(color,x,y,7,4,9,3,1.2) # screw terminal for a loudspeaker
    def foot(p,x,y,r=15,h=8): p.disc("black",x,y,r,0,h,0,1.5)
    def jack(p,x,y,r=8.5): p.disc("black",x,y,r,0,.8); p.disc("steel",x,y,r*.86,.4,2.2,r*.62,.8); p.disc("black",x,y,r*.62,.4,.5)
    def lamp(p,name,x,y,r=3.4,color="#e0301a",z=0): # lit from Swift by its name
        n=p.lamps.setdefault(name,48+len(p.lamps)); assert n<62; q="lamp "+name; p.materials[q]=m(color,.3,size=n,finish=11,glow=1.25); p.disc("slot",x,y,r+1.1,z,.4); p.disc(q,x,y,r,z+.2,1.8,0,1.4,part="")
    # --- things to turn, slide and press
    def knob(p,name,x,y,r,value=.5,depth=22,ticks=0,reach=140): # pointer straight up at the middle
        p.disc("black",x,y,r+1,0,1); p.disc("side",x,y,r,1,depth-2,0,1.6,name,name); p.disc("face",x,y,r*.88,depth-1.2,1.6,0,.9,name,name); p.slab("mark",x-r*.035-.3,y-r*.8,x+r*.035+.3,y-r*.42,depth+.35,.3,.3,0,name,name)
        for k in range(ticks): a=math.radians(90+reach-2*reach*k/(ticks-1)); p.disc("mark",x+(r+6)*math.cos(a),y-(r+6)*math.sin(a),.9,0,.3)
        p.node(name,pivot=p.pt(x,y),axis=[0,0,1],range=[reach,-reach]); p.controls[name]=dict(kind="knob",value=value)
    def switch(p,name,x,y,w,h,positions=2,thumb=.46,value=0,across=False): # slides from the top down, or from the left to the right
        p.slab("black",x-w/2,y-h/2,x+w/2,y+h/2,-.2,.8,1); s=(w if across else h); t=s*thumb; go=s-t-1.6; a=(x-w/2+.8,y-h/2+1,x-w/2+.8+t,y+h/2-1) if across else (x-w/2+1,y-h/2+.8,x+w/2-1,y-h/2+.8+t)
        p.slab("thumb",*a,.4,5,1,1.2,name,name); p.slab("black",x-w/2,y-h/2,x+w/2,y+h/2,-.3,.2,1,0,"body",name)
        p.node(name,travel=[go if across else 0,0 if across else -go,0]); p.controls[name]=dict(kind="switch",positions=positions,value=value)
    SYMBOLS=dict(record=lambda x,y,s:[circle(x,y,s*.9)],play=lambda x,y,s:[[(x-s*.8,y-s,0),(x+s,y,0),(x-s*.8,y+s,0)]],stop=lambda x,y,s:[box(x,y,1.8*s,1.8*s)],pause=lambda x,y,s:[box(x-s*.5,y,s*.55,2*s),box(x+s*.5,y,s*.55,2*s)],
        previous=lambda x,y,s:[[(x+d*s,y-s*.85,0),(x+(d-1.5)*s,y,0),(x+d*s,y+s*.85,0)] for d in(0,1.5)],next=lambda x,y,s:[[(x-d*s,y-s*.85,0),(x-(d-1.5)*s,y,0),(x-d*s,y+s*.85,0)] for d in(0,1.5)])
    def key(p,name,x0,y0,x1,y1,symbol="",depth=20,press=8,size=4.6): # name one of play, stop, previous, next, standby and it works by itself
        w=y1-y0; p.slab("key",x0,y0,x1,y1,-6,depth+6,1.4,1.3,name,name); p.slab("key",x0+.4,y1-w*.17,x1-.4,y1-.4,depth,1.6,1,.8,name,name)
        for o in (p.SYMBOLS[symbol]((x0+x1)/2,y0+w*.45,size) if symbol else ()): p.cut("red" if symbol=="record" else "symbol",depth,.4,o,node=name,part=name)
        p.node(name,press=press)
    def button(p,name,x,y,r,depth=9,press=4): p.disc("black",x,y,r,0,1.4,0,.5); p.disc("plate",x,y,r*.86,.5,depth,0,1.6,name,name); p.node(name,press=press)
    # --- things to read
    def window(p,x0,y0,x1,y1,wall=4.5,deep=26,glass=2,part="",node="body"): # frame, dark box behind it and a pane. Leave an opening of the same size in the plate
        p.frame("bezel",x0,y0,x1,y1,-deep,deep+3,wall,3.5,1.4); p.slab("well",x0+wall*.6,y0+wall*.6,x1-wall*.6,y1-wall*.6,-deep-1,1.5); p.slab("glass",x0+wall-.2,y0+wall-.2,x1-wall+.2,y1-wall+.2,glass-1.2,.8,1,part=part)
    def spectrum(p,x0,y0,x1,y1,z=-22,columns=36): # bars from the bottom edge up, 40 rows of lamps; lights 0 to columns-1
        p.materials["display"]=MATERIALS["display"]|dict(metal=columns,size=(x1-x0)/columns*p.d.k,grain=(y1-y0)/40*p.d.k); p.slab("display",x0-3,y0-3,x1+3,y1+3,z,1)
    def meter(p,name,x,y,r,marks,z=-22,swing=35,label="",cap=4.2): # x,y the middle of the arc, r its radius. marks: (share of the way, text, hot)
        cx,cy=x,y+r; q=lambda s,R:(cx+R*math.sin(math.radians((2*s-1)*swing)),cy-R*math.cos(math.radians((2*s-1)*swing))); hot=next((s for s,_,h in marks if h),1)
        def line(a,b,w,mat): dx,dy=b[0]-a[0],b[1]-a[1]; n=math.hypot(dx,dy); u,v=-dy/n*w/2,dx/n*w/2; p.cut(mat,z,.5,[(a[0]+u,a[1]+v,0),(b[0]+u,b[1]+v,0),(b[0]-u,b[1]-v,0),(a[0]-u,a[1]-v,0)])
        N=28
        for k in range(N): line(q(k/N,r),q((k+1.06)/N,r),1,"hot" if (k+.5)/N>hot else "scale")
        for (s,t,h),(e,*_) in zip(marks,marks[1:]+[marks[-1]]):
            line(q(s,r),q(s,r+7),1,"hot" if h else "scale"); p.text(t,*q(s,r+12.5),cap,16,z=z,color="#ff6a50" if h else "#efe0c4",glow=.35)
            for k in range(1,5 if e>s else 1): line(q(s+(e-s)*k/5,r),q(s+(e-s)*k/5,r+4.5),.7,"hot" if s>=hot else "scale")
        if label: p.text(label,cx,y+21,cap*1.2,40,z=z,color="#efe0c4",glow=.35)
        p.slab("needle",cx-.55,cy-r-3,cx+.55,cy,z+5,.6,.3,0,name); p.node(name,pivot=p.pt(cx,cy),axis=[0,0,1],range=[swing,-swing]); p.controls[name]=dict(kind="meter",value=0,marks=[[s,float(t.replace("−","-"))] for s,t,_ in marks])
    def pointer(p,name,x0,x1,y0,y1,z=-14,mat="amber"): # a line that wanders along a dial
        p.slab(mat,x0-.7,y0,x0+.7,y1,z,.7,.3,0,name); p.node(name,travel=[x1-x0,0,0]); p.controls[name]=dict(kind="pointer",value=0)
    def cassette(p,x0,y0,x1,z=-40,node="body",part="cassette"): # any size; nodes left, right, packleft, packright; returns what Winder needs
        cx=(x0+x1)/2; w=x1-x0; u=w/197; y1=y0+w*.664; T=w*.0866; hub,gap,full,empty=y0+46.5*u,46*u,46*u,23.5*u; hubs=[cx-gap,cx+gap]; o=[(x0,y0,6*u),(x1,y0,6*u),(x1,y1,5*u),(x0,y1,5*u)]; hole=lambda x,r:circle(x,hub,r*u); win=box(cx,hub+u,w*.905,45*u,4*u)
        P=dict(node=node,part=part); p.cut("lining",z,1.6*u,o,hole(hubs[0],11.6),hole(hubs[1],11.6),bevel=.3*u,**P); p.cut("shell",z+T-1.6*u,1.6*u,o,win,box(cx,hub-33*u,w*.905,22*u,2*u),bevel=.7*u,**P); p.frame("shell",x0,y0,x1,y1,z+u,T-2*u,1.8*u,5*u,node=node,part=part)
        p.cut("smoke",z+T-2.2*u,1.4*u,win,hole(hubs[0],21.2),hole(hubs[1],21.2),*[hole(cx+s*gap*1.66,4) for s in(-1,1)],bevel=.2*u,**P); p.slab("paper",cx-w*.45,hub-43.5*u,cx+w*.45,hub-22.5*u,z+T-1.9*u,u,1.5*u,.2*u,node,part)
        p.cut("smoke",z+T-.4*u,2.4*u,[(cx-w*.35,y1,u),(cx+w*.35,y1,u),(cx+w*.32,y1-w*.16,2*u),(cx-w*.32,y1-w*.16,2*u)],bevel=.6*u,**P)
        for x,y in ((x0+6*u,y0+6*u),(x1-6*u,y0+6*u),(x0+6*u,y1-6*u),(x1-6*u,y1-6*u)): p.disc("screw",x,y,2.8*u,z+T-.4*u,.7*u,0,.3*u,node,part)
        for x,n in zip(hubs,("left","right")):
            q=dict(node=n,part=part); p.cut("hub",z+2*u,T-2.4*u,hole(x,20),toothed(x,hub,11.4*u,2.6*u,3.6*u,6),*[arc(x,hub,15.4*u,17.6*u,a,a+34,.6*u) for a in range(20,380,60)],bevel=.5*u,**q); p.disc("black",x,hub,18.6*u,z+2.2*u,T-5.6*u,14*u,0,n,part)
            p.disc("tape",x,hub,full,z+3.5*u,T-7.5*u,empty*.88,.2*u,"pack"+n,part); v=p.pt(x,hub); p.d.node(n,parent=node,pivot=v,axis=[0,0,1]); p.d.node("pack"+n,parent=n,pivot=v)
        return dict(full=full*p.d.k,empty=empty*p.d.k,hub=[gap*p.d.k,0],roller=[0,0,1],strand=1,millimetre=w/100.4*p.d.k)
