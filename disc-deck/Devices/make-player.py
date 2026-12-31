"""Writes Player.plist: a disc player 200 wide, 94.6 high, 194.8 deep. x from the middle, y from the bottom, z from the front plate, all in millimetres.
Sizes come from a camera solved on the reference; what the picture hides (back, underside, lid thickness) is reconstructed."""
import plistlib,sys
from pathlib import Path
H,D=94.6,194.8
def m(hexa,rough=.5,metal=0,grain=0,size=1,finish=0,glow=0,alpha=1): return dict(color=hexa,rough=rough,metal=metal,grain=grain,size=size,finish=finish,glow=glow,alpha=alpha)
M=dict(shell=m("#f4f0ea",.46,grain=.018,size=.55,finish=1),shade=m("#8b8883",.6),dark=m("#2b2b2d",.42,grain=.03,size=.6,finish=1),black=m("#0c0c0d",.55),
 knobface=m("#e6e4e1",.26,1,.35,.5,2),knobside=m("#c4c3c1",.36,1,.8,18,3),key=m("#f3f1ed",.4,grain=.02,size=.5,finish=1),orange=m("#ee6a22",.38,grain=.02,size=.5,finish=1),
 window=m("#1c1b1a",.16),glass=m("#2a1e10",.2,glow=.12),wood=m("#a8602f",.5,grain=.16,size=1.6,finish=5),chrome=m("#8d8f92",.2,1),disc=m("#f6f3ee",.3),hub=m("#c9c9c8",.25,.7,.3,.6,6),mirror=m("#d5d7da",.12,1,.8,.4,6),
 vent=m("#efece7",.46,size=6.1,finish=7),smoke=m("#6d7073",.08,alpha=.07),smokeedge=m("#0d0e10",.15,alpha=.9),lamp=m("#ff9426",.4,glow=.9),ink=m("#26272a",.7))
N=["body","volume","lid","carrier","disc","display","function","previous","play","next","stop","standby"]
S=[];T=[]
def s(node,kind,mat,axis,x,y,z,w,h,d,r=0,bevel=0,a=0,b=0,c=0,e=0,f=0,part=""): S.append(dict(node=N.index(node),kind=kind,material=mat,axis=axis,box=[x,y,z,w,h,d,r,bevel],hole=[a,b,c,e,f],part=part or node))
def t(text,x,y,size,w=60,node="body",axis=0,z=0,color="#2b2c2f",weight=400,glow=0,align=0,id=""): T.append(dict(text=text,node=N.index(node),axis=axis,box=[x,y,z,w,size*2],size=size,color=color,weight=weight,glow=glow,align=align,id=id,themed=node=="body" and glow==0))
PLATE,FRAME,TURNED,BENT=range(4); front,up,right=range(3)
# case: hollow, so that the carrier can slide back under the rear deck. Lower and upper part share one outline, which leaves no seam
s("body",FRAME,"shell",up,0,2,-D/2,200,D,82,5,0,0,0,188,183,3); s("body",FRAME,"shell",up,0,84,-D/2,200,D,H-84,5,2.4,-6.6,1.4,139,137,5)
s("body",FRAME,"shell",up,-6.6,86,-D/2-1.4,138.9,136.9,6.9,5,.7,0,0,127.5,128,3.5)
s("body",FRAME,"dark",up,0,3,-D/2,187,182,80.9,2,0,-6.6,-2,136,152,2); s("body",PLATE,"dark",up,0,2,-D/2,187,182,6,2); s("body",TURNED,"black",up,-6.6,8,-D/2+4,104,104,.8,.4)
s("body",PLATE,"dark",up,0,0,-D/2,186,181,2.5,6)
# front plate
s("body",PLATE,"window",front,3.6,54.7,-.4,79.6,31.8,.9,3.2,.4); s("body",PLATE,"glass",front,4.8,54.6,.3,63.6,20.2,.35,.6)
s("standby",PLATE,"black",front,69.9,70,-.2,28.4,19.6,.5,2.4); s("standby",PLATE,"orange",front,69.9,70,0,26.6,17.9,5,1.9,1.2)
for name,x0,x1 in (("display",16.6,33.7),("function",40.9,61.1),("previous",68.7,87.8),("play",93.1,110.6),("next",116.5,134.2),("stop",140.2,154.4)):
    x,w=(x0+x1)/2-100,x1-x0; s("body",PLATE,"shade",front,x+.3,12,-.2,w+1.3,10.5,.4,2.9); s(name,PLATE,"key",front,x,12.2,0,w,9.2,3.2,2.5,1.1)
for name,x in (("previous",78.2),("play",101.9),("next",125.3),("stop",147.3)): s("body",PLATE,"ink",front,x-100,22.6,-.1,15.5 if name!="stop" else 12,.9,.25,.4)
s("body",TURNED,"black",front,-68,54,-.2,38,38,.5,.2); s("volume",TURNED,"knobside",front,-68,54,.2,35.6,35.6,19.8,0,1); s("volume",TURNED,"knobface",front,-68,54,19.5,33.4,33.4,.7,0,.3)
s("body",TURNED,"chrome",front,74,20.5,-.2,19.4,19.4,2.4,0,1,6.3); s("body",TURNED,"black",front,74,20.5,-.1,12.8,12.8,.3)
s("body",PLATE,"lamp",front,71.8,40,-.1,8.2,3.4,.5,1.7,.3)
# right side: wood inlay and vents
s("body",PLATE,"shade",right,99.7,42.6,-24.4,28.4,69.6,.45,.8); s("body",PLATE,"wood",right,99.8,42.6,-24.4,27,68.2,.9,.6,.3)
s("body",PLATE,"vent",right,99.75,57.6,-149.6,73.2,48.8,.3)
# upright disc on its carrier
s("carrier",PLATE,"dark",front,-4.5,133,-104,106,122,3.4,4,.8); s("disc",TURNED,"mirror",front,-4.5,152,-100.3,110,110,.5,0,.1,7.5); s("disc",TURNED,"disc",front,-4.5,152,-99.8,109,109,.7,0,.3,19.5)
s("disc",TURNED,"hub",front,-4.5,152,-99.9,37,37,.5,0,.2,8); s("disc",TURNED,"chrome",front,-4.5,152,-99.6,31,31,.45,0,.2,14.6); s("carrier",TURNED,"hub",front,-4.5,152,-100.4,15,15,2,0,.7)
# lid, modelled upright. It bulges outwards; sides and edges follow the same curve. 132 long, hinged at the back lip, so that it closes on the front lip
L,mid=132,162
s("lid",BENT,"smoke",front,-6.5,mid,-161,139,L,1.6,a=-7)
for x in (-75.4,62.4): s("lid",BENT,"smoke",front,x,mid,-159.4,1.6,L,14.6,a=-7); s("lid",BENT,"smokeedge",front,x,mid,-145,1.9,L,1.3,a=-7); s("lid",BENT,"smokeedge",front,x,mid,-161.2,1.9,L,1.3,a=-7)
s("lid",PLATE,"smoke",front,-6.5,mid+L/2-.8,-159.4,139,1.6,14.6,.3,.2)
for z in (-145,-161.2): s("lid",PLATE,"smokeedge",front,-6.5,mid+L/2-.8,z,139,2.2,1.5,.4,.3)
for x in (-70,57): s("lid",PLATE,"dark",front,x,98,-160,9,11,13,2,1)
for w in (("VOLUME",-68.6,82.4,4.6),("DISPLAY",-75,22.4,3),("FUNCTION",-49,21.6,3),("STANDBY",72,50.8,3.9),("PHONES",74,4.6,3.1)): t(*w)
for x,w in ((-21.8,"◀"),(1.9,"▶"),(25.3,"▶▶"),(47.3,"■")): t(w,x,27.6,3.6)
t("NAUTICA",-1.2,83,6,weight=700); t("TRACK 01/03",4.8,49.6,5.6,60,z=.65,color="#ffb547",glow=.5,id="line"); t("▮▮▮▮▮▮▯▯▯▯",-4,60.5,3,46,z=.65,color="#ffb547",glow=.4,align=-1,id="bar")
t("COMPACT",-4.5,187,4.6,node="disc",z=-99.05,weight=700); t("VERTICAL DISC",-4.5,121,3.9,node="disc",z=-99.05,weight=700); t("SIDE A",-4.5,113.5,3.4,node="disc",z=-99.05)
nodes=[dict(name=n,parent=-1) for n in N]
def node(n,**k): nodes[N.index(n)].update(k)
node("volume",pivot=[-68,54,0],axis=[0,0,1],range=[-140,140]); node("lid",pivot=[0,96,-158],axis=[1,0,0],range=[27,90]); node("carrier",pivot=[0,74,-104],axis=[1,0,0],range=[0,-90],travel=[0,-52,64],rest=20); node("disc",parent=N.index("carrier"),pivot=[-4.5,152,0],axis=[0,0,1])
for n in N[5:]: node(n,press=2.2 if n!="standby" else 3)
THEMES={"Ivory":{},
"Graphite":dict(shell="#55555b",vent="#55555b",shade="#1d1d20",key="#5e5e64",orange="#d8322f",wood="#2f2f33",ink="#e4e4e6",knobface="#8d8e93",knobside="#6d6e73",lamp="#ff4b3d",glass="#141618"),
"Navy":dict(shell="#48526d",vent="#48526d",shade="#1a1f2c",key="#4d5773",orange="#d991cf",wood="#343c52",ink="#f1f2f6",knobface="#59637f",knobside="#4a546f",lamp="#e9a6e2",dark="#1d2230",glass="#1b2740"),
"Cream":dict(shell="#e9dfc9",vent="#e9dfc9",shade="#8f8471",key="#f3ead7",orange="#e08a12",wood="#6d4a2c",ink="#4b3d2f",knobface="#d9c9a6",knobside="#c2b189",lamp="#22a7c4",glass="#2c1c08")}
import math
for i in range(13):
    a=math.radians(225-i*22.5); s("body",TURNED,"ink",front,-68+22.6*math.cos(a),54+22.6*math.sin(a),-.1,1,1,.25)
out=Path(sys.argv[1] if len(sys.argv)>1 else Path(__file__).with_name("Player.plist"))
out.write_bytes(plistlib.dumps(dict(name="Disc Player",nodes=nodes,materials=M,solids=S,labels=T,studio=dict(key=[-.42,1,.86],fill=1.02,ground=[.56,.545,.525],shadow=.42),eye=dict(target=[0,70,-D/2]),themes=THEMES)))
