"""Invented files for the film set, so that nothing personal is ever on screen."""
import numpy as np
from PIL import Image, ImageFilter

DOCS = {
 "Coast Walk.txt": "Coast Walk\n\nWe start at the lighthouse at seven, while the fog is still on the water.\n\nThe path follows the cliffs for nine kilometres. There is one steep part after the second bay, then it is flat until the harbour.\n\nBring water, a warm layer and something for the gulls to be jealous of.\n",
 "Packing List.txt": "Packing List\n\nTent\nStove\nTwo mugs\nMap\nHead torch\nCamera\n",
 "Reading List.txt": "Reading List\n\nThe Sea Around Us\nThe Living Mountain\nThe Peregrine\n",
}


def ridge(w, seed, rough):
    r = np.random.default_rng(seed); x = np.linspace(0,1,w); y = np.zeros(w)
    for k in range(1,9):
        y += np.sin(2*np.pi*(x*k*1.35+r.random()))*r.normal(1,.25)/k**rough
    return (y-y.min())/np.ptp(y)


def landscape(path, seed, sky, land, sun=None, w=1800, h=1200):
    """Layered hills in fog under a graded sky."""
    t = np.linspace(0,1,h)[:,None,None]
    top, low = (np.array(c,float) for c in sky)
    img = np.repeat(top*(1-t**.8)+low*t**.8,w,1)
    yy, xx = np.mgrid[0:h,0:w]
    if sun:
        d = np.hypot(xx-sun[0]*w,yy-sun[1]*h)
        img += (np.exp(-(d/(.22*w))**1.1)*90)[...,None]*np.array([1,.8,.55])
        img = np.where((d < .032*w)[...,None],np.array([255,244,220.]),img)
    near, far = (np.array(c,float) for c in land)
    for i in range(7):
        f = i/6; line = h*(.46+.085*i)-ridge(w,seed*31+i,1.5-.05*i)*h*(.17-.01*i)
        depth = np.clip((yy-line)/(h*.25),0,1)[...,None]
        c = (far*(1-f)+near*f)*(1-depth*.0)+(low*.32*(1-f))*depth
        edge = np.clip(yy-line,0,1)[...,None]
        img = img*(1-edge)+c*edge
    img += np.random.default_rng(seed).normal(0,2.2,(h,w,1))
    Image.fromarray(np.clip(img,0,255).astype("uint8")).filter(ImageFilter.GaussianBlur(.6)).save(path,quality=93)


PHOTOS = {
 "Morning Fog.jpg": (3,((96,132,178),(247,206,170)),((22,38,58),(168,164,184)),(.68,.33)),
 "Red Ridge.jpg": (8,((58,44,92),(250,140,92)),((38,16,34),(196,98,96)),(.3,.4)),
 "Pine Valley.jpg": (12,((120,170,196),(226,236,226)),((14,44,40),(140,176,172)),None),
 "Blue Hour.jpg": (21,((14,24,62),(110,130,190)),((6,12,30),(78,96,150)),None),
 "Desert Noon.jpg": (27,((70,140,206),(240,224,196)),((122,62,34),(226,176,130)),(.8,.18)),
}


def furnish(home):
    data = home/".local/share/pacific-native"
    for folder in ("Documents","Downloads","Pictures","Desktop"):
        (data/folder).mkdir(parents=True, exist_ok=True); (home/folder).mkdir(exist_ok=True)
    for name, text in DOCS.items():
        (data/"Documents"/name).write_text(text)
    for name, look in PHOTOS.items():
        landscape(home/"Pictures"/name,*look)
        for where in ("Pictures","Downloads"):
            (data/where/name).write_bytes((home/"Pictures"/name).read_bytes())
