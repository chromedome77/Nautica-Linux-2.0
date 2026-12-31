"""Writes Cassette.plist: a clear compact cassette in millimetres, x from the middle, y from the open edge, z from the middle of its thickness.
Sizes were measured on a front picture (5.488 pixels a millimetre; shell 100.4 x 66.7, hubs 43.4 apart, tape 21.4 thick on both reels at half time) and made symmetrical. Depth follows the standard (8.7 and 12.1 at the head) and an angled picture."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Devices"))
from parts import *
K,Z=1.9,-51.3 # Z: the cassette stands in the middle of the table
d=Device(["body","left","right","tapeleft","taperight","packleft","packright","rollerleft","rollerright"],K); s,t,sheet=d.s,d.t,d.sheet
W,H,T,HEAD=100.4,66.7,8.7,12.1; HX,HY=21.7,34.8; RX,RY,RR=39.8,6.7,4.4; FULL,EMPTY,HUB=27.,13.7,11.
M=dict(shell=clear(milk=.008,edge=1.3),inner=clear(rough=.08,milk=.004,edge=.7),frost=clear("#f1f3f4",.42,.05,.8),red=m("#e3150f",.3,grain=.02,size=.6,finish=1),deep=m("#a80d0a",.4),white=m("#f3f1ee",.35),pack=m("#2a2420",.34,.25,.9,.55,9),tape=m("#4a2a22",.25,.2),leader=m("#7c1512",.3),
 steel=m("#c9c9c6",.24,1,.3,.4,2),slot=m("#17181a",.6),brass=m("#b98350",.3,1,.3,.4,2),copper=m("#a77b4b",.35,1,.12,1,4),felt=m("#2b2622",.95,grain=.5,size=.3,finish=1),label=m("#f4f2f3",.55,grain=.01,size=.5,finish=1),ink=m("#1d1e20",.7),mark=m("#b71d25",.6))
mirror=lambda c,sx:[(sx*x,y,r) for x,y,r in c]
hub=lambda sx,r=6.95:circle(sx*HX,HY,r); hole=lambda sx:circle(sx*23.8,3.6,2.35); square=lambda sx:box(sx*13.4,5.1,3.8,3.8,1.2)
outer=[(-W/2,0,3),(W/2,0,3),(W/2,H,3),(-W/2,H,3)]
trap=[(-34.7,0,.3),(34.7,0,.3),(32.1,15.9,1.4),(-32.1,15.9,1.4)]
for side,ax in ((1,front),(-1,back)): # two halves; the back one is the front one turned around
    z=lambda a:Z+side*a # distance from the middle, outwards
    S=lambda mat,a,dep,o,*h,b=0:sheet("body",mat,z(a),dep,o,*h,bevel=b,axis=ax)
    S("shell",T/2-1.1,1.1,outer,hub(-1),hub(1),hole(-1),hole(1),square(-1),square(1),b=.55)
    S("shell",.05,T/2-1.15,outer,box(0,H/2,W-2.4,H-2.4,2),b=.12)                          # wall
    S("shell",T/2,(HEAD-T)/2,trap,hole(-1),hole(1),square(-1),square(1),b=.5)             # thicker head part
    S("inner",2.35,.35,box(0,39.3,90.6,45,2),hub(-1,7.9),hub(1,7.9),b=.15)               # slip sheet
    for y in (46.1,25.9): s("body",PLATE,"shell",ax,0,y,z(T/2-.35),97,1,.7,.2,.3)          # frame of the window
    for sx in (-1,1):
        S("shell",.05,T/2-1.2,circle(sx*47.1,63.6,2.6),circle(sx*47.1,63.6,1.2),b=.1); S("shell",.05,T/2-1.2,circle(sx*47.1,3.1,2.6),circle(sx*47.1,3.1,1.2),b=.1)
        S("shell",T/2-.9,1.0,circle(sx*HX,HY,7.7),hub(sx),b=.3)                             # collar of the hub opening
        S("shell",.05,T/2-1.2,circle(sx*13.4,5.1,3),square(sx),b=.2); S("shell",.05,T/2-1.2,circle(sx*23.8,3.6,2.9),hole(sx),b=.2)
        S("shell",T/2-.2,.35,circle(sx*29.8,3.5,1.4),circle(sx*29.8,3.5,1.15)); S("shell",T/2-.2,.35,circle(sx*47.3,57,1.25),circle(sx*47.3,57,1))
        S("shell",2,T/2-3,box(sx*42.6,14.4,12.4,1.7,.8),box(sx*42.6,14.4,11.4,.8,.4),b=.1)       # guide
        S("shell",.05,T/2-1.2,mirror([(35.2,3,.2),(36.2,3,.2),(33.6,17,.2),(32.6,17,.2)],sx),b=.2) # slanted rib
        S("shell",.05,T/2-1.2,mirror([(2.9,11.6,.2),(17.4,7.9,.2),(17.4,8.7,.2),(2.9,12.4,.2)],sx),b=.2)
        S("shell",.05,T/2-1.2,mirror([(17.4,1.2,.2),(18.1,1.2,.2),(18.1,8.4,.2),(33.2,8.4,.2),(33,9.1,.2),(17.4,9.1,.2)],sx),b=.2); S("shell",.05,T/2-1.2,mirror([(9,1.2,.2),(9.7,1.2,.2),(9.7,8.9,.2),(9,8.9,.2)],sx),b=.2)
        S("shell",.05,T/2-1.2,mirror([(30.6,62.4,1),(39.8,62.4,1),(39.8,H-1.2,.2),(38.9,H-1.2,.2),(38.9,63.3,.4),(31.5,63.3,.4),(31.5,H-1.2,.2),(30.6,H-1.2,.2)],sx),b=.15) # record tab
        for y in (63.6,3.1): # screws: head with a cross
            s("body",TURNED,"steel",ax,sx*47.1*side,y,z(T/2-.35),3.4,3.4,.75,0,.35)
            for q in (0,1): s("body",PLATE,"slot",ax,sx*47.1*side,y,z(T/2+.36),2.1 if q else .5,.5 if q else 2.1,.08,.1)
        S("frost",.3,T/2-1.5,box(sx*42,.6,11,1.1,.2),b=.1)                                # frosted foot under the rollers
    S("shell",.05,T/2-1.2,circle(0,10.4,3),circle(0,10.4,2),b=.2); s("body",TURNED,"brass",ax,0,10.4,z(0.05),3.9,3.9,T/2-1.3,0,.5)
    S("shell",.05,T/2-1.2,circle(0,HY,1.3),circle(0,HY,.6),b=.2)
    # label with its lettering
    sheet("body","label",z(T/2-.02),.16,[(-44.3,48.1,.4),(44.3,48.1,.4),(44.3,57.8,.1),(41.2,60.7,.1),(-41.2,60.7,.1),(-44.3,57.8,.1)],axis=ax,part="label")
    lz=z(T/2+.14); L=lambda x,y,w,h,mat:s("body",PLATE,mat,ax,x*side,y,lz,w,h,.04,part="label"); lab=lambda text,x,y,size,w,color="#1d1e20",**q:t(text,x*side,y,size,w,axis=ax,z=lz+side*.05,color=color,themed=False,**q)
    L(-39.9,55.2,4.8,4.9,"mark"); L(-23,55.4,24.4,.32,"ink"); L(29.5,55.4,9.8,.32,"ink"); L(29.5,51.1,9.8,.32,"ink")
    lab("AB"[side<0],-39.9,55.2,2.9,4.8,"#ffffff",weight=700); lab("NAUTICA TAPE",-23,57.7,2.3,24.4,"#b71d25",weight=700,align=-1,id="brand"+"AB"[side<0]); lab("TYPE I",38.6,58.1,1.25,5.2,align=1)
    lab("C-60",29.5,53.25,2.1,9.8,weight=700,align=-1,id="length"+"AB"[side<0]); lab("",-6.2,51.4,2.0,58,align=-1,id="title"+"AB"[side<0])
# the open edge: frosted blocks with a window, tape running through, pressure pad
for sx in (-1,1):
    s("body",FRAME,"frost",up,sx*13.4,.05,Z,9.6,HEAD-.3,.9,.4,.1,0,0,3.4,3.9,.2)
    s("body",PLATE,"shell",right,sx*50.2-(0 if sx>0 else .9),15.2,Z,T+.4,16.6,.9,.5,.4) # grip
s("body",PLATE,"tape",front,0,2.3,Z-1.9,2*RX,.14,3.8)
s("body",PLATE,"copper",front,0,6.1,Z-2.4,17,.35,4.8); s("body",PLATE,"copper",front,-8.4,4.9,Z-2.4,.3,2.6,4.8); s("body",PLATE,"copper",front,8.4,4.9,Z-2.4,.3,2.6,4.8)
s("body",PLATE,"felt",front,0,4.7,Z-1.8,9.6,2.6,3.6,.2,.1); s("body",PLATE,"mark",front,0,3.0,Z-1.6,4.9,1.3,3.2,.2,.1)
for sx,n in ((-1,"left"),(1,"right")):
    x=sx*HX; r="roller"+n; h=n
    # reel: red ring with two slots, a groove, a ring with six teeth. One white, one red, as in the picture
    sheet(h,"red",Z-2.2,4.4,circle(x,HY,HUB),arc(x,HY,8.5,9.95,72,112,.5),arc(x,HY,8.5,9.95,180,236,.5),circle(x,HY,7.9),bevel=.18,part="reel")
    sheet(h,"red",Z-1.7,3.4,circle(x,HY,8.1),circle(x,HY,6.7),bevel=.2,part="reel"); s(h,TURNED,"slot",front,x,HY,Z-1.0,20.2,20.2,2,0,0,8.2,part="reel")
    sheet(h,"white" if sx<0 else "red",Z-3.0,6.0,circle(x,HY,6.8),toothed(x,HY,4.95,1.0,1.5,6),bevel=.15,part="reel")
    sheet("pack"+n,"pack",Z-1.9,3.8,circle(0,0,FULL),circle(0,0,10.6),x=x,y=HY,bevel=.05,part="reel") # the hole shrinks with the pack and stays wider than the opening of the reel
    s("tape"+n,PLATE,"leader",front,sx*RX,RY+10,Z-1.9,.16,20,3.8)
    sheet(r,"red",Z-2.4,4.8,circle(sx*RX,RY,RR),circle(sx*RX,RY,3.45),bevel=.25); sheet(r,"red",Z-2.2,4.4,circle(sx*RX,RY,2),circle(sx*RX,RY,1),bevel=.25); s(r,TURNED,"deep",front,sx*RX,RY,Z-1.1,7.1,7.1,2.2,0,0,1.0); s("body",TURNED,"steel",front,sx*RX,RY,Z-3,2,2,6,0,.3)
    for q in range(4): a=45+90*q; o=[(*polar(sx*RX,RY,R,a+e),0) for R,e in ((1.9,-7),(3.6,-3.5),(3.6,3.5),(1.9,7))]; sheet(r,"red",Z-1.9,3.8,o,bevel=.12)
    sheet("body","tape",Z-1.9,3.8,arc(sx*RX,RY,RR+.02,RR+.17,270,270+sx*105,0,7))
    d.node(h,parent="body",pivot=[x,HY,0],axis=[0,0,1]); d.node("pack"+n,parent=h,pivot=[x,HY,0]); d.node("tape"+n,parent="body",pivot=[sx*RX,RY,0],axis=[0,0,1]); d.node(r,parent="body",pivot=[sx*RX,RY,0],axis=[0,0,1])
d.node("body",pivot=[0,H/2,Z],axis=[0,1,0])
THEMES={"Clear Red":{},
"Clear Blue":dict(red="#1666d8",deep="#0c3f8c",mark="#1456b8",leader="#123c7c",shell="#eef5ff"),
"Smoke":dict(shell="#8f949b",inner="#8f949b",frost="#7e838a",red="#e07b1a",deep="#9c4f0b",mark="#26272a",white="#e8e4dc",label="#e9e2d2"),
"Sea Glass":dict(shell="#a9e2d6",inner="#a9e2d6",frost="#c5efe6",red="#f2efe6",deep="#bdb9ac",white="#2d6f66",mark="#1d7a6d",leader="#1d5a52")}
d.write(name="Cassette",kind="tape",materials=M,studio=dict(key=[-.42,1,.86],fill=1.02,ground=[.56,.545,.525],shadow=.42,reach=225),eye=dict(home=[24,14,560,63],straight=[380,63],alone=800,middle=Z*K),first="Clear Red",themes=THEMES,reel=dict(full=FULL*K,empty=EMPTY*K,hub=[HX*K,HY*K],roller=[RX*K,RY*K,RR*K],strand=20*K))
