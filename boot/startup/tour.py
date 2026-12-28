"""Make an offline tour from the startup suite's public screens only."""
import base64
import json
from pathlib import Path
import sys

slides=[
    ("main-entries","Boot menu","Choose a startup path","Nautica starts after two seconds. Hold Space to stop the countdown, then choose with the arrow keys and Enter. Arch entries shown in the workstation rehearsal are stand-ins."),
    ("main-overview","Overview","Nautica Linux Startup","This QEMU guest reports four CPUs. Temperature appears only when Linux can read a sensor."),
    ("main-storage","Storage","Check the drives","Two test disks and the removable boot image are visible. R refreshes the list without mounting any volume."),
    ("main-devices","PCI devices","Find a device and its driver","Unbound means the recovery kernel has no active driver for that device."),
    ("main-checks","Diagnostics","Run two quick checks","M tests 32 MiB of RAM. V compares the files in memory with their packaged checksums."),
    ("main-gate","Sign in","Open Recovery Desk","Press Enter on the startup screen, then type the private recovery code. Input stays hidden."),
    ("main-recovery","Recovery Desk","Work in memory","View the boot log, browse temporary files or open a terminal. Sign out to return to startup."),
    ("main-system","System Check","Test memory and verify files","Choose System Check or press M and V in Recovery Desk. Both results stay visible in this session."),
    ("desk-system","Fallback","Independent LTS recovery","The primary archive was damaged in this test copy. The second menu entry still opened Recovery Desk. The third starts a text console.")
]

def tour(folder,output):
    images=[]
    for stem,*_ in slides:
        data=(folder/(stem+".png")).read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):raise ValueError(stem)
        images.append("data:image/png;base64,"+base64.b64encode(data).decode("ascii"))
    page=(Path(__file__).resolve().parents[1]/"gallery.html").read_text()
    page=page[:page.index("const slides=")]+"const slides="+json.dumps([s[1:] for s in slides])+";\n"+page[page.index("const images="):]
    page=page.replace("Shoal","Nautica").replace("Nautica OS boot tour","Linux Startup").replace("QEMU · 1280 × 800","QEMU · x86-64")
    with output.open("x") as f:f.write(page.replace("/*IMAGES*/[]",json.dumps(images)))

if __name__=="__main__":tour(*map(Path,sys.argv[1:]))
