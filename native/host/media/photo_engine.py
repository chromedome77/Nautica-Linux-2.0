"""The calculation behind Preview: from a photo and a recipe to pixels, and into a new file.

Runs sealed off: it sees one photo, writes into one folder and has no network. photo_service.py talks to it in lines of JSON.
The same functions make the picture on the screen and the one that is saved. They are those of Pacific Shell's Preview,
so that a recipe gives the same photo in both. A RAW file is only ever read, and developed in 16 bits.
"""
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from io import BytesIO
import json
import math
import os
from pathlib import Path
import struct
import subprocess
import sys
import threading
import numpy as np
from PIL import Image, ImageCms, ImageOps
if __package__:
    from . import camera_files as media
else:                       # in the sealed box, where only these files lie side by side
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import camera_files as media

SLIDERS = ("exposure","contrast","highlights","shadows","whites","blacks","temperature","tint","vibrance","saturation",
           "clarity","sharpness","noise","vignette")          # each from -1 to 1, or from 0 to 1 for sharpness and noise
LOOKS = (("none","Original"),("vivid","Vivid"),("warm","Warm"),("cool","Cool"),("fade","Faded"),("mono","Mono"),("noir","Noir"),("sepia","Sepia"))
INPLACE = {".jpg":"JPEG",".jpeg":"JPEG",".png":"PNG",".tif":"TIFF",".tiff":"TIFF",".bmp":"BMP"}     # Save may replace these
WEIGHTS = np.array((.2126,.7152,.0722),np.float32)
TOP = 2.0                                  # tones up to twice as bright as white are kept until the end
STEPS = 16384
LINE = [[0,0],[1,1]]
BIG = 400_000_000                          # no picture has more pixels than this
CORES = max(2,min(12,(os.cpu_count() or 4)-4))
_pool = ThreadPoolExecutor(CORES,thread_name_prefix="photo")


def fresh():
    """A recipe that changes nothing."""
    return {**{name:0.0 for name in SLIDERS},"look":"none","curve":[list(p) for p in LINE],
            "quarters":0,"flip":False,"angle":0.0,"crop":[0.0,0.0,1.0,1.0]}


# ---------------------------------------------------------------- reading
@dataclass
class Source:
    """A decoded picture. pixels is (height, width, 3) in 8 or 16 bits, in the file's own colours."""
    path: Path
    pixels: np.ndarray
    raw: bool = False
    alpha: np.ndarray | None = None
    base: np.ndarray | None = None         # a RAW's own tone curve: linear light to tones, STEPS entries
    icc: bytes | None = None
    adobe: bool = False
    exif: bytes = b""
    xmp: bytes = b""
    kept: dict = field(default_factory=dict)
    inplace: bool = False                  # Save can replace the file without losing anything but what was changed
    scale: float = 1.0                     # this copy's size against the whole picture's
    masks: tuple | None = None

    @property
    def size(self): return self.pixels.shape[1], self.pixels.shape[0]


def ppm(data):
    """The pixels of a binary PPM, as LibRaw writes it."""
    if data[:2] != b"P6":
        raise ValueError("This RAW file cannot be developed.")
    parts, at = [], 2
    while len(parts) < 3:
        while data[at:at+1].isspace():
            at += 1
        if data[at:at+1] == b"#":
            at = data.index(b"\n",at)+1
            continue
        end = at
        while data[end:end+1].isdigit():
            end += 1
        if end == at:
            raise ValueError("This RAW file cannot be developed.")
        parts.append(int(data[at:end]))
        at = end
    w, h, top = parts
    if not 0 < w*h <= BIG or top != 65535 or len(data) < at+1+w*h*6:
        raise ValueError("This RAW file cannot be developed.")
    return np.frombuffer(data,">u2",w*h*3,at+1).reshape(h,w,3).astype(np.uint16)


def develop(path, half=False):
    """The sensor's picture in linear light, 16 bits, upright. Never writes beside the file: LibRaw answers on its output."""
    done = subprocess.run(["dcraw_emu","-w","-4","-H","2",*(["-h"] if half else ["-q","3"]),"-Z","-",str(Path(path).absolute())],
                          stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=60,env={**os.environ,"OMP_NUM_THREADS":str(CORES)})
    if done.returncode or not done.stdout:
        raise ValueError("This RAW file cannot be developed.")
    return ppm(done.stdout)


def encode(light):
    """sRGB's tone curve, going on above white."""
    light = np.maximum(light,0)
    return np.where(light <= .0031308,light*12.92,1.055*np.power(np.maximum(light,1e-9),1/2.4)-.055).astype(np.float32)


def decode(tone):
    tone = np.maximum(tone,0)
    return np.where(tone <= .04045,tone/12.92,np.power((tone+.055)/1.055,2.4)).astype(np.float32)


def light_steps():
    """The places of a RAW's tone table. They follow a square root, because the eye does."""
    return (np.arange(STEPS,dtype=np.float64)/(STEPS-1))**2


def camera_picture(path, limit):
    """The camera's own JPEG inside a RAW, or LibRaw's idea of it."""
    look = media.glance(path)
    if look.preview:
        with open(path,"rb") as stream:
            stream.seek(look.preview[0])
            data, turn = stream.read(look.preview[1]), look.turn
    else:
        data, turn = subprocess.run(["dcraw_emu","-w","-h","-Z","-",str(path)],stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=60,check=True).stdout, 1
    with Image.open(BytesIO(data),formats=("JPEG","PPM")) as image:
        image.thumbnail((limit,limit))
        if turn != 1:
            image.getexif()[274] = turn
        return ImageOps.exif_transpose(image).convert("RGB")


def camera_curve(path, linear):
    """The tone curve that makes a developed RAW as bright as the camera's own JPEG of it."""
    few = linear[::4,::4].astype(np.float32)/65535 @ WEIGHTS
    steps = light_steps()
    try:
        wanted = np.asarray(camera_picture(path,1024)).astype(np.float32)/255 @ WEIGHTS
        places = np.array((1,4,10,20,32,45,58,70,80,88,94,98,99.5))
        x, y = np.percentile(few,places), np.percentile(wanted,places)
        good = (y < .975) & (y > .012)
        x, y = x[good], y[good]
        fine = np.concatenate(([True],np.diff(x) > 1e-4)) if len(x) else good
        x, y = x[fine], np.maximum.accumulate(y[fine])
        if len(x) < 4:
            raise ValueError("Too little to compare.")
        # Work on roots, where the curve is almost straight, and end at white where the sensor is full.
        roots = np.sqrt(x)
        end = max(1.0,float(roots[-1])+.05)
        full = np.interp(np.sqrt(steps),np.concatenate(([0],roots,[end])),np.concatenate(([0],y,[max(1.0,y[-1])])))
    except Exception:       # no picture of the camera in it: bright parts just under white
        high = max(1e-3,float(np.percentile(few,99)))
        full = np.minimum(encode(steps*.82/high),1.0)
    wide = STEPS//24        # rounds off the corners
    padded = np.concatenate((2*full[0]-full[wide:0:-1],full,2*full[-1]-full[-2:-wide-2:-1]))
    smooth = np.convolve(np.convolve(padded,np.ones(wide)/wide,"same"),np.ones(wide)/wide,"same")[wide:-wide]
    smooth = np.maximum.accumulate(smooth-smooth[0])
    return (smooth/max(smooth[-1],1e-3)).astype(np.float32)


def raw_exif(path):
    """What the camera noted about the photo, without its private notes."""
    try:
        with Path(path).open("rb") as stream:
            old = Image.Exif()
            old.load_from_fp(stream)
            new = Image.Exif()
            for tag in (271,272,306,315,33432):
                if tag in old:
                    new[tag] = old[tag]
            for group, unwanted in ((34665,{37500,40965,40961,40962,40963}),(34853,set())):      # read while the file is open
                found = {k:v for k, v in old.get_ifd(group).items() if k not in unwanted}
                if found:
                    new.get_ifd(group).update(found)
        new[274] = 1
        return new.tobytes()
    except Exception:       # not every maker's file is built like a TIFF
        return b""


def plain_exif(picture):
    """A picture's notes, for pixels that stand upright already."""
    try:
        notes = picture.getexif()
        if not notes:
            return b""
        notes[274] = 1
        return notes.tobytes()
    except Exception:
        return b""


def deep(path, picture):
    """Whether a file has more than 8 bits for each colour. Pillow would shorten those."""
    if picture.format == "PNG":
        with Path(path).open("rb") as stream:
            head = stream.read(25)
        return len(head) == 25 and head[24] > 8
    if picture.format == "TIFF":
        bits = picture.tag_v2.get(258,(8,))
        return max(bits if isinstance(bits,tuple) else (bits,)) > 8
    return picture.mode.startswith(("I","F"))


def read(path, half=False):
    """Decode a file for editing. half makes a RAW ready sooner, at half its size."""
    path = Path(path)
    if path.suffix.lower() in media.RAW:
        pixels = develop(path,half)
        return Source(path,pixels,raw=True,base=camera_curve(path,pixels),exif=raw_exif(path),scale=.5 if half else 1.0)
    Image.MAX_IMAGE_PIXELS = BIG
    try:
        with Image.open(path) as picture:
            # Whether the file and its folder can be written is the host's question.
            inplace = (path.suffix.lower() in INPLACE and INPLACE[path.suffix.lower()] == ("JPEG" if picture.format == "MPO" else picture.format)
                       and (getattr(picture,"n_frames",1) == 1 or picture.format == "MPO") and picture.mode in ("RGB","RGBA","L","P","LA","1") and not deep(path,picture))
            icc = picture.info.get("icc_profile")
            xmp = picture.info.get("xmp") or b""
            kept = {k:picture.info[k] for k in ("dpi","compression","pnginfo") if k in picture.info}
            adobe = not icc and picture.getexif().get_ifd(34665).get(40961) == 2
            upright = ImageOps.exif_transpose(picture)
            notes = plain_exif(picture)         # after turning, because it sets the mark to upright
            if picture.mode == "CMYK" and icc:
                upright, icc = ImageCms.applyTransform(upright,transform(icc,"CMYK")), None
            clear = upright.mode in ("RGBA","LA","PA") or "transparency" in picture.info
            alpha = np.array(upright.convert("RGBA").getchannel("A")) if clear else None
            if upright.mode.startswith("I;16"):
                pixels = np.repeat(np.array(upright).astype(np.uint16)[...,None],3,2)
            else:
                pixels = np.array(upright.convert("RGB"))
            if icc and (len(icc) > 4*1024*1024 or icc[16:20] != b"RGB "):
                icc = None          # a profile for grey or printing doesn't fit the pixels any more
            return Source(path,pixels,alpha=alpha,icc=icc,adobe=adobe,exif=notes,xmp=xmp if isinstance(xmp,bytes) else b"",kept=kept,inplace=bool(inplace))
    except (Image.UnidentifiedImageError,SyntaxError):
        raise ValueError("This kind of picture cannot be opened.") from None


def transform(icc, mode):
    source = ImageCms.getOpenProfile(BytesIO(icc) if isinstance(icc,bytes) else str(icc))
    return ImageCms.buildTransform(source,ImageCms.createProfile("sRGB"),mode,"RGB",renderingIntent=ImageCms.Intent.RELATIVE_COLORIMETRIC,
                                   flags=ImageCms.Flags.BLACKPOINTCOMPENSATION)


def plane(values, size, box=None, how=Image.Resampling.BILINEAR):
    """Resize one plane of numbers."""
    return np.array(Image.fromarray(values).resize(size,how,box=box))


def shrink(source, longest):
    """A smaller copy, for the screen."""
    w, h = source.size
    by = longest/max(w,h)
    if by >= 1:
        return source
    size = max(1,round(w*by)), max(1,round(h*by))
    if source.pixels.dtype == np.uint8:
        small = np.array(Image.fromarray(source.pixels).resize(size,Image.Resampling.BOX,reducing_gap=2.0))
    else:
        parts = list(_pool.map(lambda c:plane(source.pixels[...,c].astype(np.float32),size,how=Image.Resampling.BOX),range(3)))
        small = np.clip(np.stack(parts,2)+.5,0,65535).astype(np.uint16)
    alpha = np.array(Image.fromarray(source.alpha).resize(size,Image.Resampling.BOX)) if source.alpha is not None else None
    return Source(source.path,small,source.raw,alpha,source.base,source.icc,source.adobe,source.exif,source.xmp,source.kept,source.inplace,source.scale*size[0]/w)


# ---------------------------------------------------------------- tones
def smooth_curve(points):
    """A curve through points that never swings past them (Fritsch and Carlson), as a function."""
    x, y = np.array([p[0] for p in points],float), np.array([p[1] for p in points],float)
    d = np.diff(y)/np.diff(x)
    m = np.concatenate(([d[0]],np.where(d[:-1]*d[1:] > 0,2*d[:-1]*d[1:]/np.where(d[:-1]+d[1:] == 0,1,d[:-1]+d[1:]),0),[d[-1]]))
    def at(t):
        t = np.asarray(t,float)
        n = np.clip(np.searchsorted(x,t)-1,0,len(d)-1)
        h = x[n+1]-x[n]
        s = np.clip((t-x[n])/h,0,1)
        inside = y[n]*(1+2*s)*(1-s)**2+h*m[n]*s*(1-s)**2+y[n+1]*s*s*(3-2*s)+h*m[n+1]*s*s*(s-1)
        return np.where(t > x[-1],y[-1]+(t-x[-1])*(1 if x[-1] >= 1 else 0),inside)
    return at


def gains(recipe):
    """Exposure and white balance as three factors on linear light."""
    warm, tint = recipe["temperature"], recipe["tint"]
    by = np.array((2**(.55*warm+.12*tint),2**(-.35*tint),2**(-.75*warm+.12*tint)))
    by /= by @ WEIGHTS              # the brightness stays
    return by*2**(2.5*recipe["exposure"])


def first_tables(source, recipe):
    """For each colour: from a pixel's number to its tone after exposure and white balance."""
    count = 256 if source.pixels.dtype == np.uint8 else 65536
    at = np.arange(count)/(count-1)
    by = gains(recipe)
    if source.base is not None:
        steps = np.sqrt(light_steps())
        def tone(light):
            place = np.sqrt(np.maximum(light,0))
            slope = (source.base[-1]-source.base[-STEPS//20])/(steps[-1]-steps[-STEPS//20])
            return np.where(place > 1,source.base[-1]+(place-1)*max(.3,slope),np.interp(place,steps,source.base))
        made = {b:np.clip(tone(at*b),0,TOP).astype(np.float32) for b in set(by)}       # often the same for all three
        return [made[b] for b in by]
    if np.allclose(by,1):
        return [at.astype(np.float32)]*3
    light = decode(at)
    made = {b:np.clip(encode(light*b),0,TOP) for b in set(by)}
    return [made[b] for b in by]


def tone_table(recipe):
    """Whites, blacks, contrast and the curve in one step, for tones from 0 to TOP."""
    t = np.linspace(0,TOP,STEPS)
    low, high = -.16*recipe["blacks"], 1-.22*recipe["whites"]
    if recipe["blacks"] or recipe["whites"]:
        t = (t-low*np.clip(1-t,0,1))/(1+(high-1)*np.clip(t,0,1))
    c = recipe["contrast"]
    if c:
        inside = np.clip(t,0,1)
        if c > 0:           # an S around the middle
            steep = 1+c*1.6
            bent = np.where(inside < .5,.5*(2*inside)**steep,1-.5*(2-2*inside)**steep)
        else:
            bent = .5+(inside-.5)*(1+c*.6)
        t = np.where(t > 1,t if c > 0 else .5+(t-.5)*(1+c*.6),bent)
    if recipe["curve"] != LINE:
        t = smooth_curve(recipe["curve"])(np.maximum(t,0))
    return np.clip(t,0,1).astype(np.float32)


def bump(t, middle, wide):
    return np.exp(-((t-middle)/wide)**2)


def region_table(recipe):
    """How much brighter each neighbourhood gets from Shadows and Highlights, by the neighbourhood's own tone."""
    t = np.linspace(0,TOP,2048)
    s, h = recipe["shadows"], recipe["highlights"]
    low = (1-np.clip(t/.62,0,1))**1.4*np.clip(t/.04+.35,0,1)
    high = np.clip((t-.38)/.62,0,1)**1.3
    return np.power(2,(.85 if s > 0 else .7)*s*low+(.42 if h > 0 else .6)*h*high*np.clip(t,1,None)).astype(np.float32)


# ---------------------------------------------------------------- neighbourhoods
def box(values, r):
    """The mean over a square, by running sums."""
    for axis in (0,1):
        pad = [(0,0),(0,0)]
        pad[axis] = (r+1,r)
        run = np.cumsum(np.pad(values,pad,"edge"),axis,dtype=np.float64)
        n = values.shape[axis]
        values = (np.take(run,range(2*r+1,2*r+1+n),axis)-np.take(run,range(n),axis))/(2*r+1)
    return values


def masks(source):
    """A soft map of the picture's brightness that keeps its edges, so that no light rims appear around things (guided filter)."""
    if source.masks is None:
        neutral = first_tables(source,fresh())
        w, h = source.size
        by = min(1,512/max(w,h))
        size = max(1,round(w*by)), max(1,round(h*by))
        step = max(1,int(min(w/size[0],h/size[1])/2))
        few = source.pixels[::step,::step]
        light = sum(neutral[c][few[...,c]]*WEIGHTS[c] for c in range(3)).astype(np.float32)
        small = plane(light,size,how=Image.Resampling.BOX).astype(np.float64)
        r = max(2,round(max(size)/42))
        mean = box(small,r)
        spread = np.maximum(box(small*small,r)-mean*mean,0)
        a = spread/(spread+.006)
        b = mean*(1-a)
        source.masks = box(a,r).astype(np.float32), box(b,r).astype(np.float32), size
    return source.masks


def shifted(values, by, axis):
    """The same picture some pixels further on, with its last row or column repeated."""
    n = values.shape[axis]
    return np.take(values,np.clip(np.arange(n)+by,0,n-1),axis)


def soften(values, step):
    """One level of the wavelet that finds noise: a wide, soft mean of five."""
    for axis in (0,1):
        values = values*.375+(shifted(values,-step,axis)+shifted(values,step,axis))*.25+(shifted(values,-2*step,axis)+shifted(values,2*step,axis))*.0625
    return values


def quieten(rgb, much, scale):
    """Noise reduction. Small differences go, large ones stay. Colour noise goes first."""
    y = rgb @ WEIGHTS
    parts = [y,rgb[...,0]-y,rgb[...,2]-y]
    for n, limit in ((0,.05*much*much+.012*much),(1,.16*much),(2,.16*much)):
        rest, kept = parts[n], 0
        for level in range(3 if n else 2):
            soft = soften(rest,1<<level)
            edge = limit*scale/(1.6**level if not n else 1)
            fine = rest-soft
            kept = kept+np.sign(fine)*np.maximum(np.abs(fine)-edge,0)
            rest = soft
        parts[n] = rest+kept
    y, red, blue = parts
    r, b = y+red, y+blue
    return np.stack((r,(y-WEIGHTS[0]*r-WEIGHTS[2]*b)/WEIGHTS[1],b),2)


# ---------------------------------------------------------------- shape
def frame_of(size, recipe):
    """The picture's size after turning, before cropping."""
    w, h = size
    return (h,w) if recipe["quarters"] % 2 else (w,h)


def matrix(size, recipe):
    """From a place in the turned frame to a place in the source, both in pixels: (a, b, c, d, e, f).

    A straightened picture grows just enough that its frame has no empty corners.
    """
    w, h = size
    fw, fh = frame_of(size,recipe)
    turn = math.radians(recipe["angle"])
    c, s = math.cos(turn), math.sin(turn)
    grow = c+max(fw/fh,fh/fw)*abs(s)
    # Undo the straightening around the middle, then the mirror, then the quarters.
    a, b, d, e = c/grow, s/grow, -s/grow, c/grow
    if recipe["flip"]:
        a, b = -a, -b
    for _ in range(recipe["quarters"] % 4):         # one quarter to the right: x = y', y = -x'
        a, b, d, e = d, e, -a, -b
    return a, b, w/2-a*fw/2-b*fh/2, d, e, h/2-d*fw/2-e*fh/2


def out_size(size, recipe):
    fw, fh = frame_of(size,recipe)
    x0, y0, x1, y1 = recipe["crop"]
    return max(1,round(fw*(x1-x0))), max(1,round(fh*(y1-y0)))


def reshape(values, recipe, alpha=False):
    """Turn, straighten and crop finished pixels."""
    size = values.shape[1], values.shape[0]
    fw, fh = frame_of(size,recipe)
    x0, y0, x1, y1 = recipe["crop"]
    w, h = out_size(size,recipe)
    left, top = min(round(x0*fw),fw-w), min(round(y0*fh),fh-h)
    if not recipe["angle"]:         # exact, pixel by pixel
        turned = values
        turned = np.rot90(turned,-recipe["quarters"] % 4)
        if recipe["flip"]:
            turned = turned[:,::-1]
        return np.ascontiguousarray(turned[top:top+h,left:left+w])
    a, b, c, d, e, f = matrix(size,recipe)
    move = a, b, c+a*left+b*top, d, e, f+d*left+e*top
    def one(part):
        if part.dtype == np.uint8:
            return np.array(Image.fromarray(part).transform((w,h),Image.Transform.AFFINE,move,Image.Resampling.BICUBIC))
        return np.clip(np.array(Image.fromarray(part.astype(np.float32)).transform((w,h),Image.Transform.AFFINE,move,Image.Resampling.BICUBIC))+.5,0,65535).astype(np.uint16)
    # A pixel of rim is repeated around the picture, so that rounding can't leave a dark edge.
    a, b, c, d, e, f = move
    move = a, b, c+2, d, e, f+2
    if values.ndim == 2:
        return one(np.pad(values,2,"edge"))
    return np.stack(list(_pool.map(lambda n:one(np.pad(values[...,n],2,"edge")),range(3))),2)


# ---------------------------------------------------------------- the picture
def strip(source, recipe, first, last, tables, tones, regions, deep_out):
    """Rows first to last of the finished colours."""
    w, h = source.size
    s = min(1.0,source.scale)
    rim = 14 if recipe["noise"] or recipe["sharpness"] else 0
    top, end = max(0,first-rim), min(h,last+rim)
    rows = source.pixels[top:end]
    rgb = np.empty(rows.shape,np.float32)
    for c in range(3):
        rgb[...,c] = tables[c][rows[...,c]]
    if recipe["noise"] > 0:
        rgb = quieten(rgb,recipe["noise"],s).astype(np.float32)
    if recipe["shadows"] or recipe["highlights"] or recipe["clarity"]:
        a, b, (mw, mh) = masks(source)
        part = 0, top*mh/h, mw, min(mh,end*mh/h)
        neutral = sum(first_tables_neutral(source)[c][rows[...,c]]*WEIGHTS[c] for c in range(3))
        ground = plane(a,(w,end-top),part)*neutral+plane(b,(w,end-top),part)
        ground = np.interp(ground,*brightness_step(source,recipe)).astype(np.float32)       # the map after exposure
        if recipe["clarity"]:
            y = rgb @ WEIGHTS
            more = (y-ground)*recipe["clarity"]*(1.1 if recipe["clarity"] > 0 else .75)*np.clip(1-np.abs(2*y-1)**3,0,1)
            rgb += more[...,None]
        if recipe["shadows"] or recipe["highlights"]:
            rgb *= regions[np.clip(ground*(2047/TOP),0,2047).astype(np.int32)][...,None]
    if tones is not None:
        rgb = tones[np.clip(rgb*((STEPS-1)/TOP)+.5,0,STEPS-1).astype(np.int32)]
    else:
        np.clip(rgb,0,1,rgb)
    look = recipe["look"]
    colour, lively = 1+recipe["saturation"], recipe["vibrance"]
    if look == "vivid":
        lively, colour = lively+.45, colour*1.08
    elif look == "fade":
        colour *= .72
    if colour != 1 or lively:
        y = (rgb @ WEIGHTS)[...,None]
        by = colour
        if lively:          # pale colours get more of it than strong ones
            strong = (rgb.max(2)-rgb.min(2))[...,None]
            by = colour*(1+lively*(1-strong)*(.9 if lively > 0 else .8))
        rgb = y+(rgb-y)*by
    if look in ("warm","cool"):
        rgb = rgb*np.array((1.06,1.0,.86) if look == "warm" else (.90,1.0,1.08),np.float32)
    elif look == "fade":
        rgb = .07+rgb*.86
    elif look in ("mono","noir","sepia"):
        y = np.clip(rgb @ np.array((.35,.5,.15),np.float32),0,1)
        if look == "noir":
            y = np.where(y < .5,.5*(2*y)**1.7,1-.5*(2-2*y)**1.7)
        rgb = np.stack((y**.86,y,y**1.22),2) if look == "sepia" else np.repeat(y[...,None],3,2)
    if recipe["sharpness"] > 0:
        y = rgb @ WEIGHTS
        fine = y-soften(y,1)
        fine *= np.clip(np.abs(fine)*60,0,1)        # leaves smooth areas alone
        rgb = rgb+(np.clip(fine,-.12,.12)*recipe["sharpness"]*3*(.25+.75*s))[...,None]
    if recipe["vignette"]:
        rgb = rgb*vignette(source.size,recipe,top,end)[...,None]
    rgb = np.clip(rgb[first-top:last-top],0,1)
    return (rgb*65535+.5).astype(np.uint16) if deep_out else (rgb*255+.5).astype(np.uint8)


def first_tables_neutral(source):
    found = getattr(source,"_neutral",None)
    if found is None:
        found = source._neutral = first_tables(source,fresh())
    return found


def brightness_step(source, recipe):
    """From a neutral tone to the tone after exposure, for the brightness map."""
    before = first_tables_neutral(source)[1]
    by = float(2**(2.5*recipe["exposure"]))
    if by == 1:
        return np.array((0.,TOP)), np.array((0.,TOP))
    only = {**fresh(),"exposure":recipe["exposure"]}
    after = first_tables(source,only)[1]
    pick = np.unique(np.linspace(0,len(before)-1,512).astype(int))
    x, y = before[pick], after[pick]
    good = np.concatenate(([True],np.diff(x) > 0))
    return x[good], y[good]


def vignette(size, recipe, top, end):
    """Darker or lighter towards the corners of the finished, cropped picture."""
    w, h = size
    fw, fh = frame_of(size,recipe)
    a, b, c, d, e, f = matrix(size,recipe)
    det = a*e-b*d
    x0, y0, x1, y1 = recipe["crop"]
    X, Y = np.arange(w,dtype=np.float32)[None,:]+.5-c, np.arange(top,end,dtype=np.float32)[:,None]+.5-f
    u, v = (e*X-b*Y)/det/fw, (-d*X+a*Y)/det/fh
    u, v = (u-(x0+x1)/2)/(x1-x0)*2, (v-(y0+y1)/2)/(y1-y0)*2
    far = np.clip((np.sqrt(u*u+v*v)/math.sqrt(2)-.35)/.65,0,1.2)
    return (1+recipe["vignette"]*far*far*(3-2*np.clip(far,0,1))*.75).astype(np.float32)


def colours(source, recipe, deep_out=False):
    """The whole picture with the recipe's tones and colours, not yet turned or cropped."""
    h = source.pixels.shape[0]
    tables = first_tables(source,recipe)
    plain = not any(recipe[n] for n in ("whites","blacks","contrast")) and recipe["curve"] == LINE
    tones, regions = None if plain else tone_table(recipe), region_table(recipe)
    if recipe["shadows"] or recipe["highlights"] or recipe["clarity"]:
        masks(source)
        first_tables_neutral(source)
    if CARD:
        done = on_card(source,recipe,tables,tones,regions,deep_out)
        if done is not None:
            return done
    rows = max(48,math.ceil(h/(CORES*2)))
    parts = [(n,min(h,n+rows)) for n in range(0,h,rows)]
    out = np.empty(source.pixels.shape,np.uint16 if deep_out else np.uint8)
    def work(part):
        out[part[0]:part[1]] = strip(source,recipe,*part,tables,tones,regions,deep_out)
    list(_pool.map(work,parts))
    return out


def kept_tables(source, recipe):
    """first_tables(), which stay the same while exposure and white balance do."""
    key = recipe["exposure"], recipe["temperature"], recipe["tint"]
    found = getattr(source,"_first",None)
    if not found or found[0] != key:
        found = source._first = key, first_tables(source,recipe)
    return found[1]


def kept_step(source, recipe):
    found = getattr(source,"_step",None)
    if not found or found[0] != recipe["exposure"]:
        found = source._step = recipe["exposure"], brightness_step(source,recipe)
    return found[1]


def straight(source, recipe, into, shown):
    """The finished picture as RGBA into an open file, and its histogram, both by the card. None when the processor has to do it."""
    if not CARD or not CARD.works():
        return None
    tables = kept_tables(source,recipe)
    if recipe["shadows"] or recipe["highlights"] or recipe["clarity"]:
        masks(source)
        first_tables_neutral(source)
    plain = not any(recipe[n] for n in ("whites","blacks","contrast")) and recipe["curve"] == LINE
    return on_card(source,recipe,tables,None if plain else tone_table(recipe),region_table(recipe),False,into,shown)


CARD = None         # the graphics card, when photo_gpu.py has one


def on_card(source, recipe, tables, tones, regions, deep_out, into=None, shown=False):
    """The same as strip() for all rows, or None. Every table comes from here, so the two can't drift apart. into: see Card.colours()."""
    look, s = recipe["look"], min(1.0,source.scale)
    colour, lively = 1+recipe["saturation"], recipe["vibrance"]
    if look == "vivid":
        lively, colour = lively+.45, colour*1.08
    elif look == "fade":
        colour *= .72
    regional = bool(recipe["shadows"] or recipe["highlights"])
    mapped = regional or bool(recipe["clarity"])
    maps = masks(source) if mapped else (np.zeros(1),np.zeros(1),(1,1))
    steps = kept_step(source,recipe) if mapped else (np.array((0.,TOP)),np.array((0.,TOP)))
    much, clear = max(0,recipe["noise"]), recipe["clarity"]
    fw, fh = frame_of(source.size,recipe)
    a, b, c, d, e, f = matrix(source.size,recipe)
    numbers = {"tones":int(tones is not None),"map":int(mapped),"look":[n for n, _ in LOOKS].index(look),
               "noiseTone":(.05*much*much+.012*much)*s,"noiseColour":.16*much*s,"clarity":clear*(1.1 if clear > 0 else .75),"regions":int(regional),
               "saturation":colour,"vibrance":lively,"sharpness":max(0,recipe["sharpness"])*3*(.25+.75*s),"vignette":recipe["vignette"]}
    shape = {"m0":a,"m1":b,"m2":c,"m3":d,"m4":e,"m5":f,"det":a*e-b*d,"frameWidth":fw,"frameHeight":fh,**dict(zip(("x0","y0","x1","y1"),recipe["crop"]))}
    return CARD.colours(source,numbers,tables,first_tables_neutral(source) if mapped else tables,
                        tones if tones is not None else np.zeros(STEPS),regions,maps,steps,shape,deep_out,into,shown)


def finished(source, recipe, deep_out=False):
    """(pixels, alpha) as they are saved."""
    alpha = reshape(source.alpha,recipe) if source.alpha is not None else None
    return reshape(colours(source,recipe,deep_out),recipe), alpha


def histogram(pixels):
    """Red, green and blue in 128 columns, from the finished colours."""
    few = pixels[::max(1,pixels.shape[0]//400),::max(1,pixels.shape[1]//400)]
    return [np.bincount(few[...,c].ravel()>>1,minlength=128).astype(float) for c in range(3)]


def automatic(source, recipe):
    """Settings for a balanced picture. Shape, look and curve stay as they are."""
    found = {**recipe,**{n:0.0 for n in ("exposure","contrast","highlights","shadows","whites","blacks","vibrance")}}
    y = colours(source,{**found,"look":"none","vignette":0.0,"curve":LINE}).astype(np.float32)/255 @ WEIGHTS
    low, dark, middle, bright, high = np.percentile(y,(.5,12,50,88,99.5))
    lift = np.log2(max(decode(np.float32(.46)),1e-4)/max(float(decode(np.float32(middle))),.004))
    found["exposure"] = round(float(np.clip(lift*.36,-.9,1.0))/2.5,2)
    found["shadows"] = round(float(np.clip((.17-dark)*2.4,0,.5)),2)
    found["highlights"] = round(float(-np.clip((bright-.82)*2.6+max(0,found["exposure"])*.6,0,.6)),2)
    found["whites"] = round(float(np.clip((.95-high)*1.3,0,.45)),2)
    found["blacks"] = round(float(-np.clip((low-.03)*2.2,0,.45)),2)
    found["contrast"] = round(float(np.clip((.42-(bright-dark))*.7,0,.3)),2)
    found["vibrance"] = .12
    return found


def balance(source, recipe, x, y):
    """Temperature and tint that make the place at x, y (0 to 1, in the source) grey."""
    w, h = source.size
    cx, cy, r = int(x*w), int(y*h), max(2,max(w,h)//300)
    spot = source.pixels[max(0,cy-r):cy+r+1,max(0,cx-r):cx+r+1].reshape(-1,3).astype(np.float64)
    light = spot.mean(0)/(255 if source.pixels.dtype == np.uint8 else 65535)
    if source.base is None:
        light = decode(light).astype(np.float64)
    if light.min() < .0015 or source.base is None and light.max() > .985:
        return None         # too dark, or without any colour left in it
    red, green, blue = np.log2(light)
    # .55w+.12t+red = -.35t+green = -.75w+.12t+blue
    warm = (blue-red)/1.3
    tint = (green-red-.55*warm)/.47
    return {**recipe,"temperature":round(float(np.clip(warm,-1,1)),2),"tint":round(float(np.clip(tint,-1,1)),2)}


# ---------------------------------------------------------------- writing
def tiff(path, pixels, alpha, icc, exif):
    """A plain 16-bit TIFF. Pillow has none for colour."""
    h, w = pixels.shape[:2]
    if alpha is not None:
        pixels = np.dstack((pixels,alpha.astype(np.uint16)*257))
    n = pixels.shape[2]
    if w*h*n*2 > 4_000_000_000:
        raise ValueError("This picture is too large for a TIFF file.")
    notes = {}
    if exif:
        old = Image.Exif()
        old.load(exif)
        notes = {t:str(old[t]) for t in (271,272,306,315,33432) if t in old}
    entries, extra = [], bytearray()
    rows = 64
    counts = [min(rows,h-y)*w*n*2 for y in range(0,h,rows)]
    tags = {256:("I",[w]),257:("I",[h]),258:("H",[16]*n),259:("H",[1]),262:("H",[2]),273:("I",[0]*len(counts)),274:("H",[1]),277:("H",[n]),278:("I",[rows]),
            279:("I",counts),282:("R",[300,1]),283:("R",[300,1]),284:("H",[1]),296:("H",[2])}
    if n == 4:
        tags[338] = "H", [2]
    for tag, text in notes.items():
        tags[tag] = "A", text.encode("ascii","replace")+b"\0"
    if icc:
        tags[34675] = "B", icc
    start = 8+2+12*len(tags)+4
    def packed(kind, values):
        if kind in ("A","B"):
            return bytes(values), len(values)
        if kind == "R":
            return struct.pack("<2I",*values), 1
        return struct.pack(f"<{len(values)}{kind}",*values), len(values)
    size = sum(len(d)+(len(d) & 1) for d in (packed(*v)[0] for v in tags.values()) if len(d) > 4)
    at, places = start+size, []
    for c in counts:
        places.append(at)
        at += c
    tags[273] = "I", places
    for tag in sorted(tags):
        kind, values = tags[tag]
        data, count = packed(kind,values)
        code = {"A":2,"H":3,"I":4,"R":5,"B":7}[kind]
        if len(data) <= 4:
            entries.append(struct.pack("<HHI",tag,code,count)+data.ljust(4,b"\0"))
        else:
            entries.append(struct.pack("<HHII",tag,code,count,start+len(extra)))
            extra += data+(b"\0" if len(data) & 1 else b"")
    with open(path,"wb") as out:
        out.write(b"II*\0"+struct.pack("<I",8)+struct.pack("<H",len(entries))+b"".join(entries)+b"\0"*4+extra)
        pixels.astype("<u2").tofile(out)


def srgb():
    return ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()


ADOBE = Path("/usr/share/color/icc/colord/AdobeRGB1998.icc")


def write(path, kind, source, recipe):
    """Write the finished picture to a new file in kind: jpeg, png, tiff (16 bits), or a name of Pillow's."""
    icc = source.icc or (ADOBE.read_bytes() if source.adobe and ADOBE.is_file() else None) or (srgb() if source.raw else None)
    if kind == "tiff":
        pixels, alpha = finished(source,recipe,True)
        return tiff(path,pixels,alpha,icc,source.exif)
    pixels, alpha = finished(source,recipe)
    image = Image.fromarray(pixels)
    form = {"jpeg":"JPEG","png":"PNG"}.get(kind,kind)
    more = {k:v for k, v in (("icc_profile",icc),("exif",source.exif)) if v and form != "BMP"}
    if "dpi" in source.kept:
        more["dpi"] = source.kept["dpi"]
    if alpha is not None:
        if form == "JPEG":          # it has no see-through parts, so they become white
            white = Image.new("RGB",image.size,(255,255,255))
            white.paste(image,mask=Image.fromarray(alpha))
            image = white
        else:
            image.putalpha(Image.fromarray(alpha))
    if form == "JPEG":
        more.update(quality=96,subsampling=0,optimize=True)
        if source.xmp and len(source.xmp) < 65000:
            more["xmp"] = source.xmp
    elif form == "TIFF" and source.kept.get("compression") in ("tiff_lzw","tiff_adobe_deflate","packbits","raw"):
        more["compression"] = source.kept["compression"]
    try:
        image.save(path,form,**more)
    except (ValueError,OSError,struct.error) as problem:
        if "exif" not in more or isinstance(problem,OSError) and problem.errno:
            raise
        del more["exif"]            # notes that are too long or damaged must not cost the picture
        image.save(path,form,**more)


# ---------------------------------------------------------------- the answers
OUT = Path("/out")
FRAME = struct.Struct("<4s3I")           # then the pixels, four bytes each
LARGEST = 16384                          # the edge of a texture
FRAMES = 3                               # so many pictures of the screen's size stay: the desktop may still read one of the last two


class Editor:
    def __init__(self):
        self.full = self.small = self.table = None
        self.serial, self.made = 0, []

    def open(self, path, longest):
        self.full = read(path,half=True)
        self.small = shrink(self.full,longest)
        w, h = self.full.size
        return {"size":[round(w/self.full.scale),round(h/self.full.scale)],"raw":self.full.raw,"inplace":self.full.inplace,"name":Path(path).name}

    def whole(self):
        """Develop every pixel of a RAW. A moment after the first picture, so that nobody waits for it."""
        half = self.full
        if half.raw and half.scale < 1:
            self.full = read(half.path)
            self.full.base = half.base
        return {"size":list(self.full.size)}

    def show(self, recipe, sharp=False):
        if sharp:
            self.whole()
        source = self.full if sharp else self.small
        self.serial += 1
        name = f"{self.serial}{'s' if sharp else ''}"
        columns = self.direct(source,recipe,name,sharp)
        if columns is None:
            pixels = colours(source,recipe)
            columns = None if sharp else histogram(pixels)
            self.save(source,pixels,name)
        if not sharp:
            self.made = [*self.made,name][-FRAMES:]
        return {"frame":name} if sharp else {"bars":self.bars(columns),"frame":name}

    def save(self, source, pixels, name):
        """The processor's picture in the colours of the screen."""
        image = Image.fromarray(pixels)
        profile = self.profile(source)
        if profile:
            try:
                image = ImageCms.applyTransform(image,transform(profile,"RGB"))
            except (ImageCms.PyCMSError,OSError,TypeError,ValueError):
                pass
        if max(image.size) > LARGEST:
            image.thumbnail((LARGEST,LARGEST))
        image.putalpha(Image.fromarray(source.alpha).resize(image.size) if source.alpha is not None else 255)
        (OUT/"part").unlink(missing_ok=True)
        with open(OUT/"part","wb") as out:
            out.write(FRAME.pack(b"PXF1",*image.size,0))
            out.write(np.asarray(image).data)
        os.replace(OUT/"part",OUT/name)

    def direct(self, source, recipe, name, sharp):
        """The card writes the finished picture straight into the file that the desktop reads. The histogram, or None when it can't."""
        w, h = source.size
        if not CARD or source.alpha is not None or max(w,h) > LARGEST or not CARD.works():
            return None
        profile = self.profile(source)
        if profile and not self.on_screen(profile):
            return None
        part, size = OUT/"part", FRAME.size+4*w*h
        part.unlink(missing_ok=True)
        if not sharp and len(self.made) == FRAMES:
            # The room of the oldest picture again: new memory would cost more time than the picture. Only when it has the same
            # size, because the desktop must never see a file become shorter.
            old = OUT/self.made[0]
            if old.is_file() and old.stat().st_size == size:
                os.replace(old,part)
        fd = None
        try:
            fd = os.open(part,os.O_RDWR | os.O_CREAT | os.O_CLOEXEC | os.O_NOFOLLOW,0o600)
            os.posix_fallocate(fd,0,size)
            os.pwrite(fd,FRAME.pack(b"PXF1",w,h,0),0)
            columns = straight(source,recipe,fd,bool(profile) and self.table is True)
        except OSError:
            columns = None
        finally:
            if fd is not None:
                os.close(fd)
        if columns is not None:
            os.replace(part,OUT/name)
        return columns

    @staticmethod
    def profile(source):
        return source.icc or (ADOBE.read_bytes() if source.adobe and ADOBE.is_file() else None)

    def on_screen(self, profile):
        """Whether the card knows how the photo's colours look on the screen. The table for it has an entry for each of the 16.7 million
        colours, so that the card shows exactly what the processor would. It takes a moment to make; until then the processor draws."""
        if self.table is None:
            self.table = False
            threading.Thread(target=self.make_table,args=(profile,),daemon=True).start()
        table = self.table              # read once: the thread may finish at any moment
        if isinstance(table,np.ndarray):
            table = self.table = CARD.screen(self,table) or "none"
        return table is True or isinstance(table,str) and table == "plain"

    def make_table(self, profile):
        at = np.arange(256,dtype=np.uint8)
        every = np.empty((256,256,256,3),np.uint8)
        every[...,0], every[...,1], every[...,2] = at[:,None,None], at[None,:,None], at[None,None,:]
        try:
            self.table = np.ascontiguousarray(ImageCms.applyTransform(Image.fromarray(every.reshape(4096,4096,3)),transform(profile,"RGB")))
        except (ImageCms.PyCMSError,OSError,TypeError,ValueError):
            self.table = "plain"        # a damaged profile: the picture is shown without it, as save() does

    def bars(self, bars):
        """The histogram in thousandths of its height."""
        top = max(1,np.percentile(np.concatenate([b[1:-1] for b in bars]),99.2))
        return [[int(min(1,v/top)*1000) for v in b] for b in bars]

    def auto(self, recipe): return {"recipe":automatic(self.small,recipe)}

    def balance(self, recipe, x, y): return {"recipe":balance(self.small,recipe,x,y)}

    def write(self, recipe, kind):
        self.whole()
        write(OUT/"result",kind,self.full,recipe)
        with Image.open(OUT/"result") as check:         # what was written can be read again
            if kind != "tiff":
                check.load()
            if check.size != out_size(self.full.size,recipe):
                raise ValueError("The new picture wasn't written completely.")
        return {}


def main():
    global CARD
    if sys.argv[1:2] == ["--card"]:
        if __package__:
            from .photo_gpu import Card
        else:
            from photo_gpu import Card
        CARD = Card(int(sys.argv[2]))
    editor = Editor()
    for line in sys.stdin:
        try:
            wish = json.loads(line)
            if CARD:
                CARD.drew = False
            answer = getattr(editor,{"open":"open","whole":"whole","show":"show","auto":"auto","balance":"balance","write":"write"}[wish.pop("do")])(**wish)
        except Exception as problem:            # whatever a file can do to a decoder
            answer = {"problem":str(problem) if isinstance(problem,ValueError) else type(problem).__name__,"plain":isinstance(problem,ValueError)}
        print(json.dumps({**answer,"card":bool(CARD and CARD.drew)}),flush=True)


if __name__ == "__main__":
    main()
