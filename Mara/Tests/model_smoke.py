"""Local integration test with synthetic signal names only."""
import sys,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import heartbeat as h,brain,compute,weights
s=h.initial()
s["checks"]=[dict(title=title,priority=rank) for title,rank in zip(brain.GROUPS,["urgent","review","unknown","urgent","routine"])]
s["streak"]=2
if "--small" in sys.argv:compute.NEED_LARGE=99999
tags=compute.service("/api/tags")
print("verified",[(x,weights.verified(x,tags)) for x in (compute.LARGE,compute.SMALL)],flush=True)
print("before",compute.gpu.sample(),flush=True)
start=time.monotonic()
result=brain.choose(s)
print(s["compute"],s["lastModel"],"thinking",result,"valid",result in ("sources","updates"),"seconds",round(time.monotonic()-start,1),flush=True)
print("after",compute.gpu.sample(),flush=True)
