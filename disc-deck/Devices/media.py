"""media.py tape|disc FILE: what lies in the drawer of `Drawer.swift`. Seen straight from the front; the drawer writes the title and lays the cover on it, at the places given as `face`: x, y, width and height as shares of the picture."""
import sys
from controls import *
kind=sys.argv.pop(1)
if kind=="tape": # the kit's cassette with a paper label around its window
    W,H=197,131; d=Device(["body","left","right","packleft","packright"]); p=Panel(d,W/2,H,-8); p.cassette(0,0,W,z=0); T=W*.0866
    p.materials.update(sticker=m("#efe6d2",.62,grain=.012,size=.5,finish=1),stripe=m("#d2552f",.55),stripe2=m("#e9a23b",.55))
    p.cut("sticker",T-.3,.7,[(10.5,3,2),(186.5,3,2),(186.5,99,3),(10.5,99,3)],box(98.5,47.5,138,44,9),bevel=.2)
    p.slab("stripe",10.5,76,186.5,82,T+.35,.25); p.slab("stripe2",10.5,82,186.5,85,T+.35,.25)
    face=dict(title=[16/W,5/H,165/W,18/H],note=[16/W,85/H,165/W,13.5/H]); eye=(W,H)
    T=lambda shell,sticker,a,b,**q: dict(shell=shell,sticker=sticker,stripe=a,stripe2=b)|q
    themes={"1":T("#2a2620","#efe6d2","#d2552f","#e9a23b"),"2":T("#d9d2c3","#f7f4ec","#2f6f8f","#7fb7c4"),"3":T("#26344f","#e8edf2","#3f7fd0","#f0c24a"),"4":T("#5a2027","#f3e4dc","#a8323a","#e58a6a"),"5":T("#2f4238","#ecefe2","#3f8a63","#c9c65a"),"6":T("#3a3046","#eee8f2","#7a58b0","#e07ba6")}
else: # a cover with its disc pulled out a little
    W,H=165,126; d=Device(["body"]); p=Panel(d,W/2,H,-3); s=126
    p.materials.update(cover=m("#2f6f8f",.45,grain=.01,size=.5,finish=1),edge=m("#e8e6e0",.5),disc=m("#d5d7da",.12,1,.8,.4,6),mirror=m("#c9c9c8",.25,.7,.3,.6,6),clearhub=m("#b9bcc0",.3,.4),gloss=clear(edge=.6))
    x,y=s-24,63; p.disc("disc",x,y,60,0,1.2,19,.2); p.disc("mirror",x,y,20,0,1.3,16,.1); p.disc("clearhub",x,y,17,0,1.1,7.5,.2)
    p.slab("edge",0,0,s,s,1.6,.6,1.2,.2); p.slab("cover",1,1,s-1,s-1,2.2,.5,.8,.1)
    face=dict(cover=[1/W,1/H,(s-2)/W,(s-2)/H]); eye=(W,H)
    themes={str(i+1):dict(cover=c) for i,c in enumerate(("#c8553a","#2f6f8f","#33415f","#7d2f43","#3f7f62","#6a5296"))}
w,h=eye; far=1600; fov=24; import math
d.write(name="Media "+kind,kind=kind,face=face,size=[w,h],materials={k:v for k,v in (MATERIALS|p.materials).items() if any(s["material"]==k for s in d.S)},studio=dict(key=[-.42,1,.86],fill=1.02,ground=[.56,.545,.525],shadow=.42,reach=160),eye=dict(home=[0,0,h/2/math.tan(math.radians(fov/2)),h/2],straight=[h/2/math.tan(math.radians(fov/2)),h/2],alone=1000,middle=0),first="1",themes=themes)
