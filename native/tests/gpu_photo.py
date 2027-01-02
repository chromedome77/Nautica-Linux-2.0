"""Compares Preview's colours on the graphics card with the processor's. Drawn pictures only. Run it alone:
    python3 tests/gpu_photo.py path/to/libpacific-photo.so"""
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
sys.dont_write_bytecode = True
import numpy as np
import naut
from host.media import photo_engine as engine
from host.media.photo_gpu import Card

rng = np.random.default_rng(1)


def drawn(w, h, deep, scale=1.0):
    y, x = np.mgrid[0:h,0:w].astype(np.float32)
    base = np.stack((.5+.5*np.sin(x/97+y/301),.5+.5*np.sin(x/211-y/83),.5+.5*np.cos(x/57+y/131)),2)
    base[(x//40+y//30)%7 == 0] *= .15               # hard edges
    base = np.clip(base+rng.normal(0,.03,(h,w,3)),0,1)
    source = engine.Source(Path("x"),(base*(65535 if deep else 255)).astype(np.uint16 if deep else np.uint8),raw=deep,scale=scale)
    if deep:
        source.base = engine.encode(engine.light_steps()*1.3).clip(0,1).astype(np.float32)
    return source


recipes = {"nothing":{}}
for name in engine.SLIDERS:
    for value in (.7,) if name in ("sharpness","noise") else (.7,-.6):
        recipes[f"{name} {value}"] = {name:value}
recipes.update({"look "+n:{"look":n,"exposure":.1} for n, _ in engine.LOOKS})
recipes["curve"] = {"curve":[[0,.05],[.3,.2],[.7,.85],[1,1]]}
recipes["vignette, cropped"] = {"vignette":-.8,"crop":[.1,.2,.7,.9],"angle":7.0,"quarters":1,"flip":True}
recipes["everything"] = {"exposure":.2,"contrast":.3,"shadows":.5,"highlights":-.5,"whites":.2,"blacks":-.2,"temperature":.2,"tint":-.1,"clarity":.4,
                         "vibrance":.3,"saturation":.1,"noise":.5,"sharpness":.6,"vignette":-.3,"look":"vivid"}

with tempfile.TemporaryDirectory() as folder:
    for name, place in (("photo_gpu.py",ROOT/"host/media/photo_gpu.nmedia"),("libpacific-photo.so",Path(sys.argv[1]))):
        shutil.copy(place,Path(folder)/name)
    ours, theirs = socket.socketpair(socket.AF_UNIX,socket.SOCK_SEQPACKET)
    helper = subprocess.Popen([sys.executable,"-I","-B",folder+"/photo_gpu.py","serve",str(theirs.fileno())],pass_fds=[theirs.fileno()])
    theirs.close()
    card = Card(ours.detach())
    assert card.works(True), "no card"
    bad = []
    for label, source in (("8 bits 1503x997",drawn(1503,997,False)),("16 bits 1200x801",drawn(1200,801,True,.3)),("8 bits 61x700",drawn(61,700,False)),("16 bits 5000x3333",drawn(5000,3333,True))):
        few = ("nothing","everything","noise 0.7","vignette, cropped") if source.size[0] > 4096 else recipes
        worst = 0
        for name in few:
            recipe = {**engine.fresh(),**recipes[name]}
            for deep_out in (False,True) if name == "everything" else (False,):
                engine.CARD = None
                right = engine.colours(source,recipe,deep_out)
                engine.CARD = card
                found = engine.on_card(source,recipe,engine.first_tables(source,recipe),
                    None if not any(recipe[n] for n in ("whites","blacks","contrast")) and recipe["curve"] == engine.LINE else engine.tone_table(recipe),
                    engine.region_table(recipe),deep_out)
                assert found is not None, name
                off = np.abs(right.astype(int)-found.astype(int))
                if deep_out:
                    off = off/257
                most, share = off.max(), (off > .5).mean()
                worst = max(worst,most)
                if most > 1 or share > .01:
                    bad.append((label,name,deep_out,float(most),round(float(share)*100,3)))
        print(f"{label}: at most {worst:.2f} of 255 off",flush=True)
    for b in bad: print("DIFFERS",b)
    if "--time" in sys.argv:
        for label, source in (("2048",drawn(2048,1365,True)),("33 MP",drawn(7008,4672,True))):
            engine.masks(source)
            for name in ("nothing","everything"):
                recipe = {**engine.fresh(),**recipes[name]}; engine.colours(source,recipe)
                taken = []
                for _ in range(9 if label == "2048" else 3):
                    a = time.perf_counter(); engine.colours(source,recipe); taken.append((time.perf_counter()-a)*1000)
                print(f"{label:6} {name:11} {sorted(taken)[len(taken)//2]:7.1f} ms")
    card.line.close()
    helper.wait(5)
sys.exit(bool(bad))
