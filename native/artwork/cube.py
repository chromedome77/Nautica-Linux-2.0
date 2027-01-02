"""Pacific's marks, in one colour: an N in a box with slightly rounded corners, and a tilted cube with the N cut into its upper side.
The N of the menu bar is a drawing of its own, because it slowly pulses.
Usage: python3 -I artwork/cube.py artwork"""
import math
from pathlib import Path
import sys

LEAN = math.radians(-27)
RIGHT, DOWN, DEEP = (math.cos(LEAN), math.sin(LEAN)), (-math.sin(LEAN), math.cos(LEAN)), (-.13, .46)
LETTER = "M19 82V18H33L67 60V18H81V82H67L33 40V82Z"


def at(x, y, z=0):
    return x*RIGHT[0]+y*DOWN[0]+z*DEEP[0], x*RIGHT[1]+y*DOWN[1]+z*DEEP[1]


SIDES = {"up": (at(0, 0), at(1, 0), at(1, 1), at(0, 1)), "left": (at(0, 0), at(0, 1), at(0, 1, 1), at(0, 0, 1)),
         "front": (at(0, 1), at(1, 1), at(1, 1, 1), at(0, 1, 1))}
EVERY = [p for side in SIDES.values() for p in side]
LOW, HIGH = [min(p[i] for p in EVERY) for i in (0, 1)], [max(p[i] for p in EVERY) for i in (0, 1)]


def inside(points, by):
    """The same shape, smaller by a distance on every side."""
    middle = [sum(p[i] for p in points)/4 for i in (0, 1)]
    lines = []
    for i in range(4):
        (x0, y0), (x1, y1) = points[i], points[(i+1) % 4]
        long = math.dist(points[i], points[(i+1) % 4])
        nx, ny = (y1-y0)/long, (x0-x1)/long
        if nx*(middle[0]-x0)+ny*(middle[1]-y0) < 0:
            nx, ny = -nx, -ny
        lines.append((nx, ny, nx*x0+ny*y0+by))
    out = []
    for i in range(4):
        (a, b, c), (d, e, f) = lines[i-1], lines[i]
        n = a*e-b*d
        out.append(((c*e-b*f)/n, (a*f-c*d)/n))
    return out


def cube(size, fill, gap, line=0, before="", ground=.03):
    k = size*(1-2*ground)/max(HIGH[i]-LOW[i] for i in (0, 1))
    shift = [(size-k*(HIGH[i]-LOW[i]))/2-k*LOW[i] for i in (0, 1)]

    def place(p):
        return k*p[0]+shift[0], k*p[1]+shift[1]

    def path(points):
        return "M"+"L".join(f"{x:.2f} {y:.2f}" for x, y in points)+"Z"
    o, a, b = place(at(0, 0)), place(at(1, 0)), place(at(0, 1))
    face = f"matrix({(a[0]-o[0])/100:.4f} {(a[1]-o[1])/100:.4f} {(b[0]-o[0])/100:.4f} {(b[1]-o[1])/100:.4f} {o[0]:.3f} {o[1]:.3f})"
    shapes = {name: [place(p) for p in side] for name, side in SIDES.items()}
    if line:
        body = "".join(f'<path d="{path(inside(s, gap/2+line/2))}" fill="none" stroke="{fill}" stroke-width="{line}" stroke-linejoin="round"/>'
                       for s in shapes.values())+f'<path transform="{face}" d="{LETTER}" fill="{fill}"/>'
    else:
        # The letter is a hole, so whatever is behind the mark shows through it.
        body = (f'<mask id="cube-face" maskUnits="userSpaceOnUse" x="0" y="0" width="{size}" height="{size}"><path d="M0 0H{size}V{size}H0Z" fill="#fff"/>'
                f'<path transform="{face}" d="{LETTER}" fill="#000"/></mask><path mask="url(#cube-face)" d="{path(inside(shapes["up"], gap/2))}" fill="{fill}"/>'
                + "".join(f'<path d="{path(inside(shapes[n], gap/2))}" fill="{fill}"/>' for n in ("left", "front")))
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" width="{size}" height="{size}">{before}{body}</svg>\n'


INITIAL = "M5 11.6V4.4H6.7L9.4 8.9V4.4H11V11.6H9.3L6.6 7.1V11.6Z"
FRAME = '<rect x="1.55" y="1.55" width="12.9" height="12.9" rx="2.5" fill="none" stroke="{0}" stroke-width="1.3"/>'


def box(color, frame=True, letter=True):
    body = FRAME.format(color)*frame+f'<path d="{INITIAL}" fill="{color}"/>'*letter
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="16" height="16">{body}</svg>\n'


def fade(*stops):
    rows = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return f'<linearGradient id="s" gradientUnits="userSpaceOnUse" x1="0" y1="6" x2="0" y2="92">{rows}</linearGradient>'


FILES = {
    "start-here-symbolic": box("#363636"),
    "logo-frame-symbolic": box("#363636", letter=False),
    "logo-letter-symbolic": box("#363636", frame=False),
    "cube-symbolic": cube(16, "#363636", .8),
    "cube-outline-symbolic": cube(16, "#363636", .1, line=.95),
    "cube-black": cube(96, "#0b0b0b", 3),
    "cube-inverse": cube(96, "#ffffff", 2.4, before='<rect width="96" height="96" rx="21" fill="#2a2a2e"/>', ground=.17),
    "cube-silver": cube(96, "url(#s)", 3, before=fade((0, "#f4f4f6"), (1, "#8d8e94"))),
    "cube-outline": cube(96, "#0b0b0b", .6, line=3),
    "cube-sunset": cube(96, "url(#s)", 3, before=fade((0, "#ff3b4e"), (.5, "#ff8a1f"), (1, "#c99a00"))),
}
if __name__ == "__main__":
    for name, text in FILES.items():
        (Path(sys.argv[1])/(name+".svg")).write_text(text)
