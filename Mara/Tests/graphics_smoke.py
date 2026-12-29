"""A live, local request. A simulated Steam signal can be injected during 26B execution."""
import sys,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import brain,compute as c,heartbeat as h
s=h.initial()
s["checks"]=[dict(title=title,priority=rank) for title,rank in zip(brain.GROUPS,["urgent","review","unknown","urgent","routine"])]
s["streak"]=2
sample=c.gpu.sample
measurements=[]
def measure():
    r=sample()
    measurements.append(r["free"])
    return r
c.gpu.sample=measure
print("free at start",measure(),flush=True)
tags=c.service("/api/tags")
for name in (c.SMALL,c.LARGE):
    tag=next((m for m in tags["models"] if m["name"]==name),{})
    print(name,tag.get("digest"),c.weights.verified(name,tags),flush=True)
assert c.weights.verified(c.LARGE,tags)
assert not c.service("/api/ps")["models"]
if "--interrupt" in sys.argv:
    real=c.gpu.steam
    def interrupted():
        if measurements[-1]<10000:
            print("simulated steam signal",flush=True)
            return True
        return real()
    c.gpu.steam=interrupted
real_chat=c.chat
def stats(payload,interrupt):
    if "--direct" in sys.argv:payload["think"]=False
    result=real_chat(payload,interrupt)
    print("reply",result.get("model"),result.get("done_reason"),result.get("eval_count"),len(result.get("message",{}).get("content","")),flush=True)
    return result
c.chat=stats
start=time.monotonic()
answer=brain.choose(s)
print("choice",answer,s["compute"],s["lastModel"],"elapsed",round(time.monotonic()-start,2),flush=True)
print("minimum free MiB",min(measurements),flush=True)
time.sleep(3)
print("idle",not c.service("/api/ps")["models"],"free MiB",measure()["free"])
