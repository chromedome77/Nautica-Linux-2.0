"""Writes the Stereo Stack: spectrum display, cassette deck, tuner and amplifier, one above the other.
Everything is in pixels of the measured front picture (447 x 968), y down; .33 units each. The picture ends inside the amplifier: its last 32 pixels, all depths and the back are reconstructed.
Needles turn about the true centre of their arc, behind the cover, and the printed scales are put right; the picture shows neither."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Devices"))
from controls import *
d=Device(["body","volume","balance","hue","rumble","cut8","cut12","door","left","right","packleft","packright","record","previous","play","next","stop","pause","tape","pointer","tuning","bass","treble","needleleft","needleright","loudness","standby"],.33)
p=Panel(d,x=222.5,bottom=1008,z=-144); L,R=-6,451; lit=dict(color="#ecd6b4",glow=.35,z=-20.8)
# four cabinets on feet, faceplates in front, a filler strip above the tuner and the amplifier
for y0,y1 in ((0,456),(459,669.5),(684,799),(814,1000)): p.cabinet(L+3,y0+1.5,R-3,y1-1.5)
p.slab("groove",L+5,3,R-5,997,-298,230)
for y0,y1 in ((671.5,682),(801,812)): p.cabinet(L+3,y0,R-3,y1); p.plate(L,y0,R,y1)
for x in (30,415):
    for z in (-40,-270): d.s("body",TURNED,"black",up,p.at(x,0)[0],0,p.z+z,34,34,10,0,2)
for y0,y1 in ((40,300),(480,560),(702,781),(836,900)): p.vent(60,y0,385,y1)
p.d.s("body",PLATE,"well",back,*p.at(222.5,955),p.z-299.9,150,44,.8,2,.2)
for t,y,c in (("NAUTICA STEREO STACK",946,5.6),("SPECTRUM  N-90  TUNER  AMPLIFIER",958,3.6),("USER 0101 + CLAUDE",967,3.6)): d.t(t,*p.at(222.5,y),c,140,axis=back,z=p.z-300.6,color="#d9cdba",themed=False)
# spectrum
p.plate(L,0,R,456,(32,106,414,336),screws=[(x,y) for x in (2.5,442.5) for y in (12,112,433,)]); p.window(32,106,414,336)
p.text("SIGNAL",32.5,51.5,6.3); p.text("POWER",410.5,51.5,6.3); p.lamp("signal",33,71,2.6,"#e8801c"); p.lamp("power",410.5,71,2.6,"#e0401c"); p.text("FREQUENCY SPECTRUM",222.5,79.5,8.8,150)
p.spectrum(83,158,363,291.5)
for t,x,w in (("LEFT",76,30),("RIGHT",368,34)): p.text(t,x,140,6.4,w,**lit)
p.text("dB",223,140,6.4,150,id="line",**lit)
for t,y in (("+6",158.5),("0",192),("−6",226.5),("−18",260.5),("−24",291)): p.text(t,70.5,y,6.2,24,align=1,**lit); p.text(t,376,y,6.2,24,**lit)
for t,x in (("60",83),("150",131),("400",177),("1K",223),("2.4K",270),("6K",316),("15K",362)): p.text(t,x,308,6.4,26,**lit)
p.knob("volume",71,383.5,28,value=.6,depth=26); p.knob("balance",375,383.5,28,depth=26)
for x,a,b,n in ((71,42,101,"VOLUME"),(375,346,405,"BALANCE")): p.text("MIN" if x<99 else "L",a,420,5.6,24); p.text("MAX" if x<99 else "R",b,420,5.6,24); p.text(n,x,432.8,7.2,60)
p.frame("groove",137.5,358,308,413.5,-.2,.35,.8,4)
for n,t,x in (("hue","HUE",160.5),("rumble","IR",202.2),("cut8","8K",243.3),("cut12","12K",284.6)): p.text(t,x,369.3,5.3,24); p.switch(n,x,387.2,11,18.4)
# cassette deck. The door turns about its lower edge and takes the cassette along
p.plate(L,459,R,669.5,(102,478,344,594),screws=[(x,y) for x in (4,440.5) for y in (469,658)])
for i,t in enumerate(("CASSETTE","DECK","N-90")): p.text(t,39,509.5+13.3*i,6.6,60)
p.slab("case",94,472,352,617,-60,3); p.frame("case",94,470,352,617.5,-58,50,8.5)
for x in (115.5,330.5): p.disc("steel",x,558,5.2,-56,22,0,1.5); p.disc("black",x,547,2.6,-56,20,0,1)
[p.disc("well",x,530,13,-59,8) for x in (176.5,268.5)]; reel=p.cassette(124,483.5,321,node="door")
p.frame("door",100.5,476,345.5,597,0,5,(2.6,3.2,2.6,21),3.5,1.1,"door","door"); p.slab("glass",102,478,344,577,1.2,.8,1,0,"door","cassette"); p.text("AUTO STOP",223,587.5,6.6,80,z=5,node="door",themed=True); d.node("door",pivot=p.pt(222.5,597),axis=[1,0,0],range=[0,13])
p.text("",222.5,497,7.4,166,z=-40+197*.0866-.85,node="door",id="title")
p.jack(27,606); p.jack(63,606); p.text("MIC",27,626.5,5.3,26); p.text("PHONES",63,626.5,5.3,34)
p.slab("black",102,622.5,356,669,-.2,2.4,1)
for i,(n,t) in enumerate((("record","RECORD"),("previous","REW"),("play","PLAY"),("next","FF"),("stop","STOP"),("pause","PAUSE"))): x=103.3+42.35*i; p.key(n,x,625.8,x+40,657.5,n); p.text(t,x+20.6,612.8,5.5,38)
p.text("TAPE",397,511,5.6,30); p.text("SELECT",397,522,5.6,40); p.switch("tape",397,541.7,17.5,13.5,3,.42,across=True); [p.text(t,397,562+10.7*i,5.4,40) for i,t in enumerate(("NORMAL","CrO2","METAL"))]
# tuner
p.plate(L,684,R,799,(67,704,355,777),screws=[(x,y) for x in (4.5,440.5) for y in (696,787)]); p.frame("bezel",67,704,355,777,-20,20.6,1.6,2,.5); p.slab("well",67,704,355,777,-22,2); p.slab("glass",68,705,354,776,-1.6,.8,1,part="dial"); dial=dict(lit,z=-19.7)
p.text("FM STEREO",29.5,718.7,5.5,50); p.lamp("stereo",29.5,735.5,3.5); p.text("AM",29.5,757.5,5.5,20)
p.slab("scale",80,743,342,744,-20,.5)
for f,a,x in (("88","530",122.5),("92","700",155),("96","900",192.5),("104","1200",237.5),("108","1700",281)):
    p.text(f,x,729.5,7,30,**dial); p.text(a,x,758.5,7,34,**dial); p.slab("scale",x-.45,737,x+.45,741.5,-20,.5); p.slab("scale",x-.45,746,x+.45,750.5,-20,.5)
for a,b in ((122.5,155),(155,192.5),(192.5,237.5),(237.5,281)):
    for k in range(1,4): x=a+(b-a)*k/4; p.slab("scale",x-.3,739,x+.3,741.5,-20,.4); p.slab("scale",x-.3,746,x+.3,748.5,-20,.4)
for t,x,y in (("FM",91,729.5),("MHz",329.5,729.5),("AM",91,758.5),("kHz",329.5,758.5)): p.text(t,x,y,7,30,**dial)
p.pointer("pointer",122.5,281,711,772); p.knob("tuning",402,741.5,25,depth=24); p.text("TUNING",402,783.5,6.6,50)
# amplifier
p.plate(L,814,R,1000,(85,831.5,356.5,944.5),screws=[(x,y) for x in (4.5,440.5) for y in (826,988)]); p.window(85,831.5,356.5,944.5,5,30)
for n,t,y in (("bass","BASS",867),("treble","TREBLE",937)): p.text(t,36.5,y-32.5,6.4,44); p.knob(n,36.5,y,17.6,depth=19); p.text("−",17.5,y+22.5,5,8); p.text("+",55.5,y+22.5,5,8)
marks=[(0,"−20",False),(.25,"−10",False),(.5,"0",False),(.74,"+3",True),(1,"+6",True)]
for n,t,x in (("needleleft","LEFT",158.5),("needleright","RIGHT",283)): p.meter(n,x,870.5,66,marks,z=-26,label=t); p.disc("well",x,911,11,-14,2,0,.6); p.disc("steel",x,909,1.6,-12.2,.6)
p.slab("well",89.5,911.5,352,940,-14,2,0,.4); p.slab("bezel",98,911,344,912,-12.2,.5); p.text("dB",222.5,901,6,20,z=-25.5,color="#efe0c4",glow=.35); p.lamp("peak",216,926,2.2,"#e02a14",z=-12.2)
p.text("LOUDNESS",400,839.5,5.6,50); p.switch("loudness",400,861.8,17.5,13.5,2,.46,across=True); p.text("ON",419.5,862,5.2,16); p.text("OFF",400,878.5,5.2,20)
p.text("POWER",400.5,906,6.2,44); p.lamp("standby",400.5,919.5,2.9); p.button("standby",400.5,943.5,14.8); p.text("INTEGRATED STEREO AMPLIFIER",222.5,965,6.6,150)
THEMES={"Champagne":{},
"Silver":dict(plate="#dcdee0",case="#a5a7aa",vent="#a5a7aa",door="#b4b7ba",thumb="#74777a",key="#b9bbbd",display="#3fb4f0",amber="#ff6a3c",paper="#c9cdd0"),
"Midnight":dict(plate="#26262a",case="#1b1b1e",vent="#1b1b1e",door="#1f1f23",groove="#77716a",key="#48474a",symbol="#e9dfcc",face="#6f6a64",mark="#f0e4cc",thumb="#8d877c",ink="#e6dcc8",screw="#6a655d",display="#f0952f"),
"Walnut":dict(plate="#dcc89f",case="#7a4c2c",vent="#7a4c2c",door="#ae9a72",key="#b59f77",face="#c9ab70",thumb="#a48a59",display="#7ee04a",amber="#ff8a3c",paper="#d8c49a")}
d.write(name="Stereo Stack",kind="stack",materials={k:v for k,v in (MATERIALS|p.materials).items() if any(s["material"]==k for s in d.S)},controls=p.controls,lamps=p.lamps,reel=reel,studio=dict(key=[-.42,1,.86],fill=1.02,ground=[.56,.545,.525],shadow=.42,reach=160),eye=dict(home=[24,12,960,166],straight=[860,166],alone=1030,rise=.03,middle=-97,width=700,tall=1.3),first="Champagne",themes=THEMES)
