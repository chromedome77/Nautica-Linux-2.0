"""python3 Tests/check.py FOLDER: tests the build in FOLDER. Renders without a window; plays silent tones it makes itself."""
import ctypes as C,math,os,subprocess,sys,tempfile,time,unittest
from pathlib import Path
OUT=Path(sys.argv.pop(1)).resolve();os.environ["RELIEF_LIB"]=str(OUT/"relief.so");sys.path.insert(0,str(Path(__file__).parent))
import numpy as np,relief
ROOT=Path(__file__).resolve().parent.parent
EYE=dict(yaw=24,pitch=21,roll=0,fov=24,distance=760,tx=0,ty=82,tz=-97,sx=0,sy=0,flat=0)
class Picture(unittest.TestCase):
    @classmethod
    def setUpClass(c): c.d=relief.Device("Player")
    def test_every_control_can_be_hit(self):
        "In the straight view each control answers at the middle of its own solid."
        w,h=900,700;eye=EYE|dict(yaw=0,pitch=0,flat=1,ty=60,distance=640);self.d.draw(w,h,eye);seen={self.d.pick(x,y) for x in range(4,w,8) for y in range(4,h,8)}
        self.assertLessEqual({"volume","display","function","previous","play","next","stop","standby","lid","disc"},seen)
    def test_shadow_follows_the_light(self):
        s=self.d.m["studio"];old=s["key"]
        try:
            a=self.d.draw(500,400,EYE).astype(int);s["key"]=[.8,.6,.4];b=self.d.draw(500,400,EYE).astype(int)
        finally: s["key"]=old
        self.assertGreater(abs(a-b)[...,:3].mean(),2);self.assertTrue((self.d.draw(500,400,EYE)==a).mean()>.999)
    def test_bare_is_only_device_and_shadow(self):
        "By itself on the desktop: corners clear, body solid, the shadow see-through and never solid for the pointer."
        a=self.d.draw(760,700,EYE|dict(distance=1010),bare=1);k=a[...,3];l=self.d.l;l.deviceSolid.argtypes=[C.c_void_p,C.c_int,C.c_int]
        for y in (0,-1):
            for x in (0,-1): self.assertEqual(k[y,x],0)
        self.assertEqual(l.deviceSolid(self.d.d,5,5),0);at=np.argwhere(k==255);y,x=at[len(at)//2];self.assertEqual(l.deviceSolid(self.d.d,int(x),int(y)),1)
        dark=(k>25)&(k<170)&(a[...,:3].max(-1)==0);self.assertGreater(dark.sum(),2000);y,x=np.argwhere(dark)[dark.sum()//2];self.assertEqual(l.deviceSolid(self.d.d,int(x),int(y)),0)
        self.assertTrue((k[:,0]<6).all() and (k[:,-1]<6).all() and (k[0]<6).all() and (k[-1]<6).all(),"nothing is cut off at the edge of the window")
    def test_bounds_hold_the_device(self):
        "The card stands beside this box, so it has to fit the picture closely."
        k=self.d.draw(760,700,EYE|dict(yaw=0,pitch=14,distance=1010),bare=1)[...,3]==255;b=(C.c_float*4)();self.assertEqual(self.d.l.deviceBounds(self.d.d,b),1);y,x=np.nonzero(k);s=k.shape[1]/760
        for got,want in ((b[0],x.min()/s),(b[1],y.min()/s),(b[0]+b[2],x.max()/s),(b[1]+b[3],y.max()/s)): self.assertAlmostEqual(got,want,delta=5)
    def test_refuses_nonsense(self):
        l=self.d.l;bad=(relief.Solid*1)(relief.Solid(0,99,0,0));self.assertEqual(l.deviceModel(self.d.d,bad,1,None,0,None,0),0);self.d.__init__("Player")
class Clear(unittest.TestCase):
    @classmethod
    def setUpClass(c): c.d=relief.Device("Cassette")
    EYE=EYE|dict(pitch=14,distance=800,ty=63)
    def test_see_through_but_solid_for_the_pointer(self):
        "By itself, the desktop shows through the plastic, and a click there still reaches the cassette, not what is behind."
        d=self.d;a=d.draw(760,700,self.EYE|dict(yaw=0),bare=1,poses=relief.wound(d,1.));l=d.l;l.deviceSolid.argtypes=[C.c_void_p,C.c_int,C.c_int];b=(C.c_float*4)();l.deviceBounds(d.d,b)
        x,y=int(b[0]+b[2]*.58),int(b[1]+b[3]*.68);k=a.shape[0]/700;self.assertLess(a[int(y*k),int(x*k),3],200);inside=[(int(b[0]+b[2]*u),int(b[1]+b[3]*v)) for u in np.linspace(.06,.94,30) for v in np.linspace(.08,.92,20)]
        self.assertGreater(np.mean([l.deviceSolid(d.d,*q) for q in inside]),.97);self.assertGreater(np.mean([a[int(q[1]*k),int(q[0]*k),3]<150 for q in inside]),.12);self.assertEqual(l.deviceSolid(d.d,4,4),0)
    def test_parts_behind_the_plastic_are_hit(self):
        d=self.d;e=dict(yaw=0,pitch=0,roll=0,fov=24,distance=380,tx=0,ty=63,tz=-97.5,sx=0,sy=0,flat=1)
        for turn in (0,180): d.draw(900,700,e,poses=relief.wound(d,.5,0,turn));self.assertLessEqual({"reel","label"},{d.pick(x,y) for x in range(4,900,16) for y in range(4,700,16)})
class Winding(unittest.TestCase):
    def test_tape_keeps_its_length_and_touches_nothing(self):
        r=relief.model("Cassette")["reel"];l=C.CDLL(str(OUT/"relief.so"));d=type("D",(),dict(l=l,m=dict(reel=r)));R=relief.Reels(r["full"],r["empty"],*r["hub"],*r["roller"],r["strand"]);K=1.9
        for q in np.linspace(0,1,101):
            relief.wound(d,q);a,b=l.reelRadius(R,C.c_float(q)),l.reelRadius(R,C.c_float(1-q));self.assertAlmostEqual(a*a+b*b,r["full"]**2+r["empty"]**2,delta=1)
            self.assertGreater(2*r["hub"][0]-a-b,.5*K,"the packs");self.assertGreater(49*K-r["hub"][0]-a,.2*K,"the wall");self.assertGreater(math.hypot(r["roller"][0]-r["hub"][0],r["roller"][1]-r["hub"][1])-a-r["roller"][2],1*K,"the roller")
            for side,rad in ((-1,a),(1,b)): # the free tape ends on the pack, at a right angle to its radius
                s=l.reelStrand(R,rad,side);t=math.radians(s.angle);n=s.stretch*r["strand"];x=side*r["roller"][0]+s.x-math.sin(t)*n;y=r["roller"][1]+s.y+math.cos(t)*n;dx,dy=x-side*r["hub"][0],y-r["hub"][1];self.assertAlmostEqual(math.hypot(dx,dy),rad,delta=.05);self.assertAlmostEqual((-math.sin(t)*dx+math.cos(t)*dy)/rad,0,delta=.01);self.assertGreater(side*dx,0,"the outer side")
class Folding(unittest.TestCase):
    def test_nothing_touches(self):
        "Side view in mm, with the schedule of Player.Fold. Before the disc sank into the case first, it cut through lid and rim."
        n={v["name"]:v for v in relief.model("Player")["nodes"]};T,rest=n["carrier"]["travel"],n["carrier"]["rest"]
        def ease(q,a,b): t=min(1,max(0,(q-a)/(b-a)));return t*t*(3-2*t)
        def turn(p,z,y,deg): a=math.radians(deg);u,v=p[:,0]-z,p[:,1]-y;return np.c_[z+u*math.cos(a)+v*math.sin(a),y+v*math.cos(a)-u*math.sin(a)]
        line=lambda z,a,b,k=70:np.c_[np.full(k,float(z)),np.linspace(a,b,k)]
        carrier=np.r_[line(-104,72,194),line(-100.6,72,194),line(-99,97,207)];y=np.linspace(96,228,90);sag=-7*(1-((y-162)/66)**2);lid=np.r_[np.c_[-161+sag,y],np.c_[-159.4+sag,y]]
        for q in np.linspace(0,1,201):
            c=turn(carrier,-104,74,-90*ease(q,.38,.72))+[T[2]*ease(q,.05,.35),T[1]*ease(q,.1,.4)+(-T[1]-rest)*ease(q,.7,.9)];l=turn(lid,-158,96,27-25*ease(q,0,.2)+88*ease(q,.68,1))
            self.assertGreater(np.sqrt(((c[:,None]-l[None])**2).sum(2)).min(),4,f"lid, at {q:.2f}");self.assertGreater(c[:,1].min(),8,"floor")
            z=c[(c[:,1]>82)&(c[:,1]<96),0]
            if len(z): self.assertGreater(min(-27.7-z.max(),z.min()+164.7),4,f"rim, at {q:.2f}")
class Panel(unittest.TestCase):
    @classmethod
    def setUpClass(c): c.d=relief.Device("Stack");c.E=dict(yaw=0,pitch=0,roll=0,fov=24,distance=860,tx=0,ty=166,tz=-97,sx=0,sy=0,flat=1)
    def test_every_control_can_be_hit(self):
        self.d.draw(560,907,self.E);k=907/(2*860*math.tan(math.radians(12)));seen={self.d.pick(280+q["box"][0]*k,453.5-(q["box"][1]-166)*k) for q in self.d.m["solids"] if q["part"]!="body"}|{self.d.pick(280,453.5-((1008-590)*.33-166)*k)}; # the door below its window, and the middle of each solid
        moves={n["name"] for n in self.d.m["nodes"]}-{"body","needleleft","needleright","pointer","left","right","packleft","packright"}
        self.assertLessEqual(moves|{"cassette"},seen)
    def test_rotation_then_movement(self):
        e=self.E|dict(yaw=28,pitch=18,flat=0,distance=1090)
        a=self.d.draw(560,620,e)
        self.d.draw(640,620,e|dict(yaw=-30))
        np.testing.assert_allclose(a,self.d.draw(560,620,e),atol=1,rtol=0)
        moved={"door":12}
        b=self.d.draw(560,620,e,angles=moved)
        self.assertGreater(np.count_nonzero(a!=b),500)
        np.testing.assert_allclose(b,relief.Device("Stack").draw(560,620,e,angles=moved),atol=1,rtol=0)
    def test_each_light_is_its_own(self):
        "A column lights its own stripe of the display and nothing else; without power it is dark."
        off=[(0,0)]*63+[(1,0)];a=self.d.draw(560,907,self.E,lights=off).astype(int)
        for c in (0,17,35):
            on=list(off);on[c]=(40,0);k=abs(self.d.draw(560,907,self.E,lights=on).astype(int)-a)[...,:3].max(-1)>40;y,x=np.nonzero(k);s=560/(2*860*math.tan(math.radians(12))*560/907);want=280+(83+(c+.5)*280/36-222.5)*.33*s
            self.assertAlmostEqual((x.min()+x.max())/2,want,delta=1.5);self.assertLess(x.max()-x.min(),280/36*.33*s);on[63]=(0,0);self.assertLess(abs(self.d.draw(560,907,self.E,lights=on).astype(int)-self.d.draw(560,907,self.E,lights=off[:63]+[(0,0)]).astype(int)).max(),3)
    def test_shadow_ends_inside_its_own_window(self):
        "Also turned, and dark without music."
        e=self.d.m["eye"]
        for yaw in (0,24,-40,65,90,140): k=self.d.draw(700,910,dict(yaw=yaw,pitch=14,roll=0,fov=24,distance=e["alone"],tx=0,ty=166,tz=-97,sx=0,sy=e["rise"],flat=0),bare=1)[...,3];self.assertLess(max(k[:,0].max(),k[:,-1].max(),k[0].max(),k[-1].max()),8,yaw)
        a=self.d.draw(560,907,self.E);self.assertLess(a[200:400,120:440,0].max()-a[200:400,120:440,2].max(),60,"no lamp glows on its own")
    def test_door_takes_the_cassette_through_the_opening(self):
        "Side view in pixels of the picture: height above the hinge, distance before the plate, whose opening ends 119 above it."
        T=197*.0866;box=np.array([(z,y) for y in np.linspace(-17.3,113.5,80) for z in np.linspace(-40,-40+T+2,20)])
        for q in np.linspace(0,13,60):
            a=math.radians(q);z,y=box[:,0]*math.cos(a)+box[:,1]*math.sin(a),box[:,1]*math.cos(a)-box[:,0]*math.sin(a);inside=(z>-8)&(z<0);self.assertLess(y[inside].max(initial=0),118.5,f"{q:.1f} degrees");self.assertGreater(z.min(),-57,"back of the bay");self.assertGreater(y.min(),-20.5,"floor of the bay")
class Sections(unittest.TestCase):
    def test_never_through_each_other_and_always_home(self):
        with tempfile.TemporaryDirectory() as t: subprocess.run(["swiftc","-O","-parse-as-library",str(ROOT/"Rack.swift"),str(ROOT/"Tests/rack.swift"),"-o",t+"/rack"],check=True,capture_output=True); r=subprocess.run([t+"/rack"],capture_output=True,text=True,timeout=100); self.assertEqual(r.returncode,0,r.stdout[-600:])
    def test_contact_boxes_hold_the_real_parts(self): # Rack.width and Rack.depth, as seen in outline from the front and the side
        d=relief.Device("Stack");names=[n["name"] for n in d.m["nodes"]];wide=deep=0
        for u in d.m["units"]:
            away={v["name"]:dict(mx=5000) for v in d.m["units"] if v is not u}
            for yaw in (0,90):
                k=d.draw(900,900,dict(yaw=yaw,pitch=0,roll=0,fov=4,distance=6000,tx=0,ty=u["bottom"]+u["height"]/2,tz=-97,sx=0,sy=0,flat=1),bare=1,poses=away)[...,3]==255;x=np.nonzero(k)[1];m=(x.max()-x.min()+1)/k.shape[1]*2*6000*math.tan(math.radians(2))
                if yaw: deep=max(deep,m)
                else: wide=max(wide,m)
        self.assertGreater(wide,140);self.assertLess(wide,151.6);self.assertGreater(deep,95);self.assertLess(deep,118)
class Drawer(unittest.TestCase):
    def test_shelf_knows_and_keeps_the_music(self):
        with tempfile.TemporaryDirectory(prefix="shelf-test") as t: subprocess.run(["swiftc","-parse-as-library",str(ROOT/"Shelf.swift"),str(ROOT/"Tests/shelf.swift"),"-o",t+"/shelf"],check=True,capture_output=True); r=subprocess.run([t+"/shelf"],env=os.environ|{"HOME":t,"CFFIXED_USER_HOME":t},capture_output=True,text=True,timeout=30); self.assertEqual(r.returncode,0,r.stdout[-900:]+r.stderr[-300:])
    def test_every_app_brings_both_kinds(self):
        for a in ("Disc Deck","Cassette","Stereo Stack"):
            for k in ("tape","disc"): m=__import__("plistlib").loads((OUT/f"{a}.app/Contents/Resources/{k}.plist").read_bytes());self.assertEqual(len(m["themes"]),6);self.assertTrue(all(0<=v<=1 for r in m["face"].values() for v in r))
class Sampler(unittest.TestCase):
    def test_every_ready_made_control_builds(self):
        d=relief.Device("Sampler");a=d.draw(700,500,dict(yaw=20,pitch=20,roll=0,fov=24,distance=600,tx=0,ty=60,tz=-97,sx=0,sy=0,flat=0));self.assertGreater(a[...,:3].std(),20);self.assertEqual({v["kind"] for v in d.m["controls"].values()},{"knob","switch","meter","pointer"})
class Amplifier(unittest.TestCase):
    Sound=relief.struct("Sound",[(C.c_float,"balance bass treble loud low high"),(C.c_int,"tape")])
    def run_tone(self,hz,amp=.1,n=48000,**q):
        l=C.CDLL(str(OUT/"relief.so"));l.toneCreate.restype=C.c_void_p;t=C.c_void_p(l.toneCreate());x=np.repeat((amp*np.sin(2*np.pi*hz*np.arange(n)/48000)).astype(np.float32),2);y=x.copy()
        for i in range(0,n,1024): l.toneRun(t,self.Sound(**q),y[2*i:].ctypes.data_as(C.POINTER(C.c_float)),min(1024,n-i))
        l.toneFree(t);return x,y
    def gain(self,hz,c=0,**q): x,y=self.run_tone(hz,**q);k=slice(len(x)//2+c,None,2);return 20*math.log10(max(1e-9,np.sqrt((y[k]**2).mean())/np.sqrt((x[k]**2).mean())))
    def test_flat_changes_no_sample(self): x,y=self.run_tone(440);self.assertTrue((x==y).all())
    def test_knobs_and_filters_do_what_they_say(self):
        for hz,want,d,q in ((30,12,1,dict(bass=12)),(30,-12,1,dict(bass=-12)),(2000,0,.6,dict(bass=12)),(16000,12,1.2,dict(treble=12)),(500,0,.6,dict(treble=12)),(30,-3,.3,dict(low=30)),(1000,0,.2,dict(low=30)),(8000,-3,.3,dict(high=8000)),(1000,0,.2,dict(high=8000)),(15000,-4.7,.4,dict(tape=1)),(100,0,.3,dict(tape=1))): self.assertAlmostEqual(self.gain(hz,**q),want,delta=d,msg=f"{hz} Hz {q}")
        self.assertLess(self.gain(1000,0,balance=1),-60);self.assertAlmostEqual(self.gain(1000,1,balance=1),0,delta=.01)
    def test_boosted_peaks_stay_in_range(self): self.assertLessEqual(abs(self.run_tone(60,.98,bass=12,loud=9)[1]).max(),1)
    def test_spectrum_shows_the_right_band_and_level(self):
        l=C.CDLL(str(OUT/"relief.so"));o=(C.c_float*36)()
        for hz in (100,440,1000,6000,12000):
            for amp,dB in ((1,0),(.1,-20)): x=(amp*np.sin(2*np.pi*hz*np.arange(4096)/48000)).astype(np.float32);l.toneBands(x.ctypes.data_as(C.POINTER(C.c_float)),4096,C.c_float(50),C.c_float(16000),o,36);k=int(np.argmax(o));self.assertLess(abs(k+.5-36*math.log(hz/50)/math.log(320)),1.6,hz);self.assertAlmostEqual(10*math.log10(sum(10**(v/10) for v in o)),dB,delta=1)
class Sound(unittest.TestCase):
    def test_play_pause_seek_end_and_failure(self):
        l=C.CDLL(str(OUT/"relief.so"));l.deckCreate.restype=C.c_void_p;l.deckTime.restype=C.c_double;d=C.c_void_p(l.deckCreate());l.deckVolume(d,C.c_float(0))
        def until(state,s=4):
            end=time.monotonic()+s
            while l.deckState(d)!=state and time.monotonic()<end: time.sleep(.02)
            self.assertEqual(l.deckState(d),state)
        with tempfile.TemporaryDirectory() as t:
            f=t+"/tone.wav";subprocess.run(["ffmpeg","-v","error","-f","lavfi","-i","sine=duration=6",f],check=True)
            l.deckPlay(d,f.encode(),C.c_double(0));time.sleep(1);self.assertGreater(l.deckTime(d),.4);b=(C.c_float*36)();v=(C.c_float*2)();self.assertEqual(l.deckScope(d,b,36,v),1);self.assertLess(abs(int(np.argmax(b))-13),2,"440 Hz is seen while it is heard");self.assertAlmostEqual(v[0],-24.1,delta=1,msg="ffmpeg's sine is -21 dB, each side of it 3 less");l.deckPause(d,1);self.assertEqual(l.deckScope(d,b,36,v),0);time.sleep(.2);a=l.deckTime(d);time.sleep(.4);self.assertEqual(a,l.deckTime(d));l.deckPause(d,0);time.sleep(.6);self.assertGreater(l.deckTime(d),a)
            l.deckPlay(d,f.encode(),C.c_double(5.2));until(3);l.deckPlay(d,(t+"/none.mp3").encode(),C.c_double(0));until(4);l.deckStop(d);self.assertEqual(l.deckState(d),0);l.deckFree(d)
unittest.main()
