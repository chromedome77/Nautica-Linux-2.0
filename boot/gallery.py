"""Build an offline, portable browser tour from the seven selected QEMU captures."""
import base64
import json
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
from brand import logo

def gallery(folder,output):
    names=("startup","sign-in","desktop","search","calculator","console","shoal")
    data=[]
    for index,name in enumerate(names,1):
        raw=(folder/f"boot-{index:02d}-{name}.png").read_bytes()
        if not raw.startswith(b"\x89PNG\r\n\x1a\n"):raise ValueError(name)
        data.append("data:image/png;base64,"+base64.b64encode(raw).decode("ascii"))
    page=Path(__file__).with_suffix(".html").read_text()
    with output.open("x") as f:f.write(page.replace("<!--LOGO-->",logo()).replace("/*IMAGES*/[]",json.dumps(data)))

if __name__=="__main__":gallery(*map(Path,sys.argv[1:]))
