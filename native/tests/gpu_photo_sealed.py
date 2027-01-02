"""The whole sealed engine with the graphics card: it answers, matches the processor, and what reads photos can't open the card.
Drawn pictures only. Run it alone."""
import os
from pathlib import Path
import struct
import sys
import tempfile
import time

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
sys.dont_write_bytecode = True
import numpy as np
from PIL import Image
import naut
from host.media import photo_service as service

here = Path(service.__file__).resolve().parent
assert service.card(here), "no card, or not built"
recipe = {**service.fresh(),"exposure":.2,"contrast":.3,"shadows":.4,"clarity":.3,"noise":.5,"sharpness":.4,"vignette":-.3}


def frame(path):
    data = path.read_bytes()
    _, w, h, _ = struct.unpack("<4s3I",data[:16])
    return np.frombuffer(data,np.uint8,offset=16).reshape(h,w,4).astype(int)


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder); photo = root/"One.jpg"
    y, x = np.mgrid[0:2000,0:3000]
    Image.fromarray(np.stack(((x//12)%256,(y//8)%256,((x+y)//20)%256),2).astype(np.uint8)).save(photo,quality=95)
    pictures = {}
    for way in ("card","processor"):
        os.environ["PACIFIC_PHOTO_CPU"] = "0" if way == "card" else "1"
        out = root/way; out.mkdir()
        a = time.perf_counter(); engine = service.Engine(photo,out)
        about = engine.ask(do="open",path=engine.inside,longest=2048)
        first = engine.ask(do="show",recipe=service.fresh()); ready = time.perf_counter()-a
        taken = []
        time.sleep(1)               # the card starts beside the first picture
        for n in range(9):
            a = time.perf_counter(); got = engine.ask(do="show",recipe={**recipe,"exposure":n/20}); taken.append((time.perf_counter()-a)*1000)
        got = engine.ask(do="show",recipe=recipe)
        assert got["card"] == (way == "card"), way
        pictures[way] = frame(out/got["frame"])
        a = time.perf_counter(); got = engine.ask(do="show",recipe=recipe,sharp=True); assert got["card"] == (way == "card"); sharp = time.perf_counter()-a
        a = time.perf_counter(); got = engine.ask(do="write",recipe=recipe,kind="jpeg"); assert got["card"] == (way == "card"); saved = time.perf_counter()-a
        print(f"{way:9} first picture {ready*1000:.0f} ms, slider {sorted(taken)[4]:.0f} ms, sharp {sharp*1000:.0f} ms, save {saved*1000:.0f} ms",flush=True)
        engine.close()
    off = np.abs(pictures["card"]-pictures["processor"])
    print("largest difference",off.max(),"of 255")
    assert off.max() <= 1

    # A photo with colours of its own: the card shows them through a table, which takes a moment. Then many pictures in the same places.
    wide, same = root/"Wide.png", root/"Same.png"           # without loss, so that both have the same pixels
    Image.open(photo).save(same)
    Image.open(photo).save(wide,icc_profile=Path("/usr/share/color/icc/colord/AdobeRGB1998.icc").read_bytes())
    steps = [{**recipe,"exposure":n/20-.3} for n in range(8)]
    kept = {}
    for way in ("card","processor"):
        os.environ["PACIFIC_PHOTO_CPU"] = "0" if way == "card" else "1"
        out = root/("wide "+way); out.mkdir()
        engine = service.Engine(wide,out); engine.ask(do="open",path=engine.inside,longest=2048); engine.ask(do="show",recipe=recipe)
        time.sleep(1.5); engine.ask(do="show",recipe=recipe)
        for step in steps:
            got = engine.ask(do="show",recipe=step); assert got["card"] == (way == "card"), way
            kept.setdefault(way,[]).append((frame(out/got["frame"]),got["bars"]))
        got = engine.ask(do="show",recipe=recipe,sharp=True); kept[way].append((frame(out/got["frame"]),None))
        files = sorted(p.name for p in out.iterdir()); engine.close()
        print(way,"with a profile, files left:",len(files),flush=True)
    off = max(np.abs(a-b).max() for (a, _), (b, _) in zip(kept["card"],kept["processor"]))
    bars = max(np.abs(np.array(a)-np.array(b)).max() for (_, a), (_, b) in zip(kept["card"],kept["processor"]) if a)
    share = max((np.abs(a-b) > 0).mean() for (a, _), (b, _) in zip(kept["card"],kept["processor"]))
    print("with a profile: largest difference",off,"of 255, in",round(share*100,4),"% of the numbers, histogram",bars,"of 1000")
    assert share < .001 and bars <= 2         # one step beside in a wide profile can be several in sRGB
    # The same pixels without the profile, converted here, have to be the same picture to the last number.
    from host.media import photo_engine
    from PIL import ImageCms
    os.environ["PACIFIC_PHOTO_CPU"] = "0"
    engine = service.Engine(same,root/"card"); engine.ask(do="open",path=engine.inside,longest=2048); engine.ask(do="show",recipe=recipe); time.sleep(1)
    change = photo_engine.transform(Path("/usr/share/color/icc/colord/AdobeRGB1998.icc"),"RGB")
    for step, (shown, _) in zip(steps,kept["card"]):
        got = engine.ask(do="show",recipe=step); assert got["card"]
        plain = Image.fromarray(frame(root/"card"/got["frame"])[...,:3].astype(np.uint8))
        assert (np.asarray(ImageCms.applyTransform(plain,change)) == shown[...,:3]).all(), step["exposure"]
    engine.close(); print("the card's colours for the screen are exact")

    # The door itself, with a stand-in for the photo engine that tries the devices, the helper's memory and a child program.
    probe = root/"probe.py"
    probe.write_text("""
import json,os,subprocess,sys
def tried(path,how=os.O_RDWR):
    try: os.close(os.open(path,how)); return 'open'
    except OSError as e: return e.strerror
from photo_gpu import Card
card=Card(int(sys.argv[2])); found={'helper works':card.works(True)}
for n in ('nvidiactl','nvidia0','nvidia-uvm'): found[n]=tried('/dev/'+n)
helper=[p for p in os.listdir('/proc') if p.isdigit() and b'serve' in open('/proc/'+p+'/cmdline','rb').read()]
found['helpers']=len(helper)
for p in helper:
    found['its memory']=tried('/proc/'+p+'/mem'); found['its root']=tried('/proc/'+p+'/root/dev/nvidia0')
found['a program it starts']=subprocess.run(['/usr/bin/sh','-c','exec 3<>/dev/nvidiactl && echo open || echo denied'],capture_output=True,text=True).stdout.strip() or 'denied'
found['out']=tried('/out/x',os.O_CREAT|os.O_WRONLY)
sys.path.insert(0,'/engine')
print(json.dumps(found))
""".replace("from photo_gpu","sys.path.insert(0,'/engine')\nfrom photo_gpu",1))
    os.environ["PACIFIC_PHOTO_CPU"] = "0"
    import subprocess
    real = subprocess.Popen
    caught = []
    service.subprocess.Popen = lambda args,**more: caught.append(real([str(probe) if a == str(here/"photo_engine.nmedia") else a for a in args],**more)) or caught[-1]
    engine = service.Engine(photo,root/"card")
    import json
    found = json.loads(engine.process.stdout.readline())
    service.subprocess.Popen = real
    engine.close()
    print(found)
    assert found["helper works"] and found["helpers"] == 1 and found["out"] == "open"
    assert all("ermission" in found[n] for n in ("nvidiactl","nvidia0","nvidia-uvm","its memory","its root")) and found["a program it starts"] == "denied"

    # A broken library, and a helper that dies between two pictures: the processor goes on with the same picture.
    broken = root/"broken.so"; broken.write_bytes(b"not a library")
    for case in ("broken library","helper dies"):
        if case == "broken library":
            service.subprocess.Popen = lambda args,**more: real([str(broken) if str(a).endswith("libpacific-photo.so") and not str(a).startswith("/engine") else a for a in args],**more)
        engine = service.Engine(photo,root/"card")
        service.subprocess.Popen = real
        engine.ask(do="open",path=engine.inside,longest=2048); engine.ask(do="show",recipe=recipe); time.sleep(1)
        got = engine.ask(do="show",recipe=recipe)
        assert got["card"] == (case == "helper dies"), case
        if case == "helper dies":
            family = {engine.process.pid}
            for _ in range(5):
                for p in Path("/proc").glob("[0-9]*/stat"):
                    try:
                        if int(p.read_text().rsplit(")",1)[1].split()[1]) in family: family.add(int(p.parent.name))
                    except OSError: pass
            helper = [p for p in family if b"\0serve\0" in Path(f"/proc/{p}/cmdline").read_bytes()]
            assert len(helper) == 1, helper
            os.kill(helper[0],9)
        for wish in ({"do":"show"},{"do":"show","sharp":True},{"do":"write","kind":"jpeg"}):
            got = engine.ask(recipe=recipe,**wish)
            assert not got["card"], (case,wish)
            if wish == {"do":"show"}:
                assert (frame(root/"card"/got["frame"]) == pictures["processor"]).all(), case
        engine.close(); print(case,"- the processor goes on",flush=True)
print("PASS")
