"""Rasterize Native window controls during the package build."""
import math
from pathlib import Path
import sys
import cairo

LIGHT = 12
ROLES = ("close", "minimize", "zoom")
FILL = {"close": "#ff5f57", "minimize": "#febc2e", "zoom": "#28c840"}
EDGE = {"close": "#e2463f", "minimize": "#dfa023", "zoom": "#1dad2b"}
MARK = {"close": "#7e0a08", "minimize": "#8f5a14", "zoom": "#0c5f15"}
IDLE = {False: ("#d5d5d9", "#c3c3c8"), True: ("#55555b", "#626269")}


def rgb(value):
    return tuple(int(value[i:i+2],16)/255 for i in (1,3,5))


def rounded(cr, x, y, w, h, r):
    r = max(0,min(r,w/2,h/2))
    cr.new_sub_path()
    cr.arc(x+w-r,y+r,r,-math.pi/2,0)
    cr.arc(x+w-r,y+h-r,r,0,math.pi/2)
    cr.arc(x+r,y+h-r,r,math.pi/2,math.pi)
    cr.arc(x+r,y+r,r,math.pi,3*math.pi/2)
    cr.close_path()


def draw_light(cr, role, x=0, y=0, *, active=True, hover=False, pressed=False,
               dark=False, edited=False, mark="full", flat=False):
    """Draw one light with its top-left corner at x, y.

    mark selects the green light's symbol: "full", "restore" or "zoom".
    """
    cr.save()
    cr.translate(x,y)
    half = LIGHT/2
    live = active or hover
    fill, edge = (FILL[role],EDGE[role]) if live else IDLE[dark]
    cr.arc(half,half,half,0,2*math.pi)
    cr.set_source_rgb(*rgb(edge))
    if not flat:
        cr.fill()
        cr.arc(half,half,half-.5,0,2*math.pi)
    cr.set_source_rgb(*rgb(fill))
    cr.fill()
    if pressed:
        cr.arc(half,half,half,0,2*math.pi)
        cr.set_source_rgba(0,0,0,.22)
        cr.fill()
    cr.set_source_rgb(*rgb(MARK[role]))
    cr.set_line_width(1.5)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.translate(half,half)
    cr.scale(LIGHT/14,LIGHT/14)     # the signs are drawn for a light of 14
    if hover:
        if role == "close":
            for a, b in ((-2.6,2.6),(2.6,-2.6)):
                cr.move_to(a,-2.6)
                cr.line_to(b,2.6)
            cr.stroke()
        elif role == "minimize" or mark == "zoom":
            cr.move_to(-3.3,0)
            cr.line_to(3.3,0)
            if role == "zoom":
                cr.move_to(0,-3.3)
                cr.line_to(0,3.3)
            cr.stroke()
        else:
            # Two triangles that point apart to enter full screen, together to leave it.
            for turn in (0,math.pi):
                cr.save()
                cr.rotate(turn)
                near, far = (-3.4,1.5) if mark == "full" else (-.6,-4.6)
                cr.move_to(near,near)
                cr.line_to(far,near)
                cr.line_to(near,far)
                cr.close_path()
                cr.fill()
                cr.restore()
    elif edited and role == "close" and live:
        cr.arc(0,0,2.2,0,2*math.pi)
        cr.fill()
    cr.restore()


def compact_light(cr, role, cx, cy, material, *, hover=False, active=True, restore=False, monochrome_hover=False):
    fill, symbol, color, contrast, scale = material
    cr.save()
    cr.translate(cx,cy)
    cr.scale(scale/50,scale/50)
    if color or (hover and active and not monochrome_hover):
        fill = {"close":0xff6059, "minimize":0xffbe2e, "zoom":0x28c941}[role]
        symbol = 0x151719
    if hover and active and monochrome_hover:
        fill = 0xffffff
    cr.set_source_rgba(*rgb(f"#{fill:06x}"), 1 if active or hover or contrast else .58)
    cr.arc(0,0,5.7,0,2*math.pi)
    cr.fill()
    if not color or hover or contrast:
        cr.set_source_rgb(*rgb(f"#{symbol:06x}"))
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_width(1.2)
        if role=="close":
            for x in (-1.95,1.95):
                cr.move_to(x,-1.95)
                cr.line_to(-x,1.95)
            cr.stroke()
        elif role=="minimize":
            cr.move_to(-2.65,0)
            cr.line_to(2.65,0)
            cr.stroke()
        else:
            a,b=(-.4,-3.35) if restore else (-2.5,1.15)
            for _ in range(2):
                cr.move_to(a,a)
                cr.line_to(a,b)
                cr.line_to(b,a)
                cr.close_path()
                cr.fill()
                cr.rotate(math.pi)
    cr.restore()


def export_theme(root, row):
    name, *values = row.split()
    dark, height, diameter, pitch, inset, top, bar, text, dim, edge, idle, *material = map(int, values)
    assert diameter == LIGHT and pitch >= diameter
    folder = root/name/"labwc"
    folder.mkdir(parents=True, exist_ok=True)
    # labwc paints the entire border in the stroke color. Native's inset is
    # part of its own content layout. Keep the same bar height and button art.
    border = 1
    pad = top if material else (height - border - pitch)//2
    button_height = height - border - 2*pad
    (folder/"themerc").write_text(f"""border.width: {border}
window.titlebar.padding.width: {inset-border}
window.titlebar.padding.height: {pad}
window.button.width: {pitch}
window.button.height: {button_height}
window.button.spacing: 0
window.button.hover.bg.color: #00000000
window.label.text.justify: {"left" if material else "center"}
window.active.title.bg: Solid
window.inactive.title.bg: Solid
window.active.title.bg.color: #{bar:06x}
window.inactive.title.bg.color: #{bar:06x}
window.active.label.text.color: #{text:06x}
window.inactive.label.text.color: #{dim:06x}
window.active.border.color: #{edge:06x}
window.inactive.border.color: #{idle:06x}
window.active.shadow.size: 46
window.inactive.shadow.size: 26
window.active.shadow.color: #00000070
window.inactive.shadow.color: #0000003c
""")
    if name=="PacificNativeGraphiteMonochromeDark":
        graphite.export(root.parent/"graphite",material,compact_light)
    if material:
        # Native and server frames use the same marks. Half-point center at both densities.
        icons=root.parent/"icons"
        icons.mkdir(exist_ok=True)
        for i,role in enumerate(ROLES):
            for mode in ("idle","marked","restore"):
                image=cairo.ImageSurface(cairo.FORMAT_ARGB32,48,50)
                cr=cairo.Context(image)
                cr.scale(2,2)
                compact_light(cr,role,12,12.5,material,hover=bool(material[2]) and mode!="idle",restore=mode=="restore")
                image.write_to_png(str(icons/f"{name}-{i}-{mode}.png"))
    for part, role in (("close","close"), ("iconify","minimize"), ("max","zoom"), ("max_toggled","zoom")):
        for state in ("active","inactive"):
            for hover in ("","_hover"):
                path = folder/f"{part}{hover}-{state}.svg"
                with cairo.SVGSurface(str(path),pitch,button_height) as surface:
                    surface.set_document_unit(cairo.SVGUnit.PX)
                    if material:
                        compact_light(cairo.Context(surface),role,pitch/2,button_height/2,material,
                                      active=state=="active",hover=bool(hover),restore=part=="max_toggled",
                                      monochrome_hover=name.startswith("PacificNativeGraphiteMonochrome"))
                        continue
                    draw_light(cairo.Context(surface), role, (pitch-diameter)/2, top-1-pad,
                               active=state=="active", hover=bool(hover), dark=bool(dark),
                               mark="restore" if part=="max_toggled" else "full")


if __name__ == "__main__":
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    import graphite
    for line in sys.stdin:
        export_theme(Path(sys.argv[1]), line)
