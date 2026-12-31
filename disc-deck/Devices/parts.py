"""The building blocks of a device list. A device is a script that calls these and ends with `write`; see make-player.py and make-cassette.py.
Axes: x right, y up, z towards the viewer. `scale` turns the device's own millimetres into scene units; a device about 200 units wide fits light, shadow and camera."""
import math,plistlib,sys
from pathlib import Path
PLATE,FRAME,TURNED,BENT,SHEET=range(5); front,up,right,back,left=range(5)
def m(hexa,rough=.5,metal=0,grain=0,size=1,finish=0,glow=0,alpha=1): return dict(color=hexa,rough=rough,metal=metal,grain=grain,size=size,finish=finish,glow=glow,alpha=alpha)
def clear(hexa="#ffffff",rough=.06,milk=.05,edge=.45): return m(hexa,rough,0,edge,1,8,0,milk) # plastic: `edge` is how much light its edges gather, rough above .2 is frosted
def circle(x,y,r): return [(x-r,y-r,r),(x+r,y-r,r),(x+r,y+r,r),(x-r,y+r,r)]
def box(x,y,w,h,r=0): return [(x-w/2,y-h/2,r),(x+w/2,y-h/2,r),(x+w/2,y+h/2,r),(x-w/2,y+h/2,r)]
def polar(x,y,r,deg): a=math.radians(deg); return x+r*math.cos(a),y+r*math.sin(a)
def arc(x,y,inner,outer,a,b,r=0,step=12): # a slot or a piece of ring from angle a to b
    n=max(1,round(abs(b-a)/step)); g=[a+(b-a)*k/n for k in range(n+1)]; e=lambda R,rr:[(*polar(x,y,R,q),rr if q in(a,b) else 0) for q in g]
    return e(outer,r)+e(inner,r)[::-1]
def toothed(x,y,r,depth,width,teeth,r0=.12,start=90): # a round opening with teeth pointing inwards
    o=[];half=math.degrees(math.asin(width/2/r)); inner=math.degrees(math.asin(width/2/(r-depth))); gap=360/teeth
    for k in range(teeth):
        c=start+k*gap; o+=[(*polar(x,y,r,c-half),0),(*polar(x,y,r-depth,c-inner),r0),(*polar(x,y,r-depth,c+inner),r0),(*polar(x,y,r,c+half),0)]
        o+=[(*polar(x,y,r,c+half+(gap-2*half)*j/6),0) for j in range(1,6)]
    return o
class Device:
    def __init__(d,names,scale=1): d.N,d.k,d.S,d.T,d.O=names,scale,[],[],[]; d.nodes=[dict(name=n,parent=-1) for n in names]
    def s(d,node,kind,mat,axis,x,y,z,w,h,depth,r=0,bevel=0,a=0,b=0,c=0,e=0,f=0,part=""):
        k=d.k; d.S.append(dict(node=d.N.index(node),kind=kind,material=mat,axis=axis,box=[v*k for v in (x,y,z,w,h,depth,r,bevel)],hole=[v*k for v in (a,b,c,e,f)],part=part or node))
    def sheet(d,node,mat,z,depth,outline,*holes,bevel=0,x=0,y=0,axis=front,part=""): # any outline with holes; corners are (x,y,radius) seen along the axis
        k=d.k; at=len(d.O); d.O+=[1+len(holes)]
        for l in (outline,)+holes: d.O+=[len(l)]+[v*k for c in l for v in c]
        w=2*max(abs(c[0]) for c in outline); h=2*max(abs(c[1]) for c in outline); d.S.append(dict(node=d.N.index(node),kind=SHEET,material=mat,axis=axis,box=[v*k for v in (x,y,z,w,h,depth,0,bevel)],hole=[at,0,0,0,0],part=part or node))
    def t(d,text,x,y,size,w=60,node="body",axis=0,z=0,color="#2b2c2f",weight=400,glow=0,align=0,id="",themed=None):
        k=d.k; d.T.append(dict(text=text,node=d.N.index(node),axis=axis,box=[v*k for v in (x,y,z,w,size*2)],size=size*k,color=color,weight=weight,glow=glow,align=align,id=id,themed=node=="body" and not glow if themed is None else themed))
    def node(d,n,**q): d.nodes[d.N.index(n)].update({k:([v*d.k for v in q[k]] if k in("pivot","travel") else q[k]*d.k if k in("press","rest") else d.N.index(q[k]) if k=="parent" and isinstance(q[k],str) else q[k]) for k in q})
    def write(d,**rest):
        out=Path(sys.argv[1] if len(sys.argv)>1 else Path(sys.argv[0]).with_name(rest["name"].split()[-1]+".plist")); out.write_bytes(plistlib.dumps(dict(nodes=d.nodes,solids=d.S,labels=d.T,outlines=d.O,**rest)))
