"""Check widget edges at true 1× and 2× on the nested compositor, before outer scaling."""
import shutil
import sys
import tempfile
import time
from pathlib import Path
from PIL import Image

sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

source=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
with tempfile.TemporaryDirectory() as staging:
    root=Path(staging)
    native=root/'native'
    shutil.copytree(source,native)
    (root/'assets').symlink_to(source.parent/'assets')
    (root/'Packages').symlink_to(source.parent/'Packages')
    broker=native/'broker.py'
    original=broker.read_text()
    for scale in (1,2):
        # An outer 2× mode alone enlarges the entire nested 1× window with bilinear filtering.
        broker.write_text(f"""import subprocess
output=subprocess.check_output(['wlr-randr'],text=True).split()[0]
assert output.startswith('WL-'),output
subprocess.run(['wlr-randr','--output',output,'--scale','{scale}'],check=True)
"""+original)
        for contrast in (False,True):
            options=dict(desktopWidgets="Display,68,74,S|Weather,246,74,S|Calendar,424,74,S|Clock,602,74,S",
                         dock_hide=1,reduceMotion=1,logoStill=1,aiNoWeekly=1,desktop_icons=0,
                         widgetTheme="Glass",reduceTransparency=1,contrast=int(contrast))
            with NativeSandbox(native,width=848*scale,height=520*scale,settings=options,
                               dark=True,samples=False,software=True) as d:
                d("move",x=800*scale,y=475*scale)
                time.sleep(.6)
                path=out/f"widgets-{scale}-{'contrast' if contrast else 'normal'}.png"
                d("look",path=str(path),cursor=False)
                with Image.open(path) as image:
                    assert image.width==848*scale
                    for x in (118,152,184):
                        samples=[image.getpixel((x*scale,74*scale+y))[0] for y in range(6)]
                        print(path.name,x,samples,flush=True)
                        stroke=scale if contrast else 1
                        assert min(samples[:stroke])>samples[-1]+18, samples
                        assert max(samples[stroke:])-min(samples[stroke:])<=4, samples
                assert 'Traceback' not in d.logs(),d.logs()
