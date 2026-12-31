"""Writes the Stereo Stack: spectrum display, cassette deck, tuner and amplifier, one above the other.
Everything is in pixels of the measured front picture (447 x 968), y down; .33 units each. The picture ends inside the amplifier: its last 32 pixels, all depths and the back are reconstructed.
Needles turn about the true centre of their arc, behind the cover, and the printed scales are put right; the picture shows neither."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Devices"))
from controls import *
d=Device(["body","spectrum","deck","tuner","amplifier","volume","balance","hue","rumble","cut8","cut12","door","left","right","packleft","packright","record","previous","play","next","stop","pause","tape","pointer","tuning","bass","treble","needleleft","needleright","loudness","standby"],.33)
p=Panel(d,x=222.5,bottom=1008,z=-144); L,R=-6,451; lit=dict(color="#ecd6b4",glow=.35,z=-20.8)
# Each section is a faceplate before a hollow box under bent covers, on feet of its own, so that it can stand anywhere. The picture shows only the front: covers, slots, feet and sockets are built as such devices usually are
def case(name,y0,y1,floor,sides,top,strip=None): # strip: the filler below, behind which the feet stand
    p.unit(name,y0,floor); p.cabinet(L+6,y0+3,R-6,y1-2); hole=lambda q,rows,x0,x1,*w: [h for a,b in rows for h in (q.slots(x0,a,x1,b,*w))]
    for q in (p.face(right,R-6),p.face(left,L+6)): q.cover(1,y0+1,300,y1-1,hole(q,sides,84,276),[(26,y0+16),(26,y1-16),(288,y0+16),(288,y1-16)])
    q=p.face(up,y0+3); q.cover(L+6.5,9,R-6.5,300,hole(q,top,48,397,12,5),[(x,y) for x in (22,423) for y in (24,280)],mat="lid"); q.text("KEEP THE SLOTS FREE",222.5,30,4.6,90,z=2.6)
    q=p.face(back,300); q.frame("washer",L+7,y0+4,R-7,y1-3,-.3,1.2,5,3,.3); [q.screw(x,y,4.2) for x in (L+20,R-20) for y in (y0+18,y1-17)]
    if strip: p.plate(L,strip[0],R,strip[1])
    for x in (30,415):
        for z in (-52,-262): p.d.s(name,TURNED,"black",up,p.at(x,0)[0],p.bottom-floor,p.z+z,30,30,floor-y1+1.5,0,1)
    return q,lambda t,x,y,c=4.4: q.text(t,x,y,c,80)
# spectrum
q,say=case("spectrum",0,456,459,((34,84),(372,422)),((60,142),(158,240)))
q.cover(120,40,325,250,q.slots(140,60,305,230,11),thick=2.2); q.slab("well",150,320,295,372,0,.8,2,.2)
for t,y,c in (("NAUTICA STEREO STACK",336,6),("SPECTRUM  N-90  TUNER  AMPLIFIER",349,4),("USER 0101 + CLAUDE",360,4)): q.text(t,222.5,y,c,136,z=.8,color="#d9cdba",themed=False)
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
q,say=case("deck",459,669.5,684,((484,524),),((90,210),),(671.5,682))
for x,t in ((70,"LINE IN"),(150,"LINE OUT")): q.socket(x-11,560,"white"); q.socket(x+11,560,"red"); say(t,x,543)
p.plate(L,459,R,669.5,(102,478,344,594),screws=[(x,y) for x in (4,440.5) for y in (469,658)])
for i,t in enumerate(("CASSETTE","DECK","N-90")): p.text(t,39,509.5+13.3*i,6.6,60)
p.slab("case",94,472,352,617,-60,3); p.frame("case",94,470,352,617.5,-58,50,8.5)
for x in (115.5,330.5): p.disc("steel",x,558,5.2,-56,22,0,1.5); p.disc("black",x,547,2.6,-56,20,0,1)
[p.disc("well",x,530,13,-59,8) for x in (176.5,268.5)]; reel=p.cassette(124,483.5,321,node="door")
p.frame("door",100.5,476,345.5,597,0,5,(2.6,3.2,2.6,21),3.5,1.1,"door","door"); p.slab("glass",102,478,344,577,1.2,.8,1,0,"door","cassette"); p.text("AUTO STOP",223,587.5,6.6,80,z=5,node="door",themed=True); p.node("door",pivot=p.pt(222.5,597),axis=[1,0,0],range=[0,13])
p.text("",222.5,497,7.4,166,z=-40+197*.0866-.85,node="door",id="title")
p.jack(27,606); p.jack(63,606); p.text("MIC",27,626.5,5.3,26); p.text("PHONES",63,626.5,5.3,34)
p.slab("black",102,622.5,356,669,-.2,2.4,1)
for i,(n,t) in enumerate((("record","RECORD"),("previous","REW"),("play","PLAY"),("next","FF"),("stop","STOP"),("pause","PAUSE"))): x=103.3+42.35*i; p.key(n,x,625.8,x+40,657.5,n); p.text(t,x+20.6,612.8,5.5,38)
p.text("TAPE",397,511,5.6,30); p.text("SELECT",397,522,5.6,40); p.switch("tape",397,541.7,17.5,13.5,3,.42,across=True); [p.text(t,397,562+10.7*i,5.4,40) for i,t in enumerate(("NORMAL","CrO2","METAL"))]
# tuner
q,say=case("tuner",684,799,814,((704,736),),((90,210),),(801,812))
q.socket(99,740,"white"); q.socket(121,740,"red"); say("OUTPUT",110,723); [q.disc("steel",x,740,6,0,5,0,1) for x in (330,352,374)]; say("ANTENNA",352,722)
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
q,say=case("amplifier",814,1000,1008,((836,896),(910,970)),((60,142),(158,240)))
for x,t in ((70,"TUNER"),(150,"TAPE")): q.socket(x-11,870,"white"); q.socket(x+11,870,"red"); say(t,x,853)
for i,x in enumerate((300,330,360,390)): q.post(x,870,("red","black")[i%2])
say("LEFT",315,848); say("RIGHT",375,848); q.slab("black",60,922,112,956,0,3,3,1); q.slab("well",68,929,104,949,2.4,1,2); [q.slab("steel",x,934,x+3,944,3.2,1.4) for x in (75,84.5,94)]; say("MAINS",86,912); q.disc("black",150,939,9,0,6,0,1); q.slab("symbol",143,938,157,940,6,.3); say("FUSE",150,922)
p.plate(L,814,R,1000,(85,831.5,356.5,944.5),screws=[(x,y) for x in (4.5,440.5) for y in (826,988)]); p.window(85,831.5,356.5,944.5,5,30)
for n,t,y in (("bass","BASS",867),("treble","TREBLE",937)): p.text(t,36.5,y-32.5,6.4,44); p.knob(n,36.5,y,17.6,depth=19); p.text("−",17.5,y+22.5,5,8); p.text("+",55.5,y+22.5,5,8)
marks=[(0,"−20",False),(.25,"−10",False),(.5,"0",False),(.74,"+3",True),(1,"+6",True)]
for n,t,x in (("needleleft","LEFT",158.5),("needleright","RIGHT",283)): p.meter(n,x,870.5,66,marks,z=-26,label=t); p.disc("well",x,911,11,-14,2,0,.6); p.disc("steel",x,909,1.6,-12.2,.6)
p.slab("well",89.5,911.5,352,940,-14,2,0,.4); p.slab("bezel",98,911,344,912,-12.2,.5); p.text("dB",222.5,901,6,20,z=-25.5,color="#efe0c4",glow=.35); p.lamp("peak",216,926,2.2,"#e02a14",z=-12.2)
p.text("LOUDNESS",400,839.5,5.6,50); p.switch("loudness",400,861.8,17.5,13.5,2,.46,across=True); p.text("ON",419.5,862,5.2,16); p.text("OFF",400,878.5,5.2,20)
p.text("POWER",400.5,906,6.2,44); p.lamp("standby",400.5,919.5,2.9); p.button("standby",400.5,943.5,14.8); p.text("INTEGRATED STEREO AMPLIFIER",222.5,965,6.6,150)
THEMES={"Champagne":{},
"Silver":dict(plate="#dcdee0",case="#a5a7aa",cover="#9da0a4",lid="#9da0a4",door="#b4b7ba",thumb="#74777a",key="#b9bbbd",display="#3fb4f0",amber="#ff6a3c",paper="#c9cdd0"),
"Midnight":dict(plate="#26262a",case="#1b1b1e",cover="#1a1a1d",lid="#1a1a1d",door="#1f1f23",groove="#77716a",key="#48474a",symbol="#e9dfcc",face="#6f6a64",mark="#f0e4cc",thumb="#8d877c",ink="#e6dcc8",screw="#6a655d",display="#f0952f"),
"Walnut":dict(plate="#dcc89f",case="#5a3820",cover=dict(color="#8a4f28",finish=5,grain=.3,size=2.2,rough=.38),lid="#4b3a2a",door="#ae9a72",key="#b59f77",face="#c9ab70",thumb="#a48a59",display="#7ee04a",amber="#ff8a3c",paper="#d8c49a")}
d.write(name="Stereo Stack",kind="stack",materials={k:v for k,v in (MATERIALS|p.materials).items() if any(s["material"]==k for s in d.S)},controls=p.controls,units=p.units,lamps=p.lamps,reel=reel,studio=dict(key=[-.42,1,.86],fill=1.02,ground=[.56,.545,.525],shadow=.42,reach=160),eye=dict(home=[24,12,960,166],straight=[860,166],alone=1030,rise=.03,middle=-97,width=700,tall=1.3),first="Champagne",themes=THEMES)
