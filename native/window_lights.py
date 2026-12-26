"""Rasterize Native window controls during the package build."""
import math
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


def export_theme(root, row):
    name, *values = row.split()
    dark, height, diameter, pitch, inset, top, bar, text, dim, edge, idle = map(int, values)
    assert diameter == LIGHT and pitch >= diameter
    folder = root/name/"labwc"
    folder.mkdir(parents=True, exist_ok=True)
    # Leave the full pitch clickable. A one-pixel border surrounds the title and content.
    pad = (height - 1 - pitch)//2
    button_height = height - 1 - 2*pad
    (folder/"themerc").write_text(f"""border.width: 1
window.titlebar.padding.width: {inset-1}
window.titlebar.padding.height: {pad}
window.button.width: {pitch}
window.button.height: {button_height}
window.button.spacing: 0
window.button.hover.bg.color: #00000000
window.label.text.justify: center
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
    for part, role in (("close","close"), ("iconify","minimize"), ("max","zoom"), ("max_toggled","zoom")):
        for state in ("active","inactive"):
            for hover in ("","_hover"):
                path = folder/f"{part}{hover}-{state}.svg"
                with cairo.SVGSurface(str(path),pitch,button_height) as surface:
                    surface.set_document_unit(cairo.SVGUnit.PX)
                    draw_light(cairo.Context(surface), role, (pitch-diameter)/2, top-1-pad,
                               active=state=="active", hover=bool(hover), dark=bool(dark),
                               mark="restore" if part=="max_toggled" else "full")


if __name__ == "__main__":
    import sys
    from pathlib import Path
    for line in sys.stdin:
        export_theme(Path(sys.argv[1]), line)
