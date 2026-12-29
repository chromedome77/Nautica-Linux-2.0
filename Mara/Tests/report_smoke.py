"""Read current host evidence in memory only, without dispatching a timer, alerts, or mail."""
import json, os, sys, time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import heartbeat as h

home=Path.home()
now=int(time.time())
fd=h.folder(home,h.PRIVATE)
try:s=h.load(fd,"state.json",{})
finally:os.close(fd)
assert s["local"] and not s["paused"]
s.update(alerts=False,email=False)
h.memory.age(s,now)
h.check(home,s,now)
h.advisor.observe(home,s,now)
h.diagnostics.follow(s,h.diagnostics.scan(home,now),now,h.event)
h.compute.meter(s)
start=time.monotonic()
h.reporting.compose(s,now)
print(round(time.monotonic()-start,1),"seconds",s["compute"]["reason"])
report=s["journal"][0]
print(json.dumps(report,ensure_ascii=False))
assert report["by"].startswith("Gemma 4")
