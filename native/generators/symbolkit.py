"""Small one-colour symbols: centred by measuring them, made at every size that is shown, and checked.

Nobody lines a symbol up by hand. Draw it anywhere in its viewBox and add it to a Kit:

    kit=Kit(folder)
    kit.add("pk-bell",svg)          # svg is text or a Path
    kit.export()                    # writes the pictures, and stops with an error when one is off centre

For each name this writes `name.png` (the large picture, for unusual sizes) and `name@N.png` for every N in SIZES, so
that nothing is made smaller while a program runs. As a command, for any folder of SVGs of any project:

    python3 symbolkit.py SVG-FOLDER PNG-FOLDER      make the pictures
    python3 symbolkit.py --check SVG-FOLDER         only say how far each drawing is off centre
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import io
import os
import re
import subprocess
import sys

import cairo

POINTS = range(10,25)                                        # the sizes on the screen that count as small
SIZES = sorted({p*density for p in POINTS for density in (1,2)})
FINE = 512                                                   # pixels of the picture that is measured


def render(svg, size):
    return subprocess.run(["rsvg-convert","-w",str(size),"-h",str(size)],input=svg.encode(),check=True,stdout=subprocess.PIPE).stdout


def ink(png, least=24):
    """The box of everything that is visible: left, top, right, bottom in pixels. None when the picture is empty."""
    face = cairo.ImageSurface.create_from_png(io.BytesIO(png))
    assert face.get_format()==cairo.FORMAT_ARGB32, "a symbol needs a see-through background"
    w, h, row, data = face.get_width(), face.get_height(), face.get_stride(), bytes(face.get_data())
    alpha = 3 if sys.byteorder=="little" else 0
    lines = [data[y*row+alpha:y*row+w*4:4] for y in range(h)]
    seen = [y for y,line in enumerate(lines) if max(line)>=least]
    if not seen:
        return None
    columns = [x for x in range(w) if any(lines[y][x]>=least for y in seen)]
    return columns[0], seen[0], columns[-1]+1, seen[-1]+1


def view(svg):
    head = re.search(r"<svg\b[^>]*>",svg)[0]
    box = re.search(r"""viewBox=["']([^"']+)""",head)
    if box:
        w, h = map(float,box[1].replace(","," ").split()[2:])
    else:
        w, h = (float(re.search(rf"""\b{side}=["']([\d.]+)""",head)[1]) for side in ("width","height"))
    assert abs(w-h)<.05, "a symbol needs a square viewBox"
    return w


def moved(svg, dx, dy):
    if not dx and not dy:
        return svg
    head = re.search(r"<svg\b[^>]*>",svg)
    end = svg.rindex("</svg>")
    return f'{svg[:head.end()]}<g transform="translate({dx:.4f} {dy:.4f})">{svg[head.end():end]}</g>{svg[end:]}'


def offset(svg):
    """How far the middle of the ink is from the middle of the box, in units of the viewBox."""
    box = ink(render(svg,FINE))
    assert box, "the drawing is empty"
    unit = view(svg)/FINE
    return ((box[0]+box[2]-FINE)/2*unit, (box[1]+box[3]-FINE)/2*unit)


class Kit:
    def __init__(self, folder):
        self.folder = Path(folder)
        self.items = {}

    def add(self, name, svg, large=96, group=None, grid=False, keep=""):
        """group: symbols that replace each other, like the levels of a speaker, move together by the widest one.
        grid: drawn on whole units, so it only moves by whole units and its lines stay sharp.
        keep: "x", "y" or "xy" for a direction that is off centre on purpose, like a play triangle."""
        self.items[name] = dict(svg=svg.read_text() if isinstance(svg,Path) else svg,large=large,group=group,grid=grid,keep=keep)

    def copy(self, new, old):
        self.items[new] = dict(self.items[old])

    def centre(self, pool):
        found = dict(zip(self.items,pool.map(lambda i:ink(render(i["svg"],FINE)),self.items.values())))
        for name,box in found.items():
            assert box, name+": the drawing is empty"
        shared = {}
        for name,item in self.items.items():
            if item["group"]:
                a, b = shared.get(item["group"],found[name]), found[name]
                shared[item["group"]] = (min(a[0],b[0]),min(a[1],b[1]),max(a[2],b[2]),max(a[3],b[3]))
        for name,item in self.items.items():
            box, unit = shared.get(item["group"],found[name]), view(item["svg"])/FINE
            move = [(FINE-box[i]-box[i+2])/2*unit for i in (0,1)]
            if item["grid"]:
                move = [float(round(m)) for m in move]
            item["svg"] = moved(item["svg"],*(0 if axis in item["keep"] else m for axis,m in zip("xy",move)))

    def export(self):
        with ThreadPoolExecutor(os.cpu_count()) as pool:
            self.centre(pool)
            def write(job):
                name, size, file = job
                item = self.items[name]
                (self.folder/file).write_bytes(render(item["svg"],size))
                if size != item["large"] or item["group"]:
                    return None
                # Every size comes from the same drawing, so one exact measurement is enough. A grid drawing may be off
                # by half a unit on each side, everything else by one pixel of the measured picture.
                room = view(item["svg"])/FINE*1.01 if not item["grid"] else .51
                for axis,far in zip("xy",offset(item["svg"])):
                    if axis not in item["keep"] and abs(far)>room:
                        return f"{name} is off centre: {axis} by {far:+.2f} of {view(item['svg']):g}. Is it larger than its viewBox?"
            jobs = [(n,i["large"],n+".png") for n,i in self.items.items()]+[(n,s,f"{n}@{s}.png") for n in self.items for s in SIZES]
            wrong = [w for w in pool.map(write,jobs) if w]
        if wrong:
            raise SystemExit("\n".join(wrong))
        print(f"{len(self.items)} small symbols are centred, at {len(SIZES)} sizes each.")


if __name__=="__main__":
    args = sys.argv[1:]
    if len(args)==2 and args[0]=="--check":
        far = 0
        for file in sorted(Path(args[1]).glob("*.svg")):
            svg = file.read_text()
            x, y = offset(svg)
            if max(abs(x),abs(y))>view(svg)/48:
                far += 1
                print(f"{file.stem}: {x:+.2f} {y:+.2f} of {view(svg):g}")
        print(f"{far} drawings are off centre.")
    elif len(args)==2:
        Path(args[1]).mkdir(parents=True,exist_ok=True)
        kit = Kit(args[1])
        for file in sorted(Path(args[0]).glob("*.svg")):
            kit.add(file.stem,file)
        kit.export()
    else:
        raise SystemExit(__doc__)
