"""Drives the 3D core from Python: used by the tests, and to compare with a picture that stays outside the project."""
import ctypes as C,os,plistlib
from pathlib import Path
import numpy as np
HERE=Path(__file__).resolve().parents[1];f,i=C.c_float,C.c_int
def struct(n,fields): return type(n,(C.Structure,),{"_fields_":[(k,t) for t,ks in fields for k in ks.split()]})
Solid=struct("Solid",[(i,"node kind material axis"),(f,"x y z w h d r bevel a b c e f")]);Material=struct("Material",[(f,"r g b rough metal grain size glow alpha"),(i,"finish")])
Label=struct("Label",[(i,"node axis"),(f,"x y z w h size r g b glow"),(i,"weight align"),(C.c_char_p,"text")]);Pose=struct("Pose",[(i,"parent"),(f,"px py pz ax ay az angle mx my mz")])
Eye=struct("Eye",[(f,"yaw pitch roll fov distance tx ty tz sx sy"),(i,"flat")]);Studio=struct("Studio",[(f*3,"key"),(f,"fill"),(f*3,"ground"),(f,"shadow"),(i,"bare")])
lin=lambda h:[((v/12.92) if v<=.04045 else ((v+.055)/1.055)**2.4) for v in (int(h[k:k+2],16)/255 for k in (1,3,5))]
class Device:
    def __init__(self,name,lib=os.environ.get("RELIEF_LIB","relief.so")):
        self.l=l=C.CDLL(lib);l.deviceCreate.restype=C.c_void_p;l.deviceError.restype=l.deviceName.restype=C.c_char_p
        self.d=C.c_void_p(l.deviceCreate(str(HERE/"Shaders").encode()));assert self.d.value,l.deviceError().decode()
        m=self.m=plistlib.loads((HERE/f"Devices/{name}.plist").read_bytes());names=list(m["materials"])
        S=(Solid*len(m["solids"]))(*[Solid(s["node"],s["kind"],names.index(s["material"]),s["axis"],*s["box"],*s["hole"]) for s in m["solids"]])
        M=(Material*len(names))(*[Material(*lin(v["color"]),*(v[k] for k in ("rough","metal","grain","size","glow","alpha","finish"))) for v in m["materials"].values()])
        T=(Label*len(m["labels"]))(*[Label(t["node"],t["axis"],*t["box"],t["size"],*lin(t["color"]),t["glow"],t["weight"],t["align"],t["text"].encode()) for t in m["labels"]])
        assert l.deviceModel(self.d,S,len(S),M,len(M),T,len(T)),l.deviceError().decode()
    def draw(self,w,h,eye,angles={},press={},density=1.,bare=0):
        P=(Pose*len(self.m["nodes"]))()
        for k,n in enumerate(self.m["nodes"]): a=angles.get(n["name"],n.get("range",[0])[0] if n["name"]=="lid" else 0);t=a/n["range"][1] if "travel" in n else 0;P[k]=Pose(n["parent"],*n.get("pivot",[0,0,0]),*n.get("axis",[0,0,0]),a,*[t*v for v in n.get("travel",[0,0,0])[:2]],t*n.get("travel",[0,0,0])[2]-press.get(n["name"],0))
        s=self.m["studio"];assert self.l.deviceDraw(self.d,P,len(P),Eye(**eye),Studio((f*3)(*s["key"]),s["fill"],(f*3)(*s["ground"]),s["shadow"],bare),None,0,0,w,h,f(density)),self.l.deviceError().decode()
        H=i();W=self.l.devicePixels(self.d,None,0,C.byref(H));o=np.zeros((H.value,W,4),np.uint8);self.l.devicePixels(self.d,o.ctypes.data_as(C.c_void_p),o.size,C.byref(H));return o
    def pick(self,x,y): k=self.l.devicePick(self.d,f(x),f(y),(f*3)());return self.m["solids"][k]["part"] if k>=0 else None
