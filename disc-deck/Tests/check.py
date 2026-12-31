"""python3 Tests/check.py FOLDER: tests the build in FOLDER. Renders without a window; plays silent tones it makes itself."""
import ctypes as C,math,os,subprocess,sys,tempfile,time,unittest
from pathlib import Path
OUT=Path(sys.argv.pop(1)).resolve();os.environ["RELIEF_LIB"]=str(OUT/"relief.so");sys.path.insert(0,str(Path(__file__).parent))
import numpy as np,relief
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
        "The bubble points at this box, so it has to fit the picture closely."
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
class Sound(unittest.TestCase):
    def test_play_pause_seek_end_and_failure(self):
        l=C.CDLL(str(OUT/"relief.so"));l.deckCreate.restype=C.c_void_p;l.deckTime.restype=C.c_double;d=C.c_void_p(l.deckCreate());l.deckVolume(d,C.c_float(0))
        def until(state,s=4):
            end=time.monotonic()+s
            while l.deckState(d)!=state and time.monotonic()<end: time.sleep(.02)
            self.assertEqual(l.deckState(d),state)
        with tempfile.TemporaryDirectory() as t:
            f=t+"/tone.wav";subprocess.run(["ffmpeg","-v","error","-f","lavfi","-i","sine=duration=6",f],check=True)
            l.deckPlay(d,f.encode(),C.c_double(0));time.sleep(1);self.assertGreater(l.deckTime(d),.4);l.deckPause(d,1);time.sleep(.2);a=l.deckTime(d);time.sleep(.4);self.assertEqual(a,l.deckTime(d));l.deckPause(d,0);time.sleep(.6);self.assertGreater(l.deckTime(d),a)
            l.deckPlay(d,f.encode(),C.c_double(5.2));until(3);l.deckPlay(d,(t+"/none.mp3").encode(),C.c_double(0));until(4);l.deckStop(d);self.assertEqual(l.deckState(d),0);l.deckFree(d)
unittest.main()
