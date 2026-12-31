"""Every ready-made control once, on one plate: a picture to choose from, and the shortest example of a device. See controls.py."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parent))
from controls import *
d=Device(["body","volume","small","two","three","record","previous","play","next","stop","pause","standby","needle","pointer","door","left","right","packleft","packright"],.42)
p=Panel(d,x=300,bottom=330,z=-190); p.cabinet(3,3,597,318); p.plate(0,0,600,320,(20,20,300,130),(320,20,580,130),(380,150,580,215),screws=[(x,y) for x in (9,591) for y in (9,311)])
p.window(20,20,300,130); p.spectrum(40,34,280,112); p.window(320,20,580,130); p.meter("needle",450,60,75,[(0,"−20",False),(.25,"−10",False),(.5,"0",False),(.74,"+3",True),(1,"+6",True)],label="dB"); p.slab("well",325,102,575,125,-14,2)
p.window(380,150,580,215,3); p.slab("scale",395,182,565,183,-20,.5); p.pointer("pointer",400,560,158,207)
p.knob("volume",60,185,28,value=.6,ticks=11); p.knob("small",130,185,17); p.switch("two",185,185,11,18.4); p.switch("three",225,185,30,13.5,3,.42,across=True); p.lamp("lamp",265,185); p.jack(295,185); p.button("standby",335,185,14.8);
for q in (p.face(right,597),p.face(left,3)): q.cover(1,3,300,318,q.slots(60,40,250,90),[(20,20),(20,300),(280,20),(280,300)])
q=p.face(up,3); q.cover(5,1,595,300,q.slots(60,60,540,240,14))
for i,n in enumerate(("record","previous","play","next","stop","pause")): p.key(n,30+42.35*i,250,70+42.35*i,282,n)
for t,x,y in (("knob",60,226),("knob",130,226),("switch",185,226),("switch, 3",225,226),("lamp",265,226),("jack",295,226),("button",335,226),("pointer",480,226),("key",157,300),("cassette",370,268)): p.text(t,x,y,5.5,60)
d.node("door",pivot=p.pt(0,0)); reel=p.cassette(410,234,535,z=1,node="door")
if __name__=="__main__": d.write(name="Sampler",kind="stack",materials=MATERIALS|p.materials,controls=p.controls,lamps=p.lamps,reel=reel,studio=dict(key=[-.42,1,.86],fill=1.02,ground=[.56,.545,.525],shadow=.42,reach=260),eye=dict(home=[20,16,620,62],straight=[420,66],alone=800,middle=-97),first="Champagne",themes={"Champagne":{}})
