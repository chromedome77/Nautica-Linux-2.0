#!/usr/bin/env python3
"""Draw Nautica's mouse pointers and write them as pointer themes.

    pointers.py OUT        writes OUT/Nautica-<style>/ for each style, and OUT/pointer-<style>.png for Settings

Every shape is drawn here from its own geometry. Sizes and places were measured in the pictures of Apple's Human Interface
Guidelines (Pointing devices), so that a pointer means and measures the same as on a Mac. No picture of Apple's is used.
One unit is a point. A shape has a box of 32 by 32 points, and pointers of size 24 have one pixel for each point.
"""
import math
import os
from pathlib import Path
import shutil
import struct
import sys
import cairo

SIZES = (24,30,36,48,60,72,96)
BOX, EDGE = 32, 1.0                       # the box, and the white line around everything black
BLACK, WHITE, GREEN = (0,0,0), (1,1,1), (0,.72,.36)
STYLES = {"Classic":(BLACK,WHITE),"White":(WHITE,BLACK),"Graphite":((.27,.29,.33),WHITE),"Blue":((0,.44,.95),WHITE)}
INK, LINE = STYLES["Classic"]             # the style that is being drawn: what fills a shape, and the line around it


def polygon(points):
    def path(cr):
        for x, y in points:
            cr.line_to(x,y)
        cr.close_path()
    return path


def edged(cr, path, soft=.5):
    """A filled shape with slightly round corners and a white line around it."""
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    for colour, wide in ((LINE,2*EDGE+soft),(INK,soft)):
        cr.new_path()
        path(cr)
        cr.set_source_rgb(*colour)
        cr.set_line_width(wide)
        cr.stroke_preserve()
        cr.fill()


def arrow(cr, x=0, y=0, big=1.0, tail=True):
    """The pointer itself. Its tip is at 12, 8.5."""
    cr.save()
    cr.translate(12+x,8.5+y)
    cr.scale(big,big)
    tip = [(.25,.35),(.25,11.5)]
    edged(cr,polygon(tip+([(2.75,9.15),(5.2,14.75),(7.15,13.95),(4.8,8.55),(8.25,8.5)] if tail else [(3.0,9.1),(8.25,8.5)])))
    cr.restore()


def triangle(cr, x, y, turn, long=5.9, wide=6.1):
    """Points to the right at turn 0. x, y is the middle of its base."""
    cr.save()
    cr.translate(x,y)
    cr.rotate(math.radians(turn))
    edged(cr,polygon(((.25,-wide/2+.25),(long-.25,0),(.25,wide/2-.25))))
    cr.restore()


def window_edge(turn):
    """Two triangles that point away from each other."""
    def draw(cr):
        cr.translate(16.2 if turn%90 == 0 else 16,16.2 if turn%90 == 0 else 16)
        cr.rotate(math.radians(turn))
        out = 3.1 if turn%90 == 0 else 3.15
        triangle(cr,out,0,0,6.4,6.5)
        triangle(cr,-out,0,180,6.4,6.5)
    return draw


def divider(turn):
    """A bar with an arrow on each side."""
    def draw(cr):
        cr.translate(16,16)
        cr.rotate(math.radians(turn))
        edged(cr,lambda cr:(cr.move_to(0,-5),cr.line_to(0,5)) and None,soft=2)
        for side in (0,180):
            triangle(cr,5*(1 if side == 0 else -1),0,side,long=5.5,wide=5.5)
    return draw


def strokes(cr, path, wide=1.1):
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    for colour, width in ((LINE,wide+2*EDGE),(INK,wide)):
        cr.new_path()
        path(cr)
        cr.set_source_rgb(*colour)
        cr.set_line_width(width)
        cr.stroke()


def beam(turn=0):
    def draw(cr):
        cr.translate(16.5,15.5)         # on the middle of a pixel, so that the stem is one black line at every size
        cr.rotate(math.radians(turn))
        def path(cr):
            for end in (-1,1):
                for side in (-1,1):
                    cr.move_to(side*2.2,end*7.7)
                    cr.curve_to(side*.8,end*7.7,0,end*7.1,0,end*5.7)
            cr.move_to(0,-5.7)
            cr.line_to(0,5.7)
        strokes(cr,path,1)
    return draw


def crosshair(cr):
    strokes(cr,lambda cr:(cr.move_to(16.5,10.5),cr.line_to(16.5,22.5),cr.move_to(10.5,16.5),cr.line_to(22.5,16.5)) and None,1)


def move(cr):
    for turn in (0,90,180,270):
        cr.save()
        cr.translate(16,16)
        cr.rotate(math.radians(turn))
        triangle(cr,4.2,0,0,long=5.2,wide=5.4)
        cr.restore()
    cr.arc(16,16,1.9,0,2*math.pi)
    cr.set_source_rgb(*LINE)
    cr.fill()
    cr.arc(16,16,1,0,2*math.pi)
    cr.set_source_rgb(*INK)
    cr.fill()


def glove(outline,gaps,seams):
    """A white glove with one closed outline, the gaps between the fingers and three seams on its back.
    In quarter points, measured in Apple's pictures of the open, closed and pointing hand. It has no line around the ink."""
    def draw(cr):
        cr.scale(.25,.25)
        cr.translate(.4,.4)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        def lines(these):
            for x0, y0, x1, y1 in these:
                cr.move_to(x0,y0)
                cr.line_to(x1,y1)
        def edge():
            cr.move_to(*outline[0])
            for one in outline[1:]:
                (cr.line_to if len(one) == 2 else cr.curve_to)(*one)
            cr.close_path()
        for colour, wide, path in ((WHITE,0,edge),((.82,.82,.82),3.2,lambda:lines(seams)),(INK if INK != WHITE else BLACK,3.7,lambda:(edge(),lines(gaps)))):
            cr.set_source_rgb(*colour)
            cr.set_line_width(wide)
            path()
            cr.stroke() if wide else cr.fill()
    return draw
OPEN=glove(((51,73.5),(47,41),(46,31,58.5,30,59.3,38.5),(59.5,34),(59.5,25.5,70.7,25.5,70.9,34),(71.2,39),(71.2,31.2,83.6,31.2,83.8,40),(83.8,45),(84.5,39.2,94.8,39.2,94.7,48),(93.9,72),
 (93.6,90,86,100.3,69.5,100.3),(57,100.3,50.5,94.5,44,85.5),(33.8,71.5),(28,64,37.5,57.5,43,64)),((59.3,38.5,61.3,60),(71.2,38,72.4,60.3),(83.8,44,83.6,61)),((62.7,72.2,64.5,86.3),(72.4,71.2,72.6,85.8),(82,71.7,80.4,85.8)))
CLOSED=glove(((47.6,62.5),(45.7,49),(45,40,56.6,39.4,57.4,46),(57.6,36.4,68.5,36.4,68.8,45),(69.2,39.6,79,40,79.4,49),(81,44.8,88,45.8,89.2,53),
 (91.6,63.5,90,72.5,85,80),(80,87.5,73,90.5,65,90.5),(56,90.5,47,85.5,41.5,77.5),(37.5,71,36.6,65,37.8,60),(38.6,56.4,42.5,55,46.6,56.6)),((57.5,45,57.8,49.6),(68.8,44,68.9,50),(79.3,48,79.8,51.2)),((58.9,62,60.9,76),(68.6,61.2,68.6,75.5),(77.8,62,76.5,75.8)))
POINT=glove(((50.6,73),(44,33),(42.8,23,54.7,22.8,56,31),(58.6,48),(60.5,45.6,69,45.2,70.8,53),(71.6,47.6,80.6,48,82.2,56),(84,52.6,90.6,53,92.6,61),
 (95.2,72,92.5,84,86.5,91.5),(82,97,75.5,98.9,69,98.9),(57.5,98.9,50,93.5,43.5,84.5),(33,70),(28.5,63,36.5,57.5,42.5,64)),((58.6,47.5,60.6,59.3),(70.6,51.5,72.1,59.5),(82,54.5,83,60.8)),((62,71,64,85.2),(71.7,70,72,85),(81.4,71,79.9,85.2)))


def badge(colour, mark):
    """The small arrow of a drag, and what would happen, in a circle."""
    def draw(cr):
        cr.arc(16,20.6,6.2,0,2*math.pi)
        cr.set_source_rgb(*colour)
        cr.fill()
        cr.set_source_rgb(*WHITE)
        cr.set_line_width(1.5)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        mark(cr)
        cr.stroke()
        arrow(cr,-2.4,-3.4,.74,tail=False)
    return draw


def plus(cr):
    for dx, dy in ((2.9,0),(0,2.9)):
        cr.move_to(16-dx,20.6-dy)
        cr.line_to(16+dx,20.6+dy)


def ban(cr):
    cr.arc(16,20.6,3.5,0,2*math.pi)
    cr.new_sub_path()
    cr.move_to(16-2.45,20.6-2.45)
    cr.line_to(16+2.45,20.6+2.45)


def question(cr):
    cr.arc(16,19.3,1.75,math.pi,math.radians(400))
    cr.curve_to(16.7,20.9,16,21,16,22)
    cr.move_to(16,23.6)
    cr.line_to(16,23.61)


def link(cr):
    cr.move_to(13.9,23)
    cr.curve_to(13.9,20.2,15.2,19.2,18,19.2)
    cr.move_to(16.2,17.2)
    cr.line_to(18.3,19.2)
    cr.line_to(16.2,21.2)


def menu(cr):
    cr.save()
    cr.translate(-2.5,-3.5)
    arrow(cr,-1,-2.2)
    cr.restore()
    def sheet(cr, grow=0):
        x, y, w, h, r = 16-grow,16-grow,8.4+2*grow,10.4+2*grow,1.6+grow
        for cx, cy, a in ((x+w-r,y+r,-90),(x+w-r,y+h-r,0),(x+r,y+h-r,90),(x+r,y+r,180)):
            cr.arc(cx,cy,r,math.radians(a),math.radians(a+90))
        cr.close_path()
    for colour, grow in ((LINE,EDGE),(INK,0)):
        sheet(cr,grow)
        cr.set_source_rgb(*colour)
        cr.fill()
    cr.set_source_rgb(*LINE)
    cr.set_line_width(1)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    for y in (18.6,21.2,23.8):
        cr.move_to(18,y)
        cr.line_to(22.4,y)
    cr.stroke()


def glass(more):
    def draw(cr):
        def handle(cr):
            cr.move_to(19.2,18.7)
            cr.line_to(23.4,22.9)
        strokes(cr,handle,2.2)
        for colour, r in ((LINE,8),(INK,7),(LINE,5.2)):
            cr.arc(14.5,14,r,0,2*math.pi)
            cr.set_source_rgb(*colour)
            cr.fill()
        cr.set_source_rgb(*INK)
        cr.set_line_width(1.7)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.move_to(12,14)
        cr.line_to(17,14)
        if more:
            cr.move_to(14.5,11.5)
            cr.line_to(14.5,16.5)
        cr.stroke()
    return draw


COLOURS = ((1,.27,.23),(1,.62,.04),(1,.84,.04),(.2,.84,.29),(.04,.52,1),(.75,.35,.95))
def wheel(x, y, r):
    """Busy: a wheel of colours that turns once in a second."""
    def draw(cr, turn):
        cr.save()
        cr.translate(x,y)
        cr.rotate(turn*2*math.pi)
        for n, colour in enumerate(COLOURS):
            cr.move_to(0,0)
            cr.arc(0,0,r,n*math.pi/3,(n+1)*math.pi/3+.02)
            cr.close_path()
            cr.set_source_rgb(*colour)
            cr.fill()
        shine = cairo.RadialGradient(-r*.3,-r*.4,0,0,0,r)
        shine.add_color_stop_rgba(0,1,1,1,.45)
        shine.add_color_stop_rgba(1,0,0,0,.14)
        cr.arc(0,0,r,0,2*math.pi)
        cr.set_source(shine)
        cr.fill()
        cr.restore()
    return draw


def busy_arrow(cr, turn):
    wheel(21.6,21.4,4.2)(cr,turn)
    arrow(cr)


TIP, MIDDLE, DRAG = (12,8.5), (16,16), (9.8,5.3)
# name: (drawing, the point that clicks, other names for it)
POINTERS = {
    "default":(arrow,TIP,"left_ptr arrow top_left_arrow"),
    "ew-resize":(window_edge(0),MIDDLE,"sb_h_double_arrow size_hor e-resize w-resize left_side right_side h_double_arrow"),
    "ns-resize":(window_edge(90),MIDDLE,"sb_v_double_arrow size_ver n-resize s-resize top_side bottom_side v_double_arrow"),
    "nwse-resize":(window_edge(45),MIDDLE,"size_fdiag bd_double_arrow nw-resize se-resize top_left_corner bottom_right_corner"),
    "nesw-resize":(window_edge(-45),MIDDLE,"size_bdiag fd_double_arrow ne-resize sw-resize top_right_corner bottom_left_corner"),
    "col-resize":(divider(0),MIDDLE,"split_h"), "row-resize":(divider(90),MIDDLE,"split_v"),
    "text":(beam(),(16.5,15.5),"xterm ibeam"), "vertical-text":(beam(90),(16.5,15.5),""),
    "crosshair":(crosshair,(16.5,16.5),"cross tcross cross_reverse diamond_cross cell plus"),
    "pointer":(POINT,(12.6,6.6),"hand1 hand2 pointing_hand"), "grab":(OPEN,MIDDLE,"openhand"), "grabbing":(CLOSED,MIDDLE,"closedhand dnd-move dnd-none"),
    "move":(move,MIDDLE,"all-scroll fleur size_all all-resize"),
    "copy":(badge(GREEN,plus),DRAG,"dnd-copy"), "not-allowed":(badge((.6,.6,.62),ban),DRAG,"no-drop crossed_circle forbidden X_cursor"),
    "alias":(badge((.16,.5,.95),link),DRAG,"dnd-link link"), "help":(badge((.6,.6,.62),question),DRAG,"question_arrow dnd-ask whats_this"),
    "context-menu":(menu,(8.5,2.8),""), "zoom-in":(glass(True),(14.5,14),""), "zoom-out":(glass(False),(14.5,14),""),
    "wait":(wheel(16,16,7.5),MIDDLE,"watch"), "progress":(busy_arrow,TIP,"left_ptr_watch half-busy"),
}
MOVING, FRAMES, EACH = ("wait","progress"), 20, 50


def picture(name, scale, turn=0.0):
    """Drawn four times as large and then made smaller, so that thin white lines stay even."""
    side, more = round(BOX*scale), 4
    large = cairo.ImageSurface(cairo.FORMAT_ARGB32,side*more,side*more)
    cr = cairo.Context(large)
    cr.scale(side*more/BOX,side*more/BOX)
    (lambda draw:draw(cr,turn) if name in MOVING else draw(cr))(POINTERS[name][0])
    small = cairo.ImageSurface(cairo.FORMAT_ARGB32,side,side)
    cr = cairo.Context(small)
    cr.scale(1/more,1/more)
    cr.set_source_surface(large)
    cr.get_source().set_filter(cairo.FILTER_GOOD)
    cr.paint()
    small.flush()
    return small


def encoded(name):
    """The file that X11 and Wayland programs read: a list of pictures, with the size each one is meant for."""
    images = []
    for size in SIZES:
        scale = size/24
        for frame in range(FRAMES if name in MOVING else 1):
            one = picture(name,scale,frame/FRAMES)
            side, (x, y) = one.get_width(), POINTERS[name][1]
            images.append((size,struct.pack("<9I",36,0xfffd0002,size,1,side,side,min(side-1,round(x*scale)),min(side-1,round(y*scale)),EACH if name in MOVING else 0)+bytes(one.get_data())))
    at, head, body = 16+12*len(images), struct.pack("<4sIII",b"Xcur",16,0x10000,len(images)), b""
    for size, data in images:
        head += struct.pack("<III",0xfffd0002,size,at+len(body))
        body += data
    return head+body


def build(out):
    global INK, LINE
    out = Path(out)
    for style, (INK, LINE) in STYLES.items():
        theme = out/("Nautica-"+style)
        shutil.rmtree(theme,ignore_errors=True)
        (theme/"cursors").mkdir(parents=True)
        (theme/"index.theme").write_text(f"[Icon Theme]\nName=Nautica {style}\nComment=Nautica's pointers\nInherits=Adwaita\n")
        for name, (_, _, others) in POINTERS.items():
            if name == "wait" and style != "Classic":      # the wheel has no ink
                os.symlink("../../Nautica-Classic/cursors/wait",theme/"cursors/wait")
            else:
                (theme/"cursors"/name).write_bytes(encoded(name))
            for other in others.split():
                os.symlink(name,theme/"cursors"/other)
        sample = cairo.ImageSurface(cairo.FORMAT_ARGB32,96,96)
        cr = cairo.Context(sample)
        cr.scale(5,5)
        cr.translate(-6.6,-6.4)
        arrow(cr)
        sample.write_to_png(str(out/f"pointer-{style}.png"))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    build(sys.argv[1])
