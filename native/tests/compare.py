"""Measure paired, unmodified window captures. Position the pointer outside the window."""
from pathlib import Path
import sys
import numpy as np
from PIL import Image

def errors(left,right):
    if left.shape!=right.shape:
        raise ValueError("Compare at the same viewport and scale")
    delta=np.abs(left-right)
    return f"MAE {np.mean(delta):.2f}/255, exact RGB {100*np.mean(np.max(delta,axis=2)==0):.1f}%, within 8 {100*np.mean(np.max(delta,axis=2)<=8):.1f}%"

def compare(reference,candidate):
    left,right=[np.asarray(Image.open(p).convert("RGB"),dtype=np.int16) for p in (reference,candidate)]
    name=Path(reference).stem
    sidebar=176 if "Finder" in name else 224 if "Settings" in name else 0
    print(Path(candidate).stem,errors(left,right))
    if sidebar:
        print("Sidebar",errors(left[:,:sidebar],right[:,:sidebar]))
        print("Content",errors(left[:,sidebar:],right[:,sidebar:]))

if __name__=="__main__":
    for name in sys.argv[2:]:
        compare(sys.argv[1],name)
